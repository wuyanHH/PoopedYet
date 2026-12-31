import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/data/database.dart';
import 'package:pooped_yet/src/data/pooper_actions.dart';
import 'package:pooped_yet/src/data/record_actions.dart';
import 'package:pooped_yet/src/domain/time_entry_calculator.dart';
import 'package:pooped_yet/src/theme/tokens.dart';
import 'package:pooped_yet/src/widget/widget_binding.dart';
import 'package:pooped_yet/src/widget/widget_snapshot_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  test('WidgetSnapshot 隔离各成员进行中状态，并保留已归档成员供绑定回显', () async {
    final p1 = await db.createPooper(name: '成员甲');
    final p2 = await db.createPooper(name: '成员乙');
    final p3 = await db.createPooper(name: '归档成员');

    final now = DateTime(2026, 6, 15, 10, 30);
    final p1Start = now.subtract(const Duration(minutes: 5));
    final p2Start = now.subtract(const Duration(minutes: 2));
    // 成员甲与成员乙同时进行中；成员乙今日另有 2 次已结束打卡
    final startRes1 = await db.startPoop(pooperId: p1.id, at: p1Start);
    expect(startRes1, isA<StartPoopOk>());

    await db.addHistoricalRecord(
      pooperId: p2.id,
      startedAt: DateTime(2026, 6, 15, 7, 0),
      endedAt: DateTime(2026, 6, 15, 7, 8),
    );
    await db.addHistoricalRecord(
      pooperId: p2.id,
      startedAt: DateTime(2026, 6, 15, 9, 0),
      endedAt: DateTime(2026, 6, 15, 9, 6),
    );
    final startRes2 = await db.startPoop(pooperId: p2.id, at: p2Start);
    expect(startRes2, isA<StartPoopOk>());
    await db.archivePooper(p3.id);

    final snap = await WidgetSnapshotService(db).buildSnapshot(nowOverride: now);
    final byId = {for (final m in snap.familyMembers) m.id: m};

    expect(byId[p1.id]?.isLive, isTrue);
    expect(byId[p1.id]?.todayCount, 1);
    expect(byId[p1.id]?.liveStartedAtMillis, p1Start.millisecondsSinceEpoch);

    expect(byId[p2.id]?.isLive, isTrue);
    expect(byId[p2.id]?.todayCount, 3);
    expect(byId[p2.id]?.liveStartedAtMillis, p2Start.millisecondsSinceEpoch);

    // 多人同时进行中时，各自的 liveRecordId 与开始时间必须严格隔离不串号
    expect(byId[p1.id]?.liveRecordId, isNotNull);
    expect(byId[p2.id]?.liveRecordId, isNotNull);
    expect(byId[p1.id]?.liveRecordId, isNot(byId[p2.id]?.liveRecordId));

    // 断言本周汇总与当日按成员计数（pooperCounts）
    expect(snap.weeklySummary.totalCount, 4);
    expect(snap.weeklySummary.activeDays, 1);
    final todayDay = snap.weekDays.singleWhere((d) => d.isToday);
    expect(todayDay.pooperCounts[p1.id], 1);
    expect(todayDay.pooperCounts[p2.id], 3);

    // 已归档成员仍保留在快照数组中并正确标记 isArchived
    expect(byId[p3.id], isNotNull);
    expect(byId[p3.id]?.isArchived, isTrue);

    // 跨日后今日次数必须清零
    final nextDaySnap = await WidgetSnapshotService(db).buildSnapshot(
      nowOverride: DateTime(2026, 6, 16, 8, 0),
    );
    final nextById = {for (final m in nextDaySnap.familyMembers) m.id: m};
    expect(nextById[p2.id]?.todayCount, 0);
  });

  test('TimeEntryExtras 新字段序列化与旧数据向后兼容', () {
    const oldJson = '{"note":"旧数据","trainNo":"G520"}';
    // 真正通过 jsonDecode 反序列化旧数据 JSON，避免死变量自证断言
    final fromOld = TimeEntryExtras.fromJson(
      jsonDecode(oldJson) as Map<String, dynamic>,
    );
    expect(fromOld.note, '旧数据');
    expect(fromOld.trainNo, 'G520');
    expect(fromOld.skinAutoDark, isFalse);
    expect(fromOld.scrimAuto, isFalse);
    expect(fromOld.seasonalAuto, isFalse);
    expect(fromOld.density, 'standard');

    const modern = TimeEntryExtras(
      note: '新数据',
      skinAutoDark: true,
      scrimAuto: true,
      seasonalAuto: true,
      density: 'compact',
    );
    final roundTrip = TimeEntryExtras.fromJson(modern.toJson());
    expect(roundTrip.skinAutoDark, isTrue);
    expect(roundTrip.scrimAuto, isTrue);
    expect(roundTrip.seasonalAuto, isTrue);
    expect(roundTrip.density, 'compact');
  });

  test('WidgetBinding 缺省 skinId 时回落 classic，并支持 8 色×4 材质令牌生成', () {
    final legacy = WidgetBinding.fromJson(const {
      'widgetId': 10,
      'type': 'small',
      'typeLabel': '撕历打卡 (2×2)',
      'pooperName': '我',
      'isFollowingDefault': true,
    });
    expect(legacy.skinId, 'classic');

    final custom = WidgetBinding.fromJson(const {
      'widgetId': 11,
      'type': 'medium',
      'typeLabel': '手帐周历 (4×2)',
      'pooperName': '我',
      'isFollowingDefault': false,
      'pooperId': 'p1',
      'skinId': 'follow_app',
    });
    expect(custom.skinId, 'follow_app');

    // 验证新材质组合（OLED 浅色回落暖米，深色纯黑）
    final oledLight = PoopTokens.create(
      color: AppThemeColor.sakura,
      isDark: false,
      material: AppPaperMaterial.oled,
    );
    final warmLight = PoopTokens.create(
      color: AppThemeColor.sakura,
      isDark: false,
      material: AppPaperMaterial.warm,
    );
    final oledDark = PoopTokens.create(
      color: AppThemeColor.indigo,
      isDark: true,
      material: AppPaperMaterial.oled,
    );
    expect(oledLight.paper, warmLight.paper);
    expect(oledDark.paper.toARGB32(), 0xFF000000);
  });

  test('WidgetFamilyMember 透传 lastBristolType 与 weekCounts，并生成节日窗口', () async {
    final p = await db.createPooper(name: '测试成员');
    final now = DateTime(2026, 12, 24, 9, 0);
    await db.addHistoricalRecord(
      pooperId: p.id,
      startedAt: DateTime(2026, 12, 24, 8, 10),
      endedAt: DateTime(2026, 12, 24, 8, 16),
      bristolType: 4,
    );
    final snap = await WidgetSnapshotService(db).buildSnapshot(nowOverride: now);
    final member = snap.familyMembers.singleWhere((m) => m.id == p.id);
    expect(member.lastBristolType, 4);
    expect(member.weekCounts.length, 7);
    expect(member.weekCounts.fold<int>(0, (a, b) => a + b), 1);

    final windows = buildSeasonCalendar(now: now);
    final ids = windows.map((w) => w['skinId']).toSet();
    expect(
      ids,
      containsAll([
        'season_christmas',
        'season_spring_festival',
        'season_sakura',
        'season_mid_autumn',
      ]),
    );
  });

  test('A8：400 天窗口跨两个农历年时，春节与中秋必须各自覆盖全部出现', () {
    // 2026-09-01 起算，horizon=2027-10-06：应同时含 2026 中秋与 2027 中秋
    final autumn = buildSeasonCalendar(now: DateTime(2026, 9, 1))
        .where((w) => w['skinId'] == 'season_mid_autumn')
        .toList();
    expect(autumn.length, 2, reason: '2026 与 2027 两次中秋都应进入预计算窗口');
    expect(autumn[0]['start']!.compareTo(autumn[1]['start']!) < 0, isTrue);

    // 2026-01-10 起算，horizon=2027-02-14：应含 2026 春节与 2027 春节(2027-02-06 前后)
    final spring = buildSeasonCalendar(now: DateTime(2026, 1, 10))
        .where((w) => w['skinId'] == 'season_spring_festival')
        .toList();
    expect(spring.length, 2, reason: '2026 与 2027 两次春节都应进入预计算窗口');
  });
}
