import 'package:flutter/material.dart';

import '../../calendar/calendar_math.dart';
import '../../calendar/layout.dart';
import '../../data/database.dart';
import '../../data/queries.dart';
import '../../state/calendar_view.dart';
import '../../state/settings.dart';
import '../../theme/tokens.dart';
import 'day_cell.dart';

/// 日历的网格。月视图与周视图共用。
///
/// 两种模式的区别只有三处：日期列表、格高、每格放几行徽标。
/// 所以做一套参数化的网格，而不是写两遍 —— 写两遍迟早改漏一处。
class CalendarGrid extends StatelessWidget {
  const CalendarGrid({
    super.key,
    required this.days,
    required this.view,
    required this.settings,
    required this.badges,
    required this.holidays,
    required this.today,
    required this.onSelectDay,
    this.onLongPressDay,
    this.monthAnchor,
    this.weekMode = false,
    this.timeMarkerDays = const {},
  });

  /// 网格里的全部日期，长度恒为 7 的倍数。
  final List<DateTime> days;

  /// 用来判断"是不是本月的日期"。
  ///
  /// 周视图传 null —— 周视图没有"本月/非本月"的降级，七天都是当前周，
  /// 不该有格子被淡化。
  final DateTime? monthAnchor;

  final CalendarViewState view;
  final Settings settings;

  /// `日期键 -> 该天每人次数`，已按屙屎人顺序排好。
  final Map<String, List<PooperCount>> badges;

  /// `yyyy-MM-dd -> Holiday`。没有这条键就是普通日子，不画角标。
  final Map<String, Holiday> holidays;

  final DateTime today;
  final ValueChanged<DateTime> onSelectDay;

  /// 长按某一天（用来快速补录到那天）。
  final ValueChanged<DateTime>? onLongPressDay;

  /// 周视图标记。格高与月视图统一采用紧凑基准高度，不再额外增加留白。
  final bool weekMode;

  /// 命中时光手帐纪念日/目标日的 `dayKey(date)` 集合。
  final Set<String> timeMarkerDays;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final scale = effectiveCalendarScale(
      mq.textScaler.scale(1),
      settings.calendarTextSize.scale,
    );

    // ★ 关键：把钳制过的 textScaler 真正灌进子树。
    //   只算出来拿去算格高是不够的 —— 文字本身也得按这个倍率渲染，
    //   否则算的是一套、画的是另一套，格高白算。
    //
    //   这个 MediaQuery **只包日历格**。日历卡的月份标题、星期头、日期栏
    //   都在它外面，照常跟随系统字号。
    return MediaQuery(
      data: mq.copyWith(textScaler: TextScaler.linear(scale)),
      child: _grid(context, scale),
    );
  }

  Widget _grid(BuildContext context, double scale) {
    final t = context.tokens;
    const badgeRows = 2;
    // 月视图、周视图与设置页预览统一使用 cellHeightFor 紧凑格高，消除额外留白与模式切换跳动
    final cellHeight = cellHeightFor(scale, badgeRows: badgeRows);
    final rows = days.length ~/ 7;

    return Padding(
      // 与 CalendarCard 内边距联动收窄，释放窄屏下每一列的可用宽度
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var r = 0; r < rows; r++)
            Padding(
              padding: EdgeInsets.only(top: r == 0 ? 0 : 3),
              child: SizedBox(
                height: cellHeight,
                child: Row(
                  spacing: 3,
                  children: [
                    // 左侧周次列标识（采用整周统一的周四归属权威周数算法）
                    _WeekNumBadge(
                      weekNum: weekNumberOfRow(days.sublist(r * 7, r * 7 + 7)),
                      isCurrentWeek: _rowContains(r, view.selectedDate),
                      t: t,
                    ),
                    for (var c = 0; c < 7; c++)
                      Expanded(
                        child: _cell(days[r * 7 + c], badgeRows),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  bool _rowContains(int rowIndex, DateTime target) {
    for (var c = 0; c < 7; c++) {
      if (isSameDay(days[rowIndex * 7 + c], target)) return true;
    }
    return false;
  }

  Widget _cell(DateTime date, int badgeRows) {
    final anchor = monthAnchor;
    final inMonth = anchor == null ||
        (date.year == anchor.year && date.month == anchor.month);
    final key = dayKey(date);

    return DayCell(
      date: date,
      inMonth: inMonth,
      isToday: isSameDay(date, today),
      isSelected: isSameDay(date, view.selectedDate),
      isWeekend: date.weekday >= DateTime.saturday,
      badges: badges[key] ?? const [],
      holiday: holidayKindOf(holidays[key]),
      showBadges: settings.showBadges,
      showHolidayTags: settings.showHolidayTags,
      weekendBrandColor: settings.weekendBrandColor,
      maxBadgeRows: badgeRows,
      hasTimeMarker: timeMarkerDays.contains(key),
      onTap: () => onSelectDay(date),
      onLongPress: onLongPressDay == null ? null : () => onLongPressDay!(date),
    );
  }
}

/// 把数据库里的节假日行翻译成日历格要的角标类型。
///
/// **`isOffDay == false` 才是「班」** —— 反直觉但正确：
/// 这批日期是周末补班，一年只有五六天，恰恰是最需要提醒用户的。
HolidayKind? holidayKindOf(Holiday? h) {
  if (h == null) return null;
  return h.isOffDay ? HolidayKind.off : HolidayKind.work;
}

/// 星期头（一二三四五六日）。
///
/// 跟着 [Settings.weekStart] 换顺序 —— 网格的列序和它必须一致，
/// 不然"周一作首列"的设置下会显示成周日在前。
class WeekdayHeader extends StatelessWidget {
  const WeekdayHeader({
    super.key,
    required this.weekStart,
    required this.weekendBrandColor,
    this.showWeekNumberColumn = true,
    this.horizontalPadding = 4.0,
    this.columnSpacing = 3.0,
  });

  final WeekStart weekStart;
  final bool weekendBrandColor;

  /// 是否显示左侧 18px 的周次列头（'W'）。弹窗日期选择器等紧凑日历场景可设为 false。
  final bool showWeekNumberColumn;

  /// 星期栏左右外边距，默认与主日历网格对齐。
  final double horizontalPadding;

  /// 列间距，默认与主日历网格对齐；日期区间弹窗设 0 以确保色带无缝连贯。
  final double columnSpacing;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    const labels = ['一', '二', '三', '四', '五', '六', '日'];

    // 周一作首列时顺序是 一二三四五六日；
    // 周日作首列时把"日"挪到最前面 → 日一二三四五六。
    final ordered = weekStart == WeekStart.monday
        ? labels
        : [labels.last, ...labels.take(6)];

    // ⚠ 必须和网格用同一个 spacing，否则列宽算出来不一样、整排错位。
    // ⚠ 周末判断要看**标签本身**，不能看顺序下标 ——
    //   周日作首列时"六"跑到最后一列、"日"在第一列，按下标判断会染错两个。
    return Padding(
      padding: EdgeInsets.fromLTRB(horizontalPadding, 0, horizontalPadding, 5),
      child: Row(
        spacing: columnSpacing,
        children: [
          // 与下方周次序号对齐的微型周数列头（宽度必须与 _WeekNumBadge 保持一致）
          if (showWeekNumberColumn)
            SizedBox(
              width: 18,
              child: Text(
                'W',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  color: t.ink4.withValues(alpha: 0.7),
                  letterSpacing: 0.2,
                ),
              ),
            ),
          for (final label in ordered)
            Expanded(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                  color: weekendBrandColor && (label == '六' || label == '日')
                      ? t.brandInk
                      : t.ink3,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 每周开头的微型周次序号徽章（如 14、15、16）。
class _WeekNumBadge extends StatelessWidget {
  const _WeekNumBadge({
    required this.weekNum,
    required this.isCurrentWeek,
    required this.t,
  });

  final int weekNum;
  final bool isCurrentWeek;
  final PoopTokens t;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 18,
      alignment: Alignment.center,
      decoration: isCurrentWeek
          ? BoxDecoration(
              color: t.brandSoft,
              borderRadius: BorderRadius.circular(5),
            )
          : null,
      child: Text(
        '$weekNum',
        style: TextStyle(
          fontSize: 9.0,
          fontWeight: isCurrentWeek ? FontWeight.w800 : FontWeight.w500,
          color: isCurrentWeek ? t.brandInk : t.ink4.withValues(alpha: 0.65),
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
