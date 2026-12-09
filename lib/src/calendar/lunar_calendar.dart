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

  /// 农历月中文名（如「八月」或「闰八月」）
  String get monthName => '${isLeap ? "闰" : ""}${_monthNames[month - 1]}月';

  /// 农历日中文名（如「廿七」）
  String get dayName => _dayNames[day - 1];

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
