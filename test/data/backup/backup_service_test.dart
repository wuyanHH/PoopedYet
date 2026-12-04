import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/calendar/calendar_math.dart';
import 'package:pooped_yet/src/data/backup/backup_model.dart';
import 'package:pooped_yet/src/data/backup/backup_service.dart';
import 'package:pooped_yet/src/data/backup/webdav_config.dart';
import 'package:pooped_yet/src/data/database.dart';
import 'package:pooped_yet/src/data/pooper_actions.dart';
import 'package:pooped_yet/src/data/record_actions.dart';
import 'package:pooped_yet/src/state/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late AppDatabase db;
  const service = BackupService();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.customSelect('SELECT 1').get();
  });

  tearDown(() async {
    await db.close();
  });

  group('BackupService 安全脱敏与恢复边界', () {
    test('createBackupData 导出设置时默认剔除明文 WebDAV 密码', () async {
      await db.ensureDefaultPooper();
      const webDavConfig = WebDavConfig(
        serverUrl: 'https://dav.example.com/dav/',
        username: 'user@example.com',
        password: 'super-secret-password',
        remotePath: 'pooped_yet',
      );

      final backup = await service.createBackupData(
        db: db,
        settings: const Settings(),
        webDavConfig: webDavConfig,
      );
      final jsonMap = backup.toJson();
      final jsonStr = backup.toPrettyJson();

      expect(jsonStr.contains('super-secret-password'), isFalse);
      final webDavJson =
          (jsonMap['settings'] as Map<String, dynamic>)['webDav'] as Map<String, dynamic>;
      expect(webDavJson['serverUrl'], 'https://dav.example.com/dav/');
      expect(webDavJson['username'], 'user@example.com');
      expect(webDavJson.containsKey('password'), isFalse);
    });

    test('覆盖还原仅勾选成员而不清空记录时，保留有外键引用的成员不触发 restrict 崩溃', () async {
      final pUsed = await db.createPooper(name: '有记录成员', makeDefault: true);
      final pUnused = await db.createPooper(name: '无记录成员');
      await db.addHistoricalRecord(
        pooperId: pUsed.id,
        startedAt: DateTime(2026, 4, 1, 9, 0),
        endedAt: DateTime(2026, 4, 1, 9, 10),
      );

      final incoming = BackupData(
        metadata: BackupMetadata(
          version: kBackupFormatVersion,
          app: kBackupAppId,
          createdAt: DateTime(2026, 4, 2),
          pooperCount: 1,
          recordCount: 0,
          noteCount: 0,
          templateCount: 0,
        ),
        poopers: [
          BackupPooper(
            id: 'p_new',
            name: '新成员',
            isDefault: true,
            sortOrder: 0,
            createdAt: DateTime(2026, 4, 2),
            updatedAtMs: 1000,
          ),
        ],
        records: const [],
        notes: const [],
        templates: const [],
      );

      final prefs = await SharedPreferences.getInstance();
      await service.restoreBackupData(
        db: db,
        data: incoming,
        prefs: prefs,
        overrideAll: true,
        restorePoopers: true,
        restoreRecords: false,
        restoreTemplates: false,
        restoreSettings: false,
      );

      final poopers = await db.select(db.poopers).get();
      final ids = poopers.map((e) => e.id).toSet();
      expect(ids.contains(pUsed.id), isTrue);
      expect(ids.contains('p_new'), isTrue);
      expect(ids.contains(pUnused.id), isFalse);
      // 验证默认人严格唯一
      expect(poopers.where((p) => p.isDefault).length, 1);
    });

    test('增量恢复遇到双方各带默认标记的成员时不违反唯一索引，并写回设置偏好', () async {
      await db.createPooper(name: '本地默认人', makeDefault: true);
      final incoming = BackupData(
        metadata: BackupMetadata(
          version: kBackupFormatVersion,
          app: kBackupAppId,
          createdAt: DateTime(2026, 4, 2),
          pooperCount: 1,
          recordCount: 0,
          noteCount: 0,
          templateCount: 0,
        ),
        settings: const {
          'weekStart': 'sunday',
          'showBadges': false,
        },
        poopers: [
          BackupPooper(
            id: 'p_incoming',
            name: '备份默认人',
            isDefault: true,
            sortOrder: 0,
            createdAt: DateTime(2026, 4, 2),
            updatedAtMs: 2000,
          ),
        ],
        records: const [],
        notes: const [],
        templates: const [],
      );

      final prefs = await SharedPreferences.getInstance();
      await service.restoreBackupData(
        db: db,
        data: incoming,
        prefs: prefs,
        overrideAll: false,
      );

      final poopers = await db.select(db.poopers).get();
      expect(poopers.length, 2);
      expect(poopers.where((p) => p.isDefault).length, 1);
      final container = ProviderContainer(
        overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);
      final restoredSettings = container.read(settingsProvider);
      expect(restoredSettings.weekStart, WeekStart.sunday);
      expect(restoredSettings.showBadges, isFalse);
    });
  });
}
