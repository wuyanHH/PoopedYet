import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../calendar/calendar_math.dart';
import '../../calendar/layout.dart';
import '../../data/database.dart';
import '../../data/queries.dart';
import '../../state/calendar_data.dart';
import '../../state/calendar_view.dart';
import '../../state/settings.dart';
import '../../theme/tokens.dart';
import '../records/backfill_sheet.dart';
import 'calendar_grid.dart';
import 'year_month_picker.dart';

/// 日历卡：头部 + 星期头 + 横向连页网格 + 底部拖动小白条。
///
/// 视觉与交互升级：
///   - 横向翻页采用原生 `PageView.builder`，相邻月/周实时预加载肩并肩推拉衔接，
///     严格裁剪在星期头下方独立视口内，绝不串进头部或星期栏；
///   - 竖向手势专留给底部物理质感小白条（支持上下拖动与点击切换周/月视图）；
///   - 顶部月份与周次标题采用分段数字滚轮切换动画，下拉箭头紧贴标题右侧；
///   - 月份 5/6 行切换与周↔月切换均采用温和高度过渡，零溢出、零跳动。
class CalendarCard extends ConsumerStatefulWidget {
  const CalendarCard({super.key});

  @override
  ConsumerState<CalendarCard> createState() => _CalendarCardState();
}

class _CalendarCardState extends ConsumerState<CalendarCard> {
  DateTime? _lastAnchor;
  CalendarMode? _lastMode;
  int _direction = 1; // 1: next, -1: prev, 0: 模式切换
  bool _modeChanged = false;

  DateTime _anchorOf(CalendarViewState view, WeekStart weekStart) {
    return view.mode == CalendarMode.month
        ? DateTime(view.visibleMonth.year, view.visibleMonth.month)
        : weekDaysOf(view.selectedDate, weekStart).first;
  }

  @override
  void initState() {
    super.initState();
    final initView = ref.read(calendarViewProvider);
    final initWeekStart = ref.read(settingsProvider).weekStart;
    _lastMode = initView.mode;
    _lastAnchor = _anchorOf(initView, initWeekStart);

    // 通过 listenManual 在状态变化阶段更新翻页方向与模式切换标志，消除 build() 副作用
    ref.listenManual<CalendarViewState>(calendarViewProvider, (_, next) {
      final weekStart = ref.read(settingsProvider).weekStart;
      final nextAnchor = _anchorOf(next, weekStart);
      final modeChanged = _lastMode != null && _lastMode != next.mode;
      if (_lastAnchor != null) {
        if (modeChanged) {
          _direction = 0;
        } else if (nextAnchor.isAfter(_lastAnchor!)) {
          _direction = 1;
        } else if (nextAnchor.isBefore(_lastAnchor!)) {
          _direction = -1;
        }
      }
      _modeChanged = modeChanged;
      _lastAnchor = nextAnchor;
      _lastMode = next.mode;
    });
    ref.listenManual<Settings>(
      settingsProvider,
      (_, next) {
        _lastAnchor = _anchorOf(ref.read(calendarViewProvider), next.weekStart);
        _modeChanged = false;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final view = ref.watch(calendarViewProvider);
    final settings = ref.watch(settingsProvider);
    final nav = ref.read(calendarViewProvider.notifier);

    final isMonth = view.mode == CalendarMode.month;
    final weekDays = weekDaysOf(view.selectedDate, settings.weekStart);
    final modeChanged = _modeChanged;

    // 精确计算当前视图网格高度，供外层平滑展开/收起（5行↔6行 / 月↔周）
    final mq = MediaQuery.of(context);
    final scale = effectiveCalendarScale(
      mq.textScaler.scale(1),
      settings.calendarTextSize.scale,
    );
    const badgeRows = 2;
    // 月视图与周视图统一采用紧凑基准高度（默认字号下恰好容纳 2 个屙屎人胶囊），消除周视图额外虚高
    final cellHeight = cellHeightFor(scale, badgeRows: badgeRows);
    final rows = isMonth
        ? monthGridRows(
            view.visibleMonth.year,
            view.visibleMonth.month,
            settings.weekStart,
          )
        : 1;
    final gridHeight = rows * cellHeight + (rows - 1) * 3.0;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(PoopRadii.card),
        border: Border.all(color: t.line, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: t.isDark
                ? Colors.black.withValues(alpha: 0.3)
                : const Color(0x122D1B0D),
            blurRadius: 16,
            spreadRadius: -2,
            offset: const Offset(0, 4),
          ),
          BoxShadow(
            color: t.isDark
                ? Colors.black.withValues(alpha: 0.2)
                : const Color(0x0A2D1B0D),
            blurRadius: 6,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      // 用 hardEdge 而不是 antiAlias：网格四周有内边距，矩形裁剪无多余离屏消耗
      // 收窄左右内边距（10 -> 6），为窄屏日期格释放水平空间防止两位数日期与角标溢出
      clipBehavior: Clip.hardEdge,
      padding: const EdgeInsets.fromLTRB(6, 12, 6, 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 头部：数字滚动日期标题（紧随下拉箭头）与月/周分段控件
          _Header(
            visibleMonth: view.visibleMonth,
            weekDays: weekDays,
            mode: view.mode,
            direction: _direction,
            onTitleTap: () => _openPicker(context, ref),
            onModeChanged: (m) => nav.setMode(m),
          ),
          const SizedBox(height: 10),

          // 星期栏：固定于网格上方，绝不随网格滑动位移
          WeekdayHeader(
            weekStart: settings.weekStart,
            weekendBrandColor: settings.weekendBrandColor,
          ),

          // 日历网格独立裁剪视口：月视图与周视图各自持有独立的 PageController，
          // 切换模式时彼此平滑淡入淡出，彻底隔离 ScrollPosition 冲突与高度溢出
          AnimatedContainer(
            duration: Duration(milliseconds: modeChanged ? 280 : 220),
            curve: const Cubic(0.22, 1.0, 0.36, 1.0),
            height: gridHeight,
            clipBehavior: Clip.hardEdge,
            decoration: const BoxDecoration(),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 240),
              switchInCurve: const Cubic(0.22, 1.0, 0.36, 1.0),
              switchOutCurve: const Cubic(0.22, 1.0, 0.36, 1.0),
              child: _CalendarPager(
                key: ValueKey('pager_${isMonth ? 'm' : 'w'}_${settings.weekStart.name}'),
                isMonth: isMonth,
                weekStart: settings.weekStart,
                visibleMonth: view.visibleMonth,
                weekFirst: weekDays.first,
              ),
            ),
          ),

          // 底部拖动小白条：专职承担周/月模式的垂直拖拽与轻点切换
          _CalendarHandleBar(
            isMonth: isMonth,
            onToggle: () =>
                nav.setMode(isMonth ? CalendarMode.week : CalendarMode.month),
            onDragUp: () {
              if (isMonth) {
                nav.setMode(CalendarMode.week);
              }
            },
            onDragDown: () {
              if (!isMonth) {
                nav.setMode(CalendarMode.month);
              }
            },
          ),
        ],
      ),
    );
  }

  Future<void> _openPicker(BuildContext context, WidgetRef ref) async {
    final view = ref.read(calendarViewProvider);
    final nav = ref.read(calendarViewProvider.notifier);

    if (view.mode == CalendarMode.month) {
      final picked = await showYearMonthPickerSheet(
        context,
        current: view.visibleMonth,
      );
      if (picked != null) {
        nav.goToMonth(picked);
      }
    } else {
      final picked = await showWeekPickerSheet(
        context,
        current: view.selectedDate,
      );
      if (picked != null) {
        nav.goToWeek(picked);
      }
    }
  }
}

/// 独立的日历横向 `PageView.builder` 容器：
/// 月模式、周模式及不同每周起始日通过唯一 Key 各自拥有独立生命周期与 [PageController]，
/// 杜绝切换模式时多个 `PageView` 争抢同一个 `PageController` 导致的错页和异常。
class _CalendarPager extends ConsumerStatefulWidget {
  const _CalendarPager({
    super.key,
    required this.isMonth,
    required this.weekStart,
    required this.visibleMonth,
    required this.weekFirst,
  });

  final bool isMonth;
  final WeekStart weekStart;
  final DateTime visibleMonth;
  final DateTime weekFirst;

  @override
  ConsumerState<_CalendarPager> createState() => _CalendarPagerState();
}

class _CalendarPagerState extends ConsumerState<_CalendarPager> {
  static const int _epochYear = 1900;

  late final PageController _controller;
  late int _currentPage;
  int? _programmaticTargetPage;

  static int _monthPageOf(DateTime month) =>
      (month.year - _epochYear) * 12 + (month.month - 1);

  static DateTime _monthFromPage(int page) {
    final y = _epochYear + page ~/ 12;
    final m = page % 12 + 1;
    return DateTime(y, m);
  }

  static int _weekPageOf(DateTime weekFirst, WeekStart weekStart) {
    final epochWeekStart = weekStartOf(DateTime(_epochYear, 1, 1), weekStart);
    final a = DateTime.utc(weekFirst.year, weekFirst.month, weekFirst.day);
    final b = DateTime.utc(
      epochWeekStart.year,
      epochWeekStart.month,
      epochWeekStart.day,
    );
    return a.difference(b).inDays ~/ 7;
  }

  static DateTime _weekFirstFromPage(int page, WeekStart weekStart) {
    final epochWeekStart = weekStartOf(DateTime(_epochYear, 1, 1), weekStart);
    return addDays(epochWeekStart, page * 7);
  }

  int get _targetPage => widget.isMonth
      ? _monthPageOf(widget.visibleMonth)
      : _weekPageOf(widget.weekFirst, widget.weekStart);

  @override
  void initState() {
    super.initState();
    _currentPage = _targetPage;
    _controller = PageController(initialPage: _currentPage);
  }

  @override
  void didUpdateWidget(covariant _CalendarPager oldWidget) {
    super.didUpdateWidget(oldWidget);
    final target = _targetPage;
    if (target == _currentPage) return;

    final prevPage = _currentPage;
    _currentPage = target;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;

      // 跨度大于 2 页（回到今天/年月选择器）直接定位，否则平滑滚动过去
      if ((target - prevPage).abs() > 2) {
        _programmaticTargetPage = null;
        _controller.jumpToPage(target);
        return;
      }

      final currentDouble = _controller.page;
      if (currentDouble != null && (currentDouble - target).abs() < 0.01) {
        _programmaticTargetPage = null;
        return;
      }

      _programmaticTargetPage = target;
      _controller
          .animateToPage(
            target,
            duration: const Duration(milliseconds: 260),
            curve: const Cubic(0.22, 1.0, 0.36, 1.0),
          )
          .whenComplete(() {
        if (mounted && _programmaticTargetPage == target) {
          _programmaticTargetPage = null;
          // 若程序化翻页中途被用户手势打断拉回旧页，以真实页码校准 _currentPage 并同步状态，杜绝头/页脱节
          if (_controller.hasClients) {
            final actual = _controller.page?.round();
            if (actual != null && actual != _currentPage) {
              _currentPage = actual;
              final nav = ref.read(calendarViewProvider.notifier);
              if (widget.isMonth) {
                nav.goToMonth(_monthFromPage(actual));
              } else {
                final first = _weekFirstFromPage(actual, widget.weekStart);
                nav.goToWeek(WeekRange(first, addDays(first, 6)));
              }
            }
          }
        }
      });
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final nav = ref.read(calendarViewProvider.notifier);

    return PageView.builder(
      controller: _controller,
      physics: const BouncingScrollPhysics(),
      onPageChanged: (newPage) {
        final programmaticTarget = _programmaticTargetPage;
        if (programmaticTarget != null) {
          if (newPage == programmaticTarget) {
            _programmaticTargetPage = null;
          }
          return;
        }
        if (newPage == _currentPage) return;
        _currentPage = newPage;
        HapticFeedback.selectionClick();
        if (widget.isMonth) {
          nav.goToMonth(_monthFromPage(newPage));
        } else {
          final first = _weekFirstFromPage(newPage, widget.weekStart);
          nav.goToWeek(WeekRange(first, addDays(first, 6)));
        }
      },
      itemBuilder: (context, pageIndex) {
        return OverflowBox(
          alignment: Alignment.topCenter,
          minHeight: 0,
          maxHeight: 480,
          child: widget.isMonth
              ? _MonthPage(
                  monthAnchor: _monthFromPage(pageIndex),
                  onSelectDay: (d) => nav.selectDay(d),
                  onLongPressDay: (d) => showBackfillSheet(context, day: d),
                )
              : _WeekPage(
                  weekFirst: _weekFirstFromPage(pageIndex, widget.weekStart),
                  onSelectDay: (d) => nav.selectDay(d),
                  onLongPressDay: (d) => showBackfillSheet(context, day: d),
                ),
        );
      },
    );
  }
}

/// 单个自然月日历页：仅监听自身月份的徽标数据，独立隔离重绘避免邻页滑入掉帧。
class _MonthPage extends ConsumerWidget {
  const _MonthPage({
    required this.monthAnchor,
    required this.onSelectDay,
    required this.onLongPressDay,
  });

  final DateTime monthAnchor;
  final ValueChanged<DateTime> onSelectDay;
  final ValueChanged<DateTime> onLongPressDay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final view = ref.watch(calendarViewProvider);
    final settings = ref.watch(settingsProvider);
    final today = ref.watch(todayProvider);
    final holidays =
        ref.watch(holidaysProvider).value ?? const <String, Holiday>{};
    final badges =
        ref.watch(monthBadgesProvider(monthAnchor)).value ??
            const <String, List<PooperCount>>{};
    final days = monthGridDays(
      monthAnchor.year,
      monthAnchor.month,
      settings.weekStart,
    );

    return RepaintBoundary(
      child: Container(
        color: t.surface,
        child: CalendarGrid(
          days: days,
          monthAnchor: monthAnchor,
          view: view,
          settings: settings,
          badges: badges,
          holidays: holidays,
          today: today,
          weekMode: false,
          onSelectDay: onSelectDay,
          onLongPressDay: onLongPressDay,
        ),
      ),
    );
  }
}

/// 单个周历页：仅监听自身所在周的徽标数据。
class _WeekPage extends ConsumerWidget {
  const _WeekPage({
    required this.weekFirst,
    required this.onSelectDay,
    required this.onLongPressDay,
  });

  final DateTime weekFirst;
  final ValueChanged<DateTime> onSelectDay;
  final ValueChanged<DateTime> onLongPressDay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final view = ref.watch(calendarViewProvider);
    final settings = ref.watch(settingsProvider);
    final today = ref.watch(todayProvider);
    final holidays =
        ref.watch(holidaysProvider).value ?? const <String, Holiday>{};
    final badges =
        ref.watch(weekBadgesProvider(weekFirst)).value ??
            const <String, List<PooperCount>>{};
    final days = List<DateTime>.generate(
      7,
      (i) => addDays(weekFirst, i),
      growable: false,
    );

    return RepaintBoundary(
      child: Container(
        color: t.surface,
        child: CalendarGrid(
          days: days,
          monthAnchor: null,
          view: view,
          settings: settings,
          badges: badges,
          holidays: holidays,
          today: today,
          weekMode: true,
          onSelectDay: onSelectDay,
          onLongPressDay: onLongPressDay,
        ),
      ),
    );
  }
}

/// 日历卡片底部控制栏：
/// - 正中保持物理质感微把手，支持垂直轻拖上下折叠/展开与轻点切换。
class _CalendarHandleBar extends StatefulWidget {
  const _CalendarHandleBar({
    required this.isMonth,
    required this.onToggle,
    required this.onDragUp,
    required this.onDragDown,
  });

  final bool isMonth;
  final VoidCallback onToggle;
  final VoidCallback onDragUp;
  final VoidCallback onDragDown;

  @override
  State<_CalendarHandleBar> createState() => _CalendarHandleBarState();
}

class _CalendarHandleBarState extends State<_CalendarHandleBar> {
  double _dragOffset = 0.0;
  bool _isHoveredOrPressed = false;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onToggle,
      onVerticalDragStart: (_) {
        setState(() {
          _isHoveredOrPressed = true;
          _dragOffset = 0.0;
        });
      },
      onVerticalDragUpdate: (d) {
        setState(() {
          _dragOffset = (_dragOffset + d.delta.dy * 0.38).clamp(-6.0, 6.0);
        });
      },
      onVerticalDragEnd: (d) {
        final vy = d.velocity.pixelsPerSecond.dy;
        if (_dragOffset < -2.5 || vy < -80) {
          HapticFeedback.mediumImpact();
          widget.onDragUp();
        } else if (_dragOffset > 2.5 || vy > 80) {
          HapticFeedback.mediumImpact();
          widget.onDragDown();
        } else {
          if (_dragOffset.abs() < 2.0 && vy.abs() < 100) {
            HapticFeedback.mediumImpact();
            widget.onToggle();
          }
        }
        setState(() {
          _dragOffset = 0.0;
          _isHoveredOrPressed = false;
        });
      },
      onVerticalDragCancel: () {
        setState(() {
          _dragOffset = 0.0;
          _isHoveredOrPressed = false;
        });
      },
      child: Tooltip(
        message: '轻点或上下拖拽：切换周/月模式',
        preferBelow: false,
        verticalOffset: 16,
        waitDuration: const Duration(milliseconds: 250),
        triggerMode: TooltipTriggerMode.longPress,
        child: SizedBox(
          width: double.infinity,
          height: 20,
          child: Center(
            child: Transform.translate(
              offset: Offset(0, _dragOffset),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                curve: Curves.easeOutCubic,
                width: _isHoveredOrPressed ? 40 : 32,
                height: _isHoveredOrPressed ? 3.8 : 3.0,
                decoration: BoxDecoration(
                  color: _isHoveredOrPressed
                      ? t.brandInk.withValues(alpha: 0.7)
                      : t.line.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(PoopRadii.pill),
                  boxShadow: [
                    BoxShadow(
                      color: t.isDark
                          ? Colors.black.withValues(alpha: 0.25)
                          : const Color(0x1F2D1B0D),
                      blurRadius: _isHoveredOrPressed ? 3.0 : 1.5,
                      offset: const Offset(0, 0.8),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.visibleMonth,
    required this.weekDays,
    required this.mode,
    required this.direction,
    required this.onTitleTap,
    required this.onModeChanged,
  });

  final DateTime visibleMonth;
  final List<DateTime> weekDays;
  final CalendarMode mode;
  final int direction;
  final VoidCallback onTitleTap;
  final ValueChanged<CalendarMode> onModeChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final isMonth = mode == CalendarMode.month;

    final first = weekDays.first;
    final last = weekDays.last;
    final wNum = weekNumberOfRow(weekDays);

    final semanticTitle = isMonth
        ? '${visibleMonth.year}年${visibleMonth.month}月'
        : '第 $wNum 周 · ${first.month}月${first.day}日–'
            '${first.month == last.month ? '' : '${last.month}月'}${last.day}日';

    return Row(
      children: [
        // 标题区：外层 Align 紧缩包裹，保证下拉箭头紧贴日期文字右侧而不漂移到最右端
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: Tooltip(
              message: isMonth ? '点击切换年份与月份' : '点击切换周次',
              preferBelow: true,
              verticalOffset: 20,
              waitDuration: const Duration(milliseconds: 200),
              triggerMode: TooltipTriggerMode.longPress,
              child: Semantics(
                label: semanticTitle,
                button: true,
                child: InkWell(
                  onTap: onTitleTap,
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: SizedBox(
                            height: 26,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 220),
                              switchInCurve: Curves.easeOutCubic,
                              switchOutCurve: Curves.easeInCubic,
                              layoutBuilder: (currentChild, previousChildren) {
                                return Stack(
                                  alignment: Alignment.centerLeft,
                                  children: [
                                    ...previousChildren,
                                    ?currentChild,
                                  ],
                                );
                              },
                              child: isMonth
                                  ? _MonthRollingTitle(
                                      key: const ValueKey('mode_month'),
                                      year: visibleMonth.year,
                                      month: visibleMonth.month,
                                      direction: direction,
                                      style: displayStyle(
                                        size: 18.5,
                                        letterSpacing: 0.4,
                                        color: t.ink,
                                      ).copyWith(
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    )
                                  : _WeekRollingTitle(
                                      key: const ValueKey('mode_week'),
                                      weekNum: wNum,
                                      first: first,
                                      last: last,
                                      direction: direction,
                                      style: displayStyle(
                                        size: 15.5,
                                        letterSpacing: 0.2,
                                        color: t.ink,
                                      ).copyWith(
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                            ),
                            ),
                          ),
                        ),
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
            ),
          ),
        ),
        const SizedBox(width: 8),
        // 月/周 分段控件
        _ModeSwitch(mode: mode, onChanged: onModeChanged),
      ],
    );
  }
}

/// 月视图滚轮标题：`[year]年[month]月`，静态汉字纹丝不动，只有变化数字垂直滚动。
class _MonthRollingTitle extends StatelessWidget {
  const _MonthRollingTitle({
    super.key,
    required this.year,
    required this.month,
    required this.direction,
    required this.style,
  });

  final int year;
  final int month;
  final int direction;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        _RollingNumberText(
          value: year,
          direction: direction,
          style: style,
        ),
        Text('年', style: style),
        _RollingNumberText(
          value: month,
          direction: direction,
          style: style,
        ),
        Text('月', style: style),
      ],
    );
  }
}

/// 周视图滚轮标题：`第 [wNum] 周 · [m1]月[d1]日–([m2]月)[d2]日`，仅变化数字独立滚轮切换。
class _WeekRollingTitle extends StatelessWidget {
  const _WeekRollingTitle({
    super.key,
    required this.weekNum,
    required this.first,
    required this.last,
    required this.direction,
    required this.style,
  });

  final int weekNum;
  final DateTime first;
  final DateTime last;
  final int direction;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final crossMonth = first.month != last.month;

    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text('第 ', style: style),
          _RollingNumberText(
            value: weekNum,
            direction: direction,
            style: style,
          ),
          Text(' 周 · ', style: style),
          _RollingNumberText(
            value: first.month,
            direction: direction,
            style: style,
          ),
          Text('月', style: style),
          _RollingNumberText(
            value: first.day,
            direction: direction,
            style: style,
          ),
          Text('日–', style: style),
          if (crossMonth) ...[
            _RollingNumberText(
              value: last.month,
              direction: direction,
              style: style,
            ),
            Text('月', style: style),
          ],
          _RollingNumberText(
            value: last.day,
            direction: direction,
            style: style,
          ),
          Text('日', style: style),
        ],
      ),
    );
  }
}

/// 机械翻页计数器组件（Odometer Counter 质感）：
///
/// - 将数字按字符拆分为独立的等宽数字槽位（[_RollingDigitSlot]），
///   翻页时仅变化的数位垂直同步滚入/滚出，未变化的数位与汉字静态锚定；
/// - 彻底去除 `AnimatedSize` 导致的整行左右微晃与 `FittedBox` 缩放抖动；
/// - `direction > 0`（下一月/下一周）：新数字从下方顶入，旧数字同步向上滑出；
/// - `direction < 0`（上一月/上一周）：新数字从上方压入，旧数字同步向下滑出。
class _RollingNumberText extends StatelessWidget {
  const _RollingNumberText({
    required this.value,
    required this.direction,
    required this.style,
  });

  final int value;
  final int direction;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final text = '$value';
    final dir = direction == 0 ? 1 : direction;
    // 基于字体字号与当前系统文字缩放倍率动态估算单数字等宽槽位宽度，防止大字号下 ClipRect 裁切数字两侧
    final fontSize = style.fontSize ?? 16.0;
    final scaledSize = MediaQuery.textScalerOf(context).scale(fontSize);
    final digitWidth = scaledSize * 0.62;

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        for (var i = 0; i < text.length; i++)
          _RollingDigitSlot(
            // 从右向左绑定数位索引（个位=0、十位=1...），位数变化时十/个位依然精准对应
            key: ValueKey('digit_pos_${text.length - 1 - i}'),
            char: text[i],
            direction: dir,
            width: digitWidth,
            style: style,
          ),
      ],
    );
  }
}

/// 单个数位独立垂直翻页槽位：使用单一正向 [AnimationController] 同步驱动新旧字符，
/// 消除 [AnimatedSwitcher] 反向曲线不对称带来的跳变与闪动。
class _RollingDigitSlot extends StatefulWidget {
  const _RollingDigitSlot({
    super.key,
    required this.char,
    required this.direction,
    required this.width,
    required this.style,
  });

  final String char;
  final int direction;
  final double width;
  final TextStyle style;

  @override
  State<_RollingDigitSlot> createState() => _RollingDigitSlotState();
}

class _RollingDigitSlotState extends State<_RollingDigitSlot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
  );
  late final Animation<double> _curved = CurvedAnimation(
    parent: _controller,
    curve: const Cubic(0.22, 1.0, 0.36, 1.0),
  );

  late String _currentChar;
  String? _previousChar;
  int _animDir = 1;

  @override
  void initState() {
    super.initState();
    _currentChar = widget.char;
    _animDir = widget.direction;
    _controller.value = 1.0;
  }

  @override
  void didUpdateWidget(covariant _RollingDigitSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.char != _currentChar) {
      _previousChar = _currentChar;
      _currentChar = widget.char;
      _animDir = widget.direction == 0 ? 1 : widget.direction;
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: SizedBox(
        width: widget.width,
        child: AnimatedBuilder(
          animation: _curved,
          builder: (context, _) {
            final t = _curved.value;
            final showPrev = _previousChar != null && t < 0.999;

            return Stack(
              alignment: Alignment.center,
              children: [
                if (showPrev)
                  FractionalTranslation(
                    translation: Offset(0, -_animDir * t),
                    child: Opacity(
                      opacity: (1.0 - t * 1.15).clamp(0.0, 1.0),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Text(
                          _previousChar!,
                          style: widget.style,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ),
                FractionalTranslation(
                  translation: Offset(0, _animDir * (1.0 - t)),
                  child: Opacity(
                    opacity: showPrev ? (t * 1.25).clamp(0.0, 1.0) : 1.0,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(
                        _currentChar,
                        style: widget.style,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// 月 / 周 分段控件。
class _ModeSwitch extends StatelessWidget {
  const _ModeSwitch({required this.mode, required this.onChanged});

  final CalendarMode mode;
  final ValueChanged<CalendarMode> onChanged;

  static const double _itemWidth = 35.0;
  static const double _itemHeight = 25.0;
  static const double _padding = 2.5;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final isMonth = mode == CalendarMode.month;

    return Container(
      width: _itemWidth * 2 + _padding * 2,
      height: _itemHeight + _padding * 2,
      padding: const EdgeInsets.all(_padding),
      decoration: BoxDecoration(
        color: t.paperDeep,
        borderRadius: BorderRadius.circular(PoopRadii.pill),
      ),
      child: Stack(
        children: [
          // 丝滑物理平移的指示器胶囊滑块
          AnimatedAlign(
            duration: PoopMotions.switchDuration,
            curve: PoopMotions.switchCurve,
            alignment: isMonth ? Alignment.centerLeft : Alignment.centerRight,
            child: Container(
              width: _itemWidth,
              height: _itemHeight,
              decoration: BoxDecoration(
                gradient: t.brandGradient,
                borderRadius: BorderRadius.circular(PoopRadii.pill),
                boxShadow: t.brandShadow,
              ),
            ),
          ),
          // 上层点击与文字层
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _ModeSwitchItem(
                label: '月',
                selected: isMonth,
                width: _itemWidth,
                height: _itemHeight,
                onTap: () => onChanged(CalendarMode.month),
              ),
              _ModeSwitchItem(
                label: '周',
                selected: !isMonth,
                width: _itemWidth,
                height: _itemHeight,
                onTap: () => onChanged(CalendarMode.week),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ModeSwitchItem extends StatelessWidget {
  const _ModeSwitchItem({
    required this.label,
    required this.selected,
    required this.width,
    required this.height,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final double width;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tooltipText = label == '月' ? '切换为月历视图' : '切换为周历视图';

    return Tooltip(
      message: tooltipText,
      preferBelow: true,
      verticalOffset: 20,
      waitDuration: const Duration(milliseconds: 250),
      triggerMode: TooltipTriggerMode.longPress,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: SizedBox(
          width: width,
          height: height,
          child: Center(
            child: AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
                color: selected ? Colors.white : t.ink3,
              ),
              child: Text(label),
            ),
          ),
        ),
      ),
    );
  }
}
