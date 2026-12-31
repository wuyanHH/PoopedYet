import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/export/csv_exporter.dart';
import '../../data/queries.dart';
import '../../domain/bristol_scale.dart';
import '../../domain/poop_stats.dart';
import '../../state/history.dart';
import '../../state/settings.dart';
import '../../theme/tokens.dart';
import '../records/bristol_selector.dart';
import '../widgets/app_notice.dart';
import '../widgets/manual_sync_helper.dart';
import '../widgets/pooper_avatar.dart';
import '../widgets/rolling_number_text.dart';
import '../widgets/settings_widgets.dart';

/// 统计图表统一物理补间时长与曲线（丝滑不拖沓）。
const Duration _kChartAnimDuration = Duration(milliseconds: 320);
const Curve _kChartAnimCurve = Cubic(0.22, 1.0, 0.36, 1.0);

/// 历史页合并的「统计视图」。
///
/// 设计风格与手帐纸面语言一脉相承：
/// - 扁平一体分区 + `1px` 细描边，无重阴影、无 Emoji；
/// - 复用顶部成员筛选条，自带时间周期滑块（本周/本月/近90天/今年/全部）；
/// - 切换成员或周期时保持旧值骨架原地渲染，所有核心数字复用 [RollingNumberText] 机械翻页，
///   五大图表全部接入 320ms 物理补间动画，彻底消除整屏闪烁与突兀跳变。
class HistoryStatsView extends ConsumerStatefulWidget {
  const HistoryStatsView({
    super.key,
    required this.pooperIds,
    required this.range,
    required this.onRangeChanged,
    this.scrollController,
    this.onExportCsv,
    this.exporting = false,
  });

  final Set<String> pooperIds;
  final StatsRange range;
  final ValueChanged<StatsRange> onRangeChanged;
  final ScrollController? scrollController;
  final Future<void> Function(List<RecordDetail> records)? onExportCsv;
  final bool exporting;

  @override
  ConsumerState<HistoryStatsView> createState() => _HistoryStatsViewState();
}

class _HistoryStatsViewState extends ConsumerState<HistoryStatsView> {
  // 旧值缓存：切换人员/周期期间保持整屏卡片稳定，数据到达后原地翻页与补间过渡
  PoopStatsSummary? _cachedSummary;
  bool _wasEmpty = false;

  // 路由推入动画门控：无缓存冷进页时先让 260ms 转场满帧落稳，再一次性展开重型图表卡片
  Animation<double>? _routeAnim;
  bool _routeTransitioning = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextAnim = ModalRoute.of(context)?.animation;
    if (nextAnim != _routeAnim) {
      _routeAnim?.removeStatusListener(_onRouteAnimStatus);
      _routeAnim = nextAnim;
      if (_routeAnim != null) {
        _routeTransitioning = _routeAnim!.status == AnimationStatus.forward;
        _routeAnim!.addStatusListener(_onRouteAnimStatus);
      } else {
        _routeTransitioning = false;
      }
    }
  }

  void _onRouteAnimStatus(AnimationStatus status) {
    final active = status == AnimationStatus.forward;
    if (active == _routeTransitioning) return;
    if (!mounted) return;
    setState(() => _routeTransitioning = active);
  }

  @override
  void dispose() {
    _routeAnim?.removeStatusListener(_onRouteAnimStatus);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final weekStart = ref.watch(settingsProvider.select((s) => s.weekStart));
    final query = HistoryStatsQuery(
      pooperIds: widget.pooperIds,
      range: widget.range,
      weekStart: weekStart,
    );
    final summaryAsync = ref.watch(historyStatsSummaryProvider(query));
    if (summaryAsync.hasValue) {
      _cachedSummary = summaryAsync.value;
    }
    final summary = summaryAsync.value ?? _cachedSummary;
    final isInitialLoading = _cachedSummary == null && summaryAsync.isLoading;
    final deferForTransition =
        _routeTransitioning && _cachedSummary == null && !summaryAsync.hasValue;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    // 从有数据切换至无数据周期时自动滚回顶部，确保空态卡片立即稳稳出现在视口上方
    if (!isInitialLoading &&
        !deferForTransition &&
        (summary?.isEmpty ?? true) &&
        !_wasEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final ctrl = widget.scrollController;
        if (ctrl != null && ctrl.hasClients && ctrl.offset > 0) {
          ctrl.jumpTo(0);
        }
      });
    }
    _wasEmpty = summary?.isEmpty ?? true;

    final Widget bodyContent;
    // 【A4】首次聚合失败且没有任何旧数据时，展示带「重试」的错误卡，而不是永远转圈；
    // 已有旧数据而刷新失败时保留旧数据，并在顶部给一条轻提示，避免静默展示过期口径。
    final hasError = summaryAsync.hasError && !summaryAsync.isLoading;
    // 缓存 `_cachedSummary` 可能属于上一个筛选（其他成员/周期），当前查询自身失败且无自己的数据时
    // 必须显示错误卡，不能拿上一个筛选的旧数字冒充当前结果。
    final queryFailed = hasError && !summaryAsync.hasValue;
    if (queryFailed) {
      bodyContent = _StatsErrorCard(
        key: const ValueKey('stats_body_error'),
        onRetry: () => ref.invalidate(historyStatsSummaryProvider(query)),
      );
    } else if (deferForTransition || isInitialLoading || summary == null) {
      bodyContent = const Padding(
        key: ValueKey('stats_body_loading'),
        padding: EdgeInsets.symmetric(vertical: 64),
        child: Center(child: CircularProgressIndicator()),
      );
    } else if (summary.isEmpty) {
      bodyContent = _EmptyStatsCard(
        key: const ValueKey('stats_body_empty'),
        rangeLabel: widget.range.label,
      );
    } else {
      bodyContent = Column(
        key: const ValueKey('stats_body_data'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hasError)
            const _StatsStaleHint(key: ValueKey('stats_stale_hint')),
          _CoreMetricsGrid(range: widget.range, summary: summary),
          const SizedBox(height: 14),
          _BristolDistributionCard(summary: summary),
          const SizedBox(height: 14),
          _HourlyDistributionCard(summary: summary),
          const SizedBox(height: 14),
          _TrendBarCard(range: widget.range, summary: summary),
          if (summary.topNotes.isNotEmpty) ...[
            const SizedBox(height: 14),
            _TopNotesCard(summary: summary),
          ],
          if (widget.pooperIds.length != 1 &&
              summary.memberBreakdown.length >= 2) ...[
            const SizedBox(height: 14),
            _MemberBreakdownCard(summary: summary),
          ],
        ],
      );
    }

    // 时间区间筛选栏置顶固定在统计页顶部，向下查看趋势/分布图表时随时切换对比；
    // 导出入口统一收拢至顶栏右上角，避免底部重复按钮。
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          decoration: BoxDecoration(
            color: t.paper,
            border: Border(
              bottom: BorderSide(color: t.lineSoft, width: 0.8),
            ),
          ),
          child: _RangeSelectorStrip(
            range: widget.range,
            onChanged: widget.onRangeChanged,
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            color: t.brandFill,
            backgroundColor: t.surface,
            onRefresh: () => triggerManualRefreshAndSync(context, ref),
            child: ListView(
              controller: widget.scrollController,
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              padding: EdgeInsets.fromLTRB(16, 12, 16, 32 + bottomInset),
              children: [
                AnimatedSwitcher(
                  duration: PoopMotions.switchDuration,
                  reverseDuration: const Duration(milliseconds: 140),
                  switchInCurve: PoopMotions.switchCurve,
                  switchOutCurve: Curves.easeInCubic,
                  // 强制顶部对齐：彻底消除从长数据列表切到矮空态卡片时，
                  // 空态卡片先在中部/偏底部淡入、旧列表卸载后又闪现到顶部的跳动问题。
                  layoutBuilder: (currentChild, previousChildren) => Stack(
                    alignment: Alignment.topCenter,
                    children: [
                      for (final prev in previousChildren)
                        IgnorePointer(child: prev),
                      ?currentChild,
                    ],
                  ),
                  child: bodyContent,
                ),
              ],
            ),
          ),
        ),
      ],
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
    // 使用次级白玉滑块风格，与顶栏焦糖渐变主导航拉开清晰视觉层级
    return SettingsSegmented<StatsRange>(
      tone: SettingsSegmentedTone.surface,
      expanded: true,
      itemHeight: 30.0,
      options: [
        for (final item in StatsRange.values) (item.label, item),
      ],
      value: range,
      itemKeyBuilder: (item) => ValueKey('statsRange:${item.name}'),
      onChanged: (next) {
        if (next == range) return;
        HapticFeedback.selectionClick();
        onChanged(next);
      },
    );
  }
}

class _StatsCard extends StatelessWidget {
  const _StatsCard({
    required this.title,
    this.titleTrailing,
    this.trailing,
    required this.child,
  });

  final String title;
  final Widget? titleTrailing;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return RepaintBoundary(
      child: Container(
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
                if (titleTrailing != null) ...[
                  const SizedBox(width: 6),
                  titleTrailing!,
                ],
                const Spacer(),
                ?trailing,
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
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
    final intervalNum = summary.avgIntervalDays;
    final durationNum = summary.avgDurationMinutes;
    final streakHint = summary.currentStreakDays > 0
        ? (range == StatsRange.all
            ? '当前已连 ${summary.currentStreakDays} 天'
            : '周期末连签 ${summary.currentStreakDays} 天')
        : '今日记一次再续签';

    return RepaintBoundary(
      child: Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _MetricTile(
                icon: LucideIcons.hash,
                label: '总次数',
                valueText: '${summary.totalCount}',
                numericValue: summary.totalCount,
                suffix: ' 次',
                hint: '活跃 ${summary.activeDays} 天',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _MetricTile(
                icon: LucideIcons.calendarRange,
                label: '平均间隔',
                valueText:
                    intervalNum == null ? '--' : intervalNum.toStringAsFixed(1),
                numericValue: intervalNum,
                suffix: intervalNum == null ? null : ' 天',
                hint: intervalNum == null ? '至少 2 条计算' : '相邻记录均值',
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
                valueText:
                    durationNum == null ? '--' : durationNum.toStringAsFixed(1),
                numericValue: durationNum,
                suffix: durationNum == null ? null : ' 分钟',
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
                valueText: '${summary.longestStreakDays}',
                numericValue: summary.longestStreakDays,
                suffix: ' 天',
                hint: streakHint,
              ),
            ),
          ],
        ),
      ],
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.icon,
    required this.label,
    required this.valueText,
    required this.numericValue,
    required this.suffix,
    required this.hint,
  });

  final IconData icon;
  final String label;
  final String valueText;
  final num? numericValue;
  final String? suffix;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final numStyle = displayStyle(size: 20, color: t.ink).copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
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
          RollingNumberText(
            value: valueText,
            numericValue: numericValue,
            suffix: suffix,
            style: numStyle,
          ),
          const SizedBox(height: 2),
          AnimatedSwitcher(
            duration: PoopMotions.colorDuration,
            switchInCurve: PoopMotions.colorCurve,
            switchOutCurve: PoopMotions.colorCurve,
            layoutBuilder: (currentChild, previousChildren) => Stack(
              alignment: Alignment.centerLeft,
              children: [
                ...previousChildren,
                ?currentChild,
              ],
            ),
            child: Text(
              hint,
              key: ValueKey(hint),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10.5, color: t.ink3),
            ),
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

    final guideButton = Semantics(
      button: true,
      label: '查看布里斯托七型说明',
      child: PressScaleTap(
        key: const ValueKey('statsBristolGuideBtn'),
        scale: 0.90,
        onTap: () => showBristolGuideSheet(context),
        child: Container(
          width: 20,
          height: 20,
          decoration: BoxDecoration(
            color: t.paperDeep,
            shape: BoxShape.circle,
            border: Border.all(color: t.line, width: 0.8),
          ),
          alignment: Alignment.center,
          child: Icon(LucideIcons.helpCircle, size: 12, color: t.ink3),
        ),
      ),
    );

    if (tagged == 0) {
      return _StatsCard(
        title: '肠道形态分布',
        titleTrailing: guideButton,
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
      titleTrailing: guideButton,
      trailing: Text(
        '已记录 $tagged / ${summary.totalCount} 次',
        style: TextStyle(fontSize: 11, color: t.ink3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 三段平滑占比条（偏干 / 理想 / 偏稀），支持任意段 0 <-> >0 无级补间伸缩
          _AnimatedStackedRatioBar(
            dryRatio: tagged > 0 ? summary.dryCount / tagged : 0.0,
            idealRatio: tagged > 0 ? summary.idealCount / tagged : 0.0,
            looseRatio: tagged > 0 ? summary.looseCount / tagged : 0.0,
            dryColor: dryColors.fg,
            idealColor: idealColors.fg,
            looseColor: looseColors.fg,
            trackColor: t.paperDeep,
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
                percent: pct(summary.dryCount),
              ),
              _LegendItem(
                color: idealColors.fg,
                label: '理想(3–5)',
                percent: pct(summary.idealCount),
              ),
              _LegendItem(
                color: looseColors.fg,
                label: '偏稀(6–7)',
                percent: pct(summary.looseCount),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // 1~7 型紧凑柱图（预留数字滚轮垂直呼吸空间防溢出）
          SizedBox(
            height: 76,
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

class _AnimatedStackedRatioBar extends StatefulWidget {
  const _AnimatedStackedRatioBar({
    required this.dryRatio,
    required this.idealRatio,
    required this.looseRatio,
    required this.dryColor,
    required this.idealColor,
    required this.looseColor,
    required this.trackColor,
  });

  final double dryRatio;
  final double idealRatio;
  final double looseRatio;
  final Color dryColor;
  final Color idealColor;
  final Color looseColor;
  final Color trackColor;

  @override
  State<_AnimatedStackedRatioBar> createState() =>
      _AnimatedStackedRatioBarState();
}

class _AnimatedStackedRatioBarState extends State<_AnimatedStackedRatioBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _kChartAnimDuration,
  );
  late final Animation<double> _curved = CurvedAnimation(
    parent: _controller,
    curve: _kChartAnimCurve,
  );

  double _fromDry = 0.0;
  double _fromIdeal = 0.0;
  double _fromLoose = 0.0;
  double _toDry = 0.0;
  double _toIdeal = 0.0;
  double _toLoose = 0.0;

  @override
  void initState() {
    super.initState();
    _toDry = widget.dryRatio;
    _toIdeal = widget.idealRatio;
    _toLoose = widget.looseRatio;
    _controller.forward(from: 0.0);
  }

  @override
  void didUpdateWidget(covariant _AnimatedStackedRatioBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.dryRatio != _toDry ||
        widget.idealRatio != _toIdeal ||
        widget.looseRatio != _toLoose) {
      final t = _curved.value;
      _fromDry = _fromDry + (_toDry - _fromDry) * t;
      _fromIdeal = _fromIdeal + (_toIdeal - _fromIdeal) * t;
      _fromLoose = _fromLoose + (_toLoose - _fromLoose) * t;
      _toDry = widget.dryRatio;
      _toIdeal = widget.idealRatio;
      _toLoose = widget.looseRatio;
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
    return SizedBox(
      height: 10,
      width: double.infinity,
      child: AnimatedBuilder(
        animation: _curved,
        builder: (context, _) {
          final t = _curved.value;
          return CustomPaint(
            painter: _StackedRatioPainter(
              dry: (_fromDry + (_toDry - _fromDry) * t).clamp(0.0, 1.0),
              ideal: (_fromIdeal + (_toIdeal - _fromIdeal) * t).clamp(0.0, 1.0),
              loose: (_fromLoose + (_toLoose - _fromLoose) * t).clamp(0.0, 1.0),
              dryColor: widget.dryColor,
              idealColor: widget.idealColor,
              looseColor: widget.looseColor,
              trackColor: widget.trackColor,
            ),
          );
        },
      ),
    );
  }
}

class _StackedRatioPainter extends CustomPainter {
  const _StackedRatioPainter({
    required this.dry,
    required this.ideal,
    required this.loose,
    required this.dryColor,
    required this.idealColor,
    required this.looseColor,
    required this.trackColor,
  });

  final double dry;
  final double ideal;
  final double loose;
  final Color dryColor;
  final Color idealColor;
  final Color looseColor;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final fullRect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(99),
    );
    canvas.save();
    canvas.clipRRect(fullRect);
    canvas.drawRect(Offset.zero & size, Paint()..color = trackColor);

    final total = dry + ideal + loose;
    if (total > 0.0001) {
      var x = 0.0;
      void drawSeg(double ratio, Color color) {
        if (ratio <= 0.0001) return;
        final w = size.width * (ratio / total);
        canvas.drawRect(
          Rect.fromLTWH(x, 0, w + 0.5, size.height),
          Paint()..color = color,
        );
        x += w;
      }

      drawSeg(dry, dryColor);
      drawSeg(ideal, idealColor);
      drawSeg(loose, looseColor);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _StackedRatioPainter old) =>
      old.dry != dry ||
      old.ideal != ideal ||
      old.loose != loose ||
      old.dryColor != dryColor ||
      old.idealColor != idealColor ||
      old.looseColor != looseColor ||
      old.trackColor != trackColor;
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({
    required this.color,
    required this.label,
    required this.percent,
  });

  final Color color;
  final String label;
  final int percent;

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
        RollingNumberText(
          value: '$percent',
          numericValue: percent,
          suffix: '%',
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
        AnimatedOpacity(
          duration: PoopMotions.colorDuration,
          opacity: count > 0 ? 1.0 : 0.0,
          child: RollingNumberText(
            value: '$count',
            numericValue: count,
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              color: t.ink3,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(height: 3),
        AnimatedContainer(
          duration: _kChartAnimDuration,
          curve: _kChartAnimCurve,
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

class _HourlyDistributionCard extends StatefulWidget {
  const _HourlyDistributionCard({required this.summary});

  final PoopStatsSummary summary;

  @override
  State<_HourlyDistributionCard> createState() =>
      _HourlyDistributionCardState();
}

class _HourlyDistributionCardState extends State<_HourlyDistributionCard> {
  int? _selectedHour;

  @override
  void didUpdateWidget(covariant _HourlyDistributionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.summary != widget.summary && _selectedHour != null) {
      _selectedHour = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final summary = widget.summary;
    final maxHour = summary.hourlyCounts.fold<int>(
      1,
      (m, v) => v > m ? v : m,
    );
    const periodNames = ['凌晨', '上午', '下午', '晚间'];
    final selected = _selectedHour;
    final trailingText = selected != null
        ? '$selected时 · ${summary.hourlyCounts[selected]} 次'
        : '高峰 ${summary.peakWindowLabel}';

    return _StatsCard(
      title: '常去时段分布',
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: t.brandSoft,
          borderRadius: BorderRadius.circular(99),
        ),
        child: AnimatedSwitcher(
          duration: PoopMotions.colorDuration,
          child: Text(
            trailingText,
            key: ValueKey('hour_trailing_$trailingText'),
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: t.brandInk,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
      child: Column(
        children: [
          SizedBox(
            height: 60,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var h = 0; h < 24; h++) ...[
                  if (h > 0) const SizedBox(width: 2.5),
                  Expanded(
                    child: GestureDetector(
                      key: ValueKey('statsHourBar:$h'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(
                          () => _selectedHour = _selectedHour == h ? null : h,
                        );
                      },
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: AnimatedContainer(
                          duration: _kChartAnimDuration,
                          curve: _kChartAnimCurve,
                          height: summary.hourlyCounts[h] == 0
                              ? 3
                              : (52 * (summary.hourlyCounts[h] / maxHour))
                                  .clamp(5.0, 52.0),
                          decoration: BoxDecoration(
                            color: selected == h
                                ? t.brandFill
                                : summary.hourlyCounts[h] == 0
                                    ? t.paperDeep
                                    : selected != null
                                        ? t.brand.withValues(alpha: 0.25)
                                        : (summary.hourlyCounts[h] == maxHour
                                            ? t.brandFill
                                            : t.brand.withValues(alpha: 0.45)),
                            borderRadius: BorderRadius.circular(2.5),
                          ),
                        ),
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
                        RollingNumberText(
                          value: '${summary.periodCounts[i]}',
                          numericValue: summary.periodCounts[i],
                          suffix: ' 次',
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

class _TrendBarCard extends StatefulWidget {
  const _TrendBarCard({required this.range, required this.summary});

  final StatsRange range;
  final PoopStatsSummary summary;

  @override
  State<_TrendBarCard> createState() => _TrendBarCardState();
}

class _TrendBarCardState extends State<_TrendBarCard> {
  int? _selectedIndex;

  @override
  void didUpdateWidget(covariant _TrendBarCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.range != widget.range ||
        oldWidget.summary != widget.summary) {
      _selectedIndex = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final buckets = widget.summary.trendBuckets;
    if (buckets.isEmpty) return const SizedBox.shrink();

    final maxVal = buckets.fold<int>(1, (m, b) => b.count > m ? b.count : m);
    final selected = (_selectedIndex != null && _selectedIndex! < buckets.length)
        ? _selectedIndex
        : null;

    final Widget trailingWidget = selected != null
        ? Container(
            key: ValueKey('trend_sel_${selected}_${buckets[selected].count}'),
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: t.brandSoft,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Text(
              '${buckets[selected].label} · ${buckets[selected].count} 次',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: t.brandInk,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          )
        : Text(
            widget.range.label,
            key: ValueKey('trend_range_${widget.range.name}'),
            style: TextStyle(fontSize: 11, color: t.ink3),
          );

    return _StatsCard(
      title: '频次趋势',
      trailing: AnimatedSwitcher(
        duration: PoopMotions.colorDuration,
        child: trailingWidget,
      ),
      child: SizedBox(
        height: 90,
        child: AnimatedSwitcher(
          duration: PoopMotions.switchDuration,
          switchInCurve: PoopMotions.switchCurve,
          switchOutCurve: Curves.easeInCubic,
          child: Row(
            key: ValueKey('trend_buckets_${buckets.length}'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < buckets.length; i++) ...[
                if (i > 0) const SizedBox(width: 4),
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(
                        () => _selectedIndex = _selectedIndex == i ? null : i,
                      );
                    },
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (buckets.length <= 13)
                          AnimatedOpacity(
                            duration: PoopMotions.colorDuration,
                            opacity: buckets[i].count > 0 ? 1.0 : 0.0,
                            child: RollingNumberText(
                              value: '${buckets[i].count}',
                              numericValue: buckets[i].count,
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                color: (selected == i || buckets[i].isCurrent)
                                    ? t.brandInk
                                    : t.ink3,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        const SizedBox(height: 3),
                        AnimatedContainer(
                          duration: _kChartAnimDuration,
                          curve: _kChartAnimCurve,
                          height: buckets[i].count == 0
                              ? 3
                              : (44 * (buckets[i].count / maxVal))
                                  .clamp(5.0, 44.0),
                          decoration: BoxDecoration(
                            color: selected == i
                                ? t.brandFill
                                : buckets[i].count == 0
                                    ? t.paperDeep
                                    : selected != null
                                        ? t.brand.withValues(alpha: 0.25)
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
                            fontWeight: (selected == i || buckets[i].isCurrent)
                                ? FontWeight.w800
                                : FontWeight.w500,
                            color: (selected == i || buckets[i].isCurrent)
                                ? t.brandInk
                                : t.ink3,
                          ),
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
            RollingNumberText(
              value: '$count',
              numericValue: count,
              suffix: ' 次',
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
                AnimatedFractionallySizedBox(
                  duration: _kChartAnimDuration,
                  curve: _kChartAnimCurve,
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

/// 统计聚合失败且无可用数据时的错误卡（带「重试」）。
class _StatsErrorCard extends StatelessWidget {
  const _StatsErrorCard({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: t.lineSoft),
      ),
      child: Column(
        children: [
          Icon(LucideIcons.alertTriangle, size: 30, color: t.ink3),
          const SizedBox(height: 12),
          Text(
            '统计数据加载失败',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: t.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '请稍后重试，你的记录数据不会受影响。',
            style: TextStyle(fontSize: 12, color: t.ink3),
          ),
          const SizedBox(height: 16),
          TextButton(
            key: const ValueKey('stats_retry_btn'),
            onPressed: onRetry,
            style: TextButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              foregroundColor: t.brandInk,
            ),
            child: const Text(
              '重试',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

/// 刷新失败但仍展示上一次成功数据时的顶部轻提示。
class _StatsStaleHint extends StatelessWidget {
  const _StatsStaleHint({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        '最新统计刷新失败，当前展示的是上一次结果，下拉可重试。',
        style: TextStyle(fontSize: 11.5, color: t.ink3),
      ),
    );
  }
}

class _EmptyStatsCard extends StatelessWidget {
  const _EmptyStatsCard({super.key, required this.rangeLabel});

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
