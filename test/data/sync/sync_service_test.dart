import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/data/backup/backup_model.dart';
import 'package:pooped_yet/src/data/backup/webdav_config.dart';
import 'package:pooped_yet/src/data/database.dart';
import 'package:pooped_yet/src/data/pooper_actions.dart';
import 'package:pooped_yet/src/data/record_actions.dart';
import 'package:pooped_yet/src/data/sync/cloudflare_sync_config.dart';
import 'package:pooped_yet/src/data/sync/sync_model.dart';
import 'package:pooped_yet/src/data/sync/sync_service.dart';
import 'package:pooped_yet/src/data/tables.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('SyncService WebDAV v2 乐观锁与降级端到端', () {
    late AppDatabase db;
    late SharedPreferences prefs;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      db = AppDatabase.forTesting(NativeDatabase.memory());
      await db.customSelect('SELECT 1').get();
    });

    tearDown(() async {
      await db.close();
    });

    test('遇到 HTTP 412 乐观锁冲突时自动重拉最新远端并重新合并上传', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      final baseTime = DateTime.utc(2026, 6, 1, 10, 0);
      final localPooper = await db.createPooper(name: '我', makeDefault: true);
      final localRec = await db.addHistoricalRecord(
        pooperId: localPooper.id,
        startedAt: baseTime,
        endedAt: baseTime.add(const Duration(minutes: 6)),
      );

      // 服务器初始状态（v1）包含另一个成员「队友」和记录「r_other」
      var etag = '"v1"';
      var remoteJson = SyncEnvelope(
        snapshot: SyncSnapshot(
          poopers: [
            BackupPooper(
              id: 'p_other',
              name: '队友',
              isDefault: false,
              sortOrder: 1,
              createdAt: baseTime,
              updatedAtMs: baseTime.millisecondsSinceEpoch,
            ),
          ],
          records: [
            BackupRecord(
              id: 'r_other',
              pooperId: 'p_other',
              startedAt: baseTime.subtract(const Duration(hours: 2)),
              endedAt: baseTime.subtract(const Duration(hours: 1, minutes: 50)),
              endUnknown: false,
              createdAt: baseTime,
              updatedAtMs: baseTime.millisecondsSinceEpoch,
            ),
          ],
          notes: const [],
          templates: const [],
        ),
        meta: SyncMeta(revision: 1, deviceId: 'dev_b', syncedAt: baseTime),
      ).toPrettyJson();

      var putAttempts = 0;
      server.listen((req) async {
        final bodyText = await utf8.decoder.bind(req).join();
        final path = req.uri.path;

        if (req.method == 'MKCOL') {
          req.response.statusCode = HttpStatus.methodNotAllowed;
          await req.response.close();
          return;
        }
        if (req.method == 'GET' && path.endsWith('/$kSyncFileName')) {
          req.response.statusCode = HttpStatus.ok;
          req.response.headers.set(HttpHeaders.etagHeader, etag);
          req.response.write(remoteJson);
          await req.response.close();
          return;
        }
        if (req.method == 'PUT' && path.endsWith('/$kSyncFileName')) {
          putAttempts++;
          final ifMatch = req.headers.value(HttpHeaders.ifMatchHeader);
          if (putAttempts == 1 && ifMatch == '"v1"') {
            // 模拟设备 B 抢先更新并删除了 r_other（写入墓碑）
            etag = '"v2"';
            remoteJson = SyncEnvelope(
              snapshot: SyncSnapshot(
                poopers: [
                  BackupPooper(
                    id: 'p_other',
                    name: '队友已改名',
                    isDefault: false,
                    sortOrder: 1,
                    createdAt: baseTime,
                    updatedAtMs: baseTime.millisecondsSinceEpoch + 50000,
                  ),
                ],
                records: const [],
                notes: const [],
                templates: const [],
                tombstones: [
                  BackupTombstone(
                    entityType: SyncEntityTypes.record,
                    entityId: 'r_other',
                    deletedAtMs: baseTime.millisecondsSinceEpoch + 50000,
                  ),
                ],
              ),
              meta: SyncMeta(revision: 2, deviceId: 'dev_b', syncedAt: baseTime),
            ).toPrettyJson();

            req.response.statusCode = HttpStatus.preconditionFailed;
            await req.response.close();
            return;
          }

          expect(ifMatch, '"v2"');
          etag = '"v3"';
          remoteJson = bodyText;
          req.response.statusCode = HttpStatus.ok;
          await req.response.close();
          return;
        }

        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
      });

      final service = SyncService();
      final outcome = await service.syncNow(
        db: db,
        prefs: prefs,
        config: WebDavConfig(
          serverUrl: 'http://127.0.0.1:${server.port}',
          username: 'u',
          password: 'p',
          remotePath: 'pooped_yet',
        ),
      );

      expect(outcome.success, isTrue, reason: outcome.message);
      expect(outcome.uploaded, isTrue);
      expect(putAttempts, 2);

      // 校验最终本地数据库：保留本地记录 + 合入队友新名字 + r_other 被墓碑删除不留存
      final allPoopers = await db.select(db.poopers).get();
      final other = allPoopers.firstWhere((e) => e.id == 'p_other');
      expect(other.name, '队友已改名');

      final allRecords = await db.select(db.poopRecords).get();
      expect(allRecords.map((e) => e.id).toSet(), {localRec.id});
      expect(allRecords.any((e) => e.id == 'r_other'), isFalse);
    });

    test('网盘对 If-Match 返回 501 时自动降级无条件直写', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      await db.createPooper(name: '我', makeDefault: true);

      var sawConditionalPut = false;
      var sawFallbackPut = false;

      server.listen((req) async {
        await utf8.decoder.bind(req).join();
        if (req.method == 'MKCOL') {
          req.response.statusCode = HttpStatus.methodNotAllowed;
        } else if (req.method == 'GET') {
          req.response.statusCode = HttpStatus.ok;
          req.response.headers.set(HttpHeaders.etagHeader, '"old-etag"');
          req.response.write(
            const SyncEnvelope(snapshot: SyncSnapshot.empty, meta: SyncMeta())
                .toPrettyJson(),
          );
        } else if (req.method == 'PUT') {
          final ifMatch = req.headers.value(HttpHeaders.ifMatchHeader);
          if (ifMatch != null) {
            sawConditionalPut = true;
            req.response.statusCode = HttpStatus.notImplemented;
          } else {
            sawFallbackPut = true;
            req.response.statusCode = HttpStatus.created;
          }
        } else {
          req.response.statusCode = HttpStatus.notFound;
        }
        await req.response.close();
      });

      final outcome = await SyncService().syncNow(
        db: db,
        prefs: prefs,
        config: WebDavConfig(
          serverUrl: 'http://127.0.0.1:${server.port}',
          username: 'u',
          password: 'p',
          remotePath: 'pooped_yet',
        ),
      );

      expect(outcome.success, isTrue, reason: outcome.message);
      expect(outcome.uploaded, isTrue);
      expect(sawConditionalPut, isTrue);
      expect(sawFallbackPut, isTrue);
    });
  });

  group('SyncService Cloudflare D1 增量推拉端到端', () {
    late AppDatabase db;
    late SharedPreferences prefs;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      db = AppDatabase.forTesting(NativeDatabase.memory());
      await db.customSelect('SELECT 1').get();
    });

    tearDown(() async {
      await db.close();
    });

    test('首连全量对齐与墓碑推送/增量清除 Outbox 完整闭环', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      final t0 = DateTime.utc(2026, 7, 1, 9, 0);
      final me = await db.createPooper(name: '我', makeDefault: true);
      final keepRec = await db.addHistoricalRecord(
        pooperId: me.id,
        startedAt: t0,
        endedAt: t0.add(const Duration(minutes: 5)),
      );
      final delRec = await db.addHistoricalRecord(
        pooperId: me.id,
        startedAt: t0.add(const Duration(hours: 1)),
        endedAt: t0.add(const Duration(hours: 1, minutes: 5)),
      );
      await db.deleteRecord(delRec.id);

      var serverSeq = 1;
      Map<String, dynamic>? lastPushedBody;

      server.listen((req) async {
        expect(req.headers.value('Authorization'), 'Bearer cf-secret');
        if (req.method == 'GET' && req.uri.path == '/v2/pull') {
          req.response.statusCode = HttpStatus.ok;
          req.response.headers.contentType = ContentType.json;
          req.response.write(
            jsonEncode({
              'ok': true,
              'protocol': 2,
              'serverSeq': serverSeq,
              'generation': 1,
              'resetRequired': false,
              'changes': {
                'poopers': [
                  {
                    'id': 'p_remote',
                    'name': '云端家人',
                    'isDefault': false,
                    'sortOrder': 2,
                    'createdAtMs': t0.millisecondsSinceEpoch,
                    'updatedAtMs': t0.millisecondsSinceEpoch,
                  },
                ],
                'records': [],
                'notes': [],
                'templates': [],
                'tombstones': [],
              },
            }),
          );
        } else if (req.method == 'POST' && req.uri.path == '/v2/push') {
          final raw = await utf8.decoder.bind(req).join();
          lastPushedBody = jsonDecode(raw) as Map<String, dynamic>;
          serverSeq = 2;
          req.response.statusCode = HttpStatus.ok;
          req.response.headers.contentType = ContentType.json;
          req.response.write(
            jsonEncode({
              'ok': true,
              'protocol': 2,
              'serverSeq': serverSeq,
              'generation': 1,
              'pushedCount': 3,
            }),
          );
        } else {
          req.response.statusCode = HttpStatus.notFound;
        }
        await req.response.close();
      });

      final outcome = await SyncService().syncCloudflareNow(
        db: db,
        prefs: prefs,
        config: CloudflareSyncConfig(
          endpointUrl: 'http://127.0.0.1:${server.port}',
          syncToken: 'cf-secret',
          lastServerSeq: 0,
        ),
      );

      expect(outcome.success, isTrue, reason: outcome.message);
      expect(outcome.uploaded, isTrue);
      expect(outcome.localChanged, isTrue);
      expect(outcome.newServerSeq, 2);
      expect(outcome.newLastTombstoneSyncMs, isPositive);

      // 云端家族成员已拉取落地
      final poopers = await db.select(db.poopers).get();
      expect(poopers.any((p) => p.id == 'p_remote' && p.name == '云端家人'), isTrue);

      // 本地 Outbox 已清空，不再积压重传
      expect(await db.select(db.syncOutbox).get(), isEmpty);

      // 推送体里应包含保留记录与被删记录墓碑
      final changes = lastPushedBody!['changes'] as Map<String, dynamic>;
      final pushedRecIds = (changes['records'] as List)
          .map((e) => (e as Map)['id'])
          .toSet();
      final pushedTombIds = (changes['tombstones'] as List)
          .map((e) => (e as Map)['entityId'])
          .toSet();
      expect(pushedRecIds.contains(keepRec.id), isTrue);
      expect(pushedTombIds.contains(delRec.id), isTrue);
    });

    test('WebDAV 第1轮写库后遇到412重试成功，仍保留 localChanged == true', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      final baseTime = DateTime.utc(2026, 7, 1, 10, 0);
      final me = await db.createPooper(name: '我', makeDefault: true);
      final rec = await db.addHistoricalRecord(
        pooperId: me.id,
        startedAt: baseTime,
      );
      final remoteDoneAt = baseTime.add(const Duration(minutes: 8));

      var etag = '"v1"';
      var getCount = 0;
      var putCount = 0;

      // 云端 v1 已将同一条记录标记为完成，且时间戳更晚
      final remoteDoneJson = SyncEnvelope(
        snapshot: SyncSnapshot(
          poopers: [
            BackupPooper(
              id: me.id,
              name: me.name,
              isDefault: true,
              sortOrder: me.sortOrder,
              createdAt: me.createdAt,
              updatedAtMs: me.updatedAtMs,
            ),
          ],
          records: [
            BackupRecord(
              id: rec.id,
              pooperId: me.id,
              startedAt: baseTime,
              endedAt: remoteDoneAt,
              endUnknown: false,
              createdAt: rec.createdAt,
              updatedAtMs: rec.updatedAtMs + 5000,
            ),
          ],
          notes: const [],
          templates: const [],
        ),
        meta: SyncMeta(revision: 2, deviceId: 'dev_remote', syncedAt: baseTime),
      ).toPrettyJson();

      server.listen((req) async {
        await utf8.decoder.bind(req).join();
        if (req.method == 'MKCOL') {
          req.response.statusCode = HttpStatus.methodNotAllowed;
        } else if (req.method == 'GET' && req.uri.path.endsWith('/$kSyncFileName')) {
          getCount++;
          req.response.statusCode = HttpStatus.ok;
          req.response.headers.set(HttpHeaders.etagHeader, etag);
          req.response.write(remoteDoneJson);
        } else if (req.method == 'PUT' && req.uri.path.endsWith('/$kSyncFileName')) {
          putCount++;
          if (putCount == 1) {
            // 模拟上传撞 412，但云端实际已更新为与第1轮合并后一致的状态
            etag = '"v2"';
            req.response.statusCode = HttpStatus.preconditionFailed;
          } else {
            req.response.statusCode = HttpStatus.ok;
          }
        } else {
          req.response.statusCode = HttpStatus.notFound;
        }
        await req.response.close();
      });

      // 本地新建一条不同名记录确保第1轮会触发上传尝试并遇到412
      await db.addHistoricalRecord(
        pooperId: me.id,
        startedAt: baseTime.add(const Duration(hours: 2)),
        endedAt: baseTime.add(const Duration(hours: 2, minutes: 3)),
      );

      final outcome = await SyncService().syncNow(
        db: db,
        prefs: prefs,
        config: WebDavConfig(
          serverUrl: 'http://127.0.0.1:${server.port}',
          username: 'u',
          password: 'p',
          remotePath: 'pooped_yet',
        ),
      );

      expect(outcome.success, isTrue, reason: outcome.message);
      expect(getCount, 2);
      expect(putCount, 2);
      // 关键断言：第2轮合并无新本地写入，但第1轮写库造成的 localChanged 绝不能丢失
      expect(outcome.localChanged, isTrue);

      final updated = await (db.select(db.poopRecords)
            ..where((t) => t.id.equals(rec.id)))
          .getSingle();
      expect(updated.endedAt, isNotNull);
    });
  });

  group('SyncService 后台小组件/通知栏直传上云与模式解析', () {
    late AppDatabase db;
    late SharedPreferences prefs;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      db = AppDatabase.forTesting(NativeDatabase.memory());
      await db.customSelect('SELECT 1').get();
    });

    tearDown(() async {
      await db.close();
    });

    test('resolveActiveMode 按保存模式与配置自动识别激活通道', () async {
      expect(SyncService.resolveActiveMode(prefs), SyncBackendMode.none);

      await const WebDavConfig(
        serverUrl: 'https://dav.example.com',
        username: 'u',
        password: 'p',
      ).save(prefs);
      expect(SyncService.resolveActiveMode(prefs), SyncBackendMode.webdav);

      await const CloudflareSyncConfig(
        endpointUrl: 'https://sync.example.com',
        syncToken: 'secret',
      ).save(prefs);
      expect(SyncService.resolveActiveMode(prefs), SyncBackendMode.cloudflare);

      await CloudflareSyncConfig.saveMode(prefs, SyncBackendMode.webdav);
      expect(SyncService.resolveActiveMode(prefs), SyncBackendMode.webdav);
    });

    test('未配置或关闭自动同步时 syncFromBackgroundAction 自动清除待补推标记', () async {
      await prefs.setBool(SyncService.kWidgetPendingPushKey, true);
      await SyncService().syncFromBackgroundAction(db: db, prefs: prefs);
      expect(prefs.getBool(SyncService.kWidgetPendingPushKey), isFalse);

      // 配置了 Cloudflare 但关闭自动同步，同样应清除 pending 标记而不发起请求
      await const CloudflareSyncConfig(
        endpointUrl: 'https://127.0.0.1:1',
        syncToken: 'secret',
        autoSync: false,
      ).save(prefs);
      await CloudflareSyncConfig.saveMode(prefs, SyncBackendMode.cloudflare);
      await prefs.setBool(SyncService.kWidgetPendingPushKey, true);
      await SyncService().syncFromBackgroundAction(db: db, prefs: prefs);
      expect(prefs.getBool(SyncService.kWidgetPendingPushKey), isFalse);
    });
  });
}
