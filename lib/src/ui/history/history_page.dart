import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/database.dart';
import '../../data/queries.dart';
import '../../domain/history_filter.dart';
import '../../domain/poop_stats.dart';
import '../../providers.dart';
import '../../state/calendar_data.dart';
import '../../state/history.dart';
import '../../state/settings.dart';
import '../../theme/tokens.dart';
import '../records/record_card.dart';
import '../records/record_card_actions.dart';
import '../records/record_detail_sheet.dart';
import '../widgets/manual_sync_helper.dart';
import '../widgets/rolling_number_text.dart';
import '../widgets/settings_widgets.dart';
import 'history_filter_page.dart';
import 'history_stats_view.dart';

/// 历史记录 · 时间线与统计合并页（视觉稿 ⑥）。
///
/// 顶部使用 `明细 | 统计` 分段胶囊无缝切换，成员筛选条在双视图间完全共享：
/// - 明细态：按日分组的时间线，右上角进入筛选页；
/// - 统计态：多周期健康仪表盘 + 布里斯托分布 + 高峰时段 + 右上角一键导出 CSV。
class HistoryPage extends ConsumerStatefulWidget {
  const HistoryPage({super.key, this.focusDay});

  /// 【A6】从桌面「本周热力条」点击格子进入时携带的目标日期。
  ///
  /// 非 null 时：直接停在「明细」页，并临时把筛选器设为这一天（from=to=该日）；
  /// 退出历史页时恢复进入前的筛选条件，避免污染用户已有的筛选状态。
  final DateTime? focusDay;

  @override
  ConsumerState<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends ConsumerState<HistoryPage> {
  late HistoryTab _tab =
      widget.focusDay != null ? HistoryTab.timeline : HistoryTab.stats;
  bool _exportingCsv = false;
  late final PageController _pageController = PageController(
    initialPage: widget.focusDay != null ? HistoryTab.timeline.index : 0,
  );
  final ValueNotifier<double> _pageProgress = ValueNotifier<double>(0.0);
  late final ScrollController _timelineScrollCtrl = ScrollController();
  late final ScrollController _statsScrollCtrl = ScrollController();
  int? _programmaticTargetPage;

  /// 进入定位模式前的筛选快照（仅 focusDay 非 null 时使用）。
  HistoryFilter? _savedFilter;

  /// 提前捕获筛选 Notifier：dispose 阶段不能再安全使用 ref。
  late final HistoryFilterNotifier _filterNotifier;

  @override
  void initState() {
    super.initState();
    _pageController.addListener(_syncPageProgress);
    _filterNotifier = ref.read(historyFilterProvider.notifier);
    final day = widget.focusDay;
    if (day != null) {
      _savedFilter = ref.read(historyFilterProvider);
      final target = DateTime(day.year, day.month, day.day);
      // Riverpod 不允许在 build 阶段修改 provider，推迟到首帧后应用单日筛选
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _filterNotifier.apply(HistoryFilter(from: target, to: target));
      });
    }
  }

  void _syncPageProgress() {
    if (!_pageController.hasClients) return;
    final p = _pageController.page;
    if (p == null) return;
    _pageProgress.value = p.clamp(0.0, 1.0);
  }

  @override
  void dispose() {
    // 【A6】退出定位模式时恢复进入前的筛选；dispose 期间不能修改 provider，改用微任务延后。
    final saved = _savedFilter;
    if (saved != null) {
      final notifier = _filterNotifier;
      Future.microtask(() => notifier.apply(saved));
    }
    _pageController.removeListener(_syncPageProgress);
    _pageController.dispose();
    _pageProgress.dispose();
    _timelineScrollCtrl.dispose();
    _statsScrollCtrl.dispose();
    super.dispose();
  }

  void _switchTab(HistoryTab next) {
    if (_tab == next && _programmaticTargetPage == null) {
      // 再点一次当前已选中 Tab：平滑滚回顶部
      final ctrl =
          next == HistoryTab.timeline ? _timelineScrollCtrl : _statsScrollCtrl;
      if (ctrl.hasClients && ctrl.offset > 0) {
        HapticFeedback.selectionClick();
        ctrl.animateTo(
          0,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      }
      return;
    }
    final target = next.index;
    setState(() => _tab = next);
    if (!_pageController.hasClients) return;
    _programmaticTargetPage = target;
    _pageController
        .animateToPage(
          target,
          duration: PoopMotions.switchDuration,
          curve: PoopMotions.switchCurve,
        )
        .whenComplete(() {
      if (!mounted) return;
      if (_programmaticTargetPage == target) {
        _programmaticTargetPage = null;
      }
      // 若动画中途被手势拖拽拉回旧页，以真实页码回校 _tab，防止顶栏与页面内容脱节
      if (_pageController.hasClients) {
        final actual = _pageController.page?.round();
        if (actual != null &&
            actual >= 0 &&
            actual < HistoryTab.values.length &&
            _tab != HistoryTab.values[actual]) {
          setState(() => _tab = HistoryTab.values[actual]);
        }
      }
    });
  }

  Future<void> _exportCsvWithGuard(
    List<RecordDetail> records,
    String scopeLabel,
  ) async {
    if (_exportingCsv) return;
    setState(() => _exportingCsv = true);
    try {
      await defaultExportRecordsCsv(context, records, scopeLabel);
    } finally {
      if (mounted) setState(() => _exportingCsv = false);
    }
  }

  Future<void> _exportCurrentStatsCsv() async {
    if (_exportingCsv) return;
    final filter = ref.read(historyFilterProvider);
    final range = ref.read(statsRangeProvider);
    final weekStart = ref.read(settingsProvider).weekStart;
    final bounds = resolveStatsRange(range, DateTime.now(), weekStart);
    final exportFilter = HistoryFilter(
      pooperIds: filter.pooperIds,
      from: bounds.from,
      to: bounds.to,
    );
    setState(() => _exportingCsv = true);
    try {
      final records =
          await ref.read(databaseProvider).searchRecordsAll(exportFilter);
      if (!mounted) return;
      await defaultExportRecordsCsv(context, records, range.label);
    } finally {
      if (mounted) setState(() => _exportingCsv = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(historyFilterProvider);
    final statsRange = ref.watch(statsRangeProvider);

    return Scaffold(
      backgroundColor: context.tokens.paper,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _TopBar(
              filter: filter,
              tab: _tab,
              pageProgress: _pageProgress,
              exportingCsv: _exportingCsv,
              onTabChanged: _switchTab,
              onExportCsv: _exportCurrentStatsCsv,
            ),
            _PooperFilterStrip(filter: filter),
            Expanded(
              // 左右滑动在「统计 / 明细」之间丝滑切换，并与顶栏胶囊滑块实时 1:1 联动
              child: PageView(
                controller: _pageController,
                physics: const BouncingScrollPhysics(),
                onPageChanged: (index) {
                  final nextTab = HistoryTab.values[index];
                  final programmatic = _programmaticTargetPage;
                  if (programmatic != null) {
                    if (index == programmatic) _programmaticTargetPage = null;
                    return;
                  }
                  if (_tab != nextTab) {
                    HapticFeedback.selectionClick();
                    setState(() => _tab = nextTab);
                  }
                },
                children: [
                  _KeepAlivePage(
                    child: HistoryStatsView(
                      scrollController: _statsScrollCtrl,
                      pooperIds: filter.pooperIds,
                      range: statsRange,
                      exporting: _exportingCsv,
                      onRangeChanged: (next) =>
                          ref.read(statsRangeProvider.notifier).select(next),
                      onExportCsv: (list) =>
                          _exportCsvWithGuard(list, statsRange.label),
                    ),
                  ),
                  _KeepAlivePage(
                    // 将明细查询下沉到子视图内按需懒加载：停留在「统计」首屏时不再并发白查 500 条明细
                    child: _HistoryTimelineView(
                      scrollController: _timelineScrollCtrl,
                      onTapRecord: (id) => showRecordDetailSheet(
                        context,
                        recordId: id,
                      ),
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

/// 明细视图独立懒加载容器：仅在真正切换到「明细」Tab 后才订阅 500 条分页查询与分组。
class _HistoryTimelineView extends ConsumerStatefulWidget {
  const _HistoryTimelineView({
    required this.scrollController,
    required this.onTapRecord,
  });

  final ScrollController scrollController;
  final ValueChanged<String> onTapRecord;

  @override
  ConsumerState<_HistoryTimelineView> createState() =>
      _HistoryTimelineViewState();
}

class _HistoryTimelineViewState extends ConsumerState<_HistoryTimelineView> {
  // 旧值缓存：切换成员、状态或高级筛选条件时保持列表稳定原地过渡，杜绝闪白一帧
  List<RecordDetail>? _cachedRecords;
  int? _cachedTotal;

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(historyFilterProvider);
    final recordsAsync = ref.watch(historyRecordsProvider(filter));
    final totalAsync = ref.watch(historyCountProvider(filter));

    if (recordsAsync.hasValue) {
      _cachedRecords = recordsAsync.value;
    }
    if (totalAsync.hasValue) {
      _cachedTotal = totalAsync.value;
    }
    final displayRecords =
        recordsAsync.value ?? _cachedRecords ?? const <RecordDetail>[];
    final displayTotal =
        totalAsync.value ?? _cachedTotal ?? displayRecords.length;
    final groups = groupByDay(displayRecords);
    final isInitialLoading = _cachedRecords == null && recordsAsync.isLoading;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StatusFilterStrip(filter: filter),
        _ActiveSummary(filter: filter),
        Expanded(
          child: isInitialLoading
              ? const SizedBox.shrink()
              : displayRecords.isEmpty
                  ? _EmptyHistory(
                      hasFilter: filter.activeCount > 0,
                    )
                  : _Timeline(
                      scrollController: widget.scrollController,
                      groups: groups,
                      displayedCount: displayRecords.length,
                      // 显示的是**总数**而不是已加载条数 ——
                      // 有 limit 时两者不同，显示成"共 500 条"是错的。
                      total: displayTotal,
                      onTap: widget.onTapRecord,
                    ),
        ),
      ],
    );
  }
}

class _KeepAlivePage extends StatefulWidget {
  const _KeepAlivePage({required this.child});

  final Widget child;

  @override
  State<_KeepAlivePage> createState() => _KeepAlivePageState();
}

class _KeepAlivePageState extends State<_KeepAlivePage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.filter,
    required this.tab,
    required this.pageProgress,
    required this.exportingCsv,
    required this.onTabChanged,
    required this.onExportCsv,
  });

  final HistoryFilter filter;
  final HistoryTab tab;
  final ValueNotifier<double> pageProgress;
  final bool exportingCsv;
  final ValueChanged<HistoryTab> onTabChanged;
  final VoidCallback onExportCsv;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 8, 12, 4),
      child: Row(
        children: [
          Tooltip(
            message: '返回上一页',
            preferBelow: true,
            verticalOffset: 24,
            waitDuration: const Duration(milliseconds: 200),
            triggerMode: TooltipTriggerMode.longPress,
            child: InkWell(
              onTap: () => Navigator.of(context).maybePop(),
              borderRadius: BorderRadius.circular(11),
              child: SizedBox(
                width: 40,
                height: 40,
                child: Icon(LucideIcons.chevronLeft, size: 20, color: t.ink2),
              ),
            ),
          ),
          const Spacer(),
          ValueListenableBuilder<double>(
            valueListenable: pageProgress,
            builder: (context, progress, _) => SettingsSegmented<HistoryTab>(
              key: const ValueKey('historyTabSegmented'),
              options: const [
                ('统计', HistoryTab.stats),
                ('明细', HistoryTab.timeline),
              ],
              value: tab,
              indicatorProgress: progress,
              onChanged: onTabChanged,
            ),
          ),
          const Spacer(),
          AnimatedSwitcher(
            duration: PoopMotions.colorDuration,
            switchInCurve: PoopMotions.colorCurve,
            switchOutCurve: PoopMotions.colorCurve,
            child: tab == HistoryTab.timeline
                ? Tooltip(
                    key: const ValueKey('historyTopAction:filter'),
                    message: '筛选历史记录',
                    preferBelow: true,
                    verticalOffset: 24,
                    waitDuration: const Duration(milliseconds: 200),
                    triggerMode: TooltipTriggerMode.longPress,
                    child: InkWell(
                      onTap: () => showHistoryFilterSheet(context),
                      borderRadius: BorderRadius.circular(11),
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Icon(LucideIcons.slidersHorizontal,
                                size: 18, color: t.ink2),
                            // 仅在存在高级筛选条件（关键词或日期范围）时亮起圆点，与上方显性成员条解耦
                            if (filter.keyword.trim().isNotEmpty ||
                                filter.from != null ||
                                filter.to != null)
                              Positioned(
                                right: 8,
                                top: 8,
                                child: Container(
                                  width: 7,
                                  height: 7,
                                  decoration: BoxDecoration(
                                    color: t.brandFill,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  )
                : Tooltip(
                    key: const ValueKey('historyTopAction:export'),
                    message: '导出当前范围 CSV',
                    preferBelow: true,
                    verticalOffset: 24,
                    waitDuration: const Duration(milliseconds: 200),
                    triggerMode: TooltipTriggerMode.longPress,
                    child: InkWell(
                      key: const ValueKey('historyExportCsvBtn'),
                      onTap: exportingCsv ? null : onExportCsv,
                      borderRadius: BorderRadius.circular(11),
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: Opacity(
                          opacity: exportingCsv ? 0.45 : 1.0,
                          child: Icon(
                            LucideIcons.download,
                            size: 18,
                            color: t.brandInk,
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// 明细页记录状态快捷筛选条：全部 / 已完成 / 进行中 / 未记结束。
///
/// 统一采用次级白玉分段滑块，与隔壁「统计」页周期条像素级对称，
/// 并与上方支持多选的成员小胶囊拉开清晰层级。
class _StatusFilterStrip extends ConsumerWidget {
  const _StatusFilterStrip({required this.filter});

  final HistoryFilter filter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final notifier = ref.read(historyFilterProvider.notifier);

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      decoration: BoxDecoration(
        color: t.paper,
        border: Border(
          bottom: BorderSide(color: t.lineSoft, width: 0.8),
        ),
      ),
      child: SettingsSegmented<HistoryRecordStatus>(
        tone: SettingsSegmentedTone.surface,
        expanded: true,
        itemHeight: 30.0,
        options: [
          for (final status in HistoryRecordStatus.values)
            (status.label, status),
        ],
        value: filter.status,
        itemKeyBuilder: (status) =>
            ValueKey('historyStatusChip:${status.name}'),
        onChanged: (next) {
          if (next == filter.status) return;
          HapticFeedback.selectionClick();
          notifier.setStatus(next);
        },
      ),
    );
  }
}

/// 顶部按人筛选的横条（单成员自动隐藏，释放首屏空间）。
class _PooperFilterStrip extends ConsumerWidget {
  const _PooperFilterStrip({required this.filter});

  final HistoryFilter filter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(allPoopersProvider).value ?? const <Pooper>[];
    // 只有 1 位成员时「全部」与该成员完全等价，直接隐藏不占高度
    if (all.length <= 1) return const SizedBox.shrink();

    final notifier = ref.read(historyFilterProvider.notifier);

    return SizedBox(
      height: 42,
      child: ListView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        children: [
          _Chip(
            key: const ValueKey('historyChip:all'),
            label: '全部',
            selected: filter.pooperIds.isEmpty,
            onTap: () => notifier.setPoopers({}),
          ),
          for (final p in all) ...[
            const SizedBox(width: 7),
            _Chip(
              // 有 key 才测得准：屙屎人名字在记录卡上也会出现，
              // 单靠 find.text 会同时命中两个。
              key: ValueKey('historyChip:${p.id}'),
              label: p.name,
              selected: filter.pooperIds.contains(p.id),
              dimmed: p.archivedAt != null,
              onTap: () => notifier.togglePooper(p.id),
            ),
          ],
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.dimmed = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    // 视觉降半级为浅焦糖底 + 描边，与顶栏主渐变滑块拉开层级，纯色与文字同频过渡
    return Center(
      child: PressScaleTap(
        onTap: onTap,
        scale: 0.97,
        child: AnimatedContainer(
          duration: PoopMotions.colorDuration,
          curve: PoopMotions.colorCurve,
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 5.5),
          decoration: BoxDecoration(
            color: selected ? t.brandSoft : t.surface,
            borderRadius: BorderRadius.circular(PoopRadii.pill),
            border: Border.all(
              color: selected ? t.brandInk : t.lineSoft,
              width: selected ? 1.2 : 1.0,
            ),
          ),
          child: AnimatedDefaultTextStyle(
            duration: PoopMotions.colorDuration,
            curve: PoopMotions.colorCurve,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: selected
                  ? t.brandInk
                  : (dimmed ? t.ink4 : t.ink2),
            ),
            child: Text(label),
          ),
        ),
      ),
    );
  }
}

/// 当前生效的高级筛选条件胶囊条（仅关键词 / 日期范围），支持逐项点 × 移除。
///
/// 上方人员横条已完整展示并高亮所选成员，多选人员不再弹出冗余漏斗条与大号清空按钮。
class _ActiveSummary extends ConsumerWidget {
  const _ActiveSummary({required this.filter});

  final HistoryFilter filter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final notifier = ref.read(historyFilterProvider.notifier);
    final chips = <(String, String, VoidCallback)>[];

    final kw = filter.keyword.trim();
    if (kw.isNotEmpty) {
      chips.add(('kw', '「$kw」', () => notifier.setKeyword('')));
    }

    final from = filter.from;
    final to = filter.to;
    if (from != null || to != null) {
      String d(DateTime x) => '${x.month}/${x.day}';
      final dateLabel = from != null && to != null
          ? '${d(from)} – ${d(to)}'
          : (from != null ? '${d(from)} 起' : '至 ${d(to!)}');
      chips.add((
        'date',
        dateLabel,
        () {
          notifier.setFrom(null);
          notifier.setTo(null);
        },
      ));
    }

    return AnimatedSize(
      duration: PoopMotions.colorDuration,
      curve: PoopMotions.colorCurve,
      alignment: Alignment.topCenter,
      child: chips.isEmpty
          ? const SizedBox(width: double.infinity, height: 0)
          : Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
              child: Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (var i = 0; i < chips.length; i++) ...[
                            if (i > 0) const SizedBox(width: 6),
                            PressScaleTap(
                              key: ValueKey('historyActiveChip:${chips[i].$1}'),
                              scale: 0.95,
                              onTap: chips[i].$3,
                              child: Container(
                                padding: const EdgeInsets.fromLTRB(10, 4, 7, 4),
                                decoration: BoxDecoration(
                                  color: t.brandSoft,
                                  borderRadius:
                                      BorderRadius.circular(PoopRadii.pill),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      chips[i].$2,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: t.brandInk,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Icon(
                                      LucideIcons.x,
                                      size: 12,
                                      color: t.brandInk,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  PressScaleTap(
                    scale: 0.94,
                    onTap: notifier.clear,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: t.paperDeep,
                        borderRadius: BorderRadius.circular(PoopRadii.pill),
                      ),
                      child: Text(
                        '清空',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: t.ink2,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class _Timeline extends ConsumerWidget {
  const _Timeline({
    required this.scrollController,
    required this.groups,
    required this.displayedCount,
    required this.total,
    required this.onTap,
  });

  final ScrollController scrollController;
  final List<(String, List<RecordDetail>)> groups;
  final int displayedCount;
  final int total;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final db = ref.read(databaseProvider);

    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final renderNow = DateTime.now();

    // 将日期分组压平为一维列表项，交给 ListView.builder 按单卡粒度懒构建与回收，
    // 防止单日含大量记录时整组 Column 一次性挂载造成首帧卡顿与内存飙升。
    final flatItems = <_TimelineEntry>[
      const _TimelineTotalEntry(),
    ];
    for (var gi = 0; gi < groups.length; gi++) {
      final (_, items) = groups[gi];
      flatItems.add(_TimelineHeaderEntry(
        day: items.first.record.startedAt,
        count: items.length,
      ));
      for (final d in items) {
        flatItems.add(_TimelineRecordEntry(d));
      }
      if (gi < groups.length - 1) {
        flatItems.add(const _TimelineGapEntry());
      }
    }
    if (total > displayedCount) {
      flatItems.add(const _TimelineLimitHintEntry());
    }

    return RefreshIndicator(
      color: t.brandFill,
      backgroundColor: t.surface,
      onRefresh: () => triggerManualRefreshAndSync(context, ref),
      child: ListView.builder(
        controller: scrollController,
        // 600 会让离屏两屏的卡片都保持挂载；RecordCard 有头像、徽标、
        // 备注气泡，构建成本不低，收到 400 能让滚动更稳。
        scrollCacheExtent: const ScrollCacheExtent.pixels(400.0),
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: EdgeInsets.fromLTRB(14, 8, 14, 32 + bottomInset),
        itemCount: flatItems.length,
        addRepaintBoundaries: false,
        itemBuilder: (context, i) {
          final entry = flatItems[i];
          if (entry is _TimelineTotalEntry) {
            return Padding(
              key: const ValueKey('history_total'),
              padding: const EdgeInsets.fromLTRB(6, 2, 6, 10),
              // 「共」「条」静态锚定不动，仅中间数字位垂直机械滚轮翻页
              child: RollingNumberText(
                prefix: '共 ',
                value: '$total',
                numericValue: total,
                suffix: ' 条',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: t.ink3,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            );
          }
          if (entry is _TimelineLimitHintEntry) {
            return Padding(
              key: const ValueKey('history_limit_hint'),
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
              child: Text(
                '仅展示最近 $displayedCount 条（共 $total 条），可通过筛选缩小范围',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11, color: t.ink4),
              ),
            );
          }
          if (entry is _TimelineGapEntry) {
            return SizedBox(
              key: ValueKey('history_gap_$i'),
              height: 7,
            );
          }
          if (entry is _TimelineHeaderEntry) {
            return _DayHeader(
              key: ValueKey(
                'history_header_${entry.day.year}_${entry.day.month}_${entry.day.day}',
              ),
              day: entry.day,
              count: entry.count,
            );
          }
          final d = (entry as _TimelineRecordEntry).detail;
          return RepaintBoundary(
            key: ValueKey('history_item_${d.record.id}'),
            child: RecordCard(
              key: ValueKey('history_card_${d.record.id}'),
              detail: d,
              now: renderNow,
              liveTick: true,
              // 底部间距交由卡片内部 SizeTransition 同步折叠，消除左滑删除移除瞬间列表跳动
              bottomSpacing: 9.0,
              onTap: () => onTap(d.record.id),
              onAddNote: () => onTap(d.record.id),
              // 未记结束 (endUnknown) 同样视作已收敛状态，左滑应触发删除而非误写入当前结束时间
              onQuickEnd: (d.record.endedAt == null && !d.record.endUnknown)
                  ? () => quickEndRecordWithUndo(
                        context: context,
                        ref: ref,
                        db: db,
                        detail: d,
                      )
                  : null,
              onDelete: () => deleteRecordWithUndo(
                context: context,
                ref: ref,
                db: db,
                detail: d,
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 扁平化时间线条目基类（供一维 `ListView.builder` 虚拟化）。
sealed class _TimelineEntry {
  const _TimelineEntry();
}

final class _TimelineTotalEntry extends _TimelineEntry {
  const _TimelineTotalEntry();
}

final class _TimelineHeaderEntry extends _TimelineEntry {
  const _TimelineHeaderEntry({required this.day, required this.count});
  final DateTime day;
  final int count;
}

final class _TimelineRecordEntry extends _TimelineEntry {
  const _TimelineRecordEntry(this.detail);
  final RecordDetail detail;
}

final class _TimelineGapEntry extends _TimelineEntry {
  const _TimelineGapEntry();
}

final class _TimelineLimitHintEntry extends _TimelineEntry {
  const _TimelineLimitHintEntry();
}

/// 时间线里的日期分隔条。
class _DayHeader extends StatelessWidget {
  const _DayHeader({super.key, required this.day, required this.count});

  final DateTime day;
  final int count;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 9),
      child: Row(
        children: [
          Text(
            dayLabelCn(day),
            style: displayStyle(size: 15, letterSpacing: 0.4, color: t.ink),
          ),
          const SizedBox(width: 8),
          Text(
            '$count 次',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: t.brandInk,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: Divider(height: 1, color: t.line)),
        ],
      ),
    );
  }
}

class _EmptyHistory extends ConsumerWidget {
  const _EmptyHistory({required this.hasFilter});

  final bool hasFilter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    return RefreshIndicator(
      color: t.brandFill,
      backgroundColor: t.surface,
      onRefresh: () => triggerManualRefreshAndSync(context, ref),
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 60),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 76,
                      height: 76,
                      decoration: BoxDecoration(
                        color: t.brandSoft,
                        borderRadius: BorderRadius.circular(26),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        hasFilter ? LucideIcons.search : LucideIcons.notebookPen,
                        size: 32,
                        color: t.brandInk,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      hasFilter ? '没有符合条件的记录' : '还没有任何记录',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: t.ink,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (hasFilter)
                      TextButton(
                        onPressed: () =>
                            ref.read(historyFilterProvider.notifier).clear(),
                        child: const Text('清空筛选条件'),
                      )
                    else
                      Text(
                        '去日历页点「开屙」，\n或者长按日历上的某一天补录一条。',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: t.ink3,
                          height: 1.6,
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
