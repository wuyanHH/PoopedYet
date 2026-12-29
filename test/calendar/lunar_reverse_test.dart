import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/calendar/lunar_calendar.dart';

void main() {
  group('农历反算公历 (lunarToSolar)', () {
    test('正逆转换闭环：春节与中秋节精准往返', () {
      // 2026 年春节
      final cny = lunarToSolar(2026, 1, lunarDay: 1);
      expect(cny, isNotNull);
      final back = solarToLunar(cny!);
      expect(back.year, 2026);
      expect(back.month, 1);
      expect(back.day, 1);
      expect(back.isLeap, isFalse);

      // 2026 年中秋节
      final mid = lunarToSolar(2026, 8, lunarDay: 15);
      expect(mid, isNotNull);
      final midBack = solarToLunar(mid!);
      expect(midBack.year, 2026);
      expect(midBack.month, 8);
      expect(midBack.day, 15);
    });

    test('无闰月年份请求闰月时自动回落至平月', () {
      final d = lunarToSolar(2026, 5, lunarDay: 5, isLeap: true);
      expect(d, isNotNull);
      final back = solarToLunar(d!);
      expect(back.month, 5);
      expect(back.day, 5);
    });

    test('小月请求 30 日时自动回落至 29 日', () {
      for (var y = 2020; y <= 2030; y++) {
        final daysInDec = lunarMonthDays(y, 12);
        if (daysInDec == 29) {
          final d = lunarToSolar(y, 12, lunarDay: 30);
          expect(d, isNotNull);
          expect(solarToLunar(d!).day, 29);
          return;
        }
      }
      fail('2020-2030 年间至少应存在一个腊月为 29 天的年份');
    });

    test('nextLunarOccurrence 总返回不早于 fromDate 的公历日期', () {
      final from = DateTime(2026, 12, 28);
      final next = nextLunarOccurrence(
        lunarMonth: 12,
        lunarDay: 8,
        fromDate: from,
      );
      expect(next, isNotNull);
      expect(next!.isBefore(from), isFalse);
      final lunar = solarToLunar(next);
      expect(lunar.month, 12);
      expect(lunar.day, 8);
    });
  });
}
