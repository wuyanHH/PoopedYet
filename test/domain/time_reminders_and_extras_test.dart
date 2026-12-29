import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/data/database.dart';
import 'package:pooped_yet/src/domain/time_entry_calculator.dart';

void main() {
  group('TimeEntryExtras 与本地提醒推算', () {
    test('TimeWidgetStyle 编解码完整保留 extras 与见面票根历史并兼容旧 JSON', () {
      // 旧数据不含 extras 时平滑兜底
      final legacy = TimeWidgetStyle.parse('{"template":"love","skinId":"rose"}');
      expect(legacy.extras.note, isEmpty);
      expect(legacy.extras.reminderEnabled, isFalse);
      expect(legacy.extras.totalMeetingCount, 0);

      final rich = TimeWidgetStyle(
        template: 'ticket',
        skinId: 'ticket_modern',
        extras: TimeEntryExtras(
          note: '跨年一定要一起看烟花',
          trainNo: 'G1314',
          seatNote: '二等座 · 靠窗',
          reminderEnabled: true,
          reminderDays: const [0, 1, 7],
          reminderTime: '08:30',
          reminderMessage: '记得提前买零食！',
          meetingBaseCount: 12,
          meetingHistory: const [
            MeetingTicketRecord(
              id: 'tk_1',
              dateIso: '2026-12-28',
              fromCity: '北京',
              toCity: '曲靖',
              trainNo: 'G1314',
              memo: '重逢拥抱',
            ),
          ],
        ),
      );

      final decoded = TimeWidgetStyle.parse(rich.toJsonString());
      expect(decoded.template, 'ticket');
      expect(decoded.skinId, 'ticket_modern');
      expect(decoded.extras.note, '跨年一定要一起看烟花');
      expect(decoded.extras.trainNo, 'G1314');
      expect(decoded.extras.seatNote, '二等座 · 靠窗');
      expect(decoded.extras.reminderEnabled, isTrue);
      expect(decoded.extras.reminderDays, [0, 1, 7]);
      expect(decoded.extras.reminderTime, '08:30');
      expect(decoded.extras.reminderMessage, '记得提前买零食！');
      expect(decoded.extras.totalMeetingCount, 13);
      expect(decoded.extras.meetingHistory.single.toCity, '曲靖');
    });

    test('splitRouteCities 按 ⇄ 准确拆分双城', () {
      expect(splitRouteCities('北京 ⇄ 曲靖'), ('北京', '曲靖'));
      expect(splitRouteCities('杭州西湖'), ('杭州西湖', ''));
      expect(splitRouteCities(null), ('', ''));
    });

    test('buildUpcomingTimeReminders 精准产出未来 30 天内的提醒时间点', () {
      final now = DateTime(2026, 12, 28, 10, 0);
      final styleJson = const TimeWidgetStyle(
        template: 'ticket',
        skinId: 'ticket_vintage',
        extras: TimeEntryExtras(
          reminderEnabled: true,
          reminderDays: [0, 1, 3],
          reminderTime: '09:00',
          reminderMessage: '出发见面啦',
        ),
      ).toJsonString();

      final entry = TimeEntry(
        id: 'meet_1',
        title: '跨年见面',
        kind: 'meeting',
        calendarType: 'solar',
        anchorDate: '2026-12-28',
        lunarIsLeap: false,
        repeatRule: 'none',
        includeStartDay: false,
        nextMeetDate: '2026-12-31',
        displayFormat: 'days',
        isPinned: false,
        widgetStyleJson: styleJson,
        sortOrder: 0,
        createdAt: now,
        updatedAtMs: now.millisecondsSinceEpoch,
      );

      final reminders = buildUpcomingTimeReminders([entry], now: now);
      // 提前 3 天是 2026-12-28 09:00（已过 10:00，应自动跳过）
      // 保留提前 1 天（12-30 09:00）和当天（12-31 09:00）
      expect(reminders.length, 2);
      expect(reminders.first.body, '出发见面啦');
      expect(DateTime.fromMillisecondsSinceEpoch(reminders[0].triggerAtMs), DateTime(2026, 12, 30, 9, 0));
      expect(DateTime.fromMillisecondsSinceEpoch(reminders[1].triggerAtMs), DateTime(2026, 12, 31, 9, 0));
    });

    test('过去正数单次纪念日（如恋爱起始日）开启提醒能自动产出下个里程碑与周年提醒且 ID 确定性', () {
      final now = DateTime(2026, 12, 28, 10, 0);
      final styleJson = const TimeWidgetStyle(
        template: 'love',
        skinId: 'rose',
        extras: TimeEntryExtras(
          reminderEnabled: true,
          reminderDays: [0, 1],
          reminderTime: '09:00',
        ),
      ).toJsonString();

      final entry = TimeEntry(
        id: 'love_1',
        title: '我们在一起',
        kind: 'event',
        calendarType: 'solar',
        anchorDate: '2025-05-20',
        lunarIsLeap: false,
        repeatRule: 'none',
        includeStartDay: true,
        displayFormat: 'days',
        isPinned: true,
        widgetStyleJson: styleJson,
        sortOrder: 0,
        createdAt: now,
        updatedAtMs: now.millisecondsSinceEpoch,
      );

      final r1 = buildUpcomingTimeReminders([entry], now: now);
      final r2 = buildUpcomingTimeReminders([entry], now: now);
      expect(r1, isNotEmpty);
      // 距离 600 天在 180 天视野内（2027-01-09）
      expect(r1.any((r) => r.body.contains('600')), isTrue);
      // 同一输入两次调用产出的通知 ID 100% 稳定一致（FNV-1a）
      expect(r1.map((e) => e.id).toList(), r2.map((e) => e.id).toList());
    });

    test('recordTimeMeeting 打卡时自动清空已履约的旧 nextMeetDate 并归档历史票根', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      await db.upsertTimeEntry(
        TimeEntriesCompanion(
          id: const Value('m_1'),
          title: const Value('跨年重逢'),
          kind: const Value('meeting'),
          anchorDate: const Value('2026-12-01'),
          nextMeetDate: const Value('2026-12-28'),
          locationNote: const Value('北京 ⇄ 曲靖'),
        ),
      );

      await db.recordTimeMeeting(
        id: 'm_1',
        metDateIso: '2026-12-28',
        memo: '平安见面啦',
      );

      final after = await db.getTimeEntryById('m_1');
      expect(after, isNotNull);
      expect(after!.lastMetDate, '2026-12-28');
      expect(after.nextMeetDate, isNull);
      final parsed = TimeWidgetStyle.parse(after.widgetStyleJson);
      expect(parsed.extras.totalMeetingCount, 1);
      expect(parsed.extras.meetingHistory.single.memo, '平安见面啦');
    });
  });
}
