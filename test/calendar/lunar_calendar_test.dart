import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/calendar/lunar_calendar.dart';

void main() {
  group('LunarCalendar 公历转农历与越界保护', () {
    test('常见传统大节准确识别', () {
      // 2026-02-17：丙午马年春节正月初一
      final spring2026 = solarToLunar(DateTime(2026, 2, 17));
      expect(spring2026.year, 2026);
      expect(spring2026.month, 1);
      expect(spring2026.day, 1);
      expect(spring2026.isLeap, isFalse);
      expect(spring2026.lunarFestival, '春节');

      // 2025-07-25：乙巳蛇年闰六月初一，2025-08-23：七月初一（回归验证闰月之后月份不锁死）
      final leapSix = solarToLunar(DateTime(2025, 7, 25));
      expect(leapSix.year, 2025);
      expect(leapSix.month, 6);
      expect(leapSix.day, 1);
      expect(leapSix.isLeap, isTrue);

      final sevenOne = solarToLunar(DateTime(2025, 8, 23));
      expect(sevenOne.year, 2025);
      expect(sevenOne.month, 7);
      expect(sevenOne.day, 1);
      expect(sevenOne.isLeap, isFalse);

      // 2026-02-16：除夕（腊月廿九）
      final eve2026 = solarToLunar(DateTime(2026, 2, 16));
      expect(eve2026.month, 12);
      expect(eve2026.lunarFestival, '除夕');

      // 2026-06-19：端午节（五月初五）
      final dragonBoat2026 = solarToLunar(DateTime(2026, 6, 19));
      expect(dragonBoat2026.month, 5);
      expect(dragonBoat2026.day, 5);
      expect(dragonBoat2026.lunarFestival, '端午节');

      // 2025-10-06：中秋节（八月十五）
      final midAutumn2025 = solarToLunar(DateTime(2025, 10, 6));
      expect(midAutumn2025.month, 8);
      expect(midAutumn2025.day, 15);
      expect(midAutumn2025.lunarFestival, '中秋节');
    });

    test('本地任意时分秒（含 DST 敏感时段）均与零点对齐一致', () {
      final morning = solarToLunar(DateTime(2026, 3, 29, 0, 1));
      final lateNight = solarToLunar(DateTime(2026, 3, 29, 23, 59));
      expect(morning.year, lateNight.year);
      expect(morning.month, lateNight.month);
      expect(morning.day, lateNight.day);
      expect(morning.isLeap, lateNight.isLeap);
    });

    test('早于 1900-01-31 与晚于 2100-12-31 越界日期自动钳位不崩溃', () {
      final tooEarly = solarToLunar(DateTime(1850, 5, 20));
      final minSupported = solarToLunar(DateTime(1900, 1, 31));
      expect(tooEarly.year, minSupported.year);
      expect(tooEarly.month, minSupported.month);
      expect(tooEarly.day, minSupported.day);

      final tooLate = solarToLunar(DateTime(2150, 8, 8));
      final maxSupported = solarToLunar(DateTime(2100, 12, 31));
      expect(tooLate.year, maxSupported.year);
      expect(tooLate.month, maxSupported.month);
      expect(tooLate.day, maxSupported.day);
    });
  });
}
