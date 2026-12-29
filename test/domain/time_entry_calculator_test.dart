import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/calendar/lunar_calendar.dart';
import 'package:pooped_yet/src/data/database.dart';
import 'package:pooped_yet/src/domain/time_entry_calculator.dart';

TimeEntry _entry({
  String id = 't1',
  String title = '测试',
  String kind = 'event',
  String calendarType = 'solar',
  String anchorDate = '2025-07-26',
  String? anchorTime,
  int? lunarYear,
  int? lunarMonth,
  int? lunarDay,
  bool lunarIsLeap = false,
  bool includeStartDay = true,
  int? targetDays,
  String? lastMetDate,
  String? nextMeetDate,
  String repeatRule = 'none',
  String? widgetStyleJson,
}) {
  return TimeEntry(
    id: id,
    title: title,
    kind: kind,
    calendarType: calendarType,
    anchorDate: anchorDate,
    anchorTime: anchorTime,
    lunarYear: lunarYear,
    lunarMonth: lunarMonth,
    lunarDay: lunarDay,
    lunarIsLeap: lunarIsLeap,
    repeatRule: repeatRule,
    includeStartDay: includeStartDay,
    targetDays: targetDays,
    lastMetDate: lastMetDate,
    nextMeetDate: nextMeetDate,
    displayFormat: 'days',
    isPinned: false,
    widgetStyleJson: widgetStyleJson,
    sortOrder: 0,
    createdAt: DateTime(2025, 7, 26),
    updatedAtMs: 1000,
  );
}

void main() {
  group('时光手帐纯函数计算引擎', () {
    test('含起始日 vs 纯差值口径差 1 天', () {
      final now = DateTime(2026, 12, 28, 12, 0);
      final inclusive = computeTimeEntry(
        _entry(anchorDate: '2025-07-26', includeStartDay: true),
        now: now,
      );
      final exclusive = computeTimeEntry(
        _entry(anchorDate: '2025-07-26', includeStartDay: false),
        now: now,
      );
      expect(inclusive.direction, TimeDirection.past);
      expect(inclusive.primaryDays - exclusive.primaryDays, 1);
      expect(inclusive.nextMilestoneLabel, isNotNull);
    });

    test('第 N 天里程碑：出生满 10,000 天进度与达成日推算', () {
      final entry = _entry(
        kind: 'milestone',
        anchorDate: '2001-03-14',
        targetDays: 10000,
        includeStartDay: true,
      );
      final comp = computeTimeEntry(entry, now: DateTime(2026, 12, 28));
      expect(comp.direction, TimeDirection.future);
      expect(comp.progressRatio, isNotNull);
      expect(comp.progressRatio! > 0.9 && comp.progressRatio! < 1.0, isTrue);
      expect(comp.targetDate, isNotNull);
      expect(comp.upcomingTargetIsoDates, isNotEmpty);
    });

    test('见面记录双态：有未来约定倒数，无约定回退上次见面距今', () {
      final upcoming = computeTimeEntry(
        _entry(
          kind: 'meeting',
          lastMetDate: '2026-12-14',
          nextMeetDate: '2027-01-03',
        ),
        now: DateTime(2026, 12, 28),
      );
      expect(upcoming.direction, TimeDirection.future);
      expect(upcoming.primaryDays, 6);
      expect(upcoming.lastMetDaysAgo, 14);

      final pastOnly = computeTimeEntry(
        _entry(
          kind: 'meeting',
          lastMetDate: '2026-12-14',
        ),
        now: DateTime(2026, 12, 28),
      );
      expect(pastOnly.direction, TimeDirection.past);
      expect(pastOnly.primaryDays, 14);

      final futureLastMet = computeTimeEntry(
        _entry(
          kind: 'meeting',
          lastMetDate: '2026-12-30',
          nextMeetDate: '2026-12-31',
        ),
        now: DateTime(2026, 12, 28),
      );
      expect(futureLastMet.lastMetDaysAgo, isNull);
    });

    test('日历格关键标记 matchCalendarDayMarkers 精准命中周年与约定见面', () {
      final entries = [
        _entry(id: 'love', title: '在一起', anchorDate: '2025-07-26', repeatRule: 'yearly'),
        _entry(id: 'meet', title: '西湖见面', kind: 'meeting', nextMeetDate: '2027-01-03'),
      ];
      final hitLove = matchCalendarDayMarkers(entries, DateTime(2026, 7, 26));
      expect(hitLove.length, 1);
      expect(hitLove.first.entry.id, 'love');

      final hitMeet = matchCalendarDayMarkers(entries, DateTime(2027, 1, 3));
      expect(hitMeet.length, 1);
      expect(hitMeet.first.entry.id, 'meet');

      final miss = matchCalendarDayMarkers(entries, DateTime(2026, 8, 1));
      expect(miss, isEmpty);
    });

    test('dh（天+小时）格式严格按真实时刻跨日借位，循环事件同样产出 dhDays/hours', () {
      // 昨天 20:00 到今天 10:00：真实经过 14 小时（0 天 14 小时）
      final pastEntry = _entry(
        anchorDate: '2026-12-27',
        anchorTime: '20:00',
        includeStartDay: true,
      );
      final pastComp = computeTimeEntry(pastEntry, now: DateTime(2026, 12, 28, 10, 0));
      expect(pastComp.dhDays, 0);
      expect(pastComp.hours, 14);
      expect(formatDhText(pastComp), '0天 14小时');

      // 明天 08:00 到今天 12:00：真实剩余 20 小时（0 天 20 小时）
      final futureEntry = _entry(
        anchorDate: '2026-12-29',
        anchorTime: '08:00',
      );
      final futureComp = computeTimeEntry(futureEntry, now: DateTime(2026, 12, 28, 12, 0));
      expect(futureComp.dhDays, 0);
      expect(futureComp.hours, 20);
      expect(formatDhText(futureComp), '0天 20小时');

      // 循环事件设置 anchorTime 同样产出精确倒数小时
      final yearlyEntry = _entry(
        anchorDate: '2025-12-29',
        anchorTime: '08:00',
        repeatRule: 'yearly',
      );
      final yearlyComp = computeTimeEntry(yearlyEntry, now: DateTime(2026, 12, 28, 12, 0));
      expect(yearlyComp.dhDays, 0);
      expect(yearlyComp.hours, 20);
    });

    test('农历闰月年 matchCalendarDayMarkers 严格区分平月与闰月', () {
      // 2025 年为乙巳蛇年，含闰六月
      final plainSixth = lunarToSolar(2025, 6, lunarDay: 15, isLeap: false)!;
      final leapSixth = lunarToSolar(2025, 6, lunarDay: 15, isLeap: true)!;

      final plainEntry = _entry(
        id: 'plain',
        title: '平六月十五',
        calendarType: 'lunar',
        anchorDate: formatIsoDate(plainSixth),
        lunarYear: 2025,
        lunarMonth: 6,
        lunarDay: 15,
        lunarIsLeap: false,
        repeatRule: 'yearly',
      );
      final leapEntry = _entry(
        id: 'leap',
        title: '闰六月十五',
        calendarType: 'lunar',
        anchorDate: formatIsoDate(leapSixth),
        lunarYear: 2025,
        lunarMonth: 6,
        lunarDay: 15,
        lunarIsLeap: true,
        repeatRule: 'yearly',
      );

      expect(matchCalendarDayMarkers([plainEntry], plainSixth).length, 1);
      expect(matchCalendarDayMarkers([plainEntry], leapSixth), isEmpty);
      expect(matchCalendarDayMarkers([leapEntry], plainSixth), isEmpty);
      expect(matchCalendarDayMarkers([leapEntry], leapSixth).length, 1);
    });

    test('春节前 buildUpcomingTimeReminders 对农历腊月单次纪念日不漏发当年腊月周年提醒', () {
      // 2026-01-15（公历新年后、春节前）仍处于农历 2025 年腊月
      final now = DateTime(2026, 1, 15, 10, 0);
      final expectedSolar = lunarToSolar(2025, 12, lunarDay: 20)!;
      final styleJson = const TimeWidgetStyle(
        template: 'journal',
        skinId: 'paper',
        extras: TimeEntryExtras(
          reminderEnabled: true,
          reminderDays: [0],
          reminderTime: '09:00',
        ),
      ).toJsonString();

      final entry = _entry(
        id: 'lunar_anniv',
        title: '农历腊月二十纪念',
        calendarType: 'lunar',
        anchorDate: formatIsoDate(lunarToSolar(2024, 12, lunarDay: 20)!),
        lunarYear: 2024,
        lunarMonth: 12,
        lunarDay: 20,
        repeatRule: 'none',
        widgetStyleJson: styleJson,
      );

      final reminders = buildUpcomingTimeReminders([entry], now: now);
      expect(reminders, isNotEmpty);
      expect(
        reminders.any((r) => r.fireDateIso == formatIsoDate(expectedSolar)),
        isTrue,
      );
    });
  });
}
