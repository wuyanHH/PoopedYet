import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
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
import '../widgets/settings_widgets.dart';
import '../widgets/smooth_page_route.dart';
import 'history_filter_page.dart';
import 'history_stats_view.dart';

/// 历史记录 · 时间线与统计合并页（视觉稿 ⑥）。
///
/// 顶部使用 `明细 | 统计` 分段胶囊无缝切换，成员筛选条在双视图间完全共享：
/// - 明细态：按日分组的时间线，右上角进入筛选页；
/// - 统计态：多周期健康仪表盘 + 布里斯托分布 + 高峰时段 + 右上角一键导出 CSV。
class HistoryPage extends ConsumerStatefulWidget {
  const HistoryPage({super.key});

  @override
  ConsumerState<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends ConsumerState<HistoryPage> {
  HistoryTab _tab = HistoryTab.timeline;
  bool _exportingCsv = false;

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
    final recordsAsync = ref.watch(historyRecordsProvider(filter));
    final totalAsync = ref.watch(historyCountProvider(filter));

    final records = recordsAsync.value ?? const <RecordDetail>[];
    final groups = groupByDay(records);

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
              exportingCsv: _exportingCsv,
              onTabChanged: (next) {
                if (_tab != next) setState(() => _tab = next);
              },
              onExportCsv: _exportCurrentStatsCsv,
            ),
            _PooperFilterStrip(filter: filter),
            if (_tab == HistoryTab.timeline && filter.activeCount > 0)
              _ActiveSummary(filter: filter),
            Expanded(
              child: _tab == HistoryTab.timeline
                  ? (recordsAsync.isLoading && records.isEmpty
                      ? const SizedBox.shrink()
                      : records.isEmpty
                          ? _EmptyHistory(hasFilter: filter.activeCount > 0)
                          : _Timeline(
                              groups: groups,
                              // 显示的是**总数**而不是已加载条数 ——
                              // 有 limit 时两者不同，显示成"共 500 条"是错的。
                              total: totalAsync.value ?? records.length,
                              onTap: (id) =>
                                  showRecordDetailSheet(context, recordId: id),
                            ))
                  : HistoryStatsView(
                      pooperIds: filter.pooperIds,
                      range: statsRange,
                      exporting: _exportingCsv,
                      onRangeChanged: (next) =>
                          ref.read(statsRangeProvider.notifier).select(next),
                      onExportCsv: (list) =>
                          _exportCsvWithGuard(list, statsRange.label),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.filter,
    required this.tab,
    required this.exportingCsv,
    required this.onTabChanged,
    required this.onExportCsv,
  });

  final HistoryFilter filter;
  final HistoryTab tab;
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
          SettingsSegmented<HistoryTab>(
            key: const ValueKey('historyTabSegmented'),
            options: const [
              ('明细', HistoryTab.timeline),
              ('统计', HistoryTab.stats),
            ],
            value: tab,
            onChanged: onTabChanged,
          ),
          const Spacer(),
          if (tab == HistoryTab.timeline)
            Tooltip(
              message: '筛选历史记录',
              preferBelow: true,
              verticalOffset: 24,
              waitDuration: const Duration(milliseconds: 200),
              triggerMode: TooltipTriggerMode.longPress,
              child: InkWell(
                onTap: () => Navigator.of(context).push(
                  smoothPageRoute(const HistoryFilterPage()),
                ),
                borderRadius: BorderRadius.circular(11),
                child: SizedBox(
                  width: 40,
                  height: 40,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Icon(LucideIcons.slidersHorizontal,
                          size: 18, color: t.ink2),
                      // 有筛选条件时点一个小圆点 —— 否则用户会忘了自己筛过，
                      // 然后以为"记录少了"。
                      if (filter.activeCount > 0)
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
          else
            Tooltip(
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
                    child: Icon(LucideIcons.download, size: 18, color: t.brandInk),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 顶部按人筛选的横条。
class _PooperFilterStrip extends ConsumerWidget {
  const _PooperFilterStrip({required this.filter});

  final HistoryFilter filter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final all = ref.watch(allPoopersProvider).value ?? const <Pooper>[];
    if (all.isEmpty) return const SizedBox.shrink();

    final notifier = ref.read(historyFilterProvider.notifier);

    return SizedBox(
      height: 44,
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
          const SizedBox(width: 16),
          Center(
            child: Text(
              '可多选',
              style: TextStyle(fontSize: 10.5, color: t.ink4),
            ),
          ),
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
    return Center(
      child: PressScaleTap(
        onTap: onTap,
        scale: 0.94,
        child: AnimatedContainer(
          duration: PoopMotions.colorDuration,
          curve: PoopMotions.colorCurve,
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
          decoration: BoxDecoration(
            gradient: selected ? t.brandGradient : null,
            color: selected ? null : t.surface,
            borderRadius: BorderRadius.circular(PoopRadii.pill),
            border: Border.all(
              color: selected ? Colors.transparent : t.lineSoft,
            ),
            boxShadow: selected ? t.brandShadow : null,
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: selected
                  ? Colors.white
                  : (dimmed ? t.ink4 : t.ink2),
            ),
          ),
        ),
      ),
    );
  }
}

/// 当前生效的筛选条件摘要 + 一键清空。
class _ActiveSummary extends ConsumerWidget {
  const _ActiveSummary({required this.filter});

  final HistoryFilter filter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final parts = <String>[];

    final kw = filter.keyword.trim();
    if (kw.isNotEmpty) parts.add('「$kw」');

    final from = filter.from;
    final to = filter.to;
    if (from != null || to != null) {
      String d(DateTime x) => '${x.month}/${x.day}';
      parts.add(
        from != null && to != null
            ? '${d(from)} – ${d(to)}'
            : (from != null ? '${d(from)} 起' : '至 ${d(to!)}'),
      );
    }

    if (filter.pooperIds.length > 1) parts.add('${filter.pooperIds.length} 人');
    if (parts.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 12, 0),
      child: Row(
        children: [
          Icon(LucideIcons.filter, size: 13, color: t.brandInk),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              parts.join(' · '),
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: t.brandInk,
              ),
            ),
          ),
          TextButton(
            onPressed: () => ref.read(historyFilterProvider.notifier).clear(),
            child: const Text('清空'),
          ),
        ],
      ),
    );
  }
}

class _Timeline extends ConsumerWidget {
  const _Timeline({
    required this.groups,
    required this.total,
    required this.onTap,
  });

  final List<(String, List<RecordDetail>)> groups;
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

    return RefreshIndicator(
      color: t.brandFill,
      backgroundColor: t.surface,
      onRefresh: () => triggerManualRefreshAndSync(context, ref),
      child: ListView.builder(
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
              child: Text(
                '共 $total 条',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: t.ink3,
                ),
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
          return Padding(
            key: ValueKey('history_item_${d.record.id}'),
            padding: const EdgeInsets.only(bottom: 9),
            child: RepaintBoundary(
              key: ValueKey('history_boundary_${d.record.id}'),
              child: RecordCard(
                key: ValueKey('history_card_${d.record.id}'),
                detail: d,
                now: renderNow,
                liveTick: true,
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
