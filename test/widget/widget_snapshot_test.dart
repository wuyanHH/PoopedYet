import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/data/database.dart';
import 'package:pooped_yet/src/data/pooper_actions.dart';
import 'package:pooped_yet/src/data/record_actions.dart';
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
}
