// WebDAV v2 同步引擎（全量快照合并 + ETag If-Match 乐观锁自动重试）。
part of 'sync_service.dart';

extension _WebDavSyncEngine on SyncService {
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
      for (var attempt = 0; attempt < SyncService._maxWebDavConflictRetries; attempt++) {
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
        final webDavDeletedPoopers = <String>{};
        await _withLocalWriteGuard(
          () => db.transaction(() async {
            final localSnapshot = await _readLocalSnapshot(db, backupService);
            mergeResult = SyncMerger.merge(
              local: localSnapshot,
              remote: remoteSnapshot,
            );
            if (mergeResult.hasAnyLocalChange) {
              await _applyToDatabase(
                db,
                mergeResult,
                deletedPooperIdsOut: webDavDeletedPoopers,
              );
            }
          }),
          runLocalWrite,
        );
        for (final pid in webDavDeletedPoopers) {
          await const WidgetBindingService().clearBindingsFor(pid);
        }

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
                failIfExists: !remoteExisted,
              );
              uploaded = true;
            } on WebDavPreconditionFailedException {
              // 另一台设备抢先修改了云端文件：进入下一轮重拉最新数据合并再上传
              if (attempt == SyncService._maxWebDavConflictRetries - 1) {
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

        // 独立同步时光手帐与无损原图（不影响旧版排便 v2 同步兼容性）
        final timeChanged = await const TimeSyncService().syncWebDav(
          db: db,
          config: config,
          runLocalWrite: runLocalWrite,
        );
        if (timeChanged) anyLocalChanged = true;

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

}
