import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' as drift;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../domain/bristol_scale.dart';
import '../../state/settings.dart';
import '../../widget/widget_binding.dart';
import '../../widget/widget_snapshot_service.dart';
import '../backup/backup_model.dart';
import '../backup/backup_service.dart';
import '../backup/webdav_client.dart';
import '../backup/webdav_config.dart';
import '../database.dart';
import '../tables.dart';
import 'cloudflare_sync_client.dart';
import 'cloudflare_sync_config.dart';
import 'sync_merger.dart';
import 'sync_model.dart';
import 'time_sync_service.dart';


part 'webdav_sync_engine.dart';
part 'cloudflare_sync_engine.dart';
part 'cloudflare_delta_applier.dart';
part 'sync_batch_dao.dart';

/// 一次同步为什么没干活。
enum SyncSkipReason {
  /// 还没配同步服务。用户没启用云同步，不该报错。
  notConfigured,

  /// 上一次同步还没跑完。静默跳过，不排队。
  alreadyRunning,
}

/// 一次同步的结论。
class SyncOutcome {
  const SyncOutcome({
    required this.success,
    required this.message,
    this.skipped = false,
    this.skipReason,
    this.stats,
    this.remoteExisted = false,
    this.uploaded = false,
    this.localChanged = false,
    this.finishedAt,
    this.newServerSeq,
    this.newGeneration,
    this.newLastTombstoneSyncMs,
  });

  final bool success;
  final String message;
  final bool skipped;
  final SyncSkipReason? skipReason;

  /// 本次合并/增量拉取动了多少数据。跳过时为空。
  final SyncMergeStats? stats;

  /// 云端是否已经存在数据。
  final bool remoteExisted;

  /// 本次是否向云端回写了数据。
  final bool uploaded;

  /// 本次是否实际修改了本地 SQLite 数据（用于决定是否刷新小组件快照和页面缓存）。
  final bool localChanged;

  final DateTime? finishedAt;

  /// Cloudflare 模式成功后的最新服务端游标与代次。
  final int? newServerSeq;
  final int? newGeneration;
  final int? newLastTombstoneSyncMs;

  factory SyncOutcome.skipped(SyncSkipReason reason, String message) =>
      SyncOutcome(
        success: true,
        message: message,
        skipped: true,
        skipReason: reason,
      );

  factory SyncOutcome.failure(String message, {bool localChanged = false}) =>
      SyncOutcome(
        success: false,
        message: message,
        localChanged: localChanged,
      );

  /// 给状态行用的一句话。
  String get statusLine {
    if (skipped) return message;
    if (!success) return message;
    final tail = uploaded ? '已回写云端' : '云端无需改动';
    final detail = stats?.summary ?? '';
    return detail.isEmpty ? tail : '$detail · $tail';
  }
}

/// 同步合流写库期间的自我写入抑制包装器类型。
typedef LocalWriteGuard = Future<R> Function<R>(Future<R> Function() action);

/// 双向同步编排层（支持 Cloudflare Workers + D1 v2 增量与 WebDAV v2 乐观锁）。
class SyncService {
  SyncService();

  bool _running = false;
  bool get isRunning => _running;

  static const String _kDeviceIdKey = 'sync.deviceId';

  /// 后台小组件/通知栏写库后留下的待同步标记键，用于跨进程兜底补推。
  static const String kWidgetPendingPushKey = 'sync.widgetPendingPush';

  static const int _maxWebDavConflictRetries = 3;

  /// 解析当前生效的云同步后端模式（与主进程 Provider 逻辑完全一致）。
  static SyncBackendMode resolveActiveMode(SharedPreferences prefs) {
    if (CloudflareSyncConfig.hasSavedMode(prefs)) {
      return CloudflareSyncConfig.loadMode(prefs);
    }
    if (CloudflareSyncConfig.load(prefs).isConfigured) {
      return SyncBackendMode.cloudflare;
    }
    if (WebDavConfig.load(prefs).isConfigured) {
      return SyncBackendMode.webdav;
    }
    return SyncBackendMode.none;
  }

  /// 供桌面小组件、通知栏无界面后台引擎与 JobScheduler 补推任务在写库后直接上云同步。
  ///
  /// 1. 优先保证桌面小组件已刷新后再调用本方法；
  /// 2. 同时兼容 Cloudflare D1 增量同步与 WebDAV v2 同步；
  /// 3. 默认 [includeTimeEntries] 为 `false`，仅同步排便核心增量，避免时光手帐/原图分片挤占后台窗口；
  /// 4. 无论超时或网络异常均不抛出，保留 [kWidgetPendingPushKey] 以便后台补推或主进程下次补推；
  /// 5. 返回 `true` 表示无需补推（未配置、关闭自动同步或本次已成功送达），
  ///    返回 `false` 表示本次失败、超时或被跳过，调用方应排入系统后台补推任务。
  Future<bool> syncFromBackgroundAction({
    required AppDatabase db,
    required SharedPreferences prefs,
    Duration timeout = const Duration(seconds: 6),
    bool includeTimeEntries = false,
  }) async {
    try {
      await prefs.setBool(kWidgetPendingPushKey, true);
      final mode = resolveActiveMode(prefs);
      if (mode == SyncBackendMode.none) {
        await prefs.setBool(kWidgetPendingPushKey, false);
        return true;
      }

      SyncOutcome? outcome;
      if (mode == SyncBackendMode.cloudflare) {
        final cfg = CloudflareSyncConfig.load(prefs);
        if (!cfg.isConfigured || !cfg.autoSync) {
          await prefs.setBool(kWidgetPendingPushKey, false);
          return true;
        }
        outcome = await syncCloudflareNow(
          db: db,
          prefs: prefs,
          config: cfg,
          includeTimeEntries: includeTimeEntries,
        ).timeout(timeout);
        if (outcome.success && !outcome.skipped) {
          await cfg
              .copyWith(
                lastServerSeq: outcome.newServerSeq ?? cfg.lastServerSeq,
                serverGeneration: outcome.newGeneration ?? cfg.serverGeneration,
                lastTombstoneSyncMs:
                    outcome.newLastTombstoneSyncMs ?? cfg.lastTombstoneSyncMs,
                lastSyncAt: DateTime.now(),
                lastSyncStatus: outcome.statusLine,
              )
              .save(prefs);
          await prefs.setBool(kWidgetPendingPushKey, false);
        }
      } else {
        final cfg = WebDavConfig.load(prefs);
        if (!cfg.isConfigured || !cfg.autoSync) {
          await prefs.setBool(kWidgetPendingPushKey, false);
          return true;
        }
        outcome =
            await syncNow(db: db, prefs: prefs, config: cfg).timeout(timeout);
        if (outcome.success && !outcome.skipped) {
          await cfg
              .copyWith(
                lastSyncAt: DateTime.now(),
                lastSyncStatus: outcome.statusLine,
              )
              .save(prefs);
          await prefs.setBool(kWidgetPendingPushKey, false);
        }
      }

      if (outcome.localChanged) {
        await WidgetSyncManager.sync(db);
      }
      return outcome.success && !outcome.skipped;
    } catch (e) {
      // 超时或离线时不中断后台收尾，保留 pending 标记与本地 outbox 等后台补推或主进程恢复后重试
      if (kDebugMode) {
        debugPrint('[WIDGET-SYNC] 后台动作直传上云未完成，已留存待补推: $e');
      }
      return false;
    }
  }

  static const int _pullPageBatchLimit = 200;
  static const int _maxPullPages = 200;
  static const int _maxResetRetries = 5;

  /// 循环分页拉取 `seq > since` 的全部服务端批次，并在遇到 `resetRequired` 时自动归零重拉。
  Future<CloudflarePullPayload> _pullAllPages({
    required CloudflareSyncClient client,
    required int since,
    required int generation,
  }) async {
    var cursor = since;
    var currentGen = generation;
    var anyResetRequired = false;
    var latestSeq = since;
    var completed = false;
    var resetCount = 0;

    final poopersById = <String, Map<String, dynamic>>{};
    final recordsById = <String, Map<String, dynamic>>{};
    final notesById = <String, Map<String, dynamic>>{};
    final templatesById = <String, Map<String, dynamic>>{};
    final tombstonesByKey = <String, Map<String, dynamic>>{};

    for (var pageIndex = 0; pageIndex < _maxPullPages; pageIndex++) {
      final page = await client.pull(
        since: cursor,
        generation: currentGen,
        limit: _pullPageBatchLimit,
      );

      // 若中途服务端代次变更或游标倒退，清空已聚合缓存重新从 0 全量分页拉取（限制重试上限防死循环）
      if (pageIndex > 0 &&
          (page.resetRequired || page.generation != currentGen)) {
        resetCount++;
        if (resetCount > _maxResetRetries) {
          throw StateError('云端同步代次连续重置超过 $_maxResetRetries 次，已中止拉取');
        }
        poopersById.clear();
        recordsById.clear();
        notesById.clear();
        templatesById.clear();
        tombstonesByKey.clear();
        anyResetRequired = true;
        currentGen = page.generation;
        cursor = 0;
        latestSeq = 0;
        continue;
      }

      if (page.resetRequired) anyResetRequired = true;
      currentGen = page.generation;
      latestSeq = page.serverSeq;

      for (final item in page.poopers) {
        final id = item['id']?.toString();
        if (id != null) poopersById[id] = item;
      }
      for (final item in page.records) {
        final id = item['id']?.toString();
        if (id != null) recordsById[id] = item;
      }
      for (final item in page.notes) {
        final id = item['id']?.toString();
        if (id != null) notesById[id] = item;
      }
      for (final item in page.templates) {
        final id = item['id']?.toString();
        if (id != null) templatesById[id] = item;
      }
      for (final item in page.tombstones) {
        final key = '${item['entityType']}#${item['entityId']}';
        final prev = tombstonesByKey[key];
        final prevTs = (prev?['deletedAtMs'] as num?)?.toInt() ?? -1;
        final nextTs = (item['deletedAtMs'] as num?)?.toInt() ?? 0;
        if (prev == null || nextTs >= prevTs) {
          tombstonesByKey[key] = item;
        }
      }

      if (!page.hasMore || page.serverSeq <= cursor) {
        completed = true;
        break;
      }
      cursor = page.serverSeq;
    }

    if (!completed) {
      // 超出页数上限绝不静默返回残缺快照或推进游标，避免漏拉云端历史数据
      throw StateError('云端增量分页超过上限（$_maxPullPages 页），已中止同步并保留原游标');
    }

    return CloudflarePullPayload(
      serverSeq: latestSeq,
      latestServerSeq: latestSeq,
      hasMore: false,
      generation: currentGen,
      resetRequired: anyResetRequired,
      poopers: poopersById.values.toList(),
      records: recordsById.values.toList(),
      notes: notesById.values.toList(),
      templates: templatesById.values.toList(),
      tombstones: tombstonesByKey.values.toList(),
    );
  }

  /// 执行 WebDAV v2 双向同步（含墓碑、LWW 与 ETag 乐观锁自动并发重试）。
  Future<SyncOutcome> syncNow({
    required AppDatabase db,
    required SharedPreferences prefs,
    required WebDavConfig config,
    LocalWriteGuard? runLocalWrite,
  }) async {
    if (!config.isConfigured) {
      return SyncOutcome.skipped(
        SyncSkipReason.notConfigured,
        '尚未配置 WebDAV 服务器',
      );
    }
    if (_running) {
      return SyncOutcome.skipped(
        SyncSkipReason.alreadyRunning,
        '上一次同步还在进行中',
      );
    }

    _running = true;
    try {
      return await _runWebDav(
        db: db,
        prefs: prefs,
        config: config,
        runLocalWrite: runLocalWrite,
      );
    } finally {
      _running = false;
    }
  }

  /// 执行 Cloudflare Workers + D1 v2 多端增量同步。
  ///
  /// [includeTimeEntries] 为 `false` 时跳过时光手帐与原图分片同步，供后台极速补推使用。
  Future<SyncOutcome> syncCloudflareNow({
    required AppDatabase db,
    required SharedPreferences prefs,
    required CloudflareSyncConfig config,
    LocalWriteGuard? runLocalWrite,
    bool includeTimeEntries = true,
  }) async {
    if (!config.isConfigured) {
      return SyncOutcome.skipped(
        SyncSkipReason.notConfigured,
        '尚未配置 Cloudflare 同步服务',
      );
    }
    if (_running) {
      return SyncOutcome.skipped(
        SyncSkipReason.alreadyRunning,
        '上一次同步还在进行中',
      );
    }

    _running = true;
    try {
      return await _runCloudflare(
        db: db,
        prefs: prefs,
        config: config,
        runLocalWrite: runLocalWrite,
        includeTimeEntries: includeTimeEntries,
      );
    } catch (e) {
      return SyncOutcome.failure('Cloudflare 同步失败：$e');
    } finally {
      _running = false;
    }
  }

  Future<T> _withLocalWriteGuard<T>(
    Future<T> Function() action,
    LocalWriteGuard? guard,
  ) =>
      guard != null ? guard<T>(action) : action();

  // ==========================================================================
  //  测试转发入口
  // ==========================================================================

  @visibleForTesting
  Future<SyncMergeStats> applyCloudflareDeltaForTest(
    AppDatabase db,
    SyncSnapshot delta,
  ) =>
      db.transaction(() => _applyCloudflareDelta(db, delta));

  Future<String> _ensureDeviceId(SharedPreferences prefs) async {
    final existing = prefs.getString(_kDeviceIdKey);
    if (existing != null && existing.isNotEmpty) return existing;

    final id = const Uuid().v4();
    await prefs.setString(_kDeviceIdKey, id);
    return id;
  }

  String _deviceName(String deviceId) {
    final short = deviceId.length >= 4 ? deviceId.substring(0, 4) : deviceId;
    return '${Platform.operatingSystem}·$short';
  }
}

extension on SyncTombstone {
  Map<String, dynamic> toJsonMap() => {
        'entityType': entityType,
        'entityId': entityId,
        'deletedAtMs': deletedAtMs,
      };
}
