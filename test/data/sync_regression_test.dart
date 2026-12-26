import 'package:drift/drift.dart' show BooleanExpressionOperators, Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/data/backup/backup_model.dart';
import 'package:pooped_yet/src/data/database.dart';
import 'package:pooped_yet/src/data/note_template_actions.dart';
import 'package:pooped_yet/src/data/pooper_actions.dart';
import 'package:pooped_yet/src/data/record_actions.dart';
import 'package:pooped_yet/src/data/sync/sync_model.dart';
import 'package:pooped_yet/src/data/sync/sync_service.dart';
import 'package:pooped_yet/src/data/tables.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  test('Cloudflare 增量更新记录使用 ON CONFLICT DO UPDATE，绝不级联删除历史备注', () async {
    final pooper = await db.createPooper(name: '测试成员');
    final start = DateTime(2026, 6, 1, 9, 0);
    final rec = await db.addHistoricalRecord(
      pooperId: pooper.id,
      startedAt: start,
      endedAt: start.add(const Duration(minutes: 10)),
    );
    await db.addNote(rec.id, '历史备注不能丢', syncWidget: false);
    final note = await (db.select(db.poopNotes)
          ..where((t) => t.recordId.equals(rec.id)))
        .getSingle();

    final newerMs = rec.updatedAtMs + 10000;
    final delta = SyncSnapshot(
      poopers: const [],
      records: [
        BackupRecord(
          id: rec.id,
          pooperId: pooper.id,
          startedAt: start,
          endedAt: start.add(const Duration(minutes: 25)),
          endUnknown: false,
          createdAt: rec.createdAt,
          updatedAtMs: newerMs,
        ),
      ],
      notes: const [],
      templates: const [],
    );

    final stats = await SyncService().applyCloudflareDeltaForTest(db, delta);
    expect(stats.recordsUpdated, 1);

    final notesAfter = await (db.select(db.poopNotes)
          ..where((t) => t.recordId.equals(rec.id)))
        .get();
    expect(notesAfter.map((n) => n.id), contains(note.id));
    expect(notesAfter.first.content, '历史备注不能丢');
  });

  test('archivePooper 与 unarchivePooper 仅推进 archiveUpdatedAtMs，不污染资料 updatedAtMs', () async {
    final p = await db.createPooper(name: '小明');
    await db.createPooper(name: '小红');
    final origUpdated = p.updatedAtMs;

    await db.archivePooper(p.id);
    final archived = await (db.select(db.poopers)
          ..where((t) => t.id.equals(p.id)))
        .getSingle();
    expect(archived.archivedAt, isNotNull);
    expect(archived.updatedAtMs, origUpdated);
    expect(archived.archiveUpdatedAtMs, greaterThan(0));

    final prevArchiveMs = archived.archiveUpdatedAtMs;
    await db.unarchivePooper(p.id);
    final unarchived = await (db.select(db.poopers)
          ..where((t) => t.id.equals(p.id)))
        .getSingle();
    expect(unarchived.archivedAt, isNull);
    expect(unarchived.updatedAtMs, origUpdated);
    expect(unarchived.archiveUpdatedAtMs, greaterThan(prevArchiveMs));
  });

  test('物理删除写入 tombstone:* 队列项，撤销 restorePooper / restoreNoteTemplate 严格压制自生墓碑', () async {
    final p = await db.createPooper(name: '待删成员');
    await db.createPooper(name: '保底成员');
    final rec = await db.addHistoricalRecord(
      pooperId: p.id,
      startedAt: DateTime(2026, 6, 2, 8, 0),
      endedAt: DateTime(2026, 6, 2, 8, 12),
    );
    await db.addNote(rec.id, '成员名下备注', syncWidget: false);

    final snap = await db.snapshotPooper(p.id);
    expect(snap, isNotNull);

    await db.purgePooper(p.id);

    // 确认 tombstone:* 已写入 sync_outbox（防 NTP 时钟回拨漏推）
    final tombKey = SyncEntityTypes.tombstoneOutboxType(SyncEntityTypes.pooper);
    final outboxAfterPurge = await db.select(db.syncOutbox).get();
    expect(
      outboxAfterPurge.any((o) => o.entityType == tombKey && o.entityId == p.id),
      isTrue,
    );

    // 模拟时钟回拨：人工把墓碑时间戳调到遥远的未来
    final futureTombMs = DateTime.now().millisecondsSinceEpoch + 600000;
    await (db.update(db.syncTombstones)
          ..where(
            (t) =>
                t.entityType.equals(SyncEntityTypes.pooper) &
                t.entityId.equals(p.id),
          ))
        .write(SyncTombstonesCompanion(deletedAtMs: Value(futureTombMs)));

    // 撤销恢复成员：新 updatedAtMs 必须严格大于 futureTombMs，且清理 tombstone:pooper
    await db.restorePooper(snap!);
    final restored = await (db.select(db.poopers)
          ..where((t) => t.id.equals(p.id)))
        .getSingle();
    expect(restored.updatedAtMs, greaterThan(futureTombMs));

    final outboxAfterRestore = await db.select(db.syncOutbox).get();
    expect(
      outboxAfterRestore.any((o) => o.entityType == tombKey && o.entityId == p.id),
      isFalse,
    );

    // 模板撤销恢复同样必须压制墓碑
    final tpl = await db.createNoteTemplate('很解压');
    await db.deleteNoteTemplate(tpl.id);
    final tplFutureMs = DateTime.now().millisecondsSinceEpoch + 600000;
    await (db.update(db.syncTombstones)
          ..where(
            (t) =>
                t.entityType.equals(SyncEntityTypes.template) &
                t.entityId.equals(tpl.id),
          ))
        .write(SyncTombstonesCompanion(deletedAtMs: Value(tplFutureMs)));

    await db.restoreNoteTemplate(tpl);
    final restoredTpl = await (db.select(db.noteTemplates)
          ..where((t) => t.id.equals(tpl.id)))
        .getSingle();
    expect(restoredTpl.updatedAtMs, greaterThan(tplFutureMs));
  });
}
