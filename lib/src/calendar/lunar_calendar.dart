/// 轻量高效的纯 Dart 农历（阴历）换算工具。
///
/// 覆盖 1900 ~ 2100 年，采用经典农历天文编码表 + 预计算紧凑编码索引表，
/// 零外部第三方依赖、单次查询 O(1) 无循环，支持农历月日显示与传统大节。
library;

import 'dart:typed_data';

/// 农历日期表达
class LunarDate {
  const LunarDate({
    required this.year,
    required this.month,
    required this.day,
    required this.isLeap,
    this.lunarFestival,
  });

  final int year;
  final int month;
  final int day;
  final bool isLeap;

  /// 农历传统大节（如「春节」「中秋节」），无则为 null
  final String? lunarFestival;

  static const _monthNames = [
    '正', '二', '三', '四', '五', '六', '七', '八', '九', '十', '冬', '腊'
  ];

  static const _dayNames = [
    '初一', '初二', '初三', '初四', '初五', '初六', '初七', '初八', '初九', '初十',
    '十一', '十二', '十三', '十四', '十五', '十六', '十七', '十八', '十九', '二十',
    '廿一', '廿二', '廿三', '廿四', '廿五', '廿六', '廿七', '廿八', '廿九', '三十'
  ];

  /// 农历月中文名静态格式化方法（带下标安全保护，如「八月」或「闰八月」）。
  static String monthLabel(int month, {bool isLeap = false}) {
    final m = month.clamp(1, 12);
    return '${isLeap ? "闰" : ""}${_monthNames[m - 1]}月';
  }

  /// 农历日中文名静态格式化方法（带下标安全保护，如「廿七」）。
  static String dayLabel(int day) {
    final d = day.clamp(1, 30);
    return _dayNames[d - 1];
  }

  /// 农历月中文名（如「八月」或「闰八月」）
  String get monthName => monthLabel(month, isLeap: isLeap);

  /// 农历日中文名（如「廿七」）
  String get dayName => dayLabel(day);

  /// 农历完整显示（优先显示传统大节日，其次「八月廿七」）
  String get displayName => lunarFestival ?? '$monthName$dayName';
}

/// 农历历法编码数据 (1900 - 2100)
const List<int> _lunarInfo = [
  0x04bd8, 0x04ae0, 0x0a570, 0x054d5, 0x0d260, 0x0d950, 0x16554, 0x056a0, 0x09ad0, 0x055d2,
  0x04ae0, 0x0a5b6, 0x0a4d0, 0x0d250, 0x1d255, 0x0b540, 0x0d6a0, 0x0ada2, 0x095b0, 0x14977,
  0x04970, 0x0a4b0, 0x0b4b5, 0x06a50, 0x06d40, 0x1ab54, 0x02b60, 0x09570, 0x052f2, 0x04970,
  0x06566, 0x0d4a0, 0x0ea50, 0x06e95, 0x05ad0, 0x02b60, 0x186e3, 0x092e0, 0x1c8d7, 0x0c950,
  0x0d4a0, 0x1d8a6, 0x0b550, 0x056a0, 0x1a5b4, 0x025d0, 0x092d0, 0x0d2b2, 0x0a950, 0x0b557,
  0x06ca0, 0x0b550, 0x15355, 0x04da0, 0x0a5b0, 0x14573, 0x052b0, 0x0a9a8, 0x0e950, 0x06aa0,
  0x0aea6, 0x0ab50, 0x04b60, 0x0aae4, 0x0a570, 0x05260, 0x0f263, 0x0d950, 0x05b57, 0x056a0,
  0x096d0, 0x04dd5, 0x04ad0, 0x0a4d0, 0x0d4d4, 0x0d250, 0x0d558, 0x0b540, 0x0b6a0, 0x195a6,
  0x095b0, 0x049b0, 0x0a974, 0x0a4b0, 0x0b27a, 0x06a50, 0x06d40, 0x0af46, 0x0ab60, 0x09570,
  0x04af5, 0x04970, 0x064b0, 0x074a3, 0x0ea50, 0x06b58, 0x05ac0, 0x0ab60, 0x096e5, 0x092e0,
  0x0c960, 0x0d954, 0x0d4a0, 0x0da50, 0x07552, 0x056a0, 0x0abb7, 0x025d0, 0x092d0, 0x0cab5,
  0x0a950, 0x0b4a0, 0x0baa4, 0x0ad50, 0x055d9, 0x04ba0, 0x0a5b0, 0x15176, 0x052b0, 0x0a930,
  0x07954, 0x06aa0, 0x0ad50, 0x05b52, 0x04b60, 0x0a6e6, 0x0a4e0, 0x0d260, 0x0ea65, 0x0d530,
  0x05aa0, 0x076a3, 0x096d0, 0x04bd7, 0x04ad0, 0x0a4d0, 0x1d0b6, 0x0d250, 0x0d520, 0x0dd45,
  0x0b5a0, 0x056d0, 0x055b2, 0x049b0, 0x0a577, 0x0a4b0, 0x0aa50, 0x1b255, 0x06d20, 0x0ada0,
  0x14b63, 0x09370, 0x049f8, 0x04970, 0x064b0, 0x168a6, 0x0ea50, 0x06aa0, 0x1a6c4, 0x0aae0,
  0x092e0, 0x0d2e3, 0x0c960, 0x0d557, 0x0d4a0, 0x0da50, 0x05d55, 0x056a0, 0x0a6d0, 0x055d4,
  0x052d0, 0x0a9b8, 0x0a950, 0x0b4a0, 0x0b6a6, 0x0ad50, 0x055a0, 0x0aba4, 0x0a5b0, 0x052b0,
  0x0b273, 0x06930, 0x07337, 0x06aa0, 0x0ad50, 0x14b55, 0x04b60, 0x0a570, 0x054e4, 0x0d260,
  0x0e968, 0x0d520, 0x0daa0, 0x16aa6, 0x056d0, 0x04ae0, 0x0a9d4, 0x0a4d0, 0x0d150, 0x0f252,
  0x0d520
];

const List<String?> _festivals = [
  null,
  '春节',
  '元宵节',
  '端午节',
  '七夕节',
  '中秋节',
  '重阳节',
  '除夕',
];

/// Howard Hinnant 纯整数公历日序号（以 1970-01-01 为 0），零对象分配且天然免疫夏令时。
int _daysFromCivil(int y, int m, int d) {
  final adjY = m <= 2 ? y - 1 : y;
  final era = (adjY >= 0 ? adjY : adjY - 399) ~/ 400;
  final yoe = adjY - era * 400;
  final doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) ~/ 5 + d - 1;
  final doe = yoe * 365 + yoe ~/ 4 - yoe ~/ 100 + doy;
  return era * 146097 + doe - 719468;
}

final int _minCivilDay = _daysFromCivil(1900, 1, 31);
final int _maxCivilDay = _daysFromCivil(2100, 12, 31);
final int _maxOffset = _maxCivilDay - _minCivilDay;

/// 1900-01-31 ~ 2100-12-31 全量 73,385 天紧凑位编码表（仅 286 KB），
/// 编码格式：`year(12bit) | month(4bit) | day(5bit) | isLeap(1bit) | festIdx(3bit)`。
final Uint32List _packedLunarTable = _buildPackedLunarTable();

Uint32List _buildPackedLunarTable() {
  final table = Uint32List(_maxOffset + 1);
  var idx = 0;
  for (var year = 1900; year <= 2100 && idx <= _maxOffset; year++) {
    final info = _lunarInfo[year - 1900];
    final leapMonth = info & 0xf;
    final decIs29 = (info & (0x10000 >> 12)) == 0;
    var leapDone = false;

    for (var month = 1; month <= 12 && idx <= _maxOffset; month++) {
      bool isLeap;
      int daysInMonth;
      if (leapMonth > 0 && month == (leapMonth + 1) && !leapDone) {
        isLeap = true;
        leapDone = true;
        month--;
        daysInMonth = (info & 0x10000) != 0 ? 30 : 29;
      } else {
        isLeap = false;
        daysInMonth = (info & (0x10000 >> month)) != 0 ? 30 : 29;
      }

      for (var day = 1; day <= daysInMonth && idx <= _maxOffset; day++) {
        var festIdx = 0;
        if (!isLeap) {
          if (month == 1 && day == 1) {
            festIdx = 1;
          } else if (month == 1 && day == 15) {
            festIdx = 2;
          } else if (month == 5 && day == 5) {
            festIdx = 3;
          } else if (month == 7 && day == 7) {
            festIdx = 4;
          } else if (month == 8 && day == 15) {
            festIdx = 5;
          } else if (month == 9 && day == 9) {
            festIdx = 6;
          } else if (month == 12 && (day == 30 || (day == 29 && decIs29))) {
            festIdx = 7;
          }
        }
        table[idx++] = year |
            (month << 12) |
            (day << 16) |
            ((isLeap ? 1 : 0) << 21) |
            (festIdx << 22);
      }
    }
  }
  return table;
}

/// 公历转农历核心计算（覆盖 1900-01-31 ~ 2100-12-31，超出范围自动钳位）。
///
/// 通过预计算紧凑编码表实现真正的单次数组 $O(1)$ 查表。
LunarDate solarToLunar(DateTime date) {
  var offset = _daysFromCivil(date.year, date.month, date.day) - _minCivilDay;
  if (offset < 0) {
    offset = 0;
  } else if (offset > _maxOffset) {
    offset = _maxOffset;
  }
  final packed = _packedLunarTable[offset];
  return LunarDate(
    year: packed & 0xFFF,
    month: (packed >> 12) & 0xF,
    day: (packed >> 16) & 0x1F,
    isLeap: ((packed >> 21) & 1) != 0,
    lunarFestival: _festivals[(packed >> 22) & 0x7],
  );
}

/// 将 Howard Hinnant 整数公历日序号还原为无时区纯本地 `DateTime(y, m, d)`。
DateTime _civilFromDays(int z) {
  final adj = z + 719468;
  final era = (adj >= 0 ? adj : adj - 146096) ~/ 146097;
  final doe = adj - era * 146097;
  final yoe = (doe - doe ~/ 1460 + doe ~/ 36524 - doe ~/ 146096) ~/ 365;
  var y = yoe + era * 400;
  final doy = doe - (365 * yoe + yoe ~/ 4 - yoe ~/ 100);
  final mp = (5 * doy + 2) ~/ 153;
  final d = doy - (153 * mp + 2) ~/ 5 + 1;
  final m = mp < 10 ? mp + 3 : mp - 9;
  if (m <= 2) y += 1;
  return DateTime(y, m, d);
}

/// 查询指定农历年份的闰月月份（1~12）；无闰月或超出 1900~2100 年范围返回 0。
int lunarLeapMonth(int lunarYear) {
  if (lunarYear < 1900 || lunarYear > 2100) return 0;
  return _lunarInfo[lunarYear - 1900] & 0xf;
}

/// 按自然顺序返回指定农历年份的所有月份列表（平年 12 项，闰年 13 项）。
///
/// 闰月紧接在对应平月之后（例如 `二月` 后紧跟 `闰二月`），便于 UI 滚轮直接展示而无需外置闰月开关。
List<({int month, bool isLeap, String label})> lunarMonthsOfYear(
  int lunarYear,
) {
  final leap = lunarLeapMonth(lunarYear);
  final result = <({int month, bool isLeap, String label})>[];
  for (var m = 1; m <= 12; m++) {
    result.add((month: m, isLeap: false, label: LunarDate.monthLabel(m)));
    if (leap == m) {
      result.add((
        month: m,
        isLeap: true,
        label: LunarDate.monthLabel(m, isLeap: true),
      ));
    }
  }
  return result;
}

/// 查询指定农历年份下某月的天数（返回 29/30；若请求闰月且当年无该闰月则返回 0）。
int lunarMonthDays(int lunarYear, int lunarMonth, {bool isLeap = false}) {
  if (lunarYear < 1900 || lunarYear > 2100 || lunarMonth < 1 || lunarMonth > 12) {
    return 0;
  }
  final info = _lunarInfo[lunarYear - 1900];
  if (isLeap) {
    final leapMonth = info & 0xf;
    if (leapMonth != lunarMonth) return 0;
    return (info & 0x10000) != 0 ? 30 : 29;
  }
  return (info & (0x10000 >> lunarMonth)) != 0 ? 30 : 29;
}

/// 农历转公历（覆盖 1900 ~ 2100 年）。
///
/// 边界策略：
/// - 若指定 `isLeap = true` 但目标农历年无该闰月，自动回落至同月平月；
/// - 若目标日为 30 而当年该月仅 29 天，`fallbackToLastDayOfMonth = true` 时自动回落至 29 日。
DateTime? lunarToSolar(
  int lunarYear,
  int lunarMonth, {
  required int lunarDay,
  bool isLeap = false,
  bool fallbackToLastDayOfMonth = true,
}) {
  if (lunarYear < 1900 || lunarYear > 2100 || lunarMonth < 1 || lunarMonth > 12) {
    return null;
  }
  if (lunarDay < 1 || lunarDay > 30) return null;

  var actualLeap = isLeap;
  var daysInMonth = lunarMonthDays(lunarYear, lunarMonth, isLeap: actualLeap);
  if (daysInMonth == 0 && actualLeap) {
    actualLeap = false;
    daysInMonth = lunarMonthDays(lunarYear, lunarMonth, isLeap: false);
  }
  if (daysInMonth == 0) return null;

  final actualDay = lunarDay > daysInMonth
      ? (fallbackToLastDayOfMonth ? daysInMonth : -1)
      : lunarDay;
  if (actualDay <= 0) return null;

  // 在预计算的紧凑农历表中通过年份起始估算做 O(1) 近邻扫描（最多 ~384 步）。
  final approxStart =
      _daysFromCivil(lunarYear, 1, 15) - _minCivilDay;
  var i = (approxStart - 10).clamp(0, _maxOffset);
  final end = (approxStart + 430).clamp(0, _maxOffset);

  for (; i <= end; i++) {
    final packed = _packedLunarTable[i];
    final y = packed & 0xFFF;
    if (y > lunarYear) break;
    if (y != lunarYear) continue;
    final m = (packed >> 12) & 0xF;
    final d = (packed >> 16) & 0x1F;
    final leap = ((packed >> 21) & 1) != 0;
    if (m == lunarMonth && d == actualDay && leap == actualLeap) {
      return _civilFromDays(_minCivilDay + i);
    }
  }
  return null;
}

/// 计算从 [fromDate] 起（含当天）下一次指定农历月日的公历日期。
DateTime? nextLunarOccurrence({
  required int lunarMonth,
  required int lunarDay,
  bool isLeap = false,
  required DateTime fromDate,
}) {
  final today = DateTime(fromDate.year, fromDate.month, fromDate.day);
  final fromLunar = solarToLunar(today);
  for (var y = fromLunar.year; y <= fromLunar.year + 2 && y <= 2100; y++) {
    final candidate = lunarToSolar(
      y,
      lunarMonth,
      lunarDay: lunarDay,
      isLeap: isLeap,
      fallbackToLastDayOfMonth: true,
    );
    if (candidate != null && !candidate.isBefore(today)) {
      return candidate;
    }
  }
  return null;
}
