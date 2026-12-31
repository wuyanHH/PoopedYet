import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show BooleanExpressionOperators, Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/data/backup/backup_model.dart';
import 'package:pooped_yet/src/data/backup/backup_service.dart';
import 'package:pooped_yet/src/data/database.dart';
import 'package:pooped_yet/src/data/media/media_store.dart';
import 'package:pooped_yet/src/data/sync/time_sync_model.dart';
import 'package:pooped_yet/src/data/tables.dart';
import 'package:pooped_yet/src/domain/time_entry_calculator.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('时光手帐数据库 v5 与同步/原图库测试', () {
    test('彻底删除成员仅剥离纪念日成员引用，绝不级联删除纪念日', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      final p1 = await db.ensureDefaultPooper();
      final p2Id = await db.into(db.poopers).insertReturning(
            PoopersCompanion.insert(name: '她'),
          );

      final entryId = await db.upsertTimeEntry(
        TimeEntriesCompanion.insert(
          title: '我们在一起',
          anchorDate: '2025-07-26',
          memberIdsJson: Value(jsonEncode([p1.id, p2Id.id])),
        ),
      );

      await db.purgePooper(p2Id.id);

      final kept = await db.getTimeEntryById(entryId);
      expect(kept, isNotNull);
      expect(kept!.memberIdsJson, jsonEncode([p1.id]));
    });

    test('TimeSync LWW + Tombstone 双向合并正确解决并发删除与更新', () {
      final a = const SyncTimeEntry(
        id: 'e1',
        title: '旧标题',
        kind: 'event',
        calendarType: 'solar',
        anchorDate: '2025-07-26',
        repeatRule: 'none',
        includeStartDay: true,
        displayFormat: 'days',
        isPinned: false,
        sortOrder: 0,
        createdAtMs: 100,
        updatedAtMs: 1000,
      );
      final b = const SyncTimeEntry(
        id: 'e1',
        title: '新标题',
        kind: 'event',
        calendarType: 'solar',
        anchorDate: '2025-07-26',
        repeatRule: 'none',
        includeStartDay: true,
        displayFormat: 'days',
        isPinned: true,
        sortOrder: 0,
        createdAtMs: 100,
        updatedAtMs: 2000,
      );

      final res = mergeTimeEntries(
        localEntries: [a],
        localTombs: const [],
        remoteEntries: [b],
        remoteTombs: const [],
      );
      expect(res.toUpsertLocal.length, 1);
      expect(res.toUpsertLocal.first.title, '新标题');

      final resDel = mergeTimeEntries(
        localEntries: [b],
        localTombs: const [],
        remoteEntries: const [],
        remoteTombs: const [SyncTimeTombstone(entityId: 'e1', deletedAtMs: 3000)],
      );
      expect(resDel.mergedEntries, isEmpty);
      expect(resDel.toDeleteLocal, ['e1']);
    });

    test('MediaStore 原图 0 压缩按 SHA-256 落盘去重并支持孤儿清理', () async {
      final tempDir = await Directory.systemTemp.createTemp('pooped_media_test_');
      addTearDown(() => tempDir.delete(recursive: true));

      final store = MediaStore(baseDir: tempDir);
      final sampleBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3, 4]);
      final saved1 = await store.saveOriginalBytes(sampleBytes, ext: 'png');
      final saved2 = await store.saveOriginalBytes(sampleBytes, ext: 'png');

      expect(saved1.hash, saved2.hash);
      expect(saved1.ext, 'png');
      expect(await saved1.file.readAsBytes(), sampleBytes);

      final pruneNone = await store.pruneOrphanMedia({saved1.hash});
      expect(pruneNone.removedCount, 0);

      final pruneOne = await store.pruneOrphanMedia(const {});
      expect(pruneOne.removedCount, 1);
      expect(await store.findFileByHash(saved1.hash), isNull);
    });

    test('MediaStore 传入不匹配 expectedHash 时抛 FormatException 且不污染磁盘', () async {
      final tempDir = await Directory.systemTemp.createTemp('pooped_media_hash_');
      addTearDown(() => tempDir.delete(recursive: true));

      final store = MediaStore(baseDir: tempDir);
      final sampleBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3]);
      final wrongHash = '0' * 64;

      await expectLater(
        store.saveOriginalBytes(sampleBytes, ext: 'png', expectedHash: wrongHash),
        throwsA(isA<FormatException>()),
      );
      expect(await store.listLocalFiles(), isEmpty);
    });

    test('updateTimeEntryAppearance 仅更新外观，保留并发写入的最新票根历史与备注', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      const initialStyle = TimeWidgetStyle(template: 'ticket', skinId: 'ticket_modern');
      await db.upsertTimeEntry(
        TimeEntriesCompanion(
          id: const Value('t_app'),
          title: const Value('跨城重逢'),
          kind: const Value('meeting'),
          anchorDate: const Value('2026-12-01'),
          widgetStyleJson: Value(initialStyle.toJsonString()),
        ),
      );

      // 模拟伴侣端同步写入了一张新票根与备注
      await db.recordTimeMeeting(
        id: 't_app',
        metDateIso: '2026-12-28',
        memo: '伴侣新加的回忆',
      );

      // 装扮台拿着旧的空白 extras 仅修改皮肤为老式红票
      await db.updateTimeEntryAppearance(
        't_app',
        const TimeWidgetStyle(template: 'ticket', skinId: 'ticket_vintage'),
      );

      final after = await db.getTimeEntryById('t_app');
      final parsed = TimeWidgetStyle.parse(after!.widgetStyleJson);
      expect(parsed.skinId, 'ticket_vintage');
      expect(parsed.extras.totalMeetingCount, 1);
      expect(parsed.extras.meetingHistory.single.memo, '伴侣新加的回忆');
    });

    test('A1：updateTimeEntryAppearance 必须持久化三个外观自动开关，且仍保留并发票根', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      await db.upsertTimeEntry(
        TimeEntriesCompanion(
          id: const Value('t_flags'),
          title: const Value('跨城重逢'),
          kind: const Value('meeting'),
          anchorDate: const Value('2026-12-01'),
          widgetStyleJson: Value(
            const TimeWidgetStyle(template: 'ticket', skinId: 'ticket_modern')
                .toJsonString(),
          ),
        ),
      );
      // 模拟伴侣端并发写入一张新票根
      await db.recordTimeMeeting(
        id: 't_flags',
        metDateIso: '2026-12-28',
        memo: '并发票根',
      );

      // 装扮台打开三个开关后保存
      const edited = TimeWidgetStyle(
        template: 'ticket',
        skinId: 'ticket_modern',
        extras: TimeEntryExtras(
          skinAutoDark: true,
          scrimAuto: true,
          seasonalAuto: true,
        ),
      );
      await db.updateTimeEntryAppearance('t_flags', edited);

      final after = await db.getTimeEntryById('t_flags');
      final parsed = TimeWidgetStyle.parse(after!.widgetStyleJson);
      expect(parsed.extras.skinAutoDark, isTrue, reason: '随深浅模式自动切暗');
      expect(parsed.extras.scrimAuto, isTrue, reason: '按图片亮度自动调节');
      expect(parsed.extras.seasonalAuto, isTrue, reason: '节日限定自动换肤');
      // 并发写入的票根历史不得被装扮台旧快照覆盖
      expect(parsed.extras.totalMeetingCount, 1);
      expect(parsed.extras.meetingHistory.single.memo, '并发票根');

      // 再次保存并关闭三个开关，也必须落库为 false
      await db.updateTimeEntryAppearance(
        't_flags',
        const TimeWidgetStyle(template: 'ticket', skinId: 'ticket_modern'),
      );
      final off = TimeWidgetStyle.parse(
        (await db.getTimeEntryById('t_flags'))!.widgetStyleJson,
      );
      expect(off.extras.skinAutoDark, isFalse);
      expect(off.extras.scrimAuto, isFalse);
      expect(off.extras.seasonalAuto, isFalse);
      expect(off.extras.totalMeetingCount, 1);
    });

    test('BackupService 覆盖还原空 timeEntries 备份会清空旧条目并写入墓碑，局部覆盖不误删', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      await db.upsertTimeEntry(
        TimeEntriesCompanion(
          id: const Value('te_old'),
          title: const Value('旧纪念日'),
          anchorDate: const Value('2025-05-20'),
        ),
      );

      final emptyBackup = BackupData(
        metadata: BackupMetadata(
          version: kBackupFormatVersion,
          app: kBackupAppId,
          createdAt: DateTime(2026, 12, 29),
          pooperCount: 0,
          recordCount: 0,
          noteCount: 0,
          templateCount: 0,
          timeEntryCount: 0,
        ),
        poopers: const [],
        records: const [],
        notes: const [],
        templates: const [],
        timeEntries: const [],
      );

      const service = BackupService();
      // 1. 仅覆盖恢复模板：不得误删时光手帐
      await service.restoreBackupData(
        db: db,
        data: emptyBackup,
        prefs: prefs,
        overrideAll: true,
        restorePoopers: false,
        restoreRecords: false,
        restoreTemplates: true,
        restoreSettings: false,
        restoreTimeEntries: false,
      );
      expect(await db.getTimeEntryById('te_old'), isNotNull);

      // 2. 明确勾选覆盖恢复时光手帐（备份为空）：清空旧条目并写入 time_entry 墓碑
      await service.restoreBackupData(
        db: db,
        data: emptyBackup,
        prefs: prefs,
        overrideAll: true,
        restorePoopers: false,
        restoreRecords: false,
        restoreTemplates: false,
        restoreSettings: false,
        restoreTimeEntries: true,
      );
      expect(await db.getTimeEntryById('te_old'), isNull);
      final tomb = await (db.select(db.syncTombstones)
            ..where((t) =>
                t.entityType.equals(SyncEntityTypes.timeEntry) &
                t.entityId.equals('te_old')))
          .getSingleOrNull();
      expect(tomb, isNotNull);
    });
  });
}
