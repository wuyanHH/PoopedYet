import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/data/database.dart';
import 'package:pooped_yet/src/data/tables.dart';

void main() {
  test('Schema v1 升级到 v2 自动添加同步列、回填时间戳并建新表且不丢失存量数据', () async {
    const unixSec = 1770000000; // 2026-02-02 左右 Unix 秒

    final executor = NativeDatabase.memory(
      setup: (rawDb) {
        // 如果尚未建库，则模拟历史 v1 表结构与存量数据
        final verRows = rawDb.select('PRAGMA user_version;');
        final currentVer = verRows.first['user_version'] as int;
        if (currentVer != 0) return;

        rawDb.execute('''
          CREATE TABLE poopers (
            id TEXT NOT NULL PRIMARY KEY,
            name TEXT NOT NULL,
            icon_key TEXT,
            avatar_blob BLOB,
            remark TEXT,
            is_default INTEGER NOT NULL DEFAULT 0,
            archived_at INTEGER,
            sort_order INTEGER NOT NULL DEFAULT 0,
            created_at INTEGER NOT NULL
          );
          CREATE TABLE poop_records (
            id TEXT NOT NULL PRIMARY KEY,
            pooper_id TEXT NOT NULL REFERENCES poopers(id) ON DELETE RESTRICT,
            started_at INTEGER NOT NULL,
            ended_at INTEGER,
            end_unknown INTEGER NOT NULL DEFAULT 0,
            created_at INTEGER NOT NULL
          );
          CREATE TABLE poop_notes (
            id TEXT NOT NULL PRIMARY KEY,
            record_id TEXT NOT NULL REFERENCES poop_records(id) ON DELETE CASCADE,
            content TEXT NOT NULL,
            noted_at INTEGER NOT NULL,
            created_at INTEGER NOT NULL
          );
          CREATE TABLE note_templates (
            id TEXT NOT NULL PRIMARY KEY,
            content TEXT NOT NULL,
            use_count INTEGER NOT NULL DEFAULT 0,
            sort_order INTEGER NOT NULL DEFAULT 0,
            created_at INTEGER NOT NULL
          );
          CREATE TABLE holidays (
            day INTEGER NOT NULL PRIMARY KEY,
            name TEXT,
            is_off INTEGER NOT NULL
          );
          CREATE UNIQUE INDEX ux_default_pooper
            ON poopers(is_default) WHERE is_default = 1;
          CREATE UNIQUE INDEX ux_active_record
            ON poop_records(pooper_id) WHERE ended_at IS NULL AND end_unknown = 0;
        ''');

        rawDb.execute('''
          INSERT INTO poopers (id, name, is_default, sort_order, created_at)
          VALUES ('p_v1', '老用户', 1, 0, $unixSec);
          INSERT INTO poop_records (id, pooper_id, started_at, ended_at, end_unknown, created_at)
          VALUES ('r_v1', 'p_v1', $unixSec, ${unixSec + 600}, 0, $unixSec);
          INSERT INTO poop_notes (id, record_id, content, noted_at, created_at)
          VALUES ('n_v1', 'r_v1', '历史备注', ${unixSec + 120}, $unixSec);
          INSERT INTO note_templates (id, content, use_count, sort_order, created_at)
          VALUES ('t_v1', '历史模板', 3, 0, $unixSec);
          PRAGMA user_version = 1;
        ''');
      },
    );

    final db = AppDatabase.forTesting(executor);
    addTearDown(db.close);

    // 触发打开数据库与 onUpgrade(1 -> 2)
    final poopers = await db.select(db.poopers).get();
    final records = await db.select(db.poopRecords).get();
    final notes = await db.select(db.poopNotes).get();
    final templates = await db.select(db.noteTemplates).get();

    expect(poopers.single.name, '老用户');
    expect(poopers.single.updatedAtMs, unixSec * 1000);

    expect(records.single.id, 'r_v1');
    expect(records.single.updatedAtMs, (unixSec + 600) * 1000);
    expect(records.single.bristolType, isNull);

    expect(notes.single.content, '历史备注');
    expect(notes.single.updatedAtMs, (unixSec + 120) * 1000);

    expect(templates.single.content, '历史模板');
    expect(templates.single.updatedAtMs, unixSec * 1000);

    // 验证新表 sync_tombstones 与 sync_outbox 均可正常读写
    await db.recordSyncTombstone(SyncEntityTypes.record, 'deleted_id', atMs: 123456);
    await db.markSyncOutbox(SyncEntityTypes.pooper, 'p_v1', atMs: 123457);

    final tombstones = await db.select(db.syncTombstones).get();
    final outbox = await db.select(db.syncOutbox).get();
    expect(tombstones.single.entityId, 'deleted_id');
    // 墓碑本身也会写入带 tombstone:* 前缀的 Outbox 队列以免疫时钟回拨漏推
    expect(outbox.length, 2);
    expect(
      outbox.any(
        (e) =>
            e.entityType == SyncEntityTypes.tombstoneOutboxType(SyncEntityTypes.record) &&
            e.entityId == 'deleted_id',
      ),
      isTrue,
    );
    expect(
      outbox.any(
        (e) => e.entityType == SyncEntityTypes.pooper && e.entityId == 'p_v1',
      ),
      isTrue,
    );
  });

  test('Schema v3 升级到 v4 自动新增 bristol_type 可空列且不丢失存量数据', () async {
    const unixSec = 1770000000;
    final executor = NativeDatabase.memory(
      setup: (rawDb) {
        final currentVer =
            rawDb.select('PRAGMA user_version;').first['user_version'] as int;
        if (currentVer != 0) return;

        rawDb.execute('''
          CREATE TABLE poopers (
            id TEXT NOT NULL PRIMARY KEY,
            name TEXT NOT NULL,
            icon_key TEXT,
            avatar_blob BLOB,
            remark TEXT,
            is_default INTEGER NOT NULL DEFAULT 0,
            archived_at INTEGER,
            sort_order INTEGER NOT NULL DEFAULT 0,
            created_at INTEGER NOT NULL,
            updated_at_ms INTEGER NOT NULL DEFAULT 0,
            archive_updated_at_ms INTEGER NOT NULL DEFAULT 0
          );
          CREATE TABLE poop_records (
            id TEXT NOT NULL PRIMARY KEY,
            pooper_id TEXT NOT NULL REFERENCES poopers(id) ON DELETE RESTRICT,
            started_at INTEGER NOT NULL,
            ended_at INTEGER,
            end_unknown INTEGER NOT NULL DEFAULT 0,
            created_at INTEGER NOT NULL,
            updated_at_ms INTEGER NOT NULL DEFAULT 0
          );
          CREATE TABLE poop_notes (
            id TEXT NOT NULL PRIMARY KEY,
            record_id TEXT NOT NULL REFERENCES poop_records(id) ON DELETE CASCADE,
            content TEXT NOT NULL,
            noted_at INTEGER NOT NULL,
            created_at INTEGER NOT NULL,
            updated_at_ms INTEGER NOT NULL DEFAULT 0
          );
          CREATE TABLE note_templates (
            id TEXT NOT NULL PRIMARY KEY,
            content TEXT NOT NULL,
            use_count INTEGER NOT NULL DEFAULT 0,
            sort_order INTEGER NOT NULL DEFAULT 0,
            created_at INTEGER NOT NULL,
            updated_at_ms INTEGER NOT NULL DEFAULT 0
          );
          CREATE TABLE holidays (
            date TEXT NOT NULL PRIMARY KEY,
            name TEXT,
            is_off_day INTEGER NOT NULL
          );
          CREATE TABLE sync_tombstones (
            entity_type TEXT NOT NULL,
            entity_id TEXT NOT NULL,
            deleted_at_ms INTEGER NOT NULL,
            PRIMARY KEY (entity_type, entity_id)
          );
          CREATE TABLE sync_outbox (
            entity_type TEXT NOT NULL,
            entity_id TEXT NOT NULL,
            updated_at_ms INTEGER NOT NULL,
            PRIMARY KEY (entity_type, entity_id)
          );
          INSERT INTO poopers (id, name, is_default, sort_order, created_at, updated_at_ms)
          VALUES ('p_v3', '老成员', 1, 0, $unixSec, ${unixSec * 1000});
          INSERT INTO poop_records (id, pooper_id, started_at, ended_at, end_unknown, created_at, updated_at_ms)
          VALUES ('r_v3', 'p_v3', $unixSec, ${unixSec + 300}, 0, $unixSec, ${unixSec * 1000});
          PRAGMA user_version = 3;
        ''');
      },
    );

    final db = AppDatabase.forTesting(executor);
    addTearDown(db.close);

    final before = await db.select(db.poopRecords).get();
    expect(before.single.id, 'r_v3');
    expect(before.single.bristolType, isNull);

    await (db.update(db.poopRecords)..where((t) => t.id.equals('r_v3'))).write(
      const PoopRecordsCompanion(bristolType: Value(4)),
    );
    final after = await db.select(db.poopRecords).get();
    expect(after.single.bristolType, 4);
  });
}
