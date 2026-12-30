// Cloudflare Workers + D1 v2 增量同步引擎（推拉主流程与 Outbox 打包）。
part of 'sync_service.dart';

extension _CloudflareSyncEngine on SyncService {
  Future<SyncOutcome> _runCloudflare({
    required AppDatabase db,
    required SharedPreferences prefs,
    required CloudflareSyncConfig config,
    LocalWriteGuard? runLocalWrite,
    bool includeTimeEntries = true,
  }) async {
    final client = CloudflareSyncClient(config: config);
    const backupService = BackupService();
    final deviceId = await _ensureDeviceId(prefs);

    var localChanged = false;
    try {
      // 1. 分页拉取服务端增量（首次或重置时 since=0，每页最多 200 个 batch seq 防超时/超限）
      final initialPull = await _pullAllPages(
        client: client,
        since: config.lastServerSeq,
        generation: config.serverGeneration,
      );

      final isInitialFullSync =
          config.lastServerSeq == 0 || initialPull.resetRequired;
      final remoteDelta = _payloadToSnapshot(initialPull);

      late SyncMergeStats pullStats;
      SyncSnapshot? initialLocalSnapshot;

      final deletedPooperIds = <String>{};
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
              await _applyToDatabase(
                db,
                mergeResult,
                deletedPooperIdsOut: deletedPooperIds,
              );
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
            () => _applyCloudflareDelta(
              db,
              remoteDelta,
              deletedPooperIdsOut: deletedPooperIds,
            ),
          ),
          runLocalWrite,
        );
        localChanged = !deltaStats.isNoop;
        pullStats = deltaStats;
      } else {
        pullStats = const SyncMergeStats();
      }
      // 事务提交成功后再清理 SharedPreferences 小组件绑定，避免事务回滚产生不可逆脏写
      for (final pid in deletedPooperIds) {
        await const WidgetBindingService().clearBindingsFor(pid);
      }

      // 2. 准备推送到 Cloudflare D1 的本地变更与墓碑
      // 除了墙钟水位线 > lastTombstoneSyncMs 外，同时无条件拉出 syncOutbox 中登记的 tombstone:* 项，
      // 彻底消除 NTP 校时回拨导致删除操作永久漏推的风险。
      final outboxRows = await db.select(db.syncOutbox).get();
      final outboxTombKeys = <String>{
        for (final item in outboxRows)
          if (SyncEntityTypes.unwrapTombstoneOutboxType(item.entityType) != null)
            '${SyncEntityTypes.unwrapTombstoneOutboxType(item.entityType)}#${item.entityId}',
      };
      final allCandidateTombs = await (db.select(db.syncTombstones)
            ..where(
              (t) => isInitialFullSync
                  ? const drift.Constant(true)
                  : t.deletedAtMs.isBiggerThanValue(config.lastTombstoneSyncMs),
            ))
          .get();
      final seenTombKeys = <String>{
        for (final t in allCandidateTombs) '${t.entityType}#${t.entityId}',
      };
      final tombstoneRows = <SyncTombstone>[...allCandidateTombs];
      if (!isInitialFullSync && outboxTombKeys.isNotEmpty) {
        final missingKeys = outboxTombKeys.difference(seenTombKeys);
        if (missingKeys.isNotEmpty) {
          final allTombs = await db.select(db.syncTombstones).get();
          for (final t in allTombs) {
            if (missingKeys.contains('${t.entityType}#${t.entityId}')) {
              tombstoneRows.add(t);
            }
          }
        }
      }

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
        latestGen = pushRes.generation;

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

        // 若在 pull 与 push 之间服务端 seq 被另一台设备先步推高，或云端发生重置代次变化，
        // 顺手补拉一次增量/全量以保证本机与服务端严格齐平。
        final generationChanged = pushRes.generation != initialPull.generation;
        if (generationChanged || pushRes.serverSeq > initialPull.serverSeq + 1) {
          var catchUp = await _pullAllPages(
            client: client,
            since: generationChanged ? 0 : initialPull.serverSeq,
            generation: latestGen,
          );
          if (catchUp.generation != latestGen) latestGen = catchUp.generation;
          if (catchUp.resetRequired) {
            catchUp = await _pullAllPages(
              client: client,
              since: 0,
              generation: latestGen,
            );
            latestGen = catchUp.generation;
          }
          final catchUpDelta = _payloadToSnapshot(catchUp);
          if (catchUpDelta.isNotEmpty) {
            final catchUpDeletedPoopers = <String>{};
            final catchUpStats = await _withLocalWriteGuard(
              () => db.transaction(
                () => _applyCloudflareDelta(
                  db,
                  catchUpDelta,
                  deletedPooperIdsOut: catchUpDeletedPoopers,
                ),
              ),
              runLocalWrite,
            );
            for (final pid in catchUpDeletedPoopers) {
              await const WidgetBindingService().clearBindingsFor(pid);
            }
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

      // 仅在需要全量同步时拉取/上传时光手帐与无损原图；
      // 后台小组件/通知栏/补推 Job 仅同步排便核心增量，确保数百毫秒内极速完成。
      if (includeTimeEntries) {
        final timeChanged = await const TimeSyncService().syncCloudflare(
          db: db,
          prefs: prefs,
          config: config,
          runLocalWrite: runLocalWrite,
        );
        if (timeChanged) localChanged = true;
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
        await db.forEachChunk(pooperIds, (chunk) async {
          for (final p in await (db.select(db.poopers)
                ..where((t) => t.id.isIn(chunk)))
              .get()) {
            poopersJson.add(BackupPooper.fromDb(p).toCloudflareJson());
          }
        });
      }

      final recordIds = idsOf(SyncEntityTypes.record);
      if (recordIds.isNotEmpty) {
        await db.forEachChunk(recordIds, (chunk) async {
          for (final r in await (db.select(db.poopRecords)
                ..where((t) => t.id.isIn(chunk)))
              .get()) {
            recordsJson.add(BackupRecord.fromDb(r).toCloudflareJson());
          }
        });
      }

      final noteIds = idsOf(SyncEntityTypes.note);
      if (noteIds.isNotEmpty) {
        await db.forEachChunk(noteIds, (chunk) async {
          for (final n in await (db.select(db.poopNotes)
                ..where((t) => t.id.isIn(chunk)))
              .get()) {
            notesJson.add(BackupNote.fromDb(n).toCloudflareJson());
          }
        });
      }

      final tplIds = idsOf(SyncEntityTypes.template);
      if (tplIds.isNotEmpty) {
        await db.forEachChunk(tplIds, (chunk) async {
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

}
