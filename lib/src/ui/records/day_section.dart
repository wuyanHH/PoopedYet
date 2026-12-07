import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../calendar/calendar_math.dart';
import '../../calendar/lunar_calendar.dart';
import '../../data/database.dart';
import '../../data/record_actions.dart';
import '../../domain/record_state.dart';
import '../../providers.dart';
import '../../state/calendar_data.dart';
import '../../state/calendar_view.dart';
import '../../state/data_refresh.dart';
import '../../state/sync_state.dart';
import '../../theme/tokens.dart';
import '../calendar/swipe_to_navigate.dart';
import '../widgets/app_notice.dart';
import '../widgets/brand_widgets.dart';
import '../widgets/manual_sync_helper.dart';
import '../widgets/undo_snack_bar.dart';
import 'active_minute_ticker.dart';
import 'backfill_sheet.dart';
import 'create_record_sheet.dart';
import 'record_card.dart';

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

    // 仅在自然天发生变化时更新翻页方向；同一天内新增/完成/删除记录不改 Key，零额外重绘
    if (!isSameDay(day, _lastDay)) {
      _pageDirection = day.isAfter(_lastDay) ? 1 : -1;
      _lastDay = day;
    }

    final recordsAsync = ref.watch(dayRecordsProvider(day));
    final records = recordsAsync.value ?? const [];
    final db = ref.read(databaseProvider);
    final checkNow = DateTime.now();
    final hasActiveRecord = records.any(
      (d) => recordStateOf(d.record, now: checkNow) == RecordState.active,
    );

    // 农历计算与法定节假日读取
    final lunar = solarToLunar(day);
    final holidays =
        ref.watch(holidaysProvider).value ?? const <String, Holiday>{};
    final holiday = holidays[dayKey(day)];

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
                        '周${_weekdayCn(day)}',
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

                      // 5. 法定节假日标签与休/班胶囊
                      if (holiday != null) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4.5,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: holiday.isOffDay ? t.offSoft : t.workSoft,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: (holiday.isOffDay ? t.off : t.work)
                                  .withValues(alpha: 0.35),
                              width: 0.8,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 3,
                                  vertical: 0.5,
                                ),
                                decoration: BoxDecoration(
                                  color: holiday.isOffDay ? t.off : t.work,
                                  borderRadius: BorderRadius.circular(2.5),
                                ),
                                child: Text(
                                  holiday.isOffDay ? '休' : '班',
                                  style: const TextStyle(
                                    fontSize: 8.5,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                    height: 1.1,
                                  ),
                                ),
                              ),
                              if (holiday.name != null &&
                                  holiday.name!.isNotEmpty) ...[
                                const SizedBox(width: 3),
                                Text(
                                  holiday.name!,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: holiday.isOffDay ? t.off : t.work,
                                    height: 1.1,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              const SizedBox(width: 8),

              // 右侧：打卡次数统计胶囊（列表上方的回到今天按钮已收敛至主页全局悬浮按钮）
              _CountPill(count: records.length),
            ],
          ),
        ),
        Expanded(
          // 仅对下方的记录列表 / 空状态区域启用左右滑动切日，避免顶部日期栏一并漂移；
          // 使用 DragStartBehavior.down 并提高切换门槛，防止垂直滚动列表时误触切天。
          child: SwipeToNavigate(
            allowVertical: false,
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
                                child: ActiveMinuteTicker(
                                  hasActive: hasActiveRecord,
                                  builder: (context, now) => ListView.separated(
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
                                  96 + MediaQuery.paddingOf(context).bottom,
                                ),
                                itemCount: records.length,
                                addRepaintBoundaries: false,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 10),
                                itemBuilder: (_, i) {
                                  final item = records[i];
                                  final r = item.record;
                                  return RepaintBoundary(
                                    key: ValueKey('card_boundary_${r.id}'),
                                    child: RecordCard(
                                      key: ValueKey('record_card_${r.id}'),
                                      detail: item,
                                      now: now,
                                      onTap: () => widget.onTapRecord(r.id),
                                      onAddNote: () => widget.onTapRecord(r.id),
                                      onQuickEnd: (r.endedAt == null &&
                                              !r.endUnknown)
                                          ? () async {
                                              unawaited(
                                                  HapticFeedback.mediumImpact());
                                              final endedAt = DateTime.now();
                                              final backupItem = item;
                                              final container = ProviderScope.containerOf(
                                                context,
                                                listen: false,
                                              );
                                              await db.endPoop(r.id,
                                                  at: endedAt);
                                              container
                                                  .read(autoSyncCoordinatorProvider)
                                                  .requestImmediatePush('完成打卡');
                                              if (context.mounted) _refresh(ref);
                                              if (context.mounted) {
                                                final mins = minutesBetween(
                                                    r.startedAt, endedAt);
                                                final durStr = formatDuration(
                                                    Duration(minutes: mins));
                                                showUndoSnackBar(
                                                  context,
                                                  tone: AppNoticeTone.success,
                                                  icon: LucideIcons.check,
                                                  title:
                                                      '${item.pooper.name} 已结束打卡（结束时间 ${hhmm(endedAt)}）',
                                                  subtitle:
                                                      '本次打卡历时约 $durStr · 如需恢复可点击撤销',
                                                  onUndo: () async {
                                                    unawaited(HapticFeedback
                                                        .lightImpact());
                                                    await db.restoreRecord(
                                                        backupItem);
                                                    invalidateAllRecordProviders(
                                                      container,
                                                      recordId: r.id,
                                                    );
                                                  },
                                                );
                                              }
                                            }
                                          : null,
                                      onDelete: () async {
                                        unawaited(HapticFeedback.heavyImpact());
                                        final backupItem = item;
                                        final container = ProviderScope.containerOf(
                                          context,
                                          listen: false,
                                        );
                                        await db.deleteRecord(r.id);
                                        if (context.mounted) _refresh(ref);
                                        if (context.mounted) {
                                          showUndoSnackBar(
                                            context,
                                            title:
                                                '已删除 ${item.pooper.name} 的打卡记录',
                                            subtitle: item.notes.isNotEmpty
                                                ? '含 ${item.notes.length} 条备注 · 点击右侧可撤销'
                                                : '若为误触，可立即恢复此记录',
                                            onUndo: () async {
                                              unawaited(
                                                  HapticFeedback.lightImpact());
                                              await db
                                                  .restoreRecord(backupItem);
                                              invalidateAllRecordProviders(
                                                container,
                                                recordId: r.id,
                                              );
                                            },
                                          );
                                        }
                                      },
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
        ),
      ],
    );
  }

  void _refresh(WidgetRef ref) {
    invalidateAllRecordProviders(ref);
  }

  static String _weekdayCn(DateTime d) =>
      const ['一', '二', '三', '四', '五', '六', '日'][d.weekday - 1];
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
