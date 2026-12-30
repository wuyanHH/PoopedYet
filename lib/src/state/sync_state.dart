import 'dart:async';

import 'package:drift/drift.dart' show TableUpdate, TableUpdateQuery;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/database.dart';
import '../data/queries.dart';
import '../data/security/credential_cipher.dart';
import '../data/sync/cloudflare_sync_config.dart';
import '../data/sync/sync_merger.dart';
import '../data/sync/sync_service.dart';
import '../providers.dart';
import 'backup_state.dart';
import 'calendar_data.dart';
import 'data_refresh.dart';
import 'settings.dart';

/// 判断当前是否已配置云同步后端且开启了自动同步（供协调器与 UI 入口共用）。
bool isAutoSyncReady(T Function<T>(ProviderListenable<T>) read) {
  final mode = read(syncBackendModeProvider);
  return switch (mode) {
    SyncBackendMode.cloudflare => () {
        final cfg = read(cloudflareSyncConfigProvider);
        return cfg.isConfigured && cfg.autoSync;
      }(),
    SyncBackendMode.webdav => () {
        final cfg = read(webDavConfigProvider);
        return cfg.isConfigured && cfg.autoSync;
      }(),
    SyncBackendMode.none => false,
  };
}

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
    // 仅监听同步通道模式切换（mode）；禁止 watch 整个配置对象，
    // 否则每次同步收尾 updateSyncCursor / updateSyncResult 或跨进程 reloadFromPrefs
    // 都会触发 build() 重建，瞬间把 running / lastSuccess / lastStats 冲毁清零！
    final mode = ref.watch(syncBackendModeProvider);
    if (mode == SyncBackendMode.cloudflare) {
      final cfg = ref.read(cloudflareSyncConfigProvider);
      ref.listen(cloudflareSyncConfigProvider, (_, next) {
        final newerCrossProcessSync = next.lastSyncAt != null &&
            (state.lastSyncAt == null ||
                next.lastSyncAt!.isAfter(state.lastSyncAt!));
        // 仅当原状态处于失败（false）且接收到更新的同步时间戳时才清掉红框标记，
        // 避免同进程刚置为 true 后紧接写盘 updateSyncCursor 时把 true 洗回 null
        final nextSuccess = (state.lastSuccess == false && newerCrossProcessSync)
            ? null
            : state.lastSuccess;
        state = SyncStatus(
          running: state.running,
          lastSyncAt: next.lastSyncAt ?? state.lastSyncAt,
          lastMessage: next.lastSyncStatus ?? state.lastMessage,
          lastSuccess: nextSuccess,
          lastStats: state.lastStats,
        );
      });
      return SyncStatus(
        lastSyncAt: cfg.lastSyncAt,
        lastMessage: cfg.lastSyncStatus,
      );
    }
    final cfg = ref.read(webDavConfigProvider);
    ref.listen(webDavConfigProvider, (_, next) {
      final newerCrossProcessSync = next.lastSyncAt != null &&
          (state.lastSyncAt == null ||
              next.lastSyncAt!.isAfter(state.lastSyncAt!));
      final nextSuccess = (state.lastSuccess == false && newerCrossProcessSync)
          ? null
          : state.lastSuccess;
      state = SyncStatus(
        running: state.running,
        lastSyncAt: next.lastSyncAt ?? state.lastSyncAt,
        lastMessage: next.lastSyncStatus ?? state.lastMessage,
        lastSuccess: nextSuccess,
        lastStats: state.lastStats,
      );
    });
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
/// 2. 回到前台按模式节流拉取（Cloudflare 3s，WebDAV 30s / 进行中时 10s）；
/// 3. 本地业务表及删除墓碑表变更后防抖推送（Cloudflare 800ms，WebDAV 4s）；
/// 4. 存在未结束的「进行中」记录时，仅在前台开启轻量轮询（Cloudflare 15s，WebDAV 45s），
///    一旦全部记录收敛结束或切入后台立即停表，零常驻后台耗电；
/// 5. 退入后台（paused/detached）时若仍有挂起推送，立即取消定时器并冲刷上传。
class AutoSyncCoordinator with WidgetsBindingObserver {
  AutoSyncCoordinator(this._ref);

  final Ref _ref;

  static const Duration cloudflarePushDebounce = Duration(milliseconds: 400);
  static const Duration webdavPushDebounce = Duration(seconds: 2);
  static const Duration cloudflareResumeMinInterval = Duration(seconds: 3);
  static const Duration webdavResumeMinInterval = Duration(seconds: 30);
  static const Duration webdavActiveResumeMinInterval = Duration(seconds: 10);
  static const Duration cloudflareActivePollInterval = Duration(seconds: 6);
  // 前台空闲心跳指数退避阶梯：有活动/变更时立刻回落至 20s，持续静默时逐步放宽减少耗电与请求量
  static const List<Duration> cloudflareIdlePollBackoff = [
    Duration(seconds: 20),
    Duration(seconds: 60),
    Duration(seconds: 120),
  ];
  static const Duration webdavActivePollInterval = Duration(seconds: 30);
  static const Duration detailInspectMinInterval = Duration(seconds: 3);
  static const Duration startupDelay = Duration(milliseconds: 400);

  Timer? _debounce;
  Timer? _guardReleaseTimer;
  Timer? _startupTimer;
  Timer? _activePollTimer;
  SyncBackendMode? _activePollMode;
  Duration? _activePollInterval;
  int _idlePollBackoffStep = 0;
  // 心跳世代计数器：每次取消定时器、复位退避或切后台时自增，防止旧异步心跳误推进退避步长
  int _pollGeneration = 0;
  // 标记当前是否正在执行由心跳 Timer 发起的 run()，期间禁止 _executeRun 收尾抢先重排定时器并自增 _pollGeneration
  bool _pollRunInFlight = false;
  StreamSubscription<Set<TableUpdate>>? _tableSub;
  int _activeLocalWrites = 0;
  bool _pendingDirty = false;
  DateTime? _lastRunAt;
  DateTime? _immediatePushSuppressUntil;
  bool _started = false;
  bool _isForeground = true;
  bool _hasOngoingRecords = false;
  bool _evaluatingOngoing = false;
  bool _reevaluateOngoingPending = false;

  void start() {
    if (_started) return;
    _started = true;

    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _isForeground = lifecycle != AppLifecycleState.paused &&
        lifecycle != AppLifecycleState.detached &&
        lifecycle != AppLifecycleState.hidden;

    WidgetsBinding.instance.addObserver(this);

    // 监听后端模式与自动同步开关变化，动态启停进行中记录的前台轻量轮询
    _ref.listen<SyncBackendMode>(
      syncBackendModeProvider,
      (_, _) => unawaited(_refreshActivePollingSchedule()),
    );
    _ref.listen<(bool, bool)>(
      cloudflareSyncConfigProvider.select((c) => (c.isConfigured, c.autoSync)),
      (_, _) => unawaited(_refreshActivePollingSchedule()),
    );
    _ref.listen<(bool, bool)>(
      webDavConfigProvider.select((c) => (c.isConfigured, c.autoSync)),
      (_, _) => unawaited(_refreshActivePollingSchedule()),
    );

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
            db.timeEntries,
          ]),
        )
        .listen((_) {
      // 无论本地操作还是云端合流落库，记录状态都可能刚变为进行中或已结束，需同步更新轮询调度
      unawaited(_refreshActivePollingSchedule());
      if (_isSelfWrite()) return;
      final suppressUntil = _immediatePushSuppressUntil;
      if (suppressUntil != null && DateTime.now().isBefore(suppressUntil)) {
        return;
      }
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
    _startupTimer?.cancel();
    _startupTimer = null;
    _cancelActivePollTimer();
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
    if (!_started) return;
    await _refreshActivePollingSchedule();
    if (!_started) return;
    _startupTimer?.cancel();
    _startupTimer = Timer(startupDelay, () {
      _startupTimer = null;
      if (!_started) return;
      unawaited(run(reason: '启动'));
    });
  }

  static const MethodChannel _widgetChannel =
      MethodChannel('com.poopedyet.app/widget');

  Future<bool> _hasPendingOutbox() async {
    try {
      final db = _ref.read(databaseProvider);
      final pending = await (db.select(db.syncOutbox)..limit(1)).get();
      return pending.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<void> _scheduleNativeRetry() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _widgetChannel.invokeMethod<void>('scheduleBackgroundSyncRetry');
    } catch (_) {
      // 非 Android 环境或通道未挂载（单测）时静默忽略
    }
  }

  Future<void> _cancelNativeRetry() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _widgetChannel.invokeMethod<void>('cancelBackgroundSyncRetry');
    } catch (_) {
      // 非 Android 环境或通道未挂载（单测）时静默忽略
    }
  }

  Future<void> _scheduleNativeRetryIfOutboxPending() async {
    if (!_canAutoSync()) return;
    if (await _hasPendingOutbox()) {
      await _scheduleNativeRetry();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _isForeground = false;
      _cancelActivePollTimer();
      // 用户改完或删完数据后真正切入后台时，立即冲刷未推送的防抖队列
      // （忽略 inactive，避免系统权限弹窗/下拉通知栏等瞬时失焦误触发同步）；
      // 同时若仍有未送达的 outbox 或在途同步，排入原生 JobScheduler 作为离线/被杀兜底补推。
      final hadDebounce = _debounce?.isActive ?? false;
      if (hadDebounce) {
        _debounce?.cancel();
        _debounce = null;
        unawaited(_scheduleNativeRetry());
        unawaited(run(reason: '切后台冲刷'));
      } else if (_canAutoSync()) {
        if (_ref.read(syncServiceProvider).isRunning) {
          unawaited(_scheduleNativeRetry());
        } else {
          unawaited(_scheduleNativeRetryIfOutboxPending());
        }
      }
      return;
    }

    if (state != AppLifecycleState.resumed) return;
    _isForeground = true;
    unawaited(_syncOnResume());
  }

  bool _canAutoSync() => isAutoSyncReady(_ref.read);

  void _cancelActivePollTimer() {
    _pollGeneration++;
    _activePollTimer?.cancel();
    _activePollTimer = null;
    _activePollMode = null;
    _activePollInterval = null;
  }

  /// 复位前台空闲心跳退避档位（发生本地变更、拉到远端变更、切回前台或出现进行中记录时调用）。
  void _resetIdleBackoff() {
    _pollGeneration++;
    _idlePollBackoffStep = 0;
  }

  Future<void> _refreshActivePollingSchedule() async {
    if (!_started) return;
    if (_evaluatingOngoing) {
      _reevaluateOngoingPending = true;
      return;
    }

    _evaluatingOngoing = true;
    try {
      do {
        _reevaluateOngoingPending = false;
        var hasOngoing = false;
        try {
          hasOngoing = await _ref.read(databaseProvider).hasOngoingRecord();
        } catch (_) {
          hasOngoing = false;
        }
        if (!_started) return;
        _hasOngoingRecords = hasOngoing;
        if (!_pollRunInFlight) {
          _syncActivePollTimer();
        }
      } while (_reevaluateOngoingPending && _started);
    } finally {
      _evaluatingOngoing = false;
    }
  }

  void _syncActivePollTimer() {
    if (!_started || !_isForeground || !_canAutoSync()) {
      _cancelActivePollTimer();
      return;
    }

    final mode = _ref.read(syncBackendModeProvider);
    if (mode == SyncBackendMode.cloudflare && _hasOngoingRecords) {
      _resetIdleBackoff();
    }
    final Duration? interval = switch (mode) {
      SyncBackendMode.cloudflare => _hasOngoingRecords
          ? cloudflareActivePollInterval
          : cloudflareIdlePollBackoff[_idlePollBackoffStep
              .clamp(0, cloudflareIdlePollBackoff.length - 1)],
      SyncBackendMode.webdav =>
        _hasOngoingRecords ? webdavActivePollInterval : null,
      SyncBackendMode.none => null,
    };

    if (interval == null) {
      _cancelActivePollTimer();
      return;
    }

    if (_activePollTimer != null &&
        _activePollMode == mode &&
        _activePollInterval == interval) {
      return;
    }

    _cancelActivePollTimer();
    final gen = _pollGeneration;
    _activePollMode = mode;
    _activePollInterval = interval;
    // 使用单次 Timer 链式调度，便于 Cloudflare 空闲心跳平滑执行指数退避（20s -> 60s -> 120s）
    _activePollTimer = Timer(interval, () {
      _activePollTimer = null;
      _activePollMode = null;
      _activePollInterval = null;
      if (!_started ||
          !_isForeground ||
          !_canAutoSync() ||
          gen != _pollGeneration) {
        return;
      }
      final currentMode = _ref.read(syncBackendModeProvider);
      if (currentMode == SyncBackendMode.webdav && !_hasOngoingRecords) {
        return;
      }
      unawaited(() async {
        _pollRunInFlight = true;
        try {
          final outcome = await run(
            reason: _hasOngoingRecords ? '进行中轮询' : '前台增量心跳',
          );
          // 若异步等待期间已切后台、被复位退避或重新调度，绝不让旧心跳回调污染退避档位
          if (!_started ||
              !_isForeground ||
              !_canAutoSync() ||
              gen != _pollGeneration) {
            return;
          }
          final latestMode = _ref.read(syncBackendModeProvider);
          if (latestMode == SyncBackendMode.cloudflare && !_hasOngoingRecords) {
            final isIdleSuccess = outcome != null &&
                outcome.success &&
                !outcome.skipped &&
                !outcome.localChanged &&
                !outcome.uploaded;
            if (outcome != null && (outcome.localChanged || outcome.uploaded)) {
              _idlePollBackoffStep = 0;
            } else if (isIdleSuccess &&
                _idlePollBackoffStep < cloudflareIdlePollBackoff.length - 1) {
              _idlePollBackoffStep++;
            }
          }
        } finally {
          _pollRunInFlight = false;
          if (_started && _isForeground && _canAutoSync()) {
            _syncActivePollTimer();
          }
        }
      }());
    });
  }

  /// 关键状态变更（开屙 / 完成打卡）后立即发起一次推送，跳过防抖等待以防止切后台丢同步。
  void requestImmediatePush(String reason) {
    if (!_started || !_canAutoSync()) return;
    _resetIdleBackoff();
    _debounce?.cancel();
    _debounce = null;
    // 短暂抑制紧随其后的 Drift 异步表变更通知，避免同一批写入误设 _pendingDirty 导致二次重复推送
    _immediatePushSuppressUntil =
        DateTime.now().add(const Duration(milliseconds: 250));
    unawaited(run(reason: reason));
  }

  /// 同步跨进程磁盘配置（由后台小组件/通知栏引擎更新的游标与待补推标记）至主进程内存。
  Future<void> _reloadCrossProcessPrefs() async {
    try {
      final prefs = _ref.read(sharedPrefsProvider);
      await prefs.reload();
      await CredentialCipher.hydrate(prefs);
      if (!_started) return;
      _ref.read(syncBackendModeProvider.notifier).reloadFromPrefs();
      _ref.read(cloudflareSyncConfigProvider.notifier).reloadFromPrefs();
      _ref.read(webDavConfigProvider.notifier).reloadFromPrefs();
    } catch (e) {
      if (kDebugMode) debugPrint('[SYNC-AUTO] 重载跨进程配置失败: $e');
    }
  }

  /// 回到前台时的统一对齐与拉取入口（先对齐后台引擎可能写盘的新游标，再按节流拉取或补推）。
  Future<void> _syncOnResume() async {
    _resetIdleBackoff();
    await _reloadCrossProcessPrefs();
    if (!_started) return;
    await _refreshActivePollingSchedule();
    if (!_started) return;

    final mode = _ref.read(syncBackendModeProvider);
    final minInterval = mode == SyncBackendMode.cloudflare
        ? cloudflareResumeMinInterval
        : (_hasOngoingRecords
            ? webdavActiveResumeMinInterval
            : webdavResumeMinInterval);

    final last = _lastRunAt;
    if (last != null && DateTime.now().difference(last) < minInterval) {
      await _flushIfWidgetOrOutboxPending();
      return;
    }
    unawaited(run(reason: '回到前台'));
  }

  /// 处理来自桌面小组件/通知栏后台引擎的数据变更通知：
  /// 先重载磁盘最新游标，仅当后台直传未完成时才由主进程补推。
  Future<void> handleExternalWidgetMutation() async {
    if (!_started) return;
    await _reloadCrossProcessPrefs();
    if (!_started) return;
    await _refreshActivePollingSchedule();
    if (!_started) return;
    await _flushIfWidgetOrOutboxPending();
  }

  Future<void> _flushIfWidgetOrOutboxPending() async {
    if (!_started || !_canAutoSync()) return;
    try {
      final prefs = _ref.read(sharedPrefsProvider);
      final widgetPending =
          prefs.getBool(SyncService.kWidgetPendingPushKey) ?? false;
      if (widgetPending) {
        unawaited(run(reason: '小组件变更补推'));
        return;
      }

      if (_ref.read(syncBackendModeProvider) == SyncBackendMode.cloudflare) {
        final db = _ref.read(databaseProvider);
        final pending = await (db.select(db.syncOutbox)..limit(1)).get();
        if (pending.isNotEmpty && _started) {
          unawaited(run(reason: '回到前台补推'));
        }
      }
    } catch (_) {}
  }

  /// 若当前启用了自动同步且距离上次同步已超过 [minInterval]，则触发一次静默拉取。
  ///
  /// 供点进「进行中记录详情页」等入口按需调用，避免在短时间窗口内重复打请求。
  Future<SyncOutcome?> runIfStale({
    required String reason,
    Duration minInterval = detailInspectMinInterval,
  }) async {
    if (!_started || !_canAutoSync()) return null;
    final last = _lastRunAt;
    if (last != null && DateTime.now().difference(last) < minInterval) {
      return null;
    }
    return run(reason: reason);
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
      AppDatabase db,
      SharedPreferences prefs,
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
              _resetIdleBackoff();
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
              await _ref
                  .read(sharedPrefsProvider)
                  .setBool(SyncService.kWidgetPendingPushKey, false);
              if (!(await _hasPendingOutbox())) {
                await _cancelNativeRetry();
              }
            } else if (_canAutoSync()) {
              await _scheduleNativeRetryIfOutboxPending();
            }
          }
        } catch (e) {
          if (kDebugMode) debugPrint('[SYNC-AUTO] 同步收尾状态落盘异常: $e');
        }

        unawaited(_refreshActivePollingSchedule());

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
    _resetIdleBackoff();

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

/// 本地 `sync_outbox` 当前滞留待上传的变更条数（供云同步面板透明展示）。
///
/// 正常同步完成后应为 0；若离线或弱网未送达，界面会直接提示具体积压条数。
final pendingSyncOutboxCountProvider = FutureProvider.autoDispose<int>((ref) async {
  final db = ref.watch(databaseProvider);
  final row = await db
      .customSelect('SELECT COUNT(*) AS cnt FROM sync_outbox')
      .getSingle();
  return row.read<int>('cnt');
});

final autoSyncCoordinatorProvider = Provider<AutoSyncCoordinator>((ref) {
  final coordinator = AutoSyncCoordinator(ref);
  ref.onDispose(coordinator.dispose);
  coordinator.start();
  return coordinator;
});
