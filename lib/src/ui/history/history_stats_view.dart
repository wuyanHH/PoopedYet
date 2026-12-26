import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/export/csv_exporter.dart';
import '../../data/queries.dart';
import '../../domain/bristol_scale.dart';
import '../../domain/poop_stats.dart';
import '../../state/calendar_view.dart';
import '../../state/history.dart';
import '../../state/settings.dart';
import '../../theme/tokens.dart';
import '../widgets/app_notice.dart';
import '../widgets/manual_sync_helper.dart';
import '../widgets/pooper_avatar.dart';
import '../widgets/settings_widgets.dart';

/// 历史页合并的「统计视图」。
///
/// 设计风格与手帐纸面语言一脉相承：
/// - 扁平一体分区 + `1px` 细描边，无重阴影、无 Emoji；
/// - 复用顶部成员筛选条，自带时间周期快捷胶囊（本周/本月/近90天/今年/全部）；
/// - 涵盖核心指标、布里斯托形态分布、24h 高峰时段、频次趋势、高频标签 Top 5、
///   多成员对比以及底部 CSV 导出入口。
class HistoryStatsView extends ConsumerWidget {
  const HistoryStatsView({
    super.key,
    required this.pooperIds,
    required this.range,
    required this.onRangeChanged,
    this.onExportCsv,
    this.exporting = false,
  });

  final Set<String> pooperIds;
  final StatsRange range;
  final ValueChanged<StatsRange> onRangeChanged;
  final Future<void> Function(List<RecordDetail> records)? onExportCsv;
  final bool exporting;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final weekStart = ref.watch(settingsProvider.select((s) => s.weekStart));
    final query = HistoryStatsQuery(
      pooperIds: pooperIds,
      range: range,
      weekStart: weekStart,
    );
    final recordsAsync = ref.watch(historyStatsRecordsProvider(query));
    final records = recordsAsync.value ?? const <RecordDetail>[];
    final today = ref.watch(todayProvider);
    final summary = computePoopStats(
      records,
      range: range,
      now: today,
      weekStart: weekStart,
    );
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return RefreshIndicator(
      color: t.brandFill,
      backgroundColor: t.surface,
      onRefresh: () => triggerManualRefreshAndSync(context, ref),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: EdgeInsets.fromLTRB(16, 4, 16, 32 + bottomInset),
        children: [
          _RangeSelectorStrip(range: range, onChanged: onRangeChanged),
          const SizedBox(height: 14),
          if (recordsAsync.isLoading && records.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 64),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (summary.isEmpty)
            _EmptyStatsCard(rangeLabel: range.label)
          else ...[
            _CoreMetricsGrid(range: range, summary: summary),
            const SizedBox(height: 14),
            _BristolDistributionCard(summary: summary),
            const SizedBox(height: 14),
            _HourlyDistributionCard(summary: summary),
            const SizedBox(height: 14),
            _TrendBarCard(range: range, summary: summary),
            if (summary.topNotes.isNotEmpty) ...[
              const SizedBox(height: 14),
              _TopNotesCard(summary: summary),
            ],
            if (pooperIds.length != 1 && summary.memberBreakdown.length >= 2) ...[
              const SizedBox(height: 14),
              _MemberBreakdownCard(summary: summary),
            ],
            const SizedBox(height: 18),
            PressScaleTap(
              scale: 0.97,
              onTap: exporting
                  ? null
                  : () async {
                      if (onExportCsv != null) {
                        await onExportCsv!(records);
                      } else {
                        await defaultExportRecordsCsv(
                          context,
                          records,
                          range.label,
                        );
                      }
                    },
              child: Opacity(
                opacity: exporting ? 0.6 : 1.0,
                child: Container(
                  height: 46,
                  decoration: BoxDecoration(
                    color: t.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: t.line),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(LucideIcons.download, size: 16, color: t.brandInk),
                      const SizedBox(width: 8),
                      Text(
                        exporting
                            ? '正在导出 CSV…'
                            : '导出当前范围 CSV（${summary.totalCount} 条）',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: t.brandInk,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 默认 CSV 导出与轻提示闭环（顶栏按钮与底部按钮复用）。
Future<void> defaultExportRecordsCsv(
  BuildContext context,
  List<RecordDetail> records,
  String scopeLabel,
) async {
  if (records.isEmpty) {
    showAppNotice(
      context,
      tone: AppNoticeTone.warning,
      title: '当前范围内暂无记录可导出',
    );
    return;
  }
  try {
    final file = await exportAndShareCsv(records, scopeLabel: scopeLabel);
    if (!context.mounted) return;
    showAppNotice(
      context,
      tone: AppNoticeTone.success,
      title: '已生成 CSV（${records.length} 条）',
      subtitle: file.uri.pathSegments.last,
    );
  } catch (e) {
    if (!context.mounted) return;
    showAppNotice(
      context,
      tone: AppNoticeTone.error,
      title: '导出失败：$e',
    );
  }
}

class _RangeSelectorStrip extends StatelessWidget {
  const _RangeSelectorStrip({required this.range, required this.onChanged});

  final StatsRange range;
  final ValueChanged<StatsRange> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: t.paperDeep,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          for (final item in StatsRange.values)
            Expanded(
              child: GestureDetector(
                key: ValueKey('statsRange:${item.name}'),
                onTap: () {
                  HapticFeedback.selectionClick();
                  onChanged(item);
                },
                behavior: HitTestBehavior.opaque,
                child: AnimatedContainer(
                  duration: PoopMotions.colorDuration,
                  curve: PoopMotions.colorCurve,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: range == item ? t.surface : Colors.transparent,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: range == item ? t.lineSoft : Colors.transparent,
                      width: 0.8,
                    ),
                  ),
                  child: Text(
                    item.label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight:
                          range == item ? FontWeight.w800 : FontWeight.w600,
                      color: range == item ? t.brandInk : t.ink3,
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

class _StatsCard extends StatelessWidget {
  const _StatsCard({
    required this.title,
    this.trailing,
    required this.child,
  });

  final String title;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: t.lineSoft),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: t.ink,
                ),
              ),
              const Spacer(),
              ?trailing,
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _CoreMetricsGrid extends StatelessWidget {
  const _CoreMetricsGrid({required this.range, required this.summary});

  final StatsRange range;
  final PoopStatsSummary summary;

  @override
  Widget build(BuildContext context) {
    final intervalText = summary.avgIntervalDays == null
        ? '--'
        : '${summary.avgIntervalDays!.toStringAsFixed(1)} 天';
    final durationText = summary.avgDurationMinutes == null
        ? '--'
        : '${summary.avgDurationMinutes!.toStringAsFixed(1)} 分钟';
    final streakHint = summary.currentStreakDays > 0
        ? (range == StatsRange.all
            ? '当前已连 ${summary.currentStreakDays} 天'
            : '周期末连签 ${summary.currentStreakDays} 天')
        : '今日记一次再续签';

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _MetricTile(
                icon: LucideIcons.hash,
                label: '总次数',
                value: '${summary.totalCount} 次',
                hint: '活跃 ${summary.activeDays} 天',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _MetricTile(
                icon: LucideIcons.calendarRange,
                label: '平均间隔',
                value: intervalText,
                hint: summary.avgIntervalDays == null ? '至少 2 条计算' : '相邻记录均值',
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _MetricTile(
                icon: LucideIcons.timer,
                label: '平均耗时',
                value: durationText,
                hint: summary.durationSampleCount > 0
                    ? '基于 ${summary.durationSampleCount} 次完整计时'
                    : '暂无完整计时',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _MetricTile(
                icon: LucideIcons.flame,
                label: '最长连续',
                value: '${summary.longestStreakDays} 天',
                hint: streakHint,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.hint,
  });

  final IconData icon;
  final String label;
  final String value;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: t.lineSoft),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 13.5, color: t.brandInk),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: t.ink3,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: displayStyle(size: 20, color: t.ink).copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            hint,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10.5, color: t.ink3),
          ),
        ],
      ),
    );
  }
}

class _BristolDistributionCard extends StatelessWidget {
  const _BristolDistributionCard({required this.summary});

  final PoopStatsSummary summary;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tagged = summary.bristolTaggedCount;
    final dryColors = bristolColorsOf(t, 1);
    final idealColors = bristolColorsOf(t, 4);
    final looseColors = bristolColorsOf(t, 6);

    if (tagged == 0) {
      return _StatsCard(
        title: '肠道形态分布',
        trailing: Text(
          '布里斯托七型',
          style: TextStyle(fontSize: 11, color: t.ink3),
        ),
        child: Text(
          '当前范围内还没有标记便便形态。下次新建或打开记录详情时，可轻点 1~7 刻度记录。',
          style: TextStyle(fontSize: 12, color: t.ink3, height: 1.5),
        ),
      );
    }

    int pct(int count) => ((count / tagged) * 100).round();
    final maxTypeCount = summary.bristolCounts.values.fold<int>(
      1,
      (m, v) => v > m ? v : m,
    );

    return _StatsCard(
      title: '肠道形态分布',
      trailing: Text(
        '已记录 $tagged / ${summary.totalCount} 次',
        style: TextStyle(fontSize: 11, color: t.ink3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 三段平滑占比条（偏干 / 理想 / 偏稀）
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: SizedBox(
              height: 10,
              child: Row(
                children: [
                  if (summary.dryCount > 0)
                    Expanded(
                      flex: summary.dryCount,
                      child: Container(color: dryColors.fg),
                    ),
                  if (summary.idealCount > 0)
                    Expanded(
                      flex: summary.idealCount,
                      child: Container(color: idealColors.fg),
                    ),
                  if (summary.looseCount > 0)
                    Expanded(
                      flex: summary.looseCount,
                      child: Container(color: looseColors.fg),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            runSpacing: 6,
            children: [
              _LegendItem(
                color: dryColors.fg,
                label: '偏干(1–2)',
                value: '${pct(summary.dryCount)}%',
              ),
              _LegendItem(
                color: idealColors.fg,
                label: '理想(3–5)',
                value: '${pct(summary.idealCount)}%',
              ),
              _LegendItem(
                color: looseColors.fg,
                label: '偏稀(6–7)',
                value: '${pct(summary.looseCount)}%',
              ),
            ],
          ),
          const SizedBox(height: 14),
          // 1~7 型紧凑柱图
          SizedBox(
            height: 68,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var type = 1; type <= 7; type++) ...[
                  if (type > 1) const SizedBox(width: 6),
                  Expanded(
                    child: _MiniVerticalBar(
                      label: '$type型',
                      count: summary.bristolCounts[type] ?? 0,
                      maxCount: maxTypeCount,
                      color: bristolColorsOf(t, type).fg,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({
    required this.color,
    required this.label,
    required this.value,
  });

  final Color color;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(fontSize: 11, color: t.ink3),
        ),
        const SizedBox(width: 3),
        Text(
          value,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: t.ink,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _MiniVerticalBar extends StatelessWidget {
  const _MiniVerticalBar({
    required this.label,
    required this.count,
    required this.maxCount,
    required this.color,
  });

  final String label;
  final int count;
  final int maxCount;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final ratio = maxCount <= 0 ? 0.0 : (count / maxCount).clamp(0.0, 1.0);
    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        if (count > 0)
          Text(
            '$count',
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              color: t.ink3,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        const SizedBox(height: 3),
        Container(
          height: count == 0 ? 3 : (32 * ratio).clamp(5.0, 32.0),
          decoration: BoxDecoration(
            color: count == 0 ? t.paperDeep : color.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        const SizedBox(height: 5),
        Text(
          label,
          style: TextStyle(fontSize: 10, color: t.ink3),
        ),
      ],
    );
  }
}

class _HourlyDistributionCard extends StatelessWidget {
  const _HourlyDistributionCard({required this.summary});

  final PoopStatsSummary summary;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final maxHour = summary.hourlyCounts.fold<int>(
      1,
      (m, v) => v > m ? v : m,
    );
    const periodNames = ['凌晨', '上午', '下午', '晚间'];

    return _StatsCard(
      title: '常去时段分布',
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: t.brandSoft,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          '高峰 ${summary.peakWindowLabel}',
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: t.brandInk,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
      child: Column(
        children: [
          SizedBox(
            height: 60,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var h = 0; h < 24; h++) ...[
                  if (h > 0) const SizedBox(width: 2.5),
                  Expanded(
                    child: Container(
                      height: summary.hourlyCounts[h] == 0
                          ? 3
                          : (52 * (summary.hourlyCounts[h] / maxHour))
                              .clamp(5.0, 52.0),
                      decoration: BoxDecoration(
                        color: summary.hourlyCounts[h] == 0
                            ? t.paperDeep
                            : (summary.hourlyCounts[h] == maxHour
                                ? t.brandFill
                                : t.brand.withValues(alpha: 0.45)),
                        borderRadius: BorderRadius.circular(2.5),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 5),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final tick in const ['0时', '6时', '12时', '18时', '23时'])
                Text(tick, style: TextStyle(fontSize: 10, color: t.ink3)),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (var i = 0; i < 4; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    decoration: BoxDecoration(
                      color: t.paperDeep.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Column(
                      children: [
                        Text(
                          periodNames[i],
                          style: TextStyle(fontSize: 10.5, color: t.ink3),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${summary.periodCounts[i]} 次',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: t.ink,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _TrendBarCard extends StatelessWidget {
  const _TrendBarCard({required this.range, required this.summary});

  final StatsRange range;
  final PoopStatsSummary summary;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final buckets = summary.trendBuckets;
    if (buckets.isEmpty) return const SizedBox.shrink();

    final maxVal = buckets.fold<int>(1, (m, b) => b.count > m ? b.count : m);

    return _StatsCard(
      title: '频次趋势',
      trailing: Text(
        range.label,
        style: TextStyle(fontSize: 11, color: t.ink3),
      ),
      child: SizedBox(
        height: 82,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < buckets.length; i++) ...[
              if (i > 0) const SizedBox(width: 4),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (buckets[i].count > 0 && buckets.length <= 13)
                      Text(
                        '${buckets[i].count}',
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          color: buckets[i].isCurrent ? t.brandInk : t.ink3,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    const SizedBox(height: 3),
                    Container(
                      height: buckets[i].count == 0
                          ? 3
                          : (44 * (buckets[i].count / maxVal))
                              .clamp(5.0, 44.0),
                      decoration: BoxDecoration(
                        color: buckets[i].count == 0
                            ? t.paperDeep
                            : (buckets[i].isCurrent
                                ? t.brandFill
                                : t.brand.withValues(alpha: 0.50)),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      buckets[i].label,
                      maxLines: 1,
                      overflow: TextOverflow.clip,
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: buckets[i].isCurrent
                            ? FontWeight.w800
                            : FontWeight.w500,
                        color: buckets[i].isCurrent ? t.brandInk : t.ink3,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TopNotesCard extends StatelessWidget {
  const _TopNotesCard({required this.summary});

  final PoopStatsSummary summary;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final maxCount = summary.topNotes.first.count;

    return _StatsCard(
      title: '高频感受与备注',
      trailing: Text(
        'Top ${summary.topNotes.length}',
        style: TextStyle(fontSize: 11, color: t.ink3),
      ),
      child: Column(
        children: [
          for (var i = 0; i < summary.topNotes.length; i++) ...[
            if (i > 0) const SizedBox(height: 9),
            _HorizontalRankBar(
              label: summary.topNotes[i].label,
              count: summary.topNotes[i].count,
              ratio: summary.topNotes[i].count / maxCount,
              color: i == 0 ? t.brandFill : t.brand.withValues(alpha: 0.55),
            ),
          ],
        ],
      ),
    );
  }
}

class _MemberBreakdownCard extends StatelessWidget {
  const _MemberBreakdownCard({required this.summary});

  final PoopStatsSummary summary;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final maxCount = summary.memberBreakdown.first.count;

    return _StatsCard(
      title: '成员打卡对比',
      child: Column(
        children: [
          for (var i = 0; i < summary.memberBreakdown.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            Row(
              children: [
                PooperAvatar(
                  pooper: summary.memberBreakdown[i].pooper,
                  size: 30,
                  radius: 10,
                  dimmed: summary.memberBreakdown[i].pooper.archivedAt != null,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _HorizontalRankBar(
                    label: summary.memberBreakdown[i].pooper.name,
                    count: summary.memberBreakdown[i].count,
                    ratio: summary.memberBreakdown[i].count / maxCount,
                    color: i == 0
                        ? t.brandFill
                        : t.brand.withValues(alpha: 0.50),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _HorizontalRankBar extends StatelessWidget {
  const _HorizontalRankBar({
    required this.label,
    required this.count,
    required this.ratio,
    required this.color,
  });

  final String label;
  final int count;
  final double ratio;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: t.ink,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '$count 次',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: t.ink3,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: SizedBox(
            height: 6,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: t.paperDeep),
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: ratio.clamp(0.05, 1.0),
                  child: ColoredBox(color: color),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _EmptyStatsCard extends StatelessWidget {
  const _EmptyStatsCard({required this.rangeLabel});

  final String rangeLabel;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 56, horizontal: 24),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: t.lineSoft),
      ),
      child: Column(
        children: [
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              color: t.brandSoft,
              borderRadius: BorderRadius.circular(20),
            ),
            alignment: Alignment.center,
            child: Icon(LucideIcons.barChart3, size: 28, color: t.brandInk),
          ),
          const SizedBox(height: 12),
          Text(
            '$rangeLabel暂无统计数据',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: t.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '切换更长的时间范围，或回到日历页记一笔吧。',
            style: TextStyle(fontSize: 12, color: t.ink3),
          ),
        ],
      ),
    );
  }
}
