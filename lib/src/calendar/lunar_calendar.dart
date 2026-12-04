/// 轻量高效的纯 Dart 农历（阴历）换算工具。
///
/// 覆盖 1900 ~ 2100 年，采用经典农历天文编码表，零外部第三方依赖。
/// 支持农历月日显示（如「八月廿七」）与传统农历大节（如「中秋节」「端午」「春节」等）。
library;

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
final List<int> _lunarInfo = [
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

/// 公历转农历核心计算（覆盖 1900-01-31 ~ 2100-12-31，超出范围自动钳位）。
///
/// 采用 UTC 零点对齐计算天数差，彻底消除夏令时 (DST) 23 小时日造成的 1 天偏移。
LunarDate solarToLunar(DateTime date) {
  final utcDate = DateTime.utc(date.year, date.month, date.day);
  final minUtc = DateTime.utc(1900, 1, 31);
  final maxUtc = DateTime.utc(2100, 12, 31);
  final clampedUtc = utcDate.isBefore(minUtc)
      ? minUtc
      : (utcDate.isAfter(maxUtc) ? maxUtc : utcDate);
  var offset = clampedUtc.difference(minUtc).inDays;

  var year = 1900;
  var daysInYear = 0;

  while (year < 2100 && offset > 0) {
    daysInYear = _lunarYearDays(year);
    if (offset < daysInYear) break;
    offset -= daysInYear;
    year++;
  }

  final leapMonth = _leapMonth(year);
  var isLeap = false;
  // 标记本农历年是否已经处理过闰月，防止离开闰月后 month == leapMonth + 1 再次重入死循环
  var leapDone = false;
  var month = 1;
  var daysInMonth = 0;

  for (month = 1; month <= 12; month++) {
    // 闰月紧接在对应的普通正月初月之后
    if (leapMonth > 0 && month == (leapMonth + 1) && !leapDone) {
      isLeap = true;
      leapDone = true;
      month--;
      daysInMonth = _leapDays(year);
    } else {
      isLeap = false;
      daysInMonth = _monthDays(year, month);
    }

    if (offset < daysInMonth) break;
    offset -= daysInMonth;
  }

  final safeMonth = month.clamp(1, 12);
  final safeDay = (offset + 1).clamp(1, 30);

  // 判定传统大节
  String? festival;
  if (!isLeap) {
    if (safeMonth == 1 && safeDay == 1) festival = '春节';
    if (safeMonth == 1 && safeDay == 15) festival = '元宵节';
    if (safeMonth == 5 && safeDay == 5) festival = '端午节';
    if (safeMonth == 7 && safeDay == 7) festival = '七夕节';
    if (safeMonth == 8 && safeDay == 15) festival = '中秋节';
    if (safeMonth == 9 && safeDay == 9) festival = '重阳节';
    if (safeMonth == 12 &&
        (safeDay == 30 ||
            (safeDay == 29 && _monthDays(year, 12) == 29))) {
      festival = '除夕';
    }
  }

  return LunarDate(
    year: year,
    month: safeMonth,
    day: safeDay,
    isLeap: isLeap,
    lunarFestival: festival,
  );
}

int _lunarYearDays(int y) {
  var sum = 348;
  for (var i = 0x8000; i > 0x8; i >>= 1) {
    sum += (_lunarInfo[y - 1900] & i) != 0 ? 1 : 0;
  }
  return sum + _leapDays(y);
}

int _leapDays(int y) {
  if (_leapMonth(y) != 0) {
    return (_lunarInfo[y - 1900] & 0x10000) != 0 ? 30 : 29;
  }
  return 0;
}

int _leapMonth(int y) {
  return _lunarInfo[y - 1900] & 0xf;
}

int _monthDays(int y, int m) {
  return (_lunarInfo[y - 1900] & (0x10000 >> m)) != 0 ? 30 : 29;
}
