import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../calendar/calendar_math.dart';
import '../../calendar/lunar_calendar.dart';
import '../../core/format.dart';
import '../../state/calendar_view.dart';
import '../../state/settings.dart';
import '../../theme/tokens.dart';
import '../calendar/calendar_grid.dart';
import '../calendar/year_month_picker.dart';
import 'poop_date_bounds.dart';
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

/// 解析有效日期边界：优先使用 [bounds]，否则回退兼容参数 [firstDate]/[lastDate]。
PoopDateBounds _resolveBounds({
  PoopDateBounds? bounds,
  DateTime? firstDate,
  DateTime? lastDate,
}) {
  if (bounds != null) return bounds.normalize();
  if (firstDate == null || lastDate == null) {
    throw ArgumentError('必须提供 bounds，或同时提供 firstDate 与 lastDate');
  }
  return PoopDateBounds(first: firstDate, last: lastDate).normalize();
}

/// 单日日期选择弹窗的完整返回结果（携带用户确认时的历法模式与精确农历日期）。
class PoopDatePickResult {
  const PoopDatePickResult({
    required this.date,
    required this.isLunar,
    required this.lunar,
  });

  /// 归一化到零点的公历日期。
  final DateTime date;

  /// 用户确认时所处的历法模式（`true` 为农历，`false` 为公历）。
  final bool isLunar;

  /// 与 [date] 一一对应的农历日期表达（含闰月与传统大节信息）。
  final LunarDate lunar;
}

/// 弹出统一手帐风格的单日选择弹层，并返回完整历法结果（公历 + 农历 + 当前模式）。
///
/// 内部自动执行零点归一化与边界钳制，支持在弹层内无缝切换「公历 / 农历」。
Future<PoopDatePickResult?> showPoopDatePickerWithCalendar(
  BuildContext context, {
  required DateTime initialDate,
  PoopDateBounds? bounds,
  DateTime? firstDate,
  DateTime? lastDate,
  bool initialIsLunar = false,
  LunarDate? initialLunar,
  bool allowLunar = true,
  String title = '选择日期',
  String? subtitle,
  String confirmLabel = '确定',
}) {
  final effectiveBounds = _resolveBounds(
    bounds: bounds,
    firstDate: firstDate,
    lastDate: lastDate,
  );
  final clamped = effectiveBounds.clampDay(initialDate);
  return showPoopSheet<PoopDatePickResult>(
    context,
    builder: (_) => _PoopDatePickerSheet(
      isRange: false,
      title: title,
      subtitle: subtitle,
      confirmLabel: confirmLabel,
      firstDate: effectiveBounds.first,
      lastDate: effectiveBounds.last,
      initialStart: clamped,
      initialEnd: clamped,
      allowLunar: allowLunar,
      initialIsLunar: initialIsLunar,
      initialLunar: initialLunar,
    ),
  );
}

/// 弹出统一手帐风格的单日选择弹层（替代系统原生 `showDatePicker`）。
///
/// 内部自动执行零点归一化与边界钳制，并默认支持在弹层内切换「公历 / 农历」。
Future<DateTime?> showPoopDatePickerSheet(
  BuildContext context, {
  required DateTime initialDate,
  PoopDateBounds? bounds,
  DateTime? firstDate,
  DateTime? lastDate,
  bool allowLunar = true,
  bool initialIsLunar = false,
  LunarDate? initialLunar,
  String title = '选择日期',
  String? subtitle,
  String confirmLabel = '确定',
}) async {
  final result = await showPoopDatePickerWithCalendar(
    context,
    initialDate: initialDate,
    bounds: bounds,
    firstDate: firstDate,
    lastDate: lastDate,
    allowLunar: allowLunar,
    initialIsLunar: initialIsLunar,
    initialLunar: initialLunar,
    title: title,
    subtitle: subtitle,
    confirmLabel: confirmLabel,
  );
  return result?.date;
}

/// 弹出统一手帐风格的日期区间选择弹层（替代系统原生 `showDateRangePicker`）。
///
/// 内部支持正向/反向点选自动归一化（杜绝开始晚于结束），并支持传入 [onClear] 一键清空区间。
Future<DateTimeRange?> showPoopDateRangePickerSheet(
  BuildContext context, {
  DateTimeRange? initialRange,
  PoopDateBounds? bounds,
  DateTime? firstDate,
  DateTime? lastDate,
  String title = '选择日期区间',
  String confirmLabel = '确定',
  VoidCallback? onClear,
}) {
  final effectiveBounds = _resolveBounds(
    bounds: bounds,
    firstDate: firstDate,
    lastDate: lastDate,
  );
  DateTime? initStart;
  DateTime? initEnd;
  if (initialRange != null) {
    final s = effectiveBounds.clampDay(initialRange.start);
    final e = effectiveBounds.clampDay(initialRange.end);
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
      firstDate: effectiveBounds.first,
      lastDate: effectiveBounds.last,
      initialStart: initStart,
      initialEnd: initEnd,
      allowLunar: false,
      onClear: onClear,
    ),
  );
}

/// 单日与区间共用的手帐风日历选择弹层主体（单日模式内置公历/农历切换）。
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
    this.allowLunar = true,
    this.initialIsLunar = false,
    this.initialLunar,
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
  final bool allowLunar;
  final bool initialIsLunar;
  final LunarDate? initialLunar;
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
  late final int _minLunarYear;
  late final int _maxLunarYear;

  /// 公历月历翻页控制器；从农历切回公历时按目标月份重建，防止停留在旧月份。
  late PageController _pageController;

  late int _currentPage;
  late DateTime _visibleMonth;
  int _direction = 1;

  DateTime? _start;
  DateTime? _end;

  /// 区间模式下是否正在等待用户点击第二个日期完成区间选择。
  bool _selectingEnd = false;

  /// 单日模式下当前是否处于农历滚轮选择视图。
  late bool _isLunarMode;
  late int _lunarYear;
  late int _lunarMonth;
  late int _lunarDay;
  late bool _lunarIsLeap;

  /// 用户是否真正在农历滚轮上做过改动。
  ///
  /// 农历编码表起点为 1900-01-31，更早的公历日（如 1900-01-15）换算农历会被钳位到
  /// 1900 正月初一；若切回公历/确认时直接用农历反推，会把 1900-01-15 静默改成 1900-01-31。
  /// 因此在用户未动过滚轮时，一律以内部保存的原公历值 [_start] 为准，不被农历钳位值覆盖。
  bool _lunarDirty = false;

  @override
  void initState() {
    super.initState();
    _firstMonth = DateTime(widget.firstDate.year, widget.firstDate.month);
    _lastMonth = DateTime(widget.lastDate.year, widget.lastDate.month);
    _totalMonths = (_lastMonth.year - _firstMonth.year) * 12 +
        (_lastMonth.month - _firstMonth.month) +
        1;

    _minLunarYear = solarToLunar(widget.firstDate).year.clamp(1900, 2100);
    final rawMaxLunar = solarToLunar(widget.lastDate).year.clamp(1900, 2100);
    _maxLunarYear =
        rawMaxLunar < _minLunarYear ? _minLunarYear : rawMaxLunar;

    _start = widget.initialStart;
    _end = widget.initialEnd;

    _isLunarMode =
        !widget.isRange && widget.allowLunar && widget.initialIsLunar;

    final bounds = PoopDateBounds(first: widget.firstDate, last: widget.lastDate);
    final anchor = _start ?? bounds.clampDay(DateTime.now());
    if (!widget.isRange && widget.initialIsLunar && widget.initialLunar != null) {
      final candidate = widget.initialLunar!;
      final solar = lunarToSolar(
        candidate.year,
        candidate.month,
        lunarDay: candidate.day,
        isLeap: candidate.isLeap,
      );
      if (solar != null &&
          !solar.isBefore(widget.firstDate) &&
          !solar.isAfter(widget.lastDate)) {
        final actualLunar = solarToLunar(solar);
        _lunarYear = actualLunar.year.clamp(_minLunarYear, _maxLunarYear);
        _lunarMonth = actualLunar.month;
        _lunarDay = actualLunar.day;
        _lunarIsLeap = actualLunar.isLeap;
        _start = solar;
        _end = solar;
      } else {
        _syncLunarFromSolar(anchor);
      }
    } else {
      _syncLunarFromSolar(anchor);
    }

    final resolvedAnchor = _start ?? anchor;
    final anchorMonth = DateTime(resolvedAnchor.year, resolvedAnchor.month);
    _currentPage = _pageIndexOf(anchorMonth).clamp(0, _totalMonths - 1);
    _visibleMonth = _monthOfPage(_currentPage);
    _pageController = PageController(initialPage: _currentPage);
  }

  /// 使用给定公历日刷新内部农历状态（自动钳制至合法农历年份区间）。
  void _syncLunarFromSolar(DateTime solar) {
    final l = solarToLunar(solar);
    _lunarYear = l.year.clamp(_minLunarYear, _maxLunarYear);
    _lunarMonth = l.month;
    _lunarDay = l.day;
    _lunarIsLeap = l.isLeap;
    // 农历字段由公历派生，此刻与公历值同源，视为「未被用户改动」
    _lunarDirty = false;
  }

  /// 计算当前农历字段对应的公历日（未越界时返回公历零点，越界或无效时返回 null）。
  ///
  /// 用户未动过农历滚轮时直接返回原公历值（保护 1900-01-01 ~ 01-30 等早于农历表起点的日期）。
  DateTime? _currentLunarSolarInBounds() {
    if (!_lunarDirty && _start != null) return _start;
    final solar = lunarToSolar(
      _lunarYear,
      _lunarMonth,
      lunarDay: _lunarDay,
      isLeap: _lunarIsLeap,
    );
    if (solar == null) return null;
    if (solar.isBefore(widget.firstDate) || solar.isAfter(widget.lastDate)) {
      return null;
    }
    return solar;
  }

  /// 在「公历 / 农历」间平滑切换并保持日期双向精确同步。
  void _handleCalendarModeChanged(bool toLunar) {
    if (toLunar == _isLunarMode) return;
    HapticFeedback.selectionClick();

    final bounds = PoopDateBounds(first: widget.firstDate, last: widget.lastDate);
    if (toLunar) {
      final base = _start ?? bounds.clampDay(DateTime.now());
      setState(() {
        _syncLunarFromSolar(base);
        _isLunarMode = true;
      });
      return;
    }

    // 切回公历：将当前农历换算为合法区间内的公历日，并重建 PageController 对齐目标月；
    // 用户未动过滚轮时保持原公历值，避免早于农历表起点的日期被改写为 1900-01-31。
    final converted = (!_lunarDirty && _start != null)
        ? _start
        : lunarToSolar(
            _lunarYear,
            _lunarMonth,
            lunarDay: _lunarDay,
            isLeap: _lunarIsLeap,
          );
    final resolvedSolar = bounds.clampDay(
      converted ?? _start ?? bounds.clampDay(DateTime.now()),
    );
    final targetPage =
        _pageIndexOf(DateTime(resolvedSolar.year, resolvedSolar.month))
            .clamp(0, _totalMonths - 1);

    _pageController.dispose();
    _pageController = PageController(initialPage: targetPage);
    setState(() {
      _start = resolvedSolar;
      _end = resolvedSolar;
      _syncLunarFromSolar(resolvedSolar);
      _currentPage = targetPage;
      _visibleMonth = _monthOfPage(targetPage);
      _isLunarMode = false;
    });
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
      bounds: PoopDateBounds(first: widget.firstDate, last: widget.lastDate),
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
        _syncLunarFromSolar(normalized);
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
      if (_isLunarMode) {
        final solar = _currentLunarSolarInBounds() ??
            lunarToSolar(
              _lunarYear,
              _lunarMonth,
              lunarDay: _lunarDay,
              isLeap: _lunarIsLeap,
            );
        // 早于农历表起点且未被改动：不展示被钳位的失真农历文案，仅显示公历
        if (!_lunarDirty &&
            solar != null &&
            solar.isBefore(DateTime(1900, 1, 31))) {
          return '${solar.year}年${solar.month}月${solar.day}日 · 早于农历表起点（1900-01-31）';
        }
        final lunarText =
            '农历 $_lunarYear年${LunarDate.monthLabel(_lunarMonth, isLeap: _lunarIsLeap)}${LunarDate.dayLabel(_lunarDay)}';
        if (solar == null) return lunarText;
        return '$lunarText · 公历 ${solar.year}年${solar.month}月${solar.day}日';
      }
      final s = _start!;
      final baseText = '${s.year}年${s.month}月${s.day}日 · 周${weekdayCn(s)}';
      // 农历编码表起点为 1900-01-31，早于该日期不拼接失真的农历对照
      if (s.isBefore(DateTime(1900, 1, 31))) {
        return baseText;
      }
      final l = solarToLunar(s);
      return '$baseText · 农历${l.monthName}${l.dayName}';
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

    final showLunarToggle = !widget.isRange && widget.allowLunar;
    final canConfirmSingle =
        !_isLunarMode || _currentLunarSolarInBounds() != null;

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
                  ? (!canConfirmSingle
                      ? null
                      : () {
                          final resolvedDate = _isLunarMode
                              ? _currentLunarSolarInBounds()!
                              : _start!;
                          final lunarInfo = solarToLunar(resolvedDate);
                          Navigator.of(context).pop(
                            PoopDatePickResult(
                              date: resolvedDate,
                              isLunar: _isLunarMode,
                              lunar: LunarDate(
                                year: _isLunarMode
                                    ? _lunarYear
                                    : lunarInfo.year,
                                month: _isLunarMode
                                    ? _lunarMonth
                                    : lunarInfo.month,
                                day: _isLunarMode ? _lunarDay : lunarInfo.day,
                                isLeap: _isLunarMode
                                    ? _lunarIsLeap
                                    : lunarInfo.isLeap,
                                lunarFestival: lunarInfo.lunarFestival,
                              ),
                            ),
                          );
                        })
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
            // ---------------- 0. 顶部历法切换栏（仅单日且允许农历时显示） ----------------
            if (showLunarToggle) ...[
              SettingsSegmented<bool>(
                expanded: true,
                tone: SettingsSegmentedTone.surface,
                itemHeight: 28,
                options: const [
                  ('公历', false),
                  ('农历', true),
                ],
                value: _isLunarMode,
                onChanged: _handleCalendarModeChanged,
              ),
              const SizedBox(height: 10),
            ],

            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: _isLunarMode
                  ? _LunarWheelPicker(
                      minYear: _minLunarYear,
                      maxYear: _maxLunarYear,
                      year: _lunarYear,
                      month: _lunarMonth,
                      day: _lunarDay,
                      isLeap: _lunarIsLeap,
                      firstDate: widget.firstDate,
                      lastDate: widget.lastDate,
                      today: today,
                      onChanged: ({
                        required int year,
                        required int month,
                        required int day,
                        required bool isLeap,
                      }) {
                        setState(() {
                          _lunarDirty = true;
                          _lunarYear = year;
                          _lunarMonth = month;
                          _lunarDay = day;
                          _lunarIsLeap = isLeap;
                          final solar = lunarToSolar(
                            year,
                            month,
                            lunarDay: day,
                            isLeap: isLeap,
                          );
                          if (solar != null &&
                              !solar.isBefore(widget.firstDate) &&
                              !solar.isAfter(widget.lastDate)) {
                            _start = solar;
                            _end = solar;
                          }
                        });
                      },
                    )
                  : Column(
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
                          _syncLunarFromSolar(today);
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

/// 农历日期三列滚轮选择器（闰月自动内嵌月份列，无需外置闰月开关，实时展示公历对照与越界保护）。
class _LunarWheelPicker extends StatefulWidget {
  const _LunarWheelPicker({
    required this.minYear,
    required this.maxYear,
    required this.year,
    required this.month,
    required this.day,
    required this.isLeap,
    required this.firstDate,
    required this.lastDate,
    required this.today,
    required this.onChanged,
  });

  final int minYear;
  final int maxYear;
  final int year;
  final int month;
  final int day;
  final bool isLeap;
  final DateTime firstDate;
  final DateTime lastDate;
  final DateTime today;
  final void Function({
    required int year,
    required int month,
    required int day,
    required bool isLeap,
  }) onChanged;

  @override
  State<_LunarWheelPicker> createState() => _LunarWheelPickerState();
}

class _LunarWheelPickerState extends State<_LunarWheelPicker> {
  static const double _itemExtent = 38.0;

  late int _year;
  late int _month;
  late int _day;
  late bool _isLeap;

  late final FixedExtentScrollController _yearCtrl;
  late final FixedExtentScrollController _monthCtrl;
  late final FixedExtentScrollController _dayCtrl;

  /// 程序化跳转（如点击「今天」）期间抑制滚轮中间回调，防止竞态打断与多余震动。
  bool _suppressWheelCallbacks = false;

  /// 跳转递增令牌，防止用户连续点击「今天」时旧 Future 覆盖新状态。
  int _jumpToken = 0;

  @override
  void initState() {
    super.initState();
    _year = widget.year.clamp(widget.minYear, widget.maxYear);
    final months = lunarMonthsOfYear(_year);
    var mIdx = months.indexWhere(
      (m) => m.month == widget.month && m.isLeap == widget.isLeap,
    );
    if (mIdx < 0) {
      mIdx = months.indexWhere((m) => m.month == widget.month && !m.isLeap);
    }
    if (mIdx < 0) mIdx = 0;
    _month = months[mIdx].month;
    _isLeap = months[mIdx].isLeap;
    final maxD = _maxDay();
    _day = widget.day.clamp(1, maxD);

    _yearCtrl = FixedExtentScrollController(initialItem: _year - widget.minYear);
    _monthCtrl = FixedExtentScrollController(initialItem: mIdx);
    _dayCtrl = FixedExtentScrollController(initialItem: _day - 1);
  }

  @override
  void dispose() {
    _yearCtrl.dispose();
    _monthCtrl.dispose();
    _dayCtrl.dispose();
    super.dispose();
  }

  int _maxDay() {
    final d = lunarMonthDays(_year, _month, isLeap: _isLeap);
    if (d > 0) return d;
    return lunarMonthDays(_year, _month, isLeap: false).clamp(29, 30);
  }

  /// 在帧末安全同步月份或日期滚轮位置，防止切换年份/大小月后视觉与实际状态错位。
  void _scheduleJump(FixedExtentScrollController ctrl, int targetIndex) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !ctrl.hasClients) return;
      if (ctrl.selectedItem != targetIndex) {
        ctrl.jumpToItem(targetIndex);
      }
    });
  }

  void _emitChange() {
    HapticFeedback.selectionClick();
    widget.onChanged(
      year: _year,
      month: _month,
      day: _day,
      isLeap: _isLeap,
    );
  }

  Future<void> _jumpToTodayLunar() async {
    final todayLunar = solarToLunar(widget.today);
    final nextYear = todayLunar.year.clamp(widget.minYear, widget.maxYear);
    final months = lunarMonthsOfYear(nextYear);
    var mIdx = months.indexWhere(
      (m) => m.month == todayLunar.month && m.isLeap == todayLunar.isLeap,
    );
    if (mIdx < 0) {
      mIdx = months.indexWhere((m) => m.month == todayLunar.month && !m.isLeap);
    }
    if (mIdx < 0) mIdx = 0;
    final nextMonth = months[mIdx].month;
    final nextIsLeap = months[mIdx].isLeap;
    final maxD = lunarMonthDays(nextYear, nextMonth, isLeap: nextIsLeap)
        .clamp(29, 30);
    final nextDay = todayLunar.day.clamp(1, maxD);

    final targetYearIdx = nextYear - widget.minYear;
    final targetDayIdx = nextDay - 1;
    final yearDistance = (targetYearIdx -
            (_yearCtrl.hasClients ? _yearCtrl.selectedItem : targetYearIdx))
        .abs();

    final token = ++_jumpToken;
    _suppressWheelCallbacks = true;

    setState(() {
      _year = nextYear;
      _month = nextMonth;
      _isLeap = nextIsLeap;
      _day = nextDay;
    });

    try {
      final futures = <Future<void>>[];
      if (_yearCtrl.hasClients) {
        if (yearDistance > 12) {
          // 跨度过大时直接跳转，避免长距离滚轮逐格刷屏卡顿
          _yearCtrl.jumpToItem(targetYearIdx);
        } else {
          futures.add(
            _yearCtrl.animateToItem(
              targetYearIdx,
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
            ),
          );
        }
      }
      if (_monthCtrl.hasClients) {
        futures.add(
          _monthCtrl.animateToItem(
            mIdx,
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
          ),
        );
      }
      if (_dayCtrl.hasClients) {
        futures.add(
          _dayCtrl.animateToItem(
            targetDayIdx,
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
          ),
        );
      }
      if (futures.isNotEmpty) {
        await Future.wait(futures);
      }
    } finally {
      if (mounted && token == _jumpToken) {
        if (_yearCtrl.hasClients && _yearCtrl.selectedItem != targetYearIdx) {
          _yearCtrl.jumpToItem(targetYearIdx);
        }
        if (_monthCtrl.hasClients && _monthCtrl.selectedItem != mIdx) {
          _monthCtrl.jumpToItem(mIdx);
        }
        if (_dayCtrl.hasClients && _dayCtrl.selectedItem != targetDayIdx) {
          _dayCtrl.jumpToItem(targetDayIdx);
        }
        _suppressWheelCallbacks = false;
        _emitChange();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final months = lunarMonthsOfYear(_year);
    var selectedMonthIndex = months.indexWhere(
      (m) => m.month == _month && m.isLeap == _isLeap,
    );
    if (selectedMonthIndex < 0) selectedMonthIndex = 0;
    final maxD = _maxDay();
    final displayDay = _day.clamp(1, maxD);

    final solar = lunarToSolar(
      _year,
      _month,
      lunarDay: displayDay,
      isLeap: _isLeap,
    );
    final isOutOfBounds = solar == null ||
        solar.isBefore(widget.firstDate) ||
        solar.isAfter(widget.lastDate);
    final festival = !isOutOfBounds ? solarToLunar(solar).lunarFestival : null;

    final todayInBounds = !widget.today.isBefore(widget.firstDate) &&
        !widget.today.isAfter(widget.lastDate);
    final todayLunar = solarToLunar(widget.today);
    final isTodaySelected = _year == todayLunar.year &&
        _month == todayLunar.month &&
        displayDay == todayLunar.day &&
        _isLeap == todayLunar.isLeap;
    final showTodayBtn = todayInBounds && !isTodaySelected;

    final solarSummary = solar == null
        ? '当前农历日期无法换算为有效公历'
        : (isOutOfBounds
            ? '对应公历 ${formatYmd(solar)} 超出可选范围'
            : '对应公历：${solar.year}年${solar.month}月${solar.day}日 · 周${weekdayCn(solar)}');

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 顶部当前农历展示行与「今天」快捷跳转
        Row(
          children: [
            Text(
              '$_year年 ${LunarDate.monthLabel(_month, isLeap: _isLeap)}${LunarDate.dayLabel(displayDay)}',
              style: displayStyle(
                size: 15.5,
                letterSpacing: 0.3,
                color: t.ink,
              ).copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const Spacer(),
            if (showTodayBtn)
              PressScaleTap(
                onTap: _jumpToTodayLunar,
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
          ],
        ),
        const SizedBox(height: 10),

        // 农历三列滚轮卡片（对齐 pick_datetime.dart 视觉语言）
        Container(
          height: 180,
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: t.lineSoft),
            boxShadow: [
              BoxShadow(
                color: t.isDark
                    ? Colors.black.withValues(alpha: 0.2)
                    : const Color(0x0A2D1B0D),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              // 正中焦糖高光选中条
              Container(
                height: _itemExtent,
                margin: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: t.brandSoft.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: t.brandInk.withValues(alpha: 0.40),
                    width: 1.2,
                  ),
                ),
              ),

              // 上下渐变遮罩虚化
              Positioned.fill(
                child: IgnorePointer(
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          t.surface.withValues(alpha: 0.90),
                          t.surface.withValues(alpha: 0.0),
                          t.surface.withValues(alpha: 0.0),
                          t.surface.withValues(alpha: 0.90),
                        ],
                        stops: const [0.0, 0.26, 0.74, 1.0],
                      ),
                    ),
                  ),
                ),
              ),

              // 年 / 月（含闰月）/ 日 三列滚轮
              Row(
                children: [
                  Expanded(
                    flex: 5,
                    child: ListWheelScrollView.useDelegate(
                      controller: _yearCtrl,
                      itemExtent: _itemExtent,
                      perspective: 0.003,
                      physics: const FixedExtentScrollPhysics(),
                      onSelectedItemChanged: (idx) {
                        if (_suppressWheelCallbacks) return;
                        final nextYear = widget.minYear + idx;
                        final nextMonths = lunarMonthsOfYear(nextYear);
                        var mIdx = nextMonths.indexWhere(
                          (m) => m.month == _month && m.isLeap == _isLeap,
                        );
                        if (mIdx < 0) {
                          mIdx = nextMonths.indexWhere(
                            (m) => m.month == _month && !m.isLeap,
                          );
                        }
                        if (mIdx < 0) mIdx = 0;
                        final targetMonth = nextMonths[mIdx];
                        final nextMaxD = lunarMonthDays(
                          nextYear,
                          targetMonth.month,
                          isLeap: targetMonth.isLeap,
                        ).clamp(29, 30);
                        final nextDay = _day > nextMaxD ? nextMaxD : _day;

                        setState(() {
                          _year = nextYear;
                          _month = targetMonth.month;
                          _isLeap = targetMonth.isLeap;
                          _day = nextDay;
                        });
                        _scheduleJump(_monthCtrl, mIdx);
                        if (_dayCtrl.selectedItem != nextDay - 1) {
                          _scheduleJump(_dayCtrl, nextDay - 1);
                        }
                        _emitChange();
                      },
                      childDelegate: ListWheelChildBuilderDelegate(
                        childCount: widget.maxYear - widget.minYear + 1,
                        builder: (_, i) {
                          final y = widget.minYear + i;
                          final isSelected = y == _year;
                          return Center(
                            child: Text(
                              '$y年',
                              style: TextStyle(
                                fontSize: isSelected ? 17.5 : 14.5,
                                fontWeight: isSelected
                                    ? FontWeight.w800
                                    : FontWeight.w500,
                                color: isSelected ? t.brandInk : t.ink3,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 5,
                    child: ListWheelScrollView.useDelegate(
                      controller: _monthCtrl,
                      itemExtent: _itemExtent,
                      perspective: 0.003,
                      physics: const FixedExtentScrollPhysics(),
                      onSelectedItemChanged: (idx) {
                        if (_suppressWheelCallbacks) return;
                        final curMonths = lunarMonthsOfYear(_year);
                        final safeIdx = idx.clamp(0, curMonths.length - 1);
                        final target = curMonths[safeIdx];
                        final nextMaxD = lunarMonthDays(
                          _year,
                          target.month,
                          isLeap: target.isLeap,
                        ).clamp(29, 30);
                        final clampedDay = _day > nextMaxD ? nextMaxD : _day;
                        setState(() {
                          _month = target.month;
                          _isLeap = target.isLeap;
                          _day = clampedDay;
                        });
                        if (_dayCtrl.selectedItem != clampedDay - 1) {
                          _scheduleJump(_dayCtrl, clampedDay - 1);
                        }
                        _emitChange();
                      },
                      childDelegate: ListWheelChildBuilderDelegate(
                        childCount: months.length,
                        builder: (_, i) {
                          final m = months[i];
                          final isSelected = i == selectedMonthIndex;
                          return Center(
                            child: Text(
                              m.label,
                              style: TextStyle(
                                fontSize: isSelected ? 17.5 : 14.5,
                                fontWeight: isSelected
                                    ? FontWeight.w800
                                    : FontWeight.w500,
                                color: isSelected ? t.brandInk : t.ink3,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 4,
                    child: ListWheelScrollView.useDelegate(
                      controller: _dayCtrl,
                      itemExtent: _itemExtent,
                      perspective: 0.003,
                      physics: const FixedExtentScrollPhysics(),
                      onSelectedItemChanged: (idx) {
                        if (_suppressWheelCallbacks) return;
                        final nextDay = (idx + 1).clamp(1, maxD);
                        setState(() => _day = nextDay);
                        _emitChange();
                      },
                      childDelegate: ListWheelChildBuilderDelegate(
                        childCount: maxD,
                        builder: (_, i) {
                          final isSelected = (i + 1) == displayDay;
                          return Center(
                            child: Text(
                              LunarDate.dayLabel(i + 1),
                              style: TextStyle(
                                fontSize: isSelected ? 17.5 : 14.5,
                                fontWeight: isSelected
                                    ? FontWeight.w800
                                    : FontWeight.w500,
                                color: isSelected ? t.brandInk : t.ink3,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // 对应公历实时对照条 / 越界保护提示
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: isOutOfBounds
                ? t.danger.withValues(alpha: 0.10)
                : t.paperDeep,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isOutOfBounds
                  ? t.danger.withValues(alpha: 0.28)
                  : t.lineSoft,
            ),
          ),
          child: Row(
            children: [
              Icon(
                isOutOfBounds
                    ? LucideIcons.circleAlert
                    : LucideIcons.calendarDays,
                size: 14,
                color: isOutOfBounds ? t.danger : t.brandInk,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  solarSummary,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: isOutOfBounds ? t.danger : t.ink2,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (festival != null) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: t.brandSoft,
                    borderRadius: BorderRadius.circular(PoopRadii.pill),
                  ),
                  child: Text(
                    festival,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: t.brandInk,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
