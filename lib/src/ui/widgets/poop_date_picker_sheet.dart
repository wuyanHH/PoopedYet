import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../calendar/calendar_math.dart';
import '../../state/calendar_view.dart';
import '../../state/settings.dart';
import '../../theme/tokens.dart';
import '../calendar/calendar_grid.dart';
import '../calendar/year_month_picker.dart';
import 'rolling_number_text.dart';
import 'settings_widgets.dart';
import 'sheet_shell.dart';

/// 格式化日期区间摘要文案（单一来源，供筛选行与日期区间弹窗副标题复用）。
String formatPoopDateRangeSummary(DateTime? from, DateTime? to) {
  if (from == null && to == null) return '不限时间';
  if (from != null && to == null) {
    final s = startOfDay(from);
    return '从 ${s.year}年${s.month}月${s.day}日 起';
  }
  if (from == null && to != null) {
    final e = startOfDay(to);
    return '至 ${e.year}年${e.month}月${e.day}日 止';
  }
  final s = startOfDay(from!);
  final e = startOfDay(to!);
  final start = s.isAfter(e) ? e : s;
  final end = s.isAfter(e) ? s : e;
  if (isSameDay(start, end)) {
    return '${start.year}年${start.month}月${start.day}日 · 共 1 天';
  }
  final days = DateTime.utc(end.year, end.month, end.day)
          .difference(DateTime.utc(start.year, start.month, start.day))
          .inDays +
      1;
  if (start.year == end.year) {
    return '${start.year}年${start.month}月${start.day}日 – ${end.month}月${end.day}日 · 共 $days 天';
  }
  return '${start.year}年${start.month}月${start.day}日 – ${end.year}年${end.month}月${end.day}日 · 共 $days 天';
}

/// 将日期归一化到当天零点并钳制到 `[first, last]` 区间内。
DateTime _clampDay(DateTime value, DateTime first, DateTime last) {
  final day = startOfDay(value);
  if (day.isBefore(first)) return first;
  if (day.isAfter(last)) return last;
  return day;
}

/// 归一化起止边界并确保 `first <= last`。
({DateTime first, DateTime last}) _normalizeBounds(
  DateTime firstDate,
  DateTime lastDate,
) {
  final f = startOfDay(firstDate);
  final l = startOfDay(lastDate);
  if (f.isAfter(l)) return (first: l, last: f);
  return (first: f, last: l);
}

/// 弹出统一手帐风格的单日选择弹层（替代系统原生 `showDatePicker`）。
///
/// 内部自动执行零点归一化与边界钳制，避免调用方重复编写 `clampedInitial` 防崩溃代码。
Future<DateTime?> showPoopDatePickerSheet(
  BuildContext context, {
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
  String title = '选择日期',
  String? subtitle,
  String confirmLabel = '确定',
}) {
  final bounds = _normalizeBounds(firstDate, lastDate);
  final clamped = _clampDay(initialDate, bounds.first, bounds.last);
  return showPoopSheet<DateTime>(
    context,
    builder: (_) => _PoopDatePickerSheet(
      isRange: false,
      title: title,
      subtitle: subtitle,
      confirmLabel: confirmLabel,
      firstDate: bounds.first,
      lastDate: bounds.last,
      initialStart: clamped,
      initialEnd: clamped,
    ),
  );
}

/// 弹出统一手帐风格的日期区间选择弹层（替代系统原生 `showDateRangePicker`）。
///
/// 内部支持正向/反向点选自动归一化（杜绝开始晚于结束），并支持传入 [onClear] 一键清空区间。
Future<DateTimeRange?> showPoopDateRangePickerSheet(
  BuildContext context, {
  DateTimeRange? initialRange,
  required DateTime firstDate,
  required DateTime lastDate,
  String title = '选择日期区间',
  String confirmLabel = '确定',
  VoidCallback? onClear,
}) {
  final bounds = _normalizeBounds(firstDate, lastDate);
  DateTime? initStart;
  DateTime? initEnd;
  if (initialRange != null) {
    final s = _clampDay(initialRange.start, bounds.first, bounds.last);
    final e = _clampDay(initialRange.end, bounds.first, bounds.last);
    if (s.isAfter(e)) {
      initStart = e;
      initEnd = s;
    } else {
      initStart = s;
      initEnd = e;
    }
  }
  return showPoopSheet<DateTimeRange>(
    context,
    builder: (_) => _PoopDatePickerSheet(
      isRange: true,
      title: title,
      confirmLabel: confirmLabel,
      firstDate: bounds.first,
      lastDate: bounds.last,
      initialStart: initStart,
      initialEnd: initEnd,
      onClear: onClear,
    ),
  );
}

/// 单日与区间共用的手帐风日历选择弹层主体。
class _PoopDatePickerSheet extends ConsumerStatefulWidget {
  const _PoopDatePickerSheet({
    required this.isRange,
    required this.title,
    required this.confirmLabel,
    required this.firstDate,
    required this.lastDate,
    this.subtitle,
    this.initialStart,
    this.initialEnd,
    this.onClear,
  });

  final bool isRange;
  final String title;
  final String? subtitle;
  final String confirmLabel;
  final DateTime firstDate;
  final DateTime lastDate;
  final DateTime? initialStart;
  final DateTime? initialEnd;
  final VoidCallback? onClear;

  @override
  ConsumerState<_PoopDatePickerSheet> createState() =>
      _PoopDatePickerSheetState();
}

class _PoopDatePickerSheetState extends ConsumerState<_PoopDatePickerSheet> {
  static const double _rowHeight = 44.0;

  late final DateTime _firstMonth;
  late final DateTime _lastMonth;
  late final int _totalMonths;
  late final PageController _pageController;

  late int _currentPage;
  late DateTime _visibleMonth;
  int _direction = 1;

  DateTime? _start;
  DateTime? _end;

  /// 区间模式下是否正在等待用户点击第二个日期完成区间选择。
  bool _selectingEnd = false;

  @override
  void initState() {
    super.initState();
    _firstMonth = DateTime(widget.firstDate.year, widget.firstDate.month);
    _lastMonth = DateTime(widget.lastDate.year, widget.lastDate.month);
    _totalMonths = (_lastMonth.year - _firstMonth.year) * 12 +
        (_lastMonth.month - _firstMonth.month) +
        1;

    _start = widget.initialStart;
    _end = widget.initialEnd;

    final anchor = _start ?? _clampDay(DateTime.now(), widget.firstDate, widget.lastDate);
    final anchorMonth = DateTime(anchor.year, anchor.month);
    _currentPage = _pageIndexOf(anchorMonth).clamp(0, _totalMonths - 1);
    _visibleMonth = _monthOfPage(_currentPage);
    _pageController = PageController(initialPage: _currentPage);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  int _pageIndexOf(DateTime month) {
    return (month.year - _firstMonth.year) * 12 +
        (month.month - _firstMonth.month);
  }

  DateTime _monthOfPage(int page) {
    final total = _firstMonth.year * 12 + (_firstMonth.month - 1) + page;
    return DateTime(total ~/ 12, total % 12 + 1);
  }

  void _goToPage(int targetPage, {bool animate = true}) {
    final clamped = targetPage.clamp(0, _totalMonths - 1);
    if (clamped == _currentPage) return;
    final dir = clamped > _currentPage ? 1 : -1;
    setState(() {
      _direction = dir;
      _currentPage = clamped;
      _visibleMonth = _monthOfPage(clamped);
    });
    if (!_pageController.hasClients) return;
    if (animate && (clamped - (_pageController.page?.round() ?? clamped)).abs() <= 2) {
      _pageController.animateToPage(
        clamped,
        duration: const Duration(milliseconds: 240),
        curve: const Cubic(0.22, 1.0, 0.36, 1.0),
      );
    } else {
      _pageController.jumpToPage(clamped);
    }
  }

  Future<void> _openYearMonthPicker() async {
    final picked = await showYearMonthPickerSheet(
      context,
      current: _visibleMonth,
    );
    if (picked == null || !mounted) return;
    final targetIndex = _pageIndexOf(DateTime(picked.year, picked.month));
    _goToPage(targetIndex, animate: false);
  }

  void _handleDayTap(DateTime day) {
    final normalized = startOfDay(day);
    if (normalized.isBefore(widget.firstDate) ||
        normalized.isAfter(widget.lastDate)) {
      return;
    }
    HapticFeedback.selectionClick();

    setState(() {
      if (!widget.isRange) {
        _start = normalized;
        _end = normalized;
      } else {
        if (!_selectingEnd) {
          _start = normalized;
          _end = null;
          _selectingEnd = true;
        } else {
          // 反向点选自动归一化，彻底杜绝开始晚于结束
          if (normalized.isBefore(_start!)) {
            _end = _start;
            _start = normalized;
          } else {
            _end = normalized;
          }
          _selectingEnd = false;
        }
      }
    });

    // 若用户点了网格中相邻月的淡色日期，自动平滑翻到对应月份
    final tappedMonthPage =
        _pageIndexOf(DateTime(normalized.year, normalized.month));
    if (tappedMonthPage != _currentPage) {
      _goToPage(tappedMonthPage);
    }
  }

  String _buildSubtitle() {
    if (!widget.isRange) {
      if (widget.subtitle != null) return widget.subtitle!;
      final s = _start!;
      return '${s.year}年${s.month}月${s.day}日 · ${weekdayCn(s)}';
    }
    if (_start == null) {
      return '轻点两个日期设定起止，也可单选一天';
    }
    if (_selectingEnd) {
      final s = _start!;
      return '已选 ${s.year}年${s.month}月${s.day}日 · 再点一天组成区间，或直接确定';
    }
    return formatPoopDateRangeSummary(_start, _end ?? _start);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final settings = ref.watch(settingsProvider);
    final today = startOfDay(ref.watch(todayProvider));

    final canGoPrev = _currentPage > 0;
    final canGoNext = _currentPage < _totalMonths - 1;
    final todayInBounds =
        !today.isBefore(widget.firstDate) && !today.isAfter(widget.lastDate);
    final showTodayBtn = todayInBounds &&
        (_visibleMonth.year != today.year || _visibleMonth.month != today.month);

    final visibleRows = monthGridRows(
      _visibleMonth.year,
      _visibleMonth.month,
      settings.weekStart,
    );

    final showClearBtn = widget.isRange &&
        widget.onClear != null &&
        (widget.initialStart != null || _start != null);

    final titleStyle = displayStyle(
      size: 16.5,
      letterSpacing: 0.3,
      color: t.ink,
    ).copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return SheetShell(
      title: widget.title,
      subtitle: _buildSubtitle(),
      scrollable: true,
      maxHeightFactor: 0.88,
      bottomBar: Row(
        children: [
          Expanded(
            child: SheetGhostButton(
              label: showClearBtn ? '不限时间' : '取消',
              onTap: () {
                if (showClearBtn) {
                  widget.onClear!();
                }
                Navigator.of(context).pop();
              },
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: PrimaryButton(
              label: widget.confirmLabel,
              onTap: !widget.isRange
                  ? () => Navigator.of(context).pop(_start)
                  : (_start == null
                      ? null
                      : () => Navigator.of(context).pop(
                            DateTimeRange(
                              start: _start!,
                              end: _end ?? _start!,
                            ),
                          )),
            ),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ---------------- 1. 顶部月导航栏 ----------------
            Row(
              children: [
                Tooltip(
                  message: '点击选择年份与月份',
                  preferBelow: true,
                  verticalOffset: 18,
                  waitDuration: const Duration(milliseconds: 250),
                  triggerMode: TooltipTriggerMode.longPress,
                  child: InkWell(
                    onTap: _openYearMonthPicker,
                    borderRadius: BorderRadius.circular(10),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          RollingNumberText(
                            value: '${_visibleMonth.year}',
                            direction: _direction,
                            style: titleStyle,
                          ),
                          Text('年', style: titleStyle),
                          RollingNumberText(
                            value: '${_visibleMonth.month}',
                            direction: _direction,
                            style: titleStyle,
                          ),
                          Text('月', style: titleStyle),
                          const SizedBox(width: 5),
                          Container(
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              color: t.paperDeep,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Icon(
                              LucideIcons.chevronDown,
                              size: 13,
                              color: t.ink2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const Spacer(),
                if (showTodayBtn) ...[
                  PressScaleTap(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      final todayPage =
                          _pageIndexOf(DateTime(today.year, today.month));
                      _goToPage(todayPage);
                      if (!widget.isRange) {
                        setState(() {
                          _start = today;
                          _end = today;
                        });
                      }
                    },
                    scale: 0.94,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: t.brandSoft,
                        borderRadius: BorderRadius.circular(PoopRadii.pill),
                      ),
                      child: Text(
                        '今天',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: t.brandInk,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                _MonthNavButton(
                  tooltip: '上个月',
                  icon: LucideIcons.chevronLeft,
                  enabled: canGoPrev,
                  onTap: () => _goToPage(_currentPage - 1),
                ),
                const SizedBox(width: 4),
                _MonthNavButton(
                  tooltip: '下个月',
                  icon: LucideIcons.chevronRight,
                  enabled: canGoNext,
                  onTap: () => _goToPage(_currentPage + 1),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // ---------------- 2. 复用星期头（无周次列、零列间距保证区间色带连贯） ----------------
            WeekdayHeader(
              weekStart: settings.weekStart,
              weekendBrandColor: settings.weekendBrandColor,
              showWeekNumberColumn: false,
              horizontalPadding: 0,
              columnSpacing: 0,
            ),
            const SizedBox(height: 2),

            // ---------------- 3. 动态行数月历网格（支持左右滑动翻月） ----------------
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              height: visibleRows * _rowHeight,
              clipBehavior: Clip.hardEdge,
              decoration: const BoxDecoration(),
              child: PageView.builder(
                controller: _pageController,
                itemCount: _totalMonths,
                physics: const BouncingScrollPhysics(),
                onPageChanged: (index) {
                  if (index == _currentPage) return;
                  setState(() {
                    _direction = index > _currentPage ? 1 : -1;
                    _currentPage = index;
                    _visibleMonth = _monthOfPage(index);
                  });
                },
                itemBuilder: (context, index) {
                  final month = _monthOfPage(index);
                  final days = monthGridDays(
                    month.year,
                    month.month,
                    settings.weekStart,
                  );
                  return OverflowBox(
                    alignment: Alignment.topCenter,
                    minHeight: 0,
                    maxHeight: 6 * _rowHeight,
                    child: _PickerMonthGrid(
                      days: days,
                      monthAnchor: month,
                      today: today,
                      firstDate: widget.firstDate,
                      lastDate: widget.lastDate,
                      isRange: widget.isRange,
                      start: _start,
                      end: widget.isRange ? _end : _start,
                      rowHeight: _rowHeight,
                      onTapDay: _handleDayTap,
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 翻月圆形轻按钮。
class _MonthNavButton extends StatelessWidget {
  const _MonthNavButton({
    required this.tooltip,
    required this.icon,
    required this.enabled,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Tooltip(
      message: tooltip,
      preferBelow: true,
      verticalOffset: 18,
      waitDuration: const Duration(milliseconds: 250),
      triggerMode: TooltipTriggerMode.longPress,
      child: Material(
        color: t.paperDeep,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            width: 32,
            height: 32,
            child: Icon(
              icon,
              size: 16,
              color: enabled ? t.ink2 : t.ink4.withValues(alpha: 0.35),
            ),
          ),
        ),
      ),
    );
  }
}

/// 单个自然月的日期格矩阵（无间隙拼接以渲染无缝区间色带）。
class _PickerMonthGrid extends StatelessWidget {
  const _PickerMonthGrid({
    required this.days,
    required this.monthAnchor,
    required this.today,
    required this.firstDate,
    required this.lastDate,
    required this.isRange,
    required this.start,
    required this.end,
    required this.rowHeight,
    required this.onTapDay,
  });

  final List<DateTime> days;
  final DateTime monthAnchor;
  final DateTime today;
  final DateTime firstDate;
  final DateTime lastDate;
  final bool isRange;
  final DateTime? start;
  final DateTime? end;
  final double rowHeight;
  final ValueChanged<DateTime> onTapDay;

  @override
  Widget build(BuildContext context) {
    final rows = days.length ~/ 7;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var r = 0; r < rows; r++)
          SizedBox(
            height: rowHeight,
            child: Row(
              children: [
                for (var c = 0; c < 7; c++)
                  Expanded(
                    child: _PickerDayCell(
                      day: days[r * 7 + c],
                      columnIndex: c,
                      inMonth: days[r * 7 + c].month == monthAnchor.month,
                      isToday: isSameDay(days[r * 7 + c], today),
                      disabled: days[r * 7 + c].isBefore(firstDate) ||
                          days[r * 7 + c].isAfter(lastDate),
                      isRange: isRange,
                      start: start,
                      end: end,
                      onTap: () => onTapDay(days[r * 7 + c]),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// 单个日期格单元，支持单选态、区间起止端点态、区间中间连续色带与今天细环。
class _PickerDayCell extends StatelessWidget {
  const _PickerDayCell({
    required this.day,
    required this.columnIndex,
    required this.inMonth,
    required this.isToday,
    required this.disabled,
    required this.isRange,
    required this.start,
    required this.end,
    required this.onTap,
  });

  final DateTime day;
  final int columnIndex;
  final bool inMonth;
  final bool isToday;
  final bool disabled;
  final bool isRange;
  final DateTime? start;
  final DateTime? end;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final hasFullRange =
        isRange && start != null && end != null && !isSameDay(start!, end!);

    final isStart = start != null && isSameDay(day, start!);
    final isEnd = end != null && isSameDay(day, end!);
    final isSelectedEndpoint = isStart || isEnd;
    final isInBetween = hasFullRange &&
        day.isAfter(start!) &&
        day.isBefore(end!);

    // 决定底部连续色带渲染方式
    final paintLeftBand = hasFullRange && (isInBetween || isEnd);
    final paintRightBand = hasFullRange && (isInBetween || isStart);

    // 决定文字颜色
    Color textColor;
    FontWeight fontWeight;
    if (isSelectedEndpoint) {
      textColor = Colors.white;
      fontWeight = FontWeight.w800;
    } else if (disabled) {
      textColor = t.ink4.withValues(alpha: 0.28);
      fontWeight = FontWeight.w500;
    } else if (isInBetween) {
      textColor = t.brandInk;
      fontWeight = FontWeight.w700;
    } else if (!inMonth) {
      textColor = t.ink4.withValues(alpha: 0.45);
      fontWeight = FontWeight.w500;
    } else if (isToday) {
      textColor = t.brandInk;
      fontWeight = FontWeight.w800;
    } else {
      textColor = t.ink;
      fontWeight = FontWeight.w600;
    }

    return Semantics(
      label: '${day.year}年${day.month}月${day.day}日',
      selected: isSelectedEndpoint,
      enabled: !disabled,
      button: !disabled,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: disabled ? null : onTap,
        child: SizedBox(
          height: 36,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // 1. 区间中间或端点半侧连续浅焦糖底带
              if (paintLeftBand || paintRightBand)
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        height: 36,
                        decoration: paintLeftBand
                            ? BoxDecoration(
                                color: t.brandSoft,
                                borderRadius: columnIndex == 0 && !isEnd
                                    ? const BorderRadius.horizontal(
                                        left: Radius.circular(10),
                                      )
                                    : BorderRadius.zero,
                              )
                            : null,
                      ),
                    ),
                    Expanded(
                      child: Container(
                        height: 36,
                        decoration: paintRightBand
                            ? BoxDecoration(
                                color: t.brandSoft,
                                borderRadius: columnIndex == 6 && !isStart
                                    ? const BorderRadius.horizontal(
                                        right: Radius.circular(10),
                                      )
                                    : BorderRadius.zero,
                              )
                            : null,
                      ),
                    ),
                  ],
                ),

              // 2. 选中端点焦糖渐变圆角块 或 今天细环
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: isSelectedEndpoint
                    ? BoxDecoration(
                        gradient: t.brandGradient,
                        borderRadius: BorderRadius.circular(11),
                        boxShadow: t.brandShadow,
                      )
                    : (isToday
                        ? BoxDecoration(
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(
                              color: disabled
                                  ? t.brandInk.withValues(alpha: 0.3)
                                  : t.brandInk,
                              width: 1.2,
                            ),
                          )
                        : null),
                child: Text(
                  '${day.day}',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: fontWeight,
                    color: textColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
