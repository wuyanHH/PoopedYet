import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' as drift;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../widget/widget_snapshot_service.dart';
import '../backup/webdav_client.dart';
import '../backup/webdav_config.dart';
import '../database.dart';
import '../media/media_store.dart';
import '../tables.dart';
import 'cloudflare_sync_config.dart';
import 'sync_service.dart' show LocalWriteGuard;
import 'time_sync_model.dart';

/// 时光手帐与无损原图独立同步服务。
///
/// 设计亮点：
/// 1. 与现有 `pooped_yet_sync.json` / 排便增量游标彻底解耦，旧版伴侣手机 100% 兼容零丢数据；
/// 2. WebDAV：独立 `pooped_yet_time_sync.json`（ETag 乐观锁）+ `media/<sha256>.<ext>` 原图直传；
/// 3. Cloudflare：复用 `/v2/pull?include=time_entries`（独立游标 `time_sync.lastServerSeq`）
///    与 `/v2/push`，无损原图走 `/v2/media/:hash`（R2 优先，未开 R2 时自动 512KB 二进制分片兜底）。
class TimeSyncService {
  const TimeSyncService();

  static const String _kCfTimeSeqKey = 'time_sync.cfLastServerSeq';
  static const String _kCfTimeGenKey = 'time_sync.cfServerGeneration';
  static const int _kChunkSize = 512 * 1024; // 512 KB
  static const int _kMaxPullPages = 500;
  static const int _kMaxResetRetries = 5;

  /// WebDAV 侧同步时光手帐 + 无损原图。返回本次是否有本地变更。
  Future<bool> syncWebDav({
    required AppDatabase db,
    required WebDavConfig config,
    MediaStore? mediaStore,
    LocalWriteGuard? runLocalWrite,
  }) async {
    final client = WebDavClient(config: config);
    final store = mediaStore ?? MediaStore();
    var anyLocalChanged = false;

    try {
      for (var attempt = 0; attempt < 3; attempt++) {
        WebDavDownloadResult? downloadRes;
        try {
          downloadRes = await client.downloadFileIfExistsWithEtag(
            fileName: kTimeSyncFileName,
          );
        } catch (e) {
          if (kDebugMode) debugPrint('[TimeSync][WebDAV] 读取失败: $e');
          return anyLocalChanged;
        }

        TimeSyncEnvelope? remoteEnv;
        if (downloadRes != null) {
          try {
            remoteEnv = TimeSyncEnvelope.decode(downloadRes.content);
          } catch (e) {
            if (kDebugMode) debugPrint('[TimeSync][WebDAV] 解析失败: $e');
            return anyLocalChanged;
          }
        }

        final localRows = await db.getAllTimeEntries();
        final localEntries = localRows.map(SyncTimeEntry.fromDb).toList();
        final localTombsRows = await (db.select(db.syncTombstones)
              ..where((t) => t.entityType.equals(SyncEntityTypes.timeEntry)))
            .get();
        final localTombs = [
          for (final t in localTombsRows)
            SyncTimeTombstone(entityId: t.entityId, deletedAtMs: t.deletedAtMs),
        ];

        final merged = mergeTimeEntries(
          localEntries: localEntries,
          localTombs: localTombs,
          remoteEntries: remoteEnv?.entries ?? const [],
          remoteTombs: remoteEnv?.tombstones ?? const [],
        );

        if (merged.toUpsertLocal.isNotEmpty || merged.toDeleteLocal.isNotEmpty) {
          Future<void> apply() => _applyLocalTimeChanges(
                db,
                toUpsert: merged.toUpsertLocal,
                toDelete: merged.toDeleteLocal,
                mergedTombstones: merged.mergedTombstones,
              );
          if (runLocalWrite != null) {
            await runLocalWrite(apply);
          } else {
            await apply();
          }
          anyLocalChanged = true;
        }

        if (merged.remoteChanged || remoteEnv == null && merged.mergedEntries.isNotEmpty) {
          final nextEnv = TimeSyncEnvelope(
            entries: merged.mergedEntries,
            tombstones: merged.mergedTombstones,
            revision: (remoteEnv?.revision ?? 0) + 1,
          );
          try {
            await client.uploadFile(
              fileName: kTimeSyncFileName,
              content: nextEnv.toPrettyJson(),
              expectedEtag: downloadRes?.etag,
              failIfExists: remoteEnv == null,
            );
          } on WebDavPreconditionFailedException {
            continue;
          }
        }

        // 元数据收敛后按需补齐 0 压缩原图（失败不阻断文本同步）
        final mediaChanged = await _syncWebDavMedia(
          client: client,
          store: store,
          entries: merged.mergedEntries,
        );
        if (mediaChanged) anyLocalChanged = true;
        break;
      }
    } catch (e) {
      if (kDebugMode) debugPrint('[TimeSync][WebDAV] 异常: $e');
    }

    if (anyLocalChanged) {
      await WidgetSyncManager.sync(db);
    }
    return anyLocalChanged;
  }

  Future<bool> _syncWebDavMedia({
    required WebDavClient client,
    required MediaStore store,
    required List<SyncTimeEntry> entries,
  }) async {
    final hashes = <String>{
      for (final e in entries)
        if (e.bgMediaHash != null) e.bgMediaHash!,
    };
    if (hashes.isEmpty) return false;

    final localFiles = await store.listLocalFiles();
    var downloadedAny = false;

    for (final hash in hashes) {
      final localFile = localFiles[hash];
      final remotePath = 'media/$hash';
      try {
        if (localFile != null) {
          // 上传：远端不存在才传，避免重复传输大原图
          final exists = await client.remoteExists(remotePath);
          if (!exists) {
            final bytes = await localFile.readAsBytes();
            final ext = localFile.uri.pathSegments.last.split('.').last;
            await client.uploadBytes(
              remotePath,
              bytes,
              contentType: MediaStore.mimeTypeForExt(ext),
            );
          }
        } else {
          // 下载：本地缺该 hash 原图时原样拉取并校验 SHA-256 落盘
          final rawBytes = await client.downloadBytes(remotePath);
          if (rawBytes != null && rawBytes.isNotEmpty) {
            await store.saveOriginalBytes(
              Uint8List.fromList(rawBytes),
              expectedHash: hash,
            );
            downloadedAny = true;
          }
        }
      } catch (e) {
        if (kDebugMode) debugPrint('[TimeSync][WebDAV][Media] $hash 同步跳过: $e');
      }
    }
    return downloadedAny;
  }

  /// Cloudflare D1 侧独立同步时光手帐 + 无损原图（R2 优先 + 512KB D1 分片兜底）。
  Future<bool> syncCloudflare({
    required AppDatabase db,
    required SharedPreferences prefs,
    required CloudflareSyncConfig config,
    MediaStore? mediaStore,
    LocalWriteGuard? runLocalWrite,
  }) async {
    if (!config.isConfigured) return false;
    final store = mediaStore ?? MediaStore();
    final baseUrl = config.normalizedBaseUrl;
    final token = config.syncToken.trim();
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12)
      ..idleTimeout = const Duration(seconds: 30);

    var anyLocalChanged = false;
    try {
      final lastSeq = prefs.getInt(_kCfTimeSeqKey) ?? 0;
      final lastGen = prefs.getInt(_kCfTimeGenKey) ?? 0;

      // 1) 完整分页拉取时光手帐与对应墓碑（未拉完绝不推进游标或跳过分页执行 push）
      final pullRes = await _pullTimePages(
        client: client,
        baseUrl: baseUrl,
        token: token,
        db: db,
        initialSince: lastSeq,
        initialGen: lastGen,
        runLocalWrite: runLocalWrite,
      );
      if (pullRes.localChanged) anyLocalChanged = true;

      if (!pullRes.completed) {
        // 拉取失败或超过分页上限时中止 push 与游标推进，防止高 seq 跳过未拉取的远端历史页
        return anyLocalChanged;
      }

      var since = pullRes.serverSeq;
      var gen = pullRes.generation;
      var pullOk = true;

      // 2) 推送本地 Outbox 中待同步的时光手帐与墓碑（保留快照供推送后精确裁剪，避免误删并发新改动）
      final allOutboxRows = await db.select(db.syncOutbox).get();
      final tombOutboxType =
          SyncEntityTypes.tombstoneOutboxType(SyncEntityTypes.timeEntry);
      final timeOutboxSnapshot = [
        for (final item in allOutboxRows)
          if (item.entityType == SyncEntityTypes.timeEntry ||
              item.entityType == tombOutboxType)
            item,
      ];
      final pendingEntryIds = <String>[
        for (final item in timeOutboxSnapshot)
          if (item.entityType == SyncEntityTypes.timeEntry) item.entityId,
      ];
      final pendingTombIds = <String>{
        for (final item in timeOutboxSnapshot)
          if (item.entityType == tombOutboxType) item.entityId,
      };

      final pushEntries = <Map<String, dynamic>>[];
      if (lastSeq == 0) {
        final rows = await db.getAllTimeEntries();
        pushEntries.addAll(rows.map((r) => SyncTimeEntry.fromDb(r).toJson()));
      } else if (pendingEntryIds.isNotEmpty) {
        // 按 500 条分块查询，防止超 999 变量触发 SqliteException
        await db.forEachChunk(pendingEntryIds, (chunk) async {
          final rows = await (db.select(db.timeEntries)
                ..where((t) => t.id.isIn(chunk)))
              .get();
          pushEntries.addAll(rows.map((r) => SyncTimeEntry.fromDb(r).toJson()));
        });
      }

      final pushTombs = <Map<String, dynamic>>[];
      if (pendingTombIds.isNotEmpty || lastSeq == 0) {
        final tRows = await (db.select(db.syncTombstones)
              ..where((t) => t.entityType.equals(SyncEntityTypes.timeEntry)))
            .get();
        for (final t in tRows) {
          if (lastSeq == 0 || pendingTombIds.contains(t.entityId)) {
            pushTombs.add({
              'entityType': SyncEntityTypes.timeEntry,
              'entityId': t.entityId,
              'deletedAtMs': t.deletedAtMs,
            });
          }
        }
      }

      if (pushEntries.isNotEmpty || pushTombs.isNotEmpty) {
        final pushUri = Uri.parse('$baseUrl/v2/push');
        final req = await client.postUrl(pushUri);
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
        req.headers.set(
          HttpHeaders.contentTypeHeader,
          'application/json; charset=utf-8',
        );
        final bodyBytes = utf8.encode(jsonEncode({
          'changes': {
            'timeEntries': pushEntries,
            'tombstones': pushTombs,
          },
        }));
        req.contentLength = bodyBytes.length;
        req.add(bodyBytes);
        final resp = await req.close().timeout(const Duration(seconds: 25));
        final pushRespText = await resp.transform(utf8.decoder).join();
        if (resp.statusCode == 200) {
          // 精确裁剪本次快照内已确认送达的 Outbox 条目（推送窗口期间新增的更晚改动予以保留）
          if (timeOutboxSnapshot.isNotEmpty) {
            await db.transaction(() async {
              for (final item in timeOutboxSnapshot) {
                await (db.delete(db.syncOutbox)
                      ..where((t) =>
                          t.entityType.equals(item.entityType) &
                          t.entityId.equals(item.entityId) &
                          t.updatedAtMs.isSmallerOrEqualValue(item.updatedAtMs)))
                    .go();
              }
            });
          }

          int? pushedSeq;
          int? pushedGen;
          try {
            final pushDecoded =
                jsonDecode(pushRespText) as Map<String, dynamic>;
            pushedSeq = (pushDecoded['serverSeq'] as num?)?.toInt();
            pushedGen = (pushDecoded['generation'] as num?)?.toInt();
          } catch (_) {}

          final generationChanged =
              pushedGen != null && pushedGen > 0 && pushedGen != gen;
          final skippedConcurrentBatch =
              pushedSeq != null && pushedSeq > since + 1;

          if (generationChanged || skippedConcurrentBatch) {
            // pull 到 push 之间出现他端并发推送或云端代次重置：补拉缺口增量，杜绝跳游标漏数据
            final catchUp = await _pullTimePages(
              client: client,
              baseUrl: baseUrl,
              token: token,
              db: db,
              initialSince: generationChanged ? 0 : since,
              initialGen: generationChanged ? pushedGen : gen,
              runLocalWrite: runLocalWrite,
            );
            if (catchUp.localChanged) anyLocalChanged = true;
            if (catchUp.completed) {
              since = catchUp.serverSeq;
              gen = catchUp.generation;
            } else {
              pullOk = false;
            }
          } else {
            if (pushedSeq != null && pushedSeq > since) {
              since = pushedSeq;
            }
            if (pushedGen != null && pushedGen > 0) {
              gen = pushedGen;
            }
          }
        }
      }

      // 仅在拉取与必要的补拉全部完整成功时才落盘游标
      if (pullOk) {
        await prefs.setInt(_kCfTimeSeqKey, since);
        if (gen > 0) await prefs.setInt(_kCfTimeGenKey, gen);
      }

      // 3) 按需补齐无损原图（R2 优先；未开 R2 自动 512KB 二进制分片）
      final allCurrent = await db.getAllTimeEntries();
      final mediaChanged = await _syncCloudflareMedia(
        client: client,
        baseUrl: baseUrl,
        token: token,
        store: store,
        entries: allCurrent.map(SyncTimeEntry.fromDb).toList(),
      );
      if (mediaChanged) anyLocalChanged = true;
    } catch (e) {
      if (kDebugMode) debugPrint('[TimeSync][CF] 异常: $e');
    } finally {
      client.close(force: true);
    }

    if (anyLocalChanged) {
      await WidgetSyncManager.sync(db);
    }
    return anyLocalChanged;
  }

  Future<bool> _syncCloudflareMedia({
    required HttpClient client,
    required String baseUrl,
    required String token,
    required MediaStore store,
    required List<SyncTimeEntry> entries,
  }) async {
    final hashes = <String>{
      for (final e in entries)
        if (e.bgMediaHash != null) e.bgMediaHash!,
    };
    if (hashes.isEmpty) return false;

    final localFiles = await store.listLocalFiles();
    var downloadedAny = false;

    for (final hash in hashes) {
      try {
        final metaUri = Uri.parse('$baseUrl/v2/media/$hash/meta');
        final metaReq = await client.getUrl(metaUri);
        metaReq.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
        final metaResp = await metaReq.close().timeout(const Duration(seconds: 15));
        final metaText = await metaResp.transform(utf8.decoder).join();
        if (metaResp.statusCode != 200) continue;
        final meta = jsonDecode(metaText) as Map<String, dynamic>;
        final exists = meta['exists'] as bool? ?? false;

        final localFile = localFiles[hash];
        if (localFile != null && !exists) {
          // 提前读取服务端存储能力，未开 R2 且原图 >512KB 时直接走分片上传，杜绝双倍流量与 OOM
          final bytes = await localFile.readAsBytes();
          final ext = localFile.uri.pathSegments.last.split('.').last;
          final mime = MediaStore.mimeTypeForExt(ext);
          final maxSingleBytes =
              (meta['maxSingleBytes'] as num?)?.toInt() ?? _kChunkSize;
          await _uploadCfMedia(
            client,
            baseUrl,
            token,
            hash,
            bytes,
            mime,
            maxSingleBytes: maxSingleBytes,
          );
        } else if (localFile == null && exists) {
          // 本地无此原图：按 meta 信息直拉或逐片流式拉取拼装
          final totalChunks = (meta['totalChunks'] as num?)?.toInt() ?? 1;
          final storage = (meta['storage'] as String?) ?? 'd1_chunks';
          final mime = meta['mimeType'] as String?;
          final bytes = await _downloadCfMedia(
            client,
            baseUrl,
            token,
            hash,
            storage: storage,
            totalChunks: totalChunks,
          );
          if (bytes != null && bytes.isNotEmpty) {
            await store.saveOriginalBytes(
              bytes,
              ext: MediaStore.extForMimeType(mime),
              expectedHash: hash,
            );
            downloadedAny = true;
          }
        }
      } catch (e) {
        if (kDebugMode) debugPrint('[TimeSync][CF][Media] $hash 同步跳过: $e');
      }
    }
    return downloadedAny;
  }

  Future<void> _uploadCfMedia(
    HttpClient client,
    String baseUrl,
    String token,
    String hash,
    Uint8List bytes,
    String mime, {
    int maxSingleBytes = _kChunkSize,
  }) async {
    if (bytes.length <= maxSingleBytes) {
      final putUri = Uri.parse('$baseUrl/v2/media/$hash');
      final putReq = await client.putUrl(putUri);
      putReq.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      putReq.headers.set(HttpHeaders.contentTypeHeader, mime);
      putReq.contentLength = bytes.length;
      putReq.add(bytes);
      final putResp = await putReq.close().timeout(const Duration(seconds: 90));
      await putResp.drain<void>();
      if (putResp.statusCode >= 200 && putResp.statusCode < 300) {
        return;
      }
      if (putResp.statusCode != 413) {
        throw HttpException('上传原图失败 HTTP ${putResp.statusCode}');
      }
    }

    // D1 分片兜底：逐片上传 512KB 原始二进制
    final totalChunks = (bytes.length + _kChunkSize - 1) ~/ _kChunkSize;
    for (var i = 0; i < totalChunks; i++) {
      final start = i * _kChunkSize;
      final end = (start + _kChunkSize < bytes.length)
          ? start + _kChunkSize
          : bytes.length;
      final chunk = bytes.sublist(start, end);
      final chunkUri = Uri.parse('$baseUrl/v2/media/$hash/chunks/$i');
      final cReq = await client.putUrl(chunkUri);
      cReq.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      cReq.headers.set(HttpHeaders.contentTypeHeader, 'application/octet-stream');
      cReq.contentLength = chunk.length;
      cReq.add(chunk);
      final cResp = await cReq.close().timeout(const Duration(seconds: 60));
      await cResp.drain<void>();
      if (cResp.statusCode < 200 || cResp.statusCode >= 300) {
        throw HttpException('上传原图分片 #$i 失败 HTTP ${cResp.statusCode}');
      }
    }

    // 提交元信息校验完整性
    final commitUri = Uri.parse('$baseUrl/v2/media/$hash/commit');
    final commitReq = await client.postUrl(commitUri);
    commitReq.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    commitReq.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
    final payload = utf8.encode(jsonEncode({
      'mimeType': mime,
      'totalBytes': bytes.length,
      'totalChunks': totalChunks,
    }));
    commitReq.contentLength = payload.length;
    commitReq.add(payload);
    final commitResp = await commitReq.close().timeout(const Duration(seconds: 20));
    await commitResp.drain<void>();
    if (commitResp.statusCode < 200 || commitResp.statusCode >= 300) {
      throw HttpException('提交原图分片失败 HTTP ${commitResp.statusCode}');
    }
  }

  Future<Uint8List?> _downloadCfMedia(
    HttpClient client,
    String baseUrl,
    String token,
    String hash, {
    required String storage,
    required int totalChunks,
  }) async {
    if (storage == 'r2' || totalChunks <= 1) {
      final uri = Uri.parse('$baseUrl/v2/media/$hash');
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      final resp = await req.close().timeout(const Duration(seconds: 90));
      if (resp.statusCode == 200) {
        final bb = BytesBuilder(copy: false);
        await for (final chunk in resp) {
          bb.add(chunk);
        }
        return bb.takeBytes();
      }
      await resp.drain<void>();
      if (resp.statusCode != 409) return null;
    }

    final bb = BytesBuilder(copy: false);
    for (var i = 0; i < totalChunks; i++) {
      final uri = Uri.parse('$baseUrl/v2/media/$hash/chunks/$i');
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      final resp = await req.close().timeout(const Duration(seconds: 60));
      if (resp.statusCode != 200) {
        await resp.drain<void>();
        return null;
      }
      await for (final chunk in resp) {
        bb.add(chunk);
      }
    }
    return bb.takeBytes();
  }

  /// 完整分页拉取时光手帐与墓碑，支持服务端代次重置重拉；未拉完或异常时返回 `completed: false`。
  Future<({bool completed, int serverSeq, int generation, bool localChanged})>
      _pullTimePages({
    required HttpClient client,
    required String baseUrl,
    required String token,
    required AppDatabase db,
    required int initialSince,
    required int initialGen,
    LocalWriteGuard? runLocalWrite,
  }) async {
    var since = initialSince;
    var gen = initialGen;
    var localChanged = false;
    var resetCount = 0;

    for (var pageIndex = 0; pageIndex < _kMaxPullPages; pageIndex++) {
      final uri = Uri.parse('$baseUrl/v2/pull').replace(queryParameters: {
        'since': since.toString(),
        if (gen > 0) 'generation': gen.toString(),
        'limit': '200',
        'include': 'time_entries',
      });
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      final resp = await req.close().timeout(const Duration(seconds: 25));
      final text = await resp.transform(utf8.decoder).join();
      if (resp.statusCode != 200) {
        return (
          completed: false,
          serverSeq: since,
          generation: gen,
          localChanged: localChanged,
        );
      }

      final decoded = jsonDecode(text) as Map<String, dynamic>;
      final serverGen = (decoded['generation'] as num?)?.toInt() ?? 1;
      final serverSeq = (decoded['serverSeq'] as num?)?.toInt() ?? since;
      final reset = decoded['resetRequired'] as bool? ?? false;
      final hasMore = decoded['hasMore'] as bool? ?? false;

      // 若中途服务端代次变更或游标倒退，归零重新分页拉取（限制上限防死循环）
      if (pageIndex > 0 && (reset || (gen > 0 && serverGen != gen))) {
        resetCount++;
        if (resetCount > _kMaxResetRetries) {
          return (
            completed: false,
            serverSeq: since,
            generation: gen,
            localChanged: localChanged,
          );
        }
        since = 0;
        gen = serverGen;
        continue;
      }

      final changes = decoded['changes'] as Map<String, dynamic>? ?? const {};
      final remoteEntriesRaw = changes['timeEntries'] as List? ?? const [];
      final remoteTombsRaw = changes['tombstones'] as List? ?? const [];

      final remoteEntries = remoteEntriesRaw
          .whereType<Map<String, dynamic>>()
          .map(SyncTimeEntry.fromJson)
          .where((e) => e.id.isNotEmpty && e.title.isNotEmpty)
          .toList();
      final remoteTombs = remoteTombsRaw
          .whereType<Map<String, dynamic>>()
          .where((t) => t['entityType'] == SyncEntityTypes.timeEntry)
          .map((t) => SyncTimeTombstone(
                entityId: t['entityId'] as String? ?? '',
                deletedAtMs: (t['deletedAtMs'] as num?)?.toInt() ?? 0,
              ))
          .where((t) => t.entityId.isNotEmpty)
          .toList();

      if (remoteEntries.isNotEmpty || remoteTombs.isNotEmpty) {
        final localRows = await db.getAllTimeEntries();
        final localEntries = localRows.map(SyncTimeEntry.fromDb).toList();
        final localTombsRows = await (db.select(db.syncTombstones)
              ..where((t) => t.entityType.equals(SyncEntityTypes.timeEntry)))
            .get();
        final localTombs = [
          for (final t in localTombsRows)
            SyncTimeTombstone(entityId: t.entityId, deletedAtMs: t.deletedAtMs),
        ];

        final merged = mergeTimeEntries(
          localEntries: localEntries,
          localTombs: localTombs,
          remoteEntries: remoteEntries,
          remoteTombs: remoteTombs,
        );
        if (merged.toUpsertLocal.isNotEmpty || merged.toDeleteLocal.isNotEmpty) {
          Future<void> apply() => _applyLocalTimeChanges(
                db,
                toUpsert: merged.toUpsertLocal,
                toDelete: merged.toDeleteLocal,
                mergedTombstones: merged.mergedTombstones,
              );
          if (runLocalWrite != null) {
            await runLocalWrite(apply);
          } else {
            await apply();
          }
          localChanged = true;
        }
      }

      if (reset && serverSeq == 0) {
        since = 0;
        gen = serverGen;
        return (
          completed: true,
          serverSeq: 0,
          generation: serverGen,
          localChanged: localChanged,
        );
      }

      if (!hasMore || serverSeq <= since) {
        return (
          completed: true,
          serverSeq: serverSeq > since ? serverSeq : since,
          generation: serverGen,
          localChanged: localChanged,
        );
      }
      since = serverSeq;
      gen = serverGen;
    }

    return (
      completed: false,
      serverSeq: since,
      generation: gen,
      localChanged: localChanged,
    );
  }

  Future<void> _applyLocalTimeChanges(
    AppDatabase db, {
    required List<SyncTimeEntry> toUpsert,
    required List<String> toDelete,
    required List<SyncTimeTombstone> mergedTombstones,
  }) async {
    await db.transaction(() async {
      for (final t in mergedTombstones) {
        await db.into(db.syncTombstones).insert(
              SyncTombstonesCompanion.insert(
                entityType: SyncEntityTypes.timeEntry,
                entityId: t.entityId,
                deletedAtMs: t.deletedAtMs,
              ),
              mode: drift.InsertMode.insertOrReplace,
            );
      }
      for (final id in toDelete) {
        await (db.delete(db.timeEntries)..where((t) => t.id.equals(id))).go();
        await (db.delete(db.syncOutbox)
              ..where((t) =>
                  t.entityType.equals(SyncEntityTypes.timeEntry) &
                  t.entityId.equals(id)))
            .go();
      }
      for (final entry in toUpsert) {
        await db.into(db.timeEntries).insert(
              entry.toCompanion(),
              mode: drift.InsertMode.insertOrReplace,
            );
        await (db.delete(db.syncOutbox)
              ..where((t) =>
                  t.entityType.equals(SyncEntityTypes.timeEntry) &
                  t.entityId.equals(entry.id)))
            .go();
      }
    });
  }
}
