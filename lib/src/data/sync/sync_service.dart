import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' as drift;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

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

/// 一次同步为什么没干活。
enum SyncSkipReason {
  /// 还没配同步服务。用户没启用云同步，不该报错。
  notConfigured,

  /// 配了，但用户把自动同步关掉了（手动同步不会走到这里）。
  disabled,

  /// 上一次同步还没跑完。静默跳过，不排队。
  alreadyRunning,

  /// 数据库是空的、云端也没有文件，没什么可同步的。
  nothingToDo,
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

  /// 供桌面小组件与通知栏无界面后台引擎在写库后直接上云同步。
  ///
  /// 1. 优先保证桌面小组件已刷新后再调用本方法；
  /// 2. 同时兼容 Cloudflare D1 增量同步与 WebDAV v2 同步；
  /// 3. 无论超时或网络异常均不抛出，保留 [kWidgetPendingPushKey] 以便主进程下次补推。
  Future<void> syncFromBackgroundAction({
    required AppDatabase db,
    required SharedPreferences prefs,
    Duration timeout = const Duration(seconds: 7),
  }) async {
    try {
      await prefs.setBool(kWidgetPendingPushKey, true);
      final mode = resolveActiveMode(prefs);
      if (mode == SyncBackendMode.none) {
        await prefs.setBool(kWidgetPendingPushKey, false);
        return;
      }

      SyncOutcome? outcome;
      if (mode == SyncBackendMode.cloudflare) {
        final cfg = CloudflareSyncConfig.load(prefs);
        if (!cfg.isConfigured || !cfg.autoSync) {
          await prefs.setBool(kWidgetPendingPushKey, false);
          return;
        }
        outcome = await syncCloudflareNow(db: db, prefs: prefs, config: cfg)
            .timeout(timeout);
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
          return;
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
    } catch (e) {
      // 超时或离线时不中断后台收尾，保留 pending 标记与本地 outbox 等主进程恢复后补推
      debugPrint('[WIDGET-SYNC] 后台动作直传上云未完成，已留存待补推: $e');
    }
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
  Future<SyncOutcome> syncCloudflareNow({
    required AppDatabase db,
    required SharedPreferences prefs,
    required CloudflareSyncConfig config,
    LocalWriteGuard? runLocalWrite,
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
  //  通道 1：WebDAV v2（全量合并 + ETag If-Match 重试）
  // ==========================================================================

  Future<SyncOutcome> _runWebDav({
    required AppDatabase db,
    required SharedPreferences prefs,
    required WebDavConfig config,
    LocalWriteGuard? runLocalWrite,
  }) async {
    final client = WebDavClient(config: config);
    const backupService = BackupService();
    // 累计多轮冲突重试过程中是否曾修改过本地数据库，防止后续重试无本地改动时把 localChanged 冲掉
    var anyLocalChanged = false;

    try {
      for (var attempt = 0; attempt < _maxWebDavConflictRetries; attempt++) {
        WebDavDownloadResult? downloadRes;
        try {
          downloadRes = await client.downloadFileIfExistsWithEtag(
            fileName: kSyncFileName,
          );
        } on HttpException catch (e) {
          return SyncOutcome.failure(
            '读取云端同步文件失败：${e.message}',
            localChanged: anyLocalChanged,
          );
        }

        SyncEnvelope? remoteEnvelope;
        if (downloadRes != null) {
          try {
            remoteEnvelope = SyncEnvelope.decode(downloadRes.content);
          } catch (e) {
            return SyncOutcome.failure(
              '云端同步文件无法解析，已中止本次同步以免把云端覆盖成空：$e',
              localChanged: anyLocalChanged,
            );
          }
        }

        final remoteSnapshot = remoteEnvelope?.snapshot ?? SyncSnapshot.empty;
        final remoteExisted = remoteEnvelope != null;
        final remoteProtocolNewer = remoteEnvelope != null &&
            remoteEnvelope.meta.protocol > kSyncProtocolVersion;

        late SyncMergeResult mergeResult;
        await _withLocalWriteGuard(
          () => db.transaction(() async {
            final localSnapshot = await _readLocalSnapshot(db, backupService);
            mergeResult = SyncMerger.merge(
              local: localSnapshot,
              remote: remoteSnapshot,
            );
            if (mergeResult.hasAnyLocalChange) {
              await _applyToDatabase(db, mergeResult);
            }
          }),
          runLocalWrite,
        );

        if (mergeResult.hasAnyLocalChange) {
          anyLocalChanged = true;
          await WidgetSyncManager.sync(db);
        }

        var uploaded = false;
        if (!remoteProtocolNewer) {
          final alreadyEquivalent = remoteExisted &&
              SyncMerger.isEquivalent(mergeResult.snapshot, remoteSnapshot);

          if (!alreadyEquivalent) {
            final deviceId = await _ensureDeviceId(prefs);
            final envelope = SyncEnvelope(
              snapshot: mergeResult.snapshot,
              meta: SyncMeta(
                protocol: kSyncProtocolVersion,
                revision: (remoteEnvelope?.meta.revision ?? 0) + 1,
                deviceId: deviceId,
                deviceName: _deviceName(deviceId),
                syncedAt: DateTime.now(),
              ),
            );

            try {
              await client.uploadFile(
                fileName: kSyncFileName,
                content: envelope.toPrettyJson(),
                expectedEtag: downloadRes?.etag,
              );
              uploaded = true;
            } on WebDavPreconditionFailedException {
              // 另一台设备抢先修改了云端文件：进入下一轮重拉最新数据合并再上传
              if (attempt == _maxWebDavConflictRetries - 1) {
                if (anyLocalChanged) {
                  await WidgetSyncManager.sync(db);
                }
                return SyncOutcome.failure(
                  '云端并发写入频繁，多次冲突重试后仍未能落盘，请稍后再试',
                  localChanged: anyLocalChanged,
                );
              }
              continue;
            }
          }
        }

        final stats = mergeResult.stats;
        final message = remoteProtocolNewer
            ? '云端文件来自更新版本，本次只拉取未回写'
            : (stats.isNoop && !uploaded ? '两端已完全一致' : stats.summary);

        return SyncOutcome(
          success: true,
          message: message,
          stats: stats,
          remoteExisted: remoteExisted,
          uploaded: uploaded,
          localChanged: anyLocalChanged,
          finishedAt: DateTime.now(),
        );
      }

      return SyncOutcome.failure(
        'WebDAV 同步未能完成',
        localChanged: anyLocalChanged,
      );
    } catch (e) {
      if (anyLocalChanged) {
        await WidgetSyncManager.sync(db);
      }
      return SyncOutcome.failure(
        '同步失败：$e',
        localChanged: anyLocalChanged,
      );
    }
  }

  // ==========================================================================
  //  通道 2：Cloudflare Workers + D1 v2（真·增量推拉 + 墓碑传播）
  // ==========================================================================

  Future<SyncOutcome> _runCloudflare({
    required AppDatabase db,
    required SharedPreferences prefs,
    required CloudflareSyncConfig config,
    LocalWriteGuard? runLocalWrite,
  }) async {
    final client = CloudflareSyncClient(config: config);
    const backupService = BackupService();
    final deviceId = await _ensureDeviceId(prefs);

    var localChanged = false;
    try {
      // 1. 拉取服务端增量（首次或重置时 since=0）
      final initialPull = await client.pull(
        since: config.lastServerSeq,
        generation: config.serverGeneration,
      );

      final isInitialFullSync =
          config.lastServerSeq == 0 || initialPull.resetRequired;
      final remoteDelta = _payloadToSnapshot(initialPull);

      late SyncMergeStats pullStats;
      SyncSnapshot? initialLocalSnapshot;

      if (isInitialFullSync) {
        // 首次接入或云端重置：走全量同源合并（带同姓名/指纹去重，避免两台独立设备各出一个"我"）
        late SyncMergeResult mergeResult;
        await _withLocalWriteGuard(
          () => db.transaction(() async {
            final localSnapshot = await _readLocalSnapshot(db, backupService);
            mergeResult = SyncMerger.merge(
              local: localSnapshot,
              remote: remoteDelta,
            );
            if (mergeResult.hasAnyLocalChange) {
              await _applyToDatabase(db, mergeResult);
            }
            initialLocalSnapshot = mergeResult.snapshot;
          }),
          runLocalWrite,
        );
        localChanged = mergeResult.hasAnyLocalChange;
        pullStats = mergeResult.stats;
      } else if (remoteDelta.isNotEmpty) {
        // 常规增量拉取：只把 seq > lastServerSeq 的服务端变更在事务内 LWW 合流落库
        final deltaStats = await _withLocalWriteGuard(
          () => db.transaction(
            () => _applyCloudflareDelta(db, remoteDelta),
          ),
          runLocalWrite,
        );
        localChanged = !deltaStats.isNoop;
        pullStats = deltaStats;
      } else {
        pullStats = const SyncMergeStats();
      }

      // 2. 准备推送到 Cloudflare D1 的本地变更与墓碑
      final outboxRows = await db.select(db.syncOutbox).get();
      final tombstoneRows = await (db.select(db.syncTombstones)
            ..where(
              (t) => isInitialFullSync
                  ? const drift.Constant(true)
                  : t.deletedAtMs.isBiggerThanValue(config.lastTombstoneSyncMs),
            ))
          .get();

      final pushPayload = await _buildPushPayload(
        db: db,
        fullSnapshot: isInitialFullSync ? initialLocalSnapshot : null,
        outboxRows: outboxRows,
        tombstones: tombstoneRows,
        isInitialFullSync: isInitialFullSync,
        remoteSnapshotIfInitial: isInitialFullSync ? remoteDelta : null,
      );

      var latestSeq = initialPull.serverSeq;
      var latestGen = initialPull.generation;
      var latestTombstoneMs = config.lastTombstoneSyncMs;
      var uploaded = false;

      if (pushPayload.totalCount > 0) {
        final pushRes = await client.push(
          clientId: deviceId,
          changes: pushPayload.body,
        );
        uploaded = true;
        latestSeq = pushRes.serverSeq;

        // 精准清除本次快照内已确认送达的 Outbox 条目（推送窗口期间新增的更晚改动保留）
        if (outboxRows.isNotEmpty) {
          await _pruneOutboxSnapshot(db, outboxRows);
        }

        if (tombstoneRows.isNotEmpty) {
          final maxTs = tombstoneRows
              .map((e) => e.deletedAtMs)
              .reduce((a, b) => a > b ? a : b);
          if (maxTs > latestTombstoneMs) latestTombstoneMs = maxTs;
        }

        // 若在 pull 与 push 之间服务端 seq 被另一台设备先步推高，顺手补拉一次中间增量保证严格齐平
        if (pushRes.serverSeq > initialPull.serverSeq + 1) {
          var catchUp = await client.pull(
            since: initialPull.serverSeq,
            generation: latestGen,
          );
          if (catchUp.generation > latestGen) latestGen = catchUp.generation;
          if (catchUp.resetRequired) {
            catchUp = await client.pull(since: 0, generation: latestGen);
            latestGen = catchUp.generation;
          }
          final catchUpDelta = _payloadToSnapshot(catchUp);
          if (catchUpDelta.isNotEmpty) {
            final catchUpStats = await _withLocalWriteGuard(
              () => db.transaction(() => _applyCloudflareDelta(db, catchUpDelta)),
              runLocalWrite,
            );
            if (!catchUpStats.isNoop) localChanged = true;
          }
          latestSeq = catchUp.serverSeq;
        }
      } else if (isInitialFullSync &&
          initialLocalSnapshot != null &&
          outboxRows.isNotEmpty) {
        // 初次对齐且无需补推时，仅精准清理本次快照期间的旧 outbox（防止误删推送窗口内新写入）
        await _pruneOutboxSnapshot(db, outboxRows);
      }

      if (localChanged) {
        await WidgetSyncManager.sync(db);
      }

      final summaryParts = <String>[];
      if (!pullStats.isNoop) summaryParts.add(pullStats.summary);
      if (uploaded) summaryParts.add('推送 ${pushPayload.totalCount} 项变更');
      final statusMsg = summaryParts.isEmpty
          ? '云端与本机已完全一致 (#$latestSeq)'
          : '${summaryParts.join(' · ')} (#$latestSeq)';

      return SyncOutcome(
        success: true,
        message: statusMsg,
        stats: pullStats,
        remoteExisted: initialPull.serverSeq > 0,
        uploaded: uploaded,
        localChanged: localChanged,
        finishedAt: DateTime.now(),
        newServerSeq: latestSeq,
        newGeneration: latestGen,
        newLastTombstoneSyncMs: latestTombstoneMs,
      );
    } catch (e) {
      if (localChanged) {
        await WidgetSyncManager.sync(db);
      }
      return SyncOutcome.failure(
        'Cloudflare 同步失败：$e',
        localChanged: localChanged,
      );
    }
  }

  // ==========================================================================
  //  读取全量快照与合并落库（共用基础设施）
  // ==========================================================================

  Future<SyncSnapshot> _readLocalSnapshot(
    AppDatabase db,
    BackupService backupService,
  ) async {
    final localBackup = await backupService.createBackupData(
      db: db,
      settings: const Settings(),
      includeSettings: false,
    );
    final localTombstones = (await db.select(db.syncTombstones).get())
        .map(
          (t) => BackupTombstone(
            entityType: t.entityType,
            entityId: t.entityId,
            deletedAtMs: t.deletedAtMs,
          ),
        )
        .toList();
    return SyncSnapshot.fromBackupData(
      localBackup,
      tombstones: localTombstones,
    );
  }

  Future<void> _applyToDatabase(AppDatabase db, SyncMergeResult result) async {
    // ---- 0. 处理被墓碑裁决需要从本地删除的人员 ----
    if (result.pooperIdsToDelete.isNotEmpty) {
      await _cascadeDeletePoopers(db, result.pooperIdsToDelete);
    }

    // ---- 1 & 2 & 3 & 5 & 6：使用共享批处理原语消除 N+1 往返 ----
    if (result.recordIdsToDelete.isNotEmpty) {
      await _forEachChunk(result.recordIdsToDelete, (chunk) async {
        await (db.update(db.poopRecords)
              ..where(
                (t) =>
                    t.id.isIn(chunk) &
                    t.endedAt.isNull() &
                    t.endUnknown.equals(false),
              ))
            .write(const PoopRecordsCompanion(endUnknown: drift.Value(true)));
      });
    }

    final liveHolder = <String, String>{};
    for (final row in await (db.select(db.poopRecords)
          ..where((t) => t.endedAt.isNull() & t.endUnknown.equals(false)))
        .get()) {
      liveHolder[row.pooperId] = row.id;
    }

    final existingPooperIds = <String>{};
    if (result.poopersToWrite.isNotEmpty) {
      await _forEachChunk([for (final p in result.poopersToWrite) p.id], (chunk) async {
        final rows = await (db.selectOnly(db.poopers)
              ..addColumns([db.poopers.id])
              ..where(db.poopers.id.isIn(chunk)))
            .map((r) => r.read(db.poopers.id)!)
            .get();
        existingPooperIds.addAll(rows);
      });
    }

    final orderedRecords = [...result.recordsToWrite]..sort((a, b) {
        final aLive = a.endedAt == null && !a.endUnknown;
        final bLive = b.endedAt == null && !b.endUnknown;
        if (aLive == bLive) return 0;
        return aLive ? 1 : -1;
      });

    final resolvedRecords = <PoopRecordsCompanion>[];
    for (final r in orderedRecords) {
      var endedAt = r.endedAt;
      var endUnknown = r.endUnknown;
      final isLive = endedAt == null && !endUnknown;
      if (isLive) {
        final holder = liveHolder[r.pooperId];
        if (holder != null && holder != r.id) {
          endUnknown = true;
          endedAt = null;
        } else {
          liveHolder[r.pooperId] = r.id;
        }
      } else if (liveHolder[r.pooperId] == r.id) {
        liveHolder.remove(r.pooperId);
      }
      resolvedRecords.add(
        PoopRecordsCompanion.insert(
          id: drift.Value(r.id),
          pooperId: r.pooperId,
          startedAt: r.startedAt,
          endedAt: drift.Value(endedAt),
          endUnknown: drift.Value(endUnknown),
          createdAt: drift.Value(r.createdAt),
          updatedAtMs: drift.Value(r.updatedAtMs),
        ),
      );
    }

    await db.batch((b) {
      for (final p in result.poopersToWrite) {
        final fields = PoopersCompanion(
          id: drift.Value(p.id),
          name: drift.Value(p.name),
          iconKey: drift.Value(p.iconKey),
          avatarBlob: drift.Value(p.avatarBlob),
          remark: drift.Value(p.remark),
          archivedAt: drift.Value(p.archivedAt),
          sortOrder: drift.Value(p.sortOrder),
          createdAt: drift.Value(p.createdAt),
          updatedAtMs: drift.Value(p.updatedAtMs),
          archiveUpdatedAtMs: drift.Value(p.archiveUpdatedAtMs),
        );
        if (existingPooperIds.contains(p.id)) {
          b.update(db.poopers, fields, where: (t) => t.id.equals(p.id));
        } else {
          b.insert(db.poopers, fields);
        }
      }
      for (final t in result.templatesToWrite) {
        b.insert(
          db.noteTemplates,
          NoteTemplatesCompanion.insert(
            id: drift.Value(t.id),
            content: t.content,
            useCount: drift.Value(t.useCount),
            sortOrder: drift.Value(t.sortOrder),
            createdAt: drift.Value(t.createdAt),
            updatedAtMs: drift.Value(t.updatedAtMs),
          ),
          mode: drift.InsertMode.insertOrReplace,
        );
      }
      for (final key in result.tombstoneKeysToDelete) {
        b.deleteWhere(
          db.syncTombstones,
          (t) => t.entityType.equals(key.$1) & t.entityId.equals(key.$2),
        );
      }
    });

    await _bulkUpsertRecords(db, resolvedRecords);
    await _bulkUpsertNotes(db, [
      for (final n in result.notesToWrite)
        PoopNotesCompanion.insert(
          id: drift.Value(n.id),
          recordId: n.recordId,
          content: n.content,
          notedAt: n.notedAt,
          createdAt: drift.Value(n.createdAt),
          updatedAtMs: drift.Value(n.updatedAtMs),
        ),
    ]);
    await _bulkUpsertTombstones(db, [
      for (final tomb in result.tombstonesToWrite)
        SyncTombstonesCompanion.insert(
          entityType: tomb.entityType,
          entityId: tomb.entityId,
          deletedAtMs: tomb.deletedAtMs,
        ),
    ]);

    // ---- 4. 删除无效或去重淘汰项（必须在写完改嫁备注后分块执行） ----
    await _deleteIds(db, db.poopNotes, db.poopNotes.id, result.noteIdsToDelete);
    await _deleteIds(db, db.poopRecords, db.poopRecords.id, result.recordIdsToDelete);
    await _deleteIds(db, db.noteTemplates, db.noteTemplates.id, result.templateIdsToDelete);

    // ---- 7. 收敛全局默认成员 ----
    final targetDefaultId = result.snapshot.poopers
        .where((p) => p.isDefault)
        .map((p) => p.id)
        .firstOrNull;
    if (targetDefaultId != null) {
      final currentDefault = await (db.select(db.poopers)
            ..where((t) => t.isDefault.equals(true)))
          .getSingleOrNull();

      if (currentDefault?.id != targetDefaultId) {
        await db.update(db.poopers).write(
              const PoopersCompanion(isDefault: drift.Value(false)),
            );
        await (db.update(db.poopers)..where((t) => t.id.equals(targetDefaultId)))
            .write(const PoopersCompanion(isDefault: drift.Value(true)));
      }
    }

    await db.ensureDefaultPooper();
  }

  // ==========================================================================
  //  Cloudflare D1 增量合流与打包推送工具
  // ==========================================================================

  @visibleForTesting
  Future<SyncMergeStats> applyCloudflareDeltaForTest(
    AppDatabase db,
    SyncSnapshot delta,
  ) =>
      db.transaction(() => _applyCloudflareDelta(db, delta));

  /// 三段式批量增量合流：单次预加载 Map → 纯内存 LWW/墓碑/不变量决策 → `db.batch()` 批量落盘。
  Future<SyncMergeStats> _applyCloudflareDelta(
    AppDatabase db,
    SyncSnapshot delta,
  ) async {
    var poopersAdded = 0;
    var poopersUpdated = 0;
    var poopersDeleted = 0;
    var recordsAdded = 0;
    var recordsUpdated = 0;
    var recordsDeleted = 0;
    var notesAdded = 0;
    var notesUpdated = 0;
    var notesDeleted = 0;
    var templatesAdded = 0;
    var templatesUpdated = 0;
    var templatesDeleted = 0;

    // ======================================================================
    //  阶段 1：按需批量预加载本地关联状态到内存 Map（消除循环内 N+1 SQL 往返）
    // ======================================================================
    final tombByKey = <String, SyncTombstone>{};
    for (final t in await db.select(db.syncTombstones).get()) {
      tombByKey['${t.entityType}#${t.entityId}'] = t;
    }

    final pooperById = <String, Pooper>{};
    for (final p in await db.select(db.poopers).get()) {
      pooperById[p.id] = p;
    }

    final templateById = <String, NoteTemplate>{};
    final templateContentSet = <String>{};
    var maxTplSort = -1;
    for (final t in await db.select(db.noteTemplates).get()) {
      templateById[t.id] = t;
      templateContentSet.add(t.content);
      if (t.sortOrder > maxTplSort) maxTplSort = t.sortOrder;
    }

    final neededRecordIds = <String>{
      for (final t in delta.tombstones)
        if (t.entityType == SyncEntityTypes.record) t.entityId,
      for (final r in delta.records) r.id,
      for (final n in delta.notes) n.recordId,
    };
    final tombPooperIds = <String>[
      for (final t in delta.tombstones)
        if (t.entityType == SyncEntityTypes.pooper) t.entityId,
    ];

    final recordById = <String, PoopRecord>{};
    if (neededRecordIds.isNotEmpty) {
      await _forEachChunk(neededRecordIds.toList(), (chunk) async {
        for (final r in await (db.select(db.poopRecords)
              ..where((t) => t.id.isIn(chunk)))
            .get()) {
          recordById[r.id] = r;
        }
      });
    }
    if (tombPooperIds.isNotEmpty) {
      await _forEachChunk(tombPooperIds, (chunk) async {
        for (final r in await (db.select(db.poopRecords)
              ..where((t) => t.pooperId.isIn(chunk)))
            .get()) {
          recordById[r.id] = r;
        }
      });
    }

    // 预加载当前所有进行中记录，供活跃记录唯一性收敛使用
    final liveByPooper = <String, PoopRecord>{};
    for (final r in await (db.select(db.poopRecords)
          ..where((t) => t.endedAt.isNull() & t.endUnknown.equals(false)))
        .get()) {
      liveByPooper[r.pooperId] = r;
      recordById[r.id] = r;
    }

    final neededNoteIds = <String>{
      for (final t in delta.tombstones)
        if (t.entityType == SyncEntityTypes.note) t.entityId,
      for (final n in delta.notes) n.id,
    };
    final noteById = <String, PoopNote>{};
    if (neededNoteIds.isNotEmpty) {
      await _forEachChunk(neededNoteIds.toList(), (chunk) async {
        for (final n in await (db.select(db.poopNotes)
              ..where((t) => t.id.isIn(chunk)))
            .get()) {
          noteById[n.id] = n;
        }
      });
    }

    // ======================================================================
    //  阶段 2：纯内存决策（墓碑处理 → 成员 → 记录 → 备注 → 模板）
    // ======================================================================
    final tombstonesToUpsert = <SyncTombstonesCompanion>[];
    final tombstoneKeysToDelete = <(String, String)>[];
    final outboxKeysToDelete = <(String, String)>[];

    final poopersToDelete = <String>[];
    final recordsToDelete = <String>[];
    final notesToDelete = <String>[];
    final templatesToDelete = <String>[];

    final poopersToInsert = <PoopersCompanion>[];
    final poopersToUpdate = <(String, PoopersCompanion)>[];
    final recordsToUpsert = <PoopRecordsCompanion>[];
    final recordsToReleaseLock = <(String, int)>[];
    final notesToUpsert = <PoopNotesCompanion>[];
    final templatesToInsert = <NoteTemplatesCompanion>[];
    final templatesToUpdate = <(String, NoteTemplatesCompanion)>[];

    // 2.1 应用远端墓碑
    for (final tomb in delta.tombstones) {
      final tKey = '${tomb.entityType}#${tomb.entityId}';
      final localTomb = tombByKey[tKey];
      if (localTomb == null || tomb.deletedAtMs > localTomb.deletedAtMs) {
        tombByKey[tKey] = SyncTombstone(
          entityType: tomb.entityType,
          entityId: tomb.entityId,
          deletedAtMs: tomb.deletedAtMs,
        );
        tombstonesToUpsert.add(
          SyncTombstonesCompanion.insert(
            entityType: tomb.entityType,
            entityId: tomb.entityId,
            deletedAtMs: tomb.deletedAtMs,
          ),
        );
      }

      switch (tomb.entityType) {
        case SyncEntityTypes.pooper:
          final existing = pooperById[tomb.entityId];
          if (existing != null && existing.updatedAtMs <= tomb.deletedAtMs) {
            await const WidgetBindingService().clearBindingsFor(existing.id);
            final childRecs = recordById.values
                .where((r) => r.pooperId == existing.id)
                .map((r) => r.id)
                .toList();
            for (final rid in childRecs) {
              recordById.remove(rid);
              recordsToDelete.add(rid);
            }
            liveByPooper.remove(existing.id);
            pooperById.remove(existing.id);
            poopersToDelete.add(existing.id);
            outboxKeysToDelete.add((SyncEntityTypes.pooper, existing.id));
            poopersDeleted++;
          }
        case SyncEntityTypes.record:
          final existing = recordById[tomb.entityId];
          if (existing != null && existing.updatedAtMs <= tomb.deletedAtMs) {
            if (liveByPooper[existing.pooperId]?.id == existing.id) {
              liveByPooper.remove(existing.pooperId);
            }
            recordById.remove(existing.id);
            recordsToDelete.add(existing.id);
            outboxKeysToDelete.add((SyncEntityTypes.record, existing.id));
            recordsDeleted++;
          }
        case SyncEntityTypes.note:
          final existing = noteById[tomb.entityId];
          if (existing != null && existing.updatedAtMs <= tomb.deletedAtMs) {
            noteById.remove(existing.id);
            notesToDelete.add(existing.id);
            outboxKeysToDelete.add((SyncEntityTypes.note, existing.id));
            notesDeleted++;
          }
        case SyncEntityTypes.template:
          final existing = templateById[tomb.entityId];
          if (existing != null && existing.updatedAtMs <= tomb.deletedAtMs) {
            templateById.remove(existing.id);
            templatesToDelete.add(existing.id);
            outboxKeysToDelete.add((SyncEntityTypes.template, existing.id));
            templatesDeleted++;
          }
      }
    }

    // 2.2 应用远端成员变更
    var nextPooperSort = pooperById.isEmpty
        ? 0
        : pooperById.values
                .map((p) => p.sortOrder)
                .reduce((a, b) => a > b ? a : b) +
            1;
    for (final p in delta.poopers) {
      final tKey = '${SyncEntityTypes.pooper}#${p.id}';
      final tomb = tombByKey[tKey];
      final effectiveMs = p.updatedAtMs > p.archiveUpdatedAtMs
          ? p.updatedAtMs
          : p.archiveUpdatedAtMs;
      if (tomb != null && tomb.deletedAtMs >= effectiveMs) continue;
      if (tomb != null) {
        tombByKey.remove(tKey);
        tombstoneKeysToDelete.add((SyncEntityTypes.pooper, p.id));
      }

      final existing = pooperById[p.id];
      if (existing == null) {
        final avatar = p.avatarBlob;
        final sort = nextPooperSort++;
        poopersToInsert.add(
          PoopersCompanion.insert(
            id: drift.Value(p.id),
            name: p.name,
            iconKey: drift.Value(p.iconKey),
            avatarBlob: drift.Value(avatar),
            remark: drift.Value(p.remark),
            isDefault: const drift.Value(false),
            archivedAt: drift.Value(p.archivedAt),
            sortOrder: drift.Value(sort),
            createdAt: drift.Value(p.createdAt),
            updatedAtMs: drift.Value(p.updatedAtMs),
            archiveUpdatedAtMs: drift.Value(p.archiveUpdatedAtMs),
          ),
        );
        pooperById[p.id] = Pooper(
          id: p.id,
          name: p.name,
          iconKey: p.iconKey,
          avatarBlob: avatar,
          remark: p.remark,
          isDefault: false,
          archivedAt: p.archivedAt,
          sortOrder: sort,
          createdAt: p.createdAt,
          updatedAtMs: p.updatedAtMs,
          archiveUpdatedAtMs: p.archiveUpdatedAtMs,
        );
        poopersAdded++;
      } else {
        final updateProfile = p.updatedAtMs > existing.updatedAtMs;
        final updateArchive =
            p.archiveUpdatedAtMs > existing.archiveUpdatedAtMs;
        if (updateProfile || updateArchive) {
          final nextArchivedAt =
              updateArchive ? p.archivedAt : existing.archivedAt;
          final nextArchiveMs = updateArchive
              ? p.archiveUpdatedAtMs
              : existing.archiveUpdatedAtMs;
          final keepDefault = existing.isDefault && nextArchivedAt == null;
          final nextName = updateProfile ? p.name : existing.name;
          final nextIcon = updateProfile ? p.iconKey : existing.iconKey;
          final nextAvatar =
              updateProfile ? p.avatarBlob : existing.avatarBlob;
          final nextRemark = updateProfile ? p.remark : existing.remark;
          final nextUpdatedMs =
              updateProfile ? p.updatedAtMs : existing.updatedAtMs;

          poopersToUpdate.add((
            p.id,
            PoopersCompanion(
              name: drift.Value(nextName),
              iconKey: drift.Value(nextIcon),
              avatarBlob: drift.Value(nextAvatar),
              remark: drift.Value(nextRemark),
              isDefault: drift.Value(keepDefault),
              archivedAt: drift.Value(nextArchivedAt),
              updatedAtMs: drift.Value(nextUpdatedMs),
              archiveUpdatedAtMs: drift.Value(nextArchiveMs),
            ),
          ));
          pooperById[p.id] = Pooper(
            id: p.id,
            name: nextName,
            iconKey: nextIcon,
            avatarBlob: nextAvatar,
            remark: nextRemark,
            isDefault: keepDefault,
            archivedAt: nextArchivedAt,
            sortOrder: existing.sortOrder,
            createdAt: existing.createdAt,
            updatedAtMs: nextUpdatedMs,
            archiveUpdatedAtMs: nextArchiveMs,
          );
          poopersUpdated++;
        }
      }
    }

    // 2.3 应用远端记录变更
    final sortedRecords = [...delta.records]
      ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    for (final r in sortedRecords) {
      final tKey = '${SyncEntityTypes.record}#${r.id}';
      final tomb = tombByKey[tKey];
      if (tomb != null && tomb.deletedAtMs >= r.updatedAtMs) continue;

      if (!pooperById.containsKey(r.pooperId)) continue;

      if (tomb != null) {
        tombByKey.remove(tKey);
        tombstoneKeysToDelete.add((SyncEntityTypes.record, r.id));
      }

      final existing = recordById[r.id];
      if (existing != null && r.updatedAtMs <= existing.updatedAtMs) {
        continue;
      }

      var endedAt = r.endedAt;
      var endUnknown = endedAt != null ? false : r.endUnknown;
      final isLive = endedAt == null && !endUnknown;

      if (isLive) {
        final holder = liveByPooper[r.pooperId];
        if (holder != null && holder.id != r.id) {
          if (r.startedAt.isAfter(holder.startedAt)) {
            final bumpedMs = db.nextUpdatedAtMs(holder.updatedAtMs);
            recordsToReleaseLock.add((holder.id, bumpedMs));
            recordById[holder.id] = holder.copyWith(
              endedAt: const drift.Value(null),
              endUnknown: true,
              updatedAtMs: bumpedMs,
            );
            liveByPooper[r.pooperId] = PoopRecord(
              id: r.id,
              pooperId: r.pooperId,
              startedAt: r.startedAt,
              endedAt: null,
              endUnknown: false,
              createdAt: r.createdAt,
              updatedAtMs: r.updatedAtMs,
            );
          } else {
            endUnknown = true;
            endedAt = null;
          }
        } else {
          liveByPooper[r.pooperId] = PoopRecord(
            id: r.id,
            pooperId: r.pooperId,
            startedAt: r.startedAt,
            endedAt: null,
            endUnknown: false,
            createdAt: r.createdAt,
            updatedAtMs: r.updatedAtMs,
          );
        }
      } else if (liveByPooper[r.pooperId]?.id == r.id) {
        liveByPooper.remove(r.pooperId);
      }

      recordsToUpsert.add(
        PoopRecordsCompanion.insert(
          id: drift.Value(r.id),
          pooperId: r.pooperId,
          startedAt: r.startedAt,
          endedAt: drift.Value(endedAt),
          endUnknown: drift.Value(endUnknown),
          createdAt: drift.Value(r.createdAt),
          updatedAtMs: drift.Value(r.updatedAtMs),
        ),
      );
      recordById[r.id] = PoopRecord(
        id: r.id,
        pooperId: r.pooperId,
        startedAt: r.startedAt,
        endedAt: endedAt,
        endUnknown: endUnknown,
        createdAt: r.createdAt,
        updatedAtMs: r.updatedAtMs,
      );
      if (existing == null) {
        recordsAdded++;
      } else {
        recordsUpdated++;
      }
    }

    // 2.4 应用远端备注变更
    for (final n in delta.notes) {
      final tKey = '${SyncEntityTypes.note}#${n.id}';
      final tomb = tombByKey[tKey];
      if (tomb != null && tomb.deletedAtMs >= n.updatedAtMs) continue;
      if (!recordById.containsKey(n.recordId)) continue;

      if (tomb != null) {
        tombByKey.remove(tKey);
        tombstoneKeysToDelete.add((SyncEntityTypes.note, n.id));
      }

      final existing = noteById[n.id];
      if (existing != null && n.updatedAtMs <= existing.updatedAtMs) {
        continue;
      }

      notesToUpsert.add(
        PoopNotesCompanion.insert(
          id: drift.Value(n.id),
          recordId: n.recordId,
          content: n.content,
          notedAt: n.notedAt,
          createdAt: drift.Value(n.createdAt),
          updatedAtMs: drift.Value(n.updatedAtMs),
        ),
      );
      noteById[n.id] = PoopNote(
        id: n.id,
        recordId: n.recordId,
        content: n.content,
        notedAt: n.notedAt,
        createdAt: n.createdAt,
        updatedAtMs: n.updatedAtMs,
      );
      if (existing == null) {
        notesAdded++;
      } else {
        notesUpdated++;
      }
    }

    // 2.5 应用远端快捷模板变更
    for (final tpl in delta.templates) {
      final tKey = '${SyncEntityTypes.template}#${tpl.id}';
      final tomb = tombByKey[tKey];
      if (tomb != null && tomb.deletedAtMs >= tpl.updatedAtMs) continue;
      if (tomb != null) {
        tombByKey.remove(tKey);
        tombstoneKeysToDelete.add((SyncEntityTypes.template, tpl.id));
      }

      final existing = templateById[tpl.id];
      if (existing != null && tpl.updatedAtMs <= existing.updatedAtMs) {
        continue;
      }

      if (existing == null) {
        if (templateContentSet.contains(tpl.content)) continue;
        final nextSort = ++maxTplSort;
        templatesToInsert.add(
          NoteTemplatesCompanion.insert(
            id: drift.Value(tpl.id),
            content: tpl.content,
            useCount: const drift.Value(0),
            sortOrder: drift.Value(nextSort),
            createdAt: drift.Value(tpl.createdAt),
            updatedAtMs: drift.Value(tpl.updatedAtMs),
          ),
        );
        templateContentSet.add(tpl.content);
        templateById[tpl.id] = NoteTemplate(
          id: tpl.id,
          content: tpl.content,
          useCount: 0,
          sortOrder: nextSort,
          createdAt: tpl.createdAt,
          updatedAtMs: tpl.updatedAtMs,
        );
        templatesAdded++;
      } else {
        templatesToUpdate.add((
          tpl.id,
          NoteTemplatesCompanion(
            content: drift.Value(tpl.content),
            updatedAtMs: drift.Value(tpl.updatedAtMs),
          ),
        ));
        templateById[tpl.id] = existing.copyWith(
          content: tpl.content,
          updatedAtMs: tpl.updatedAtMs,
        );
        templatesUpdated++;
      }
    }

    // ======================================================================
    //  阶段 3：批量落盘（先清理外键子表与活跃锁，再调用共享批处理原语写入实体）
    // ======================================================================
    await _deleteIds(db, db.poopNotes, db.poopNotes.id, notesToDelete);
    if (recordsToDelete.isNotEmpty) {
      await _forEachChunk(recordsToDelete, (chunk) async {
        await (db.delete(db.poopNotes)..where((t) => t.recordId.isIn(chunk)))
            .go();
        await (db.delete(db.poopRecords)..where((t) => t.id.isIn(chunk))).go();
      });
    }
    await _deleteIds(db, db.poopers, db.poopers.id, poopersToDelete);
    await _deleteIds(db, db.noteTemplates, db.noteTemplates.id, templatesToDelete);

    await db.batch((b) {
      for (final key in tombstoneKeysToDelete) {
        b.deleteWhere(
          db.syncTombstones,
          (t) => t.entityType.equals(key.$1) & t.entityId.equals(key.$2),
        );
      }
      for (final key in outboxKeysToDelete) {
        b.deleteWhere(
          db.syncOutbox,
          (t) => t.entityType.equals(key.$1) & t.entityId.equals(key.$2),
        );
      }
      for (final item in poopersToInsert) {
        b.insert(db.poopers, item);
      }
      for (final (id, comp) in poopersToUpdate) {
        b.update(db.poopers, comp, where: (t) => t.id.equals(id));
      }
      for (final (id, bumpedMs) in recordsToReleaseLock) {
        b.update(
          db.poopRecords,
          PoopRecordsCompanion(
            endedAt: const drift.Value(null),
            endUnknown: const drift.Value(true),
            updatedAtMs: drift.Value(bumpedMs),
          ),
          where: (t) => t.id.equals(id),
        );
      }
      for (final item in templatesToInsert) {
        b.insert(db.noteTemplates, item);
      }
      for (final (id, comp) in templatesToUpdate) {
        b.update(db.noteTemplates, comp, where: (t) => t.id.equals(id));
      }
    });

    await _bulkUpsertTombstones(db, tombstonesToUpsert);
    await _bulkUpsertRecords(db, recordsToUpsert);
    await _bulkUpsertNotes(db, notesToUpsert);

    await db.ensureDefaultPooper();

    return SyncMergeStats(
      poopersAdded: poopersAdded,
      poopersUpdated: poopersUpdated,
      poopersDeleted: poopersDeleted,
      recordsAdded: recordsAdded,
      recordsUpdated: recordsUpdated,
      recordsDeleted: recordsDeleted,
      notesAdded: notesAdded,
      notesUpdated: notesUpdated,
      notesDeleted: notesDeleted,
      templatesAdded: templatesAdded,
      templatesUpdated: templatesUpdated,
      templatesDeleted: templatesDeleted,
    );
  }

  SyncSnapshot _payloadToSnapshot(CloudflarePullPayload payload) {
    DateTime fromMs(int ms) =>
        DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal();
    DateTime? optFromMs(dynamic v) => v is num ? fromMs(v.toInt()) : null;
    String? nonEmptyStr(dynamic v) =>
        v is String && v.trim().isNotEmpty ? v : null;
    int? reqInt(dynamic v) => v is num && v.isFinite ? v.toInt() : null;

    final poopers = <BackupPooper>[];
    for (final m in payload.poopers) {
      final id = nonEmptyStr(m['id']);
      final name = nonEmptyStr(m['name']);
      final createdMs = reqInt(m['createdAtMs']);
      final updatedMs = reqInt(m['updatedAtMs']);
      if (id == null || name == null || createdMs == null || updatedMs == null) {
        continue;
      }
      final archivedAt = optFromMs(m['archivedAtMs']);
      final rawArchMs = reqInt(m['archiveUpdatedAtMs']);
      poopers.add(
        BackupPooper(
          id: id,
          name: name,
          iconKey: m['iconKey'] is String ? m['iconKey'] as String : null,
          avatarBlobBase64: m['avatarBlobBase64'] is String
              ? m['avatarBlobBase64'] as String
              : null,
          remark: m['remark'] is String ? m['remark'] as String : null,
          isDefault: m['isDefault'] == true,
          archivedAt: archivedAt,
          sortOrder: (m['sortOrder'] as num?)?.toInt() ?? 0,
          createdAt: fromMs(createdMs),
          updatedAtMs: updatedMs,
          archiveUpdatedAtMs: rawArchMs ?? (archivedAt != null ? updatedMs : 0),
        ),
      );
    }

    final records = <BackupRecord>[];
    for (final m in payload.records) {
      final id = nonEmptyStr(m['id']);
      final pooperId = nonEmptyStr(m['pooperId']);
      final startedMs = reqInt(m['startedAtMs']);
      final createdMs = reqInt(m['createdAtMs']);
      final updatedMs = reqInt(m['updatedAtMs']);
      if (id == null ||
          pooperId == null ||
          startedMs == null ||
          createdMs == null ||
          updatedMs == null) {
        continue;
      }
      records.add(
        BackupRecord(
          id: id,
          pooperId: pooperId,
          startedAt: fromMs(startedMs),
          endedAt: optFromMs(m['endedAtMs']),
          endUnknown: m['endUnknown'] == true,
          createdAt: fromMs(createdMs),
          updatedAtMs: updatedMs,
        ),
      );
    }

    final notes = <BackupNote>[];
    for (final m in payload.notes) {
      final id = nonEmptyStr(m['id']);
      final recordId = nonEmptyStr(m['recordId']);
      final content = m['content'] is String ? m['content'] as String : null;
      final notedMs = reqInt(m['notedAtMs']);
      final createdMs = reqInt(m['createdAtMs']);
      final updatedMs = reqInt(m['updatedAtMs']);
      if (id == null ||
          recordId == null ||
          content == null ||
          notedMs == null ||
          createdMs == null ||
          updatedMs == null) {
        continue;
      }
      notes.add(
        BackupNote(
          id: id,
          recordId: recordId,
          content: content,
          notedAt: fromMs(notedMs),
          createdAt: fromMs(createdMs),
          updatedAtMs: updatedMs,
        ),
      );
    }

    final templates = <BackupNoteTemplate>[];
    for (final m in payload.templates) {
      final id = nonEmptyStr(m['id']);
      final content = nonEmptyStr(m['content']);
      final createdMs = reqInt(m['createdAtMs']);
      final updatedMs = reqInt(m['updatedAtMs']);
      if (id == null ||
          content == null ||
          createdMs == null ||
          updatedMs == null) {
        continue;
      }
      templates.add(
        BackupNoteTemplate(
          id: id,
          content: content,
          useCount: (m['useCount'] as num?)?.toInt() ?? 0,
          sortOrder: (m['sortOrder'] as num?)?.toInt() ?? 0,
          createdAt: fromMs(createdMs),
          updatedAtMs: updatedMs,
        ),
      );
    }

    final tombstones = <BackupTombstone>[];
    for (final m in payload.tombstones) {
      final entityType = nonEmptyStr(m['entityType']);
      final entityId = nonEmptyStr(m['entityId']);
      final deletedMs = reqInt(m['deletedAtMs']);
      if (entityType == null || entityId == null || deletedMs == null) {
        continue;
      }
      tombstones.add(
        BackupTombstone(
          entityType: entityType,
          entityId: entityId,
          deletedAtMs: deletedMs,
        ),
      );
    }

    return SyncSnapshot(
      poopers: poopers,
      records: records,
      notes: notes,
      templates: templates,
      tombstones: tombstones,
    );
  }

  Future<({Map<String, dynamic> body, int totalCount})> _buildPushPayload({
    required AppDatabase db,
    SyncSnapshot? fullSnapshot,
    required List<SyncOutboxItem> outboxRows,
    required List<SyncTombstone> tombstones,
    required bool isInitialFullSync,
    SyncSnapshot? remoteSnapshotIfInitial,
  }) async {
    final poopersJson = <Map<String, dynamic>>[];
    final recordsJson = <Map<String, dynamic>>[];
    final notesJson = <Map<String, dynamic>>[];
    final templatesJson = <Map<String, dynamic>>[];
    final tombstonesJson = <Map<String, dynamic>>[
      for (final t in tombstones) t.toJsonMap(),
    ];

    if (isInitialFullSync && fullSnapshot != null) {
      // 首次接入仅推送云端尚未齐平的条目，节省带宽与不必要的 seq 跳动
      final remote = remoteSnapshotIfInitial ?? SyncSnapshot.empty;
      final remotePoopers = {for (final p in remote.poopers) p.id: p};
      final remoteRecords = {for (final r in remote.records) r.id: r};
      final remoteNotes = {for (final n in remote.notes) n.id: n};
      final remoteTemplates = {for (final t in remote.templates) t.id: t};

      for (final p in fullSnapshot.poopers) {
        final rp = remotePoopers[p.id];
        if (rp == null ||
            p.updatedAtMs > rp.updatedAtMs ||
            p.archiveUpdatedAtMs > rp.archiveUpdatedAtMs) {
          poopersJson.add(p.toCloudflareJson());
        }
      }
      for (final r in fullSnapshot.records) {
        final rr = remoteRecords[r.id];
        if (rr == null || r.updatedAtMs > rr.updatedAtMs) {
          recordsJson.add(r.toCloudflareJson());
        }
      }
      for (final n in fullSnapshot.notes) {
        final rn = remoteNotes[n.id];
        if (rn == null || n.updatedAtMs > rn.updatedAtMs) {
          notesJson.add(n.toCloudflareJson());
        }
      }
      for (final t in fullSnapshot.templates) {
        final rt = remoteTemplates[t.id];
        if (rt == null || t.updatedAtMs > rt.updatedAtMs) {
          templatesJson.add(t.toCloudflareJson());
        }
      }
    } else if (outboxRows.isNotEmpty) {
      List<String> idsOf(String type) => [
            for (final e in outboxRows)
              if (e.entityType == type) e.entityId,
          ];

      final pooperIds = idsOf(SyncEntityTypes.pooper);
      if (pooperIds.isNotEmpty) {
        await _forEachChunk(pooperIds, (chunk) async {
          for (final p in await (db.select(db.poopers)
                ..where((t) => t.id.isIn(chunk)))
              .get()) {
            poopersJson.add(BackupPooper.fromDb(p).toCloudflareJson());
          }
        });
      }

      final recordIds = idsOf(SyncEntityTypes.record);
      if (recordIds.isNotEmpty) {
        await _forEachChunk(recordIds, (chunk) async {
          for (final r in await (db.select(db.poopRecords)
                ..where((t) => t.id.isIn(chunk)))
              .get()) {
            recordsJson.add(BackupRecord.fromDb(r).toCloudflareJson());
          }
        });
      }

      final noteIds = idsOf(SyncEntityTypes.note);
      if (noteIds.isNotEmpty) {
        await _forEachChunk(noteIds, (chunk) async {
          for (final n in await (db.select(db.poopNotes)
                ..where((t) => t.id.isIn(chunk)))
              .get()) {
            notesJson.add(BackupNote.fromDb(n).toCloudflareJson());
          }
        });
      }

      final tplIds = idsOf(SyncEntityTypes.template);
      if (tplIds.isNotEmpty) {
        await _forEachChunk(tplIds, (chunk) async {
          for (final t in await (db.select(db.noteTemplates)
                ..where((t) => t.id.isIn(chunk)))
              .get()) {
            templatesJson.add(BackupNoteTemplate.fromDb(t).toCloudflareJson());
          }
        });
      }
    }

    final totalCount = poopersJson.length +
        recordsJson.length +
        notesJson.length +
        templatesJson.length +
        tombstonesJson.length;

    return (
      body: {
        'poopers': poopersJson,
        'records': recordsJson,
        'notes': notesJson,
        'templates': templatesJson,
        'tombstones': tombstonesJson,
      },
      totalCount: totalCount,
    );
  }

  // ==========================================================================
  //  设备标识
  // ==========================================================================

  Future<void> _pruneOutboxSnapshot(
    AppDatabase db,
    List<SyncOutboxItem> outboxRows,
  ) async {
    if (outboxRows.isEmpty) return;
    await db.transaction(() async {
      await db.batch((b) {
        for (final item in outboxRows) {
          b.deleteWhere(
            db.syncOutbox,
            (t) =>
                t.entityType.equals(item.entityType) &
                t.entityId.equals(item.entityId) &
                t.updatedAtMs.isSmallerOrEqualValue(item.updatedAtMs),
          );
        }
      });
    });
  }

  /// 按 ID 列表分块级联删除成员（小组件绑定 → 备注 → 记录 → 成员）。
  Future<void> _cascadeDeletePoopers(AppDatabase db, List<String> pooperIds) async {
    for (final pid in pooperIds) {
      await const WidgetBindingService().clearBindingsFor(pid);
    }
    final recIds = <String>[];
    await _forEachChunk(pooperIds, (chunk) async {
      final rows = await (db.selectOnly(db.poopRecords)
            ..addColumns([db.poopRecords.id])
            ..where(db.poopRecords.pooperId.isIn(chunk)))
          .map((r) => r.read(db.poopRecords.id)!)
          .get();
      recIds.addAll(rows);
    });
    if (recIds.isNotEmpty) {
      await _forEachChunk(recIds, (chunk) async {
        await (db.delete(db.poopNotes)..where((t) => t.recordId.isIn(chunk))).go();
        await (db.delete(db.poopRecords)..where((t) => t.id.isIn(chunk))).go();
      });
    }
    await _deleteIds(db, db.poopers, db.poopers.id, pooperIds);
  }

  Future<void> _deleteIds<T extends drift.Table, D>(
    AppDatabase db,
    drift.TableInfo<T, D> table,
    drift.GeneratedColumn<String> idCol,
    List<String> ids,
  ) async {
    if (ids.isEmpty) return;
    await _forEachChunk(ids, (chunk) async {
      await (db.delete(table)..where((_) => idCol.isIn(chunk))).go();
    });
  }

  Future<void> _bulkUpsertTombstones(
    AppDatabase db,
    List<SyncTombstonesCompanion> items,
  ) async {
    if (items.isEmpty) return;
    await _forEachChunk(items, (chunk) async {
      final ph = List.filled(chunk.length, '(?, ?, ?)').join(',');
      await db.customInsert(
        'INSERT OR REPLACE INTO sync_tombstones (entity_type, entity_id, deleted_at_ms) VALUES $ph',
        variables: [
          for (final t in chunk) ...[
            drift.Variable.withString(t.entityType.value),
            drift.Variable.withString(t.entityId.value),
            drift.Variable.withInt(t.deletedAtMs.value),
          ],
        ],
        updates: {db.syncTombstones},
      );
    }, chunkSize: 300);
  }

  Future<void> _bulkUpsertRecords(
    AppDatabase db,
    List<PoopRecordsCompanion> items,
  ) async {
    if (items.isEmpty) return;
    await _forEachChunk(items, (chunk) async {
      final ph = List.filled(chunk.length, '(?, ?, ?, ?, ?, ?, ?)').join(',');
      await db.customInsert(
        'INSERT OR REPLACE INTO poop_records '
        '(id, pooper_id, started_at, ended_at, end_unknown, created_at, updated_at_ms) '
        'VALUES $ph',
        variables: [
          for (final r in chunk) ...[
            drift.Variable.withString(r.id.value),
            drift.Variable.withString(r.pooperId.value),
            drift.Variable.withInt(r.startedAt.value.millisecondsSinceEpoch ~/ 1000),
            r.endedAt.value == null
                ? const drift.Variable<Object>(null)
                : drift.Variable.withInt(r.endedAt.value!.millisecondsSinceEpoch ~/ 1000),
            drift.Variable.withBool(r.endUnknown.value),
            drift.Variable.withInt(r.createdAt.value.millisecondsSinceEpoch ~/ 1000),
            drift.Variable.withInt(r.updatedAtMs.value),
          ],
        ],
        updates: {db.poopRecords},
      );
    }, chunkSize: 120);
  }

  Future<void> _bulkUpsertNotes(
    AppDatabase db,
    List<PoopNotesCompanion> items,
  ) async {
    if (items.isEmpty) return;
    await _forEachChunk(items, (chunk) async {
      final ph = List.filled(chunk.length, '(?, ?, ?, ?, ?, ?)').join(',');
      await db.customInsert(
        'INSERT OR REPLACE INTO poop_notes '
        '(id, record_id, content, noted_at, created_at, updated_at_ms) '
        'VALUES $ph',
        variables: [
          for (final n in chunk) ...[
            drift.Variable.withString(n.id.value),
            drift.Variable.withString(n.recordId.value),
            drift.Variable.withString(n.content.value),
            drift.Variable.withInt(n.notedAt.value.millisecondsSinceEpoch ~/ 1000),
            drift.Variable.withInt(n.createdAt.value.millisecondsSinceEpoch ~/ 1000),
            drift.Variable.withInt(n.updatedAtMs.value),
          ],
        ],
        updates: {db.poopNotes},
      );
    }, chunkSize: 150);
  }

  /// 按 SQLite 安全批次上限（500 < 999）分批执行 `isIn` 查询或删除，避免触发变量上限异常。
  Future<void> _forEachChunk<T>(
    List<T> items,
    Future<void> Function(List<T> chunk) action, {
    int chunkSize = 500,
  }) async {
    for (var i = 0; i < items.length; i += chunkSize) {
      final end = (i + chunkSize < items.length) ? i + chunkSize : items.length;
      await action(items.sublist(i, end));
    }
  }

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
