import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../calendar/calendar_math.dart';
import '../../calendar/lunar_calendar.dart';
import '../../data/database.dart';
import '../../providers.dart';
import '../../state/calendar_data.dart';
import '../../state/calendar_view.dart';
import '../../state/settings.dart';
import '../../state/time_journal.dart';
import '../../theme/tokens.dart';
import '../calendar/swipe_to_navigate.dart';
import '../time_journal/time_entry_detail_page.dart';
import '../widgets/brand_widgets.dart';
import '../widgets/manual_sync_helper.dart';
import '../widgets/smooth_page_route.dart';
import 'backfill_sheet.dart';
import 'create_record_sheet.dart';
import 'record_card.dart';
import 'record_card_actions.dart';

/// 日期栏 + 选中日期的记录列表。
///
/// 视觉与交互升级：
///   - 支持右滑卡片快速补充便签、左滑卡片快速结束打卡或删除记录
///   - 在日期栏、空状态与列表空白处支持左右滑动切换前一天 / 后一天，并联动同步日历
///   - 空状态优化，动效更顺滑
class DaySection extends ConsumerStatefulWidget {
  const DaySection({super.key, required this.onTapRecord});

  final void Function(String recordId) onTapRecord;

  @override
  ConsumerState<DaySection> createState() => _DaySectionState();
}

class _DaySectionState extends ConsumerState<DaySection> {
  final ValueNotifier<Offset> _swipeOffset = ValueNotifier(Offset.zero);

  /// 记录上一次渲染的日期，用于对比新旧日期并确定翻页滑入方向：
  /// `1` = 向后一天/下一月（新页从右向左滑入），`-1` = 向前一天/上一月（新页从左向右滑入）。
  late DateTime _lastDay;
  int _pageDirection = 1;

  DateTime _normalizeDay(DateTime d) => DateTime(d.year, d.month, d.day);

  @override
  void initState() {
    super.initState();
    _lastDay = _normalizeDay(ref.read(calendarViewProvider).selectedDate);
    // 通过 listenManual 在状态变化时同步记录翻页方向，彻底消除 build() 内的字段写入副作用
    ref.listenManual<CalendarViewState>(calendarViewProvider, (_, next) {
      final nextDay = _normalizeDay(next.selectedDate);
      if (!isSameDay(nextDay, _lastDay)) {
        _pageDirection = nextDay.isAfter(_lastDay) ? 1 : -1;
        _lastDay = nextDay;
      }
    });
  }

  @override
  void dispose() {
    _swipeOffset.dispose();
    super.dispose();
  }

  void _shiftDay(int deltaDays) {
    final currentDay = ref.read(calendarViewProvider).selectedDate;
    HapticFeedback.selectionClick();
    // 切换触发瞬间清零残留拖拽偏移，避免复位平移与新页推入动画叠加抖动
    _swipeOffset.value = Offset.zero;
    ref.read(calendarViewProvider.notifier).selectDay(
          addDays(currentDay, deltaDays),
          syncMonth: true,
        );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final view = ref.watch(calendarViewProvider);
    final today = ref.watch(todayProvider);
    final day = _normalizeDay(view.selectedDate);
    final isToday = isSameDay(day, today);

    final recordsAsync = ref.watch(dayRecordsProvider(day));
    final records = recordsAsync.value ?? const [];
    final db = ref.read(databaseProvider);
    final renderNow = DateTime.now();

    // 农历计算与法定节假日读取
    final lunar = solarToLunar(day);
    final holidays =
        ref.watch(holidaysProvider).value ?? const <String, Holiday>{};
    final holiday = holidays[dayKey(day)];
    final showTimeOnCal =
        ref.watch(settingsProvider.select((s) => s.showTimeJournalOnCalendar));
    final dayMarkers = showTimeOnCal
        ? ref.watch(dayTimeMarkersProvider(day))
        : const [];

    final dayPageKey = ValueKey(
      'day_page_${day.year}_${day.month}_${day.day}',
    );
    final dir = _pageDirection;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 顶部日期栏固定锚定在列表上方，不随下方列表左右滑动而位移
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // 左侧信息区：公历日期 + 星期 + 今天标记 + 农历 + 节假日休/班
              // 采用 FittedBox(scaleDown) 严格锁定为单行自适应缩放，彻底杜绝向下换行折行！
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      // 1. 公历大字
                      Text(
                        '${day.month}月${day.day}日',
                        style: displayStyle(
                          size: 17.5,
                          letterSpacing: 0.4,
                          color: t.ink,
                        ),
                      ),
                      const SizedBox(width: 6),

                      // 2. 星期
                      Text(
                        '周${weekdayCn(day)}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: t.ink2,
                        ),
                      ),

                      // 3. 今天徽章
                      if (isToday) ...[
                        const SizedBox(width: 5),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: t.brandSoft,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            '今天',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: t.brandInk,
                            ),
                          ),
                        ),
                      ],

                      const SizedBox(width: 6),
                      // 细圆点分隔符
                      Container(
                        width: 3,
                        height: 3,
                        decoration: BoxDecoration(
                          color: t.ink4,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),

                      // 4. 农历月日 / 传统节日
                      Text(
                        lunar.displayName,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: t.ink3,
                        ),
                      ),

                      // 5. 法定节假日标签与休/班胶囊（无缝一体式分色徽章，圆角与高度完全贴合）
                      if (holiday != null) ...[
                        const SizedBox(width: 6),
                        _HolidayPill(holiday: holiday),
                      ],
                    ],
                  ),
                ),
              ),

              const SizedBox(width: 8),

              // 右侧：当天纪念日轻量胶囊（如有）+ 打卡次数统计胶囊
              if (dayMarkers.isNotEmpty) ...[
                GestureDetector(
                  onTap: () => Navigator.of(context).push(
                    smoothPageRoute(
                      TimeEntryDetailPage(entryId: dayMarkers.first.entry.id),
                    ),
                  ),
                  child: Container(
                    margin: const EdgeInsets.only(right: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: t.brandSoft,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(LucideIcons.heart, size: 10, color: t.brandInk),
                        const SizedBox(width: 4),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 96),
                          child: Text(
                            dayMarkers.first.shortBadge,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: t.brandInk,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              _CountPill(count: records.length),
            ],
          ),
        ),
        Expanded(
          // 仅对下方的记录列表 / 空状态区域启用左右滑动切日，避免顶部日期栏一并漂移；
          // 使用 DragStartBehavior.down 并提高切换门槛，防止垂直滚动列表时误触切天。
          child: SwipeToNavigate(
            dragStartBehavior: DragStartBehavior.down,
            dragOffsetNotifier: _swipeOffset,
            distanceThreshold: 112,
            velocityThreshold: 780,
            minFlingDistance: 48,
            onPrev: ({required bool isVertical}) => _shiftDay(-1),
            onNext: ({required bool isVertical}) => _shiftDay(1),
            child: ClipRect(
              child: ValueListenableBuilder<Offset>(
                valueListenable: _swipeOffset,
                builder: (context, offset, child) {
                  return Transform.translate(
                    // 轻柔的 0.25 阻尼水平微偏移提示，不与内层卡片大滑抽屉混淆
                    offset: Offset(offset.dx * 0.25, 0),
                    child: child,
                  );
                },
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  reverseDuration: const Duration(milliseconds: 180),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  layoutBuilder: (currentChild, previousChildren) {
                    return Stack(
                      fit: StackFit.expand,
                      alignment: Alignment.topCenter,
                      children: [
                        ...previousChildren,
                        ?currentChild,
                      ],
                    );
                  },
                  transitionBuilder: (child, animation) {
                    final isIncoming = child.key == dayPageKey;
                    final offsetTween = isIncoming
                        ? Tween<Offset>(
                            begin: Offset(dir * 0.28, 0),
                            end: Offset.zero,
                          )
                        : Tween<Offset>(
                            begin: Offset(-dir * 0.20, 0),
                            end: Offset.zero,
                          );
                    return IgnorePointer(
                      ignoring: !isIncoming,
                      child: SlideTransition(
                        position: offsetTween.animate(animation),
                        child: FadeTransition(
                          opacity: animation,
                          child: child,
                        ),
                      ),
                    );
                  },
                  child: RepaintBoundary(
                    key: dayPageKey,
                    child: recordsAsync.isLoading && records.isEmpty
                        ? const SizedBox.shrink()
                        : records.isEmpty
                            ? RefreshIndicator(
                                color: t.brandFill,
                                backgroundColor: t.surface,
                                onRefresh: () =>
                                    triggerManualRefreshAndSync(context, ref),
                                child: _EmptyDay(
                                  key: const ValueKey('empty_day'),
                                  isToday: isToday,
                                ),
                              )
                            : RefreshIndicator(
                                color: t.brandFill,
                                backgroundColor: t.surface,
                                onRefresh: () =>
                                    triggerManualRefreshAndSync(context, ref),
                                child: ListView.builder(
                                  key: ValueKey(
                                    'list_${day.year}_${day.month}_${day.day}',
                                  ),
                                scrollCacheExtent:
                                    const ScrollCacheExtent.pixels(400.0),
                                physics: const AlwaysScrollableScrollPhysics(
                                  parent: BouncingScrollPhysics(),
                                ),
                                padding: EdgeInsets.fromLTRB(
                                  14,
                                  0,
                                  14,
                                  // 每张卡片已自带 10px bottomSpacing，此处相应减少 10px 保持底部总留白不变
                                  86 + MediaQuery.paddingOf(context).bottom,
                                ),
                                itemCount: records.length,
                                addRepaintBoundaries: false,
                                itemBuilder: (_, i) {
                                  final item = records[i];
                                  final r = item.record;
                                  return RepaintBoundary(
                                    key: ValueKey('card_boundary_${r.id}'),
                                    child: RecordCard(
                                      key: ValueKey('record_card_${r.id}'),
                                      detail: item,
                                      now: renderNow,
                                      liveTick: true,
                                      bottomSpacing: 10.0,
                                      onTap: () => widget.onTapRecord(r.id),
                                      onAddNote: () => widget.onTapRecord(r.id),
                                      onQuickEnd: (r.endedAt == null &&
                                              !r.endUnknown)
                                          ? () => quickEndRecordWithUndo(
                                                context: context,
                                                ref: ref,
                                                db: db,
                                                detail: item,
                                                haptic: true,
                                              )
                                          : null,
                                      onDelete: () => deleteRecordWithUndo(
                                        context: context,
                                        ref: ref,
                                        db: db,
                                        detail: item,
                                        haptic: true,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 日期栏法定节假日无缝一体式分色标签。
class _HolidayPill extends StatelessWidget {
  const _HolidayPill({required this.holiday});

  final Holiday holiday;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final accent = holiday.isOffDay ? t.off : t.work;
    final soft = holiday.isOffDay ? t.offSoft : t.workSoft;
    final hasName = holiday.name != null && holiday.name!.isNotEmpty;
    const radius = 5.0;

    // 统一关闭字体上下默认额外留白，确保 Android Noto Sans CJK 中文小字号像素级垂直居中
    const evenBehavior = TextHeightBehavior(
      applyHeightToFirstAscent: false,
      applyHeightToLastDescent: false,
      leadingDistribution: TextLeadingDistribution.even,
    );

    // 使用 ClipRRect + Stack 底层均匀描边 + 上层左侧实心块全高覆盖：
    // 1) 左侧「休/班」实心块采用 minWidth: 18 + 等距 padding，呈 1:1 近似正方形小方印；
    // 2) 左右两侧文字统一通过 StrutStyle(forceStrutHeight: true) 实现严格垂直居中；
    // 3) 底层使用四边均匀 Border 配合 BorderRadius，避免 Flutter 非均匀边框断言。
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: IntrinsicHeight(
        child: Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: soft,
                  borderRadius: BorderRadius.circular(radius),
                  border: Border.all(
                    color: accent.withValues(alpha: t.isDark ? 0.48 : 0.36),
                    width: 0.9,
                  ),
                ),
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 18),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 3.5,
                      vertical: 3.5,
                    ),
                    color: accent,
                    alignment: Alignment.center,
                    child: Text(
                      holiday.isOffDay ? '休' : '班',
                      strutStyle: const StrutStyle(
                        fontSize: 10.0,
                        height: 1.0,
                        leading: 0,
                        forceStrutHeight: true,
                      ),
                      textHeightBehavior: evenBehavior,
                      style: const TextStyle(
                        fontSize: 10.0,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        height: 1.0,
                      ),
                    ),
                  ),
                ),
                if (hasName)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(5.5, 3.5, 6.5, 3.5),
                    child: Center(
                      child: Text(
                        holiday.name!,
                        strutStyle: const StrutStyle(
                          fontSize: 10.5,
                          height: 1.0,
                          leading: 0,
                          forceStrutHeight: true,
                        ),
                        textHeightBehavior: evenBehavior,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: accent,
                          height: 1.0,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CountPill extends StatelessWidget {
  const _CountPill({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: t.brandSoft,
        borderRadius: BorderRadius.circular(PoopRadii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(LucideIcons.chartColumn, size: 12, color: t.brandInk),
          const SizedBox(width: 4),
          Text(
            '共 $count 次',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: t.brandInk,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyDay extends StatelessWidget {
  const _EmptyDay({super.key, required this.isToday});

  final bool isToday;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final bottomPadding = 72.0 + MediaQuery.paddingOf(context).bottom;

    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Align(
            // 适度居中偏上排列，并留出底部安全避让间距，彻底防止被右下角「现在开屙」主按钮遮挡
            alignment: const Alignment(0, -0.28),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (isToday) {
                  showCreateRecordSheet(context);
                } else {
                  showBackfillSheet(context);
                }
              },
              child: Padding(
                padding: EdgeInsets.fromLTRB(28, 12, 28, bottomPadding * 0.4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // 空白状态核心品牌插画（单一来源，全工程自动同步）
                    const BrandEmptyStateIllustration(size: 84),
                    const SizedBox(height: 12),
                    Text(
                      isToday ? '今天还没有便便打卡' : '这一天没有记录',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: t.ink,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      isToday
                          ? '随时点击右下角开启一次新记录'
                          : '长按上方日历格或轻触此处可快速补录',
                      style: TextStyle(
                        fontSize: 12,
                        color: t.ink3,
                        height: 1.4,
                      ),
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
