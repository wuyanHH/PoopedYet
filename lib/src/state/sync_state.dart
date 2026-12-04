import 'dart:async';

import 'package:drift/drift.dart' show TableUpdate, TableUpdateQuery;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/sync/cloudflare_sync_config.dart';
import '../data/sync/sync_merger.dart';
import '../data/sync/sync_service.dart';
import '../providers.dart';
import 'backup_state.dart';
import 'calendar_data.dart';
import 'data_refresh.dart';
import 'settings.dart';

/// 双向同步服务。
final syncServiceProvider = Provider<SyncService>((ref) => SyncService());

/// 同步状态（给界面看的那一份）。
class SyncStatus {
  const SyncStatus({
    this.running = false,
    this.lastSyncAt,
    this.lastMessage,
    this.lastSuccess,
    this.lastStats,
  });

  final bool running;
  final DateTime? lastSyncAt;
  final String? lastMessage;

  /// 上次同步是否失败。null = 还没同步过。
  final bool? lastSuccess;

  final SyncMergeStats? lastStats;

  SyncStatus copyWith({
    bool? running,
    DateTime? lastSyncAt,
    String? lastMessage,
    bool? lastSuccess,
    SyncMergeStats? lastStats,
  }) {
    return SyncStatus(
      running: running ?? this.running,
      lastSyncAt: lastSyncAt ?? this.lastSyncAt,
      lastMessage: lastMessage ?? this.lastMessage,
      lastSuccess: lastSuccess ?? this.lastSuccess,
      lastStats: lastStats ?? this.lastStats,
    );
  }
}

class SyncStatusNotifier extends Notifier<SyncStatus> {
  @override
  SyncStatus build() {
    final mode = ref.watch(syncBackendModeProvider);
    if (mode == SyncBackendMode.cloudflare) {
      final cfg = ref.watch(cloudflareSyncConfigProvider);
      return SyncStatus(
        lastSyncAt: cfg.lastSyncAt,
        lastMessage: cfg.lastSyncStatus,
      );
    }
    final cfg = ref.watch(webDavConfigProvider);
    return SyncStatus(
      lastSyncAt: cfg.lastSyncAt,
      lastMessage: cfg.lastSyncStatus,
    );
  }

  void markRunning() {
    state = state.copyWith(running: true);
  }

  void recordOutcome(SyncOutcome? outcome) {
    if (outcome == null) {
      state = state.copyWith(running: false);
      return;
    }
    state = SyncStatus(
      running: false,
      lastSyncAt: (!outcome.skipped && outcome.success)
          ? DateTime.now()
          : state.lastSyncAt,
      lastMessage: outcome.statusLine,
      lastSuccess: outcome.success,
      lastStats: outcome.stats,
    );
  }
}

final syncStatusProvider =
    NotifierProvider<SyncStatusNotifier, SyncStatus>(SyncStatusNotifier.new);

/// 自动同步协调器：同时调度「Cloudflare 增量」与「WebDAV v2」激活通道。
///
/// 触发时机：
/// 1. 冷启动延迟拉取；
/// 2. 回到前台按模式节流拉取（Cloudflare 10s，WebDAV 3m）；
/// 3. 本地业务表及删除墓碑表变更后防抖推送（Cloudflare 2s，WebDAV 15s）；
/// 4. 退入后台（paused/inactive）时若仍有挂起推送，立即取消定时器并冲刷上传。
class AutoSyncCoordinator with WidgetsBindingObserver {
  AutoSyncCoordinator(this._ref);

  final Ref _ref;

  static const Duration cloudflarePushDebounce = Duration(milliseconds: 800);
  static const Duration webdavPushDebounce = Duration(seconds: 4);
  static const Duration cloudflareResumeMinInterval = Duration(seconds: 3);
  static const Duration webdavResumeMinInterval = Duration(seconds: 30);
  static const Duration startupDelay = Duration(milliseconds: 400);

  Timer? _debounce;
  Timer? _guardReleaseTimer;
  StreamSubscription<Set<TableUpdate>>? _tableSub;
  int _activeLocalWrites = 0;
  bool _pendingDirty = false;
  DateTime? _lastRunAt;
  bool _started = false;

  void start() {
    if (_started) return;
    _started = true;

    WidgetsBinding.instance.addObserver(this);

    // 等待本地数据库初始化（bootstrapProvider）完成后再延迟 400ms 拉取，
    // 既避免与本地建库/默认数据初始化并发，也错开启动页与首帧渲染高峰。
    unawaited(_scheduleStartupSync());

    // 监听业务表 + 墓碑表：无论新增、修改还是物理删除，都能精准感知并入队同步
    final db = _ref.read(databaseProvider);
    _tableSub = db
        .tableUpdates(
          TableUpdateQuery.onAllTables([
            db.poopers,
            db.poopRecords,
            db.poopNotes,
            db.noteTemplates,
            db.syncTombstones,
          ]),
        )
        .listen((_) {
      if (_isSelfWrite()) return;
      scheduleDebouncedPush();
    });
  }

  void dispose() {
    if (!_started) return;
    _started = false;
    WidgetsBinding.instance.removeObserver(this);
    _debounce?.cancel();
    _debounce = null;
    _guardReleaseTimer?.cancel();
    _guardReleaseTimer = null;
    _activeLocalWrites = 0;
    _tableSub?.cancel();
    _tableSub = null;
  }

  Future<void> _scheduleStartupSync() async {
    try {
      await _ref.read(bootstrapProvider.future);
    } catch (_) {
      // 本地初始化失败不阻断后续按需同步检查
    }
    await Future<void>.delayed(startupDelay);
    if (!_started) return;
    unawaited(run(reason: '启动'));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      // 用户改完或删完数据后真正切入后台时，立即冲刷未推送的防抖队列
      // （忽略 inactive，避免系统权限弹窗/下拉通知栏等瞬时失焦误触发同步）
      if (_debounce?.isActive ?? false) {
        _debounce?.cancel();
        _debounce = null;
        unawaited(run(reason: '切后台冲刷'));
      }
      return;
    }

    if (state != AppLifecycleState.resumed) return;

    final mode = _ref.read(syncBackendModeProvider);
    final minInterval = mode == SyncBackendMode.cloudflare
        ? cloudflareResumeMinInterval
        : webdavResumeMinInterval;

    final last = _lastRunAt;
    if (last != null && DateTime.now().difference(last) < minInterval) {
      // 若处于回前台节流窗口内，且 Cloudflare 模式下本地仍有未清空的 Outbox（例如由后台小组件写库产生），
      // 立即绕过节流补推，防止出现“切回前台却因节流窗口未同步”的情况。
      if (mode == SyncBackendMode.cloudflare) {
        unawaited(_flushIfOutboxPending());
      }
      return;
    }
    unawaited(run(reason: '回到前台'));
  }

  Future<void> _flushIfOutboxPending() async {
    if (!_started) return;
    try {
      final db = _ref.read(databaseProvider);
      final pending = await (db.select(db.syncOutbox)..limit(1)).get();
      if (pending.isNotEmpty && _started) {
        unawaited(run(reason: '回到前台补推'));
      }
    } catch (_) {}
  }

  /// 执行一次同步。可显式传入 [modeOverride] 用于界面内针对某个后端手动同步测试。
  Future<SyncOutcome?> run({
    required String reason,
    bool manual = false,
    SyncBackendMode? modeOverride,
  }) async {
    final SyncBackendMode mode =
        modeOverride ?? _ref.read(syncBackendModeProvider);
    if (mode == SyncBackendMode.none) return null;

    if (mode == SyncBackendMode.cloudflare) {
      final cfg = _ref.read(cloudflareSyncConfigProvider);
      if (!cfg.isConfigured) return null;
      if (!manual && !cfg.autoSync) return null;
      return _executeRun(
        runTask: (service, db, prefs) => service.syncCloudflareNow(
          db: db,
          prefs: prefs,
          config: cfg,
          runLocalWrite: _runUnderMergeWriteGuard,
        ),
        mode: mode,
      );
    } else {
      final cfg = _ref.read(webDavConfigProvider);
      if (!cfg.isConfigured) return null;
      if (!manual && !cfg.autoSync) return null;
      return _executeRun(
        runTask: (service, db, prefs) => service.syncNow(
          db: db,
          prefs: prefs,
          config: cfg,
          runLocalWrite: _runUnderMergeWriteGuard,
        ),
        mode: mode,
      );
    }
  }

  Future<SyncOutcome?> _executeRun({
    required Future<SyncOutcome> Function(
      SyncService service,
      dynamic db,
      dynamic prefs,
    ) runTask,
    required SyncBackendMode mode,
  }) async {
    final service = _ref.read(syncServiceProvider);
    if (service.isRunning) {
      // 若同步正在进行中且此时有新写入/触发请求，标记待补推，绝不静默丢弃
      _pendingDirty = true;
      return null;
    }

    _lastRunAt = DateTime.now();
    _ref.read(syncStatusProvider.notifier).markRunning();

    SyncOutcome? outcome;
    try {
      outcome = await runTask(
        service,
        _ref.read(databaseProvider),
        _ref.read(sharedPrefsProvider),
      );
    } finally {
      if (_started) {
        try {
          _ref.read(syncStatusProvider.notifier).recordOutcome(outcome);

          if (outcome != null && !outcome.skipped) {
            if (outcome.localChanged && _started) {
              _refreshDataProviders();
            }
            if (outcome.success) {
              if (mode == SyncBackendMode.cloudflare) {
                final cfState = _ref.read(cloudflareSyncConfigProvider);
                await _ref
                    .read(cloudflareSyncConfigProvider.notifier)
                    .updateSyncCursor(
                      serverSeq: outcome.newServerSeq ?? cfState.lastServerSeq,
                      generation:
                          outcome.newGeneration ?? cfState.serverGeneration,
                      lastTombstoneSyncMs: outcome.newLastTombstoneSyncMs ??
                          cfState.lastTombstoneSyncMs,
                      status: outcome.statusLine,
                    );
              } else {
                await _ref.read(webDavConfigProvider.notifier).updateSyncResult(
                      status: outcome.statusLine,
                    );
              }
            }
          }
        } catch (e) {
          debugPrint('[SYNC-AUTO] 同步收尾状态落盘异常: $e');
        }

        if (_pendingDirty && _started) {
          _pendingDirty = false;
          unawaited(
            Future<void>.microtask(() => unawaited(run(reason: '并发变更补推'))),
          );
        }
      }
    }
    return outcome;
  }

  /// 仅在真正执行云端合流写入本地 SQLite 事务的短暂窗口内开启自我写入抑制，
  /// 事务结束后保留 120ms 排空 Drift 异步表变更通知（由可取消定时器精确控制，避免旧回调干扰新同步）。
  /// 漫长的网络 pull/push 期间不再抑制本地 tableUpdates，确保同步途中用户的操作不会丢失补推。
  Future<T> _runUnderMergeWriteGuard<T>(Future<T> Function() action) async {
    _guardReleaseTimer?.cancel();
    _guardReleaseTimer = null;
    _activeLocalWrites++;
    try {
      return await action();
    } finally {
      _activeLocalWrites--;
      if (_activeLocalWrites <= 0) {
        _activeLocalWrites = 0;
        _guardReleaseTimer?.cancel();
        _guardReleaseTimer = Timer(const Duration(milliseconds: 120), () {
          _guardReleaseTimer = null;
          if (!_started) return;
          if (_pendingDirty) {
            _pendingDirty = false;
            scheduleDebouncedPush();
          }
        });
      }
    }
  }

  /// 触发一次防抖推送（供本地表变更监听与跨引擎小组件写库通知复用）。
  void scheduleDebouncedPush() {
    final mode = _ref.read(syncBackendModeProvider);
    if (mode == SyncBackendMode.none) return;

    final service = _ref.read(syncServiceProvider);
    if (service.isRunning || _isSelfWrite()) {
      _pendingDirty = true;
      return;
    }

    final delay = mode == SyncBackendMode.cloudflare
        ? cloudflarePushDebounce
        : webdavPushDebounce;

    _debounce?.cancel();
    _debounce = Timer(delay, () {
      unawaited(run(reason: '数据变更'));
    });
  }

  bool _isSelfWrite() => _activeLocalWrites > 0 || _guardReleaseTimer != null;

  void _refreshDataProviders() {
    invalidateAllRecordProviders(_ref);
  }
}

final autoSyncCoordinatorProvider = Provider<AutoSyncCoordinator>((ref) {
  final coordinator = AutoSyncCoordinator(ref);
  ref.onDispose(coordinator.dispose);
  coordinator.start();
  return coordinator;
});
