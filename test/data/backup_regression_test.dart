import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/data/backup/backup_model.dart';
import 'package:pooped_yet/src/data/backup/backup_service.dart';
import 'package:pooped_yet/src/data/database.dart';
import 'package:pooped_yet/src/data/note_template_actions.dart';
import 'package:pooped_yet/src/data/pooper_actions.dart';
import 'package:pooped_yet/src/state/calendar_view.dart';
import 'package:pooped_yet/src/state/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late AppDatabase db;
  late SharedPreferences prefs;
  const service = BackupService();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  test('备份导出与恢复完整往返 6 个新增偏好设置项', () async {
    const settings = Settings(
      defaultCalendarMode: CalendarMode.week,
      recordSortOrder: RecordSortOrder.asc,
      liveIslandEnabled: false,
      liveNotificationStyle: LiveNotificationStyle.custom,
      noteTemplateSortMode: NoteTemplateSortMode.usageDesc,
    );

    final backup = await service.createBackupData(
      db: db,
      settings: settings,
      incognitoMode: true,
    );

    expect(backup.settings?['defaultCalendarMode'], 'week');
    expect(backup.settings?['recordSortOrder'], 'asc');
    expect(backup.settings?['liveIslandEnabled'], false);
    expect(backup.settings?['liveNotificationStyle'], 'custom');
    expect(backup.settings?['noteTemplateSortMode'], 'usageDesc');
    expect(backup.settings?['incognitoMode'], true);

    await service.restoreBackupData(
      db: db,
      data: backup,
      prefs: prefs,
      overrideAll: false,
    );

    final container = ProviderContainer(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
    final loaded = container.read(settingsProvider);
    expect(loaded.defaultCalendarMode, CalendarMode.week);
    expect(loaded.recordSortOrder, RecordSortOrder.asc);
    expect(loaded.liveIslandEnabled, false);
    expect(loaded.liveNotificationStyle, LiveNotificationStyle.custom);
    expect(loaded.noteTemplateSortMode, NoteTemplateSortMode.usageDesc);
    expect(prefs.getBool('pref_incognito_mode'), true);
  });

  test('增量恢复模板防 ID/内容冲突且批次内去重，成员按资料与归档双时钟 LWW 更新', () async {
    final p = await db.createPooper(name: '旧名字');
    final seedCount = (await db.select(db.noteTemplates).get()).length;
    final tpl = await db.createNoteTemplate('原标签');

    final newerProfileMs = p.updatedAtMs + 5000;
    final newerArchiveMs = p.archiveUpdatedAtMs + 9000;
    final archivedTime = DateTime(2026, 5, 1, 12, 0);

    final backup = BackupData(
      metadata: BackupMetadata(
        version: kBackupFormatVersion,
        app: kBackupAppId,
        createdAt: DateTime(2026, 6, 1),
        pooperCount: 1,
        recordCount: 0,
        noteCount: 0,
        templateCount: 4,
      ),
      poopers: [
        BackupPooper(
          id: p.id,
          name: '新名字',
          isDefault: p.isDefault,
          archivedAt: archivedTime,
          sortOrder: p.sortOrder,
          createdAt: p.createdAt,
          updatedAtMs: newerProfileMs,
          archiveUpdatedAtMs: newerArchiveMs,
        ),
      ],
      records: const [],
      notes: const [],
      templates: [
        // 同 id 改名：增量模式按 ID 已存在跳过，不覆写本机且不撞约束
        BackupNoteTemplate(
          id: tpl.id,
          content: '同ID改名标签',
          useCount: 10,
          sortOrder: 0,
          createdAt: tpl.createdAt,
          updatedAtMs: tpl.updatedAtMs + 5000,
        ),
        // 不同 id 但与本机已有内容重名：应跳过而不抛 UNIQUE 异常
        BackupNoteTemplate(
          id: 'dup_existing_content',
          content: '原标签',
          useCount: 2,
          sortOrder: 1,
          createdAt: DateTime(2026, 6, 1),
          updatedAtMs: tpl.updatedAtMs + 5500,
        ),
        // 全新 id 且全新内容：应正常导入
        BackupNoteTemplate(
          id: 'new_tpl_1',
          content: '新增标签',
          useCount: 3,
          sortOrder: 2,
          createdAt: DateTime(2026, 6, 1),
          updatedAtMs: tpl.updatedAtMs + 6000,
        ),
        // 同批次内重复内容：应被去重跳过而不抛 UNIQUE 异常
        BackupNoteTemplate(
          id: 'new_tpl_dup',
          content: '新增标签',
          useCount: 1,
          sortOrder: 3,
          createdAt: DateTime(2026, 6, 1),
          updatedAtMs: tpl.updatedAtMs + 7000,
        ),
      ],
    );

    await service.restoreBackupData(
      db: db,
      data: backup,
      prefs: prefs,
      overrideAll: false,
    );

    final updatedPooper = await (db.select(db.poopers)
          ..where((t) => t.id.equals(p.id)))
        .getSingle();
    expect(updatedPooper.name, '新名字');
    expect(updatedPooper.archivedAt, isNotNull);
    expect(updatedPooper.archiveUpdatedAtMs, newerArchiveMs);

    final allTemplates = await db.select(db.noteTemplates).get();
    expect(allTemplates.length, seedCount + 2);
    expect(
      allTemplates.singleWhere((t) => t.id == tpl.id).content,
      '原标签',
    );
    expect(
      allTemplates.where((t) => t.content == '同ID改名标签'),
      isEmpty,
    );
    expect(
      allTemplates.where((t) => t.content == '新增标签').map((t) => t.id).toList(),
      ['new_tpl_1'],
    );
  });

  test('覆盖恢复时归档时钟推进 >= 本地旧时间戳，防被云端较新旧状态反弹', () async {
    final p = await db.createPooper(name: '现有成员');
    await db.archivePooper(p.id);
    final oldPooper = await (db.select(db.poopers)
          ..where((t) => t.id.equals(p.id)))
        .getSingle();
    final futureMs = oldPooper.archiveUpdatedAtMs + 100000;

    // 模拟备份中保存的是较早的未归档状态，覆盖恢复后应变为未归档且双时钟推进超过本地旧值
    final backup = BackupData(
      metadata: BackupMetadata(
        version: kBackupFormatVersion,
        app: kBackupAppId,
        createdAt: DateTime(2026, 1, 1),
        pooperCount: 1,
        recordCount: 0,
        noteCount: 0,
        templateCount: 0,
      ),
      poopers: [
        BackupPooper(
          id: p.id,
          name: '还原成员',
          isDefault: true,
          archivedAt: null,
          sortOrder: 0,
          createdAt: DateTime(2026, 1, 1),
          updatedAtMs: 1000,
          archiveUpdatedAtMs: 1000,
        ),
      ],
      records: const [],
      notes: const [],
      templates: const [],
    );

    await service.restoreBackupData(
      db: db,
      data: backup,
      prefs: prefs,
      overrideAll: true,
    );

    final restored = await (db.select(db.poopers)
          ..where((t) => t.id.equals(p.id)))
        .getSingle();
    expect(restored.archivedAt, isNull);
    expect(restored.updatedAtMs, greaterThan(oldPooper.updatedAtMs));
    expect(restored.archiveUpdatedAtMs, greaterThan(oldPooper.archiveUpdatedAtMs));
    expect(restored.archiveUpdatedAtMs < futureMs, isTrue);
  });

  test('备份导出与恢复（覆盖/增量）完整往返 bristolType 并兼容旧版缺失字段', () async {
    final p = await db.createPooper(name: '形态测试成员');
    final now = DateTime(2026, 12, 20, 9, 0);
    await db.into(db.poopRecords).insert(
          PoopRecordsCompanion.insert(
            id: const Value('rec_b4'),
            pooperId: p.id,
            startedAt: now,
            endedAt: Value(now.add(const Duration(minutes: 10))),
            bristolType: const Value(4),
          ),
        );
    await db.into(db.poopRecords).insert(
          PoopRecordsCompanion.insert(
            id: const Value('rec_bnull'),
            pooperId: p.id,
            startedAt: now.add(const Duration(hours: 2)),
            endedAt: Value(now.add(const Duration(hours: 2, minutes: 8))),
          ),
        );

    final exported = await service.createBackupData(
      db: db,
      settings: const Settings(),
    );
    expect(
      exported.records.singleWhere((r) => r.id == 'rec_b4').bristolType,
      4,
    );
    expect(
      exported.records.singleWhere((r) => r.id == 'rec_bnull').bristolType,
      isNull,
    );

    // 模拟旧版无 bristolType 字段的 JSON 记录与新版记录混合覆盖还原
    final legacyRecord = BackupRecord.fromJson({
      'id': 'rec_legacy',
      'pooperId': p.id,
      'startedAt': now.add(const Duration(hours: 4)).toIso8601String(),
      'endedAt': now.add(const Duration(hours: 4, minutes: 5)).toIso8601String(),
      'endUnknown': false,
      'createdAt': now.add(const Duration(hours: 4)).toIso8601String(),
      'updatedAtMs': now.millisecondsSinceEpoch + 1000,
    });
    final mixed = BackupData(
      metadata: exported.metadata,
      poopers: exported.poopers,
      records: [...exported.records, legacyRecord],
      notes: exported.notes,
      templates: exported.templates,
    );

    await service.restoreBackupData(
      db: db,
      data: mixed,
      prefs: prefs,
      overrideAll: true,
    );

    final afterOverride = await db.select(db.poopRecords).get();
    expect(
      afterOverride.singleWhere((r) => r.id == 'rec_b4').bristolType,
      4,
    );
    expect(
      afterOverride.singleWhere((r) => r.id == 'rec_bnull').bristolType,
      isNull,
    );
    expect(
      afterOverride.singleWhere((r) => r.id == 'rec_legacy').bristolType,
      isNull,
    );

    // 再验证增量恢复新增一条带 bristolType = 2 的记录
    final incBackup = BackupData(
      metadata: exported.metadata,
      poopers: const [],
      records: [
        BackupRecord(
          id: 'rec_inc_b2',
          pooperId: p.id,
          startedAt: now.add(const Duration(hours: 6)),
          endedAt: now.add(const Duration(hours: 6, minutes: 12)),
          endUnknown: false,
          bristolType: 2,
          createdAt: now.add(const Duration(hours: 6)),
          updatedAtMs: now.millisecondsSinceEpoch + 2000,
        ),
      ],
      notes: const [],
      templates: const [],
    );
    await service.restoreBackupData(
      db: db,
      data: incBackup,
      prefs: prefs,
      overrideAll: false,
    );
    final afterInc = await db.select(db.poopRecords).get();
    expect(
      afterInc.singleWhere((r) => r.id == 'rec_inc_b2').bristolType,
      2,
    );
  });
}
