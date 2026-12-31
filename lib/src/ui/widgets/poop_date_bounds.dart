import 'package:flutter/foundation.dart';

import '../../calendar/calendar_math.dart';

/// 公共日期/时间选择器全链路边界值对象（单一来源）。
///
/// 取代逐层手工透传 `firstDate` / `lastDate` / `minYear` / `maxYear` 多个散装参数，
/// 确保时光手帐等历史/远期场景在任意二级弹窗（如「换日期」「年月跳转」）都不会静默回落近 5 年。
@immutable
class PoopDateBounds {
  const PoopDateBounds({
    required this.first,
    required this.last,
  });

  /// 允许选择的起始日期（含当天）。
  final DateTime first;

  /// 允许选择的结束日期（含当天）。
  final DateTime last;

  /// 历史与远期全范围场景（出生日期、纪念日、目标基准日）：`1900-01-01 ~ 2100-12-31`。
  static final PoopDateBounds history = PoopDateBounds(
    first: DateTime(1900, 1, 1),
    last: DateTime(2100, 12, 31),
  );

  /// 日常打卡/记录场景：默认近 [yearsBack] 年至未来 [yearsAhead] 年。
  factory PoopDateBounds.recent({
    DateTime? now,
    int yearsBack = 5,
    int yearsAhead = 2,
  }) {
    final base = now ?? DateTime.now();
    return PoopDateBounds(
      first: DateTime(base.year - yearsBack, 1, 1),
      last: DateTime(base.year + yearsAhead, 12, 31),
    );
  }

  /// 最小年份。
  int get minYear => normalize().first.year;

  /// 最大年份。
  int get maxYear => normalize().last.year;

  /// 归一化到零点并确保 `first <= last`。
  PoopDateBounds normalize() {
    final f = startOfDay(first);
    final l = startOfDay(last);
    if (f.isAfter(l)) return PoopDateBounds(first: l, last: f);
    return PoopDateBounds(first: f, last: l);
  }

  /// 将目标日期归一化到零点并钳制至 `[first, last]` 闭区间内。
  DateTime clampDay(DateTime value) {
    final n = normalize();
    final day = startOfDay(value);
    if (day.isBefore(n.first)) return n.first;
    if (day.isAfter(n.last)) return n.last;
    return day;
  }

  @override
  bool operator ==(Object other) =>
      other is PoopDateBounds &&
      startOfDay(first) == startOfDay(other.first) &&
      startOfDay(last) == startOfDay(other.last);

  @override
  int get hashCode => Object.hash(startOfDay(first), startOfDay(last));
}
