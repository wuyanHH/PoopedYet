import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/database.dart';
import '../../domain/time_entry_calculator.dart';
import '../widgets/pooper_avatar.dart';

/// 四大全新专属艺术主题的 Flutter 高保真渲染组件（与 Android 原生 `TimeSpecialThemeRenderer.kt` 1:1 同构）：
/// - `love_letter`（情书邮戳）：暖米棉纸、航空红蓝斜纹细边、锯齿邮票邮戳、火漆蜡封、爱心进度条、4×4 时间轴与便签；
/// - `love_vinyl`（黑胶情歌）：暗酒红渐变、黑胶唱片同心反光纹理、红标嵌头像、香槟金唱针、音乐播放进度条；
/// - `journal_calendar`（复古撕页日历）：朱红装订头、双金属活页环、叠页厚纸边、4×2 小撕页块、4×4 内嵌高亮迷你月历；
/// - `milestone_odometer`（机械里程表）：哑光黑金属机身、四角铆钉、凹陷翻页滚轮数字格、游标刻度槽、4×4 百格灯阵。
class TimeSpecialThemeCard extends StatelessWidget {
  const TimeSpecialThemeCard({
    super.key,
    required this.entry,
    required this.style,
    required this.comp,
    required this.linkedPoopers,
    required this.width,
    required this.height,
    required this.isWide,
    required this.isLarge,
    required this.lunarLabel,
  });

  final TimeEntry entry;
  final TimeWidgetStyle style;
  final TimeEntryComputation comp;
  final List<Pooper> linkedPoopers;
  final double width;
  final double height;
  final bool isWide;
  final bool isLarge;
  final String lunarLabel;

  String get _sizeMode => isLarge ? 'lg' : (isWide ? 'wide' : 'sq');

  String get _subLine {
    if (entry.displayFormat == 'dh' && comp.hours != null) {
      return '${comp.dhDays ?? comp.primaryDays}天 ${comp.hours}小时';
    }
    final ymd = formatYmdText(comp);
    if (ymd.replaceAll(' ', '') != '${comp.primaryDays}天') return ymd;
    return '';
  }

  TextStyle _display(double size, Color color) => TextStyle(
        fontFamily: 'SmileySans',
        fontSize: size,
        color: color,
        height: 1.0,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(24);
    final child = switch (style.skinId) {
      'love_letter' => _buildLoveLetter(),
      'love_vinyl' => _buildLoveVinyl(),
      'journal_calendar' => _buildJournalCalendar(),
      'milestone_odometer' => _buildMilestoneOdometer(),
      _ => _buildNativeOnlyFallback(),
    };
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 16,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: SizedBox(width: width, height: height, child: child),
      ),
    );
  }

  /// 决策 A：新增专属艺术皮肤仅在 Android 原生 Canvas 精细绘制，
  /// 非 Android / 测试环境降级为所属色板渐变 + 主题水印标签。
  Widget _buildNativeOnlyFallback() {
    final p = timeSkinPalette(style.skinId) ?? kSkinJournalCalendarLightPalette;
    final skinName = timeSkinLabel(style.skinId, short: true);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [p.bgStart, p.bgEnd],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(color: p.border, width: 1.2),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Padding(
        padding: EdgeInsets.all(isLarge ? 20 : 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    entry.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: isLarge ? 16 : 13,
                      fontWeight: FontWeight.w800,
                      color: p.ink,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: p.accentSoft,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    skinName,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: p.accent,
                    ),
                  ),
                ),
              ],
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  '${comp.primaryDays}',
                  style: _display(isLarge ? 56 : (isWide ? 42 : 38), p.ink),
                ),
                const SizedBox(width: 4),
                Text(
                  '天',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: p.accent,
                  ),
                ),
              ],
            ),
            Text(
              comp.directionLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: p.ink2),
            ),
          ],
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 1. 相恋时光 · 情书邮戳（love_letter）
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _buildLoveLetter() {
    const p = kSkinLoveLetterLightPalette;
    final ink = p.ink;
    final ink2 = p.ink2;
    final accent = p.accent;
    final hasMilestone = (comp.nextMilestoneTarget ?? 0) > 0;
    final prog = (comp.nextMilestoneProgress ?? 0.0).clamp(0.0, 1.0);
    final pct = '${(prog * 100).toStringAsFixed(1)}%';
    final year = entry.anchorDate.length >= 4 ? entry.anchorDate.substring(0, 4) : '2026';

    return Stack(
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [p.bgStart, p.bgEnd],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: CustomPaint(
            painter: _AirmailDecorPainter(
              thick: isLarge ? 5.0 : 4.0,
              year: year,
              showSeal: isWide || isLarge,
              stampScale: isLarge ? 1.05 : (isWide ? 0.72 : 0.65),
            ),
          ),
        ),
        if (_sizeMode == 'sq')
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _avatarRow(size: 32, heartSize: 13, heartColor: accent),
                const SizedBox(height: 5),
                Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: ink)),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text('${comp.primaryDays}', style: _display(42, ink)),
                        const SizedBox(width: 3),
                        Text('天', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: accent)),
                      ],
                    ),
                  ),
                ),
                Divider(height: 8, thickness: 0.8, color: accent.withValues(alpha: 0.25)),
                if (_subLine.isNotEmpty)
                  Text(_subLine, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10, color: ink2)),
                if (hasMilestone)
                  Text('距 ${comp.nextMilestoneTarget} 天还剩 ${comp.nextMilestoneLeft} 天', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 9.8, fontWeight: FontWeight.w700, color: accent)),
              ],
            ),
          )
        else if (_sizeMode == 'wide')
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    _avatarRow(size: 34, heartSize: 13, heartColor: accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: ink)),
                    ),
                    Container(
                      margin: const EdgeInsets.only(right: 40),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF2DAD4),
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(color: accent.withValues(alpha: 0.45), width: 0.8),
                      ),
                      child: Text(entry.anchorDate, style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: accent, fontFamily: 'monospace')),
                    ),
                  ],
                ),
                Expanded(
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                children: [
                                  Text(comp.directionLabel, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: accent)),
                                  const SizedBox(width: 4),
                                  Text('${comp.primaryDays}', style: _display(40, ink)),
                                  const SizedBox(width: 3),
                                  Text('天', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: accent)),
                                ],
                              ),
                            ),
                            if (_subLine.isNotEmpty)
                              Text(_subLine, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10, color: ink2)),
                          ],
                        ),
                      ),
                      if (hasMilestone || comp.targetDate != null)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFFAF4).withValues(alpha: 0.94),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: accent.withValues(alpha: 0.35), width: 0.9),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(hasMilestone ? '下个里程碑 · ${comp.nextMilestoneTarget}天' : '目标日期', style: TextStyle(fontSize: 8.8, color: ink2)),
                              const SizedBox(height: 1),
                              Text(
                                hasMilestone ? '还剩 ${comp.nextMilestoneLeft} 天' : formatIsoDate(comp.targetDate!),
                                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: accent),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                if (hasMilestone) ...[
                  CustomPaint(
                    size: const Size(double.infinity, 10),
                    painter: _HeartProgressPainter(progress: prog, color: accent, track: const Color(0xFFE0C6BE)),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('距 ${comp.nextMilestoneTarget} 天 · $pct', style: TextStyle(fontSize: 9.2, fontWeight: FontWeight.w700, color: accent)),
                      if (comp.nextMilestoneDate != null)
                        Text('${formatIsoDate(comp.nextMilestoneDate!)} 达成', style: TextStyle(fontSize: 9.2, color: ink2)),
                    ],
                  ),
                ],
              ],
            ),
          )
        else
          _buildLoveLetterLarge(ink, ink2, accent, hasMilestone),
      ],
    );
  }

  Widget _buildLoveLetterLarge(Color ink, Color ink2, Color accent, bool hasMilestone) {
    final milestones = comp.primaryDays > 900
        ? const [0, 500, 1000, 1314, 2000, 3000]
        : const [0, 100, 200, 300, 520, 1000];
    double frac = 1.0;
    if (comp.primaryDays <= 0) {
      frac = 0.0;
    } else {
      for (var i = 0; i < milestones.length - 1; i++) {
        final a = milestones[i];
        final b = milestones[i + 1];
        if (comp.primaryDays <= b) {
          frac = (i + (comp.primaryDays - a) / (b - a)) / (milestones.length - 1);
          break;
        }
      }
    }
    frac = frac.clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _avatarRow(size: 46, heartSize: 16, heartColor: accent),
          const SizedBox(height: 10),
          Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: ink)),
          Text('始于 ${entry.anchorDate}  ·  ${comp.directionLabel} ${comp.primaryDays} 天', style: TextStyle(fontSize: 10.5, color: ink2)),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text('${comp.primaryDays}', style: _display(62, ink)),
              const SizedBox(width: 4),
              Text('天', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: accent)),
              if (_subLine.isNotEmpty) ...[
                const SizedBox(width: 10),
                Text(_subLine, style: TextStyle(fontSize: 11.5, color: ink2)),
              ],
            ],
          ),
          const Spacer(),
          CustomPaint(
            size: const Size(double.infinity, 12),
            painter: _HeartProgressPainter(progress: frac, color: accent, track: const Color(0xFFE0C6BE)),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final m in milestones)
                Text(
                  m == 0 ? '起点' : '$m天',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: comp.primaryDays >= m ? FontWeight.w800 : FontWeight.w500,
                    color: comp.primaryDays >= m ? accent : ink2,
                  ),
                ),
            ],
          ),
          const Spacer(),
          Transform.rotate(
            angle: -0.012,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFCF6),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: accent.withValues(alpha: 0.28)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        hasMilestone ? '下个纪念日 · ${comp.nextMilestoneTarget} 天' : '致我们 · 重要日子',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: accent),
                      ),
                      if (hasMilestone)
                        Text('还剩 ${comp.nextMilestoneLeft} 天', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: accent)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    hasMilestone && comp.nextMilestoneDate != null
                        ? '预计达成日：${formatIsoDate(comp.nextMilestoneDate!)}'
                        : '每一天都值得被认真收藏',
                    style: TextStyle(fontSize: 10, color: ink),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 2. 相恋时光 · 黑胶情歌（love_vinyl）
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _buildLoveVinyl() {
    const p = kSkinLoveVinylLightPalette;
    final cream = p.ink;
    final roseSoft = p.accent;
    final muted = p.ink2;
    final hasMilestone = (comp.nextMilestoneTarget ?? 0) > 0;
    final prog = hasMilestone ? (comp.nextMilestoneProgress ?? 0.0).clamp(0.0, 1.0) : 0.5;
    final mainPooper = linkedPoopers.isNotEmpty ? linkedPoopers.first : null;

    Widget vinyl(double d) => SizedBox(
          width: d,
          height: d,
          child: Stack(
            alignment: Alignment.center,
            children: [
              CustomPaint(size: Size(d, d), painter: _VinylDiscPainter()),
              if (mainPooper != null)
                Container(
                  padding: const EdgeInsets.all(2),
                  decoration: const BoxDecoration(color: Color(0xFFFFFCF6), shape: BoxShape.circle),
                  child: PooperAvatar(pooper: mainPooper, size: d * 0.31),
                )
              else
                Icon(Icons.favorite, size: d * 0.18, color: const Color(0xFFFFE4DE)),
            ],
          ),
        );

    Widget playerBar() => ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(
            value: prog,
            minHeight: 4.5,
            backgroundColor: Colors.white.withValues(alpha: 0.24),
            valueColor: AlwaysStoppedAnimation(roseSoft),
          ),
        );

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [p.bgStart, p.bgEnd],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      padding: EdgeInsets.all(_sizeMode == 'lg' ? 20 : 12),
      child: _sizeMode == 'sq'
          ? Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                vinyl(68),
                Text('${entry.title} · ${comp.primaryDays} 天', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: cream)),
                Column(
                  children: [
                    playerBar(),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(hasMilestone ? '${(prog * 100).toStringAsFixed(1)}%' : comp.directionLabel, style: TextStyle(fontSize: 9.5, color: roseSoft, fontFamily: 'monospace')),
                        Text(hasMilestone ? '剩 ${comp.nextMilestoneLeft} 天' : entry.anchorDate, style: TextStyle(fontSize: 9.5, color: muted)),
                      ],
                    ),
                  ],
                ),
              ],
            )
          : _sizeMode == 'wide'
              ? Row(
                  children: [
                    vinyl(108),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${entry.title} · 单曲循环中', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: roseSoft)),
                          const SizedBox(height: 2),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text('${comp.primaryDays}', style: _display(46, cream)),
                              const SizedBox(width: 3),
                              Text('天', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: roseSoft)),
                            ],
                          ),
                          Text(
                            hasMilestone ? '下个里程碑 ${comp.nextMilestoneTarget} 天 · 还剩 ${comp.nextMilestoneLeft} 天' : _subLine,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 9.8, color: muted),
                          ),
                          const SizedBox(height: 10),
                          playerBar(),
                          const SizedBox(height: 3),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('${comp.primaryDays}d', style: TextStyle(fontSize: 9, color: muted, fontFamily: 'monospace')),
                              Text(hasMilestone ? '${comp.nextMilestoneTarget}d' : '∞', style: TextStyle(fontSize: 9, color: muted, fontFamily: 'monospace')),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                )
              : Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    vinyl(136),
                    Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: cream)),
                    Text('${comp.primaryDays} 天', style: _display(48, cream)),
                    Column(
                      children: [
                        playerBar(),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('已爱 ${comp.primaryDays} 天', style: TextStyle(fontSize: 10.5, color: roseSoft, fontFamily: 'monospace')),
                            Text(hasMilestone ? '距 ${comp.nextMilestoneTarget} 天剩 ${comp.nextMilestoneLeft} 天' : comp.directionLabel, style: TextStyle(fontSize: 10.5, color: muted)),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 3. 手帐倒数 · 复古撕页日历（journal_calendar）
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _buildJournalCalendar() {
    const p = kSkinJournalCalendarLightPalette;
    final red = p.accent;
    final ink = p.ink;
    final ink2 = p.ink2;
    final dt = comp.targetDate ?? comp.anchorDateParsed ?? DateTime.now();
    final ym = '${dt.year}年${dt.month}月';
    final dateStr = formatIsoDate(dt);

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [p.bgStart, p.bgEnd],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: _sizeMode == 'sq'
          ? Column(
              children: [
                Container(
                  height: 36,
                  width: double.infinity,
                  color: red,
                  alignment: Alignment.bottomCenter,
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Text('$ym · ${comp.directionLabel}', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Color(0xFFFFF2EE))),
                ),
                Expanded(
                  child: Center(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text('${comp.primaryDays}', style: _display(54, ink)),
                        const SizedBox(width: 2),
                        Text('天', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: red)),
                      ],
                    ),
                  ),
                ),
                Divider(height: 1, color: red.withValues(alpha: 0.35)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
                  child: Column(
                    children: [
                      Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: ink)),
                      Text(dateStr, style: TextStyle(fontSize: 9.5, color: ink2)),
                    ],
                  ),
                ),
              ],
            )
          : _sizeMode == 'wide'
              ? Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Container(
                        width: 102,
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFFFFC),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFFDACEBE)),
                          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 6, offset: const Offset(0, 3))],
                        ),
                        child: Column(
                          children: [
                            Container(
                              height: 26,
                              decoration: BoxDecoration(
                                color: red,
                                borderRadius: const BorderRadius.vertical(top: Radius.circular(13)),
                              ),
                              alignment: Alignment.center,
                              child: Text('${dt.month}月 · ${comp.directionLabel}', style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: Color(0xFFFFF0EC))),
                            ),
                            Expanded(
                              child: Center(
                                child: Text('${comp.primaryDays}', style: _display(46, ink)),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Text('DAYS', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: red, fontFamily: 'monospace')),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Stack(
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text('$ym · 重要倒数', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: red)),
                                const SizedBox(height: 4),
                                Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: ink)),
                                const SizedBox(height: 6),
                                Divider(height: 1, color: red.withValues(alpha: 0.28)),
                                const SizedBox(height: 6),
                                Text('目标日期  $dateStr', style: TextStyle(fontSize: 11, color: ink)),
                                if (lunarLabel.isNotEmpty)
                                  Text('农历参考  $lunarLabel', style: TextStyle(fontSize: 10.5, color: ink2)),
                              ],
                            ),
                            Positioned(
                              right: 0,
                              bottom: 0,
                              child: Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: red, width: 1.6),
                                ),
                                alignment: Alignment.center,
                                child: Text('岁岁\n平安', style: TextStyle(fontSize: 8.5, height: 1.1, fontWeight: FontWeight.w900, color: red)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                )
              : Column(
                  children: [
                    Container(
                      height: 42,
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      color: red,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(ym, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFFFFF4F0))),
                          Text(lunarLabel, style: const TextStyle(fontSize: 10.5, color: Color(0xFFFFE4DC))),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: ink)),
                                Text('${comp.directionLabel} · $dateStr', style: TextStyle(fontSize: 10.5, color: ink2)),
                              ],
                            ),
                          ),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text('${comp.primaryDays}', style: _display(46, ink)),
                              const SizedBox(width: 2),
                              Text('天', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: red)),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Divider(height: 1, indent: 18, endIndent: 18, color: red.withValues(alpha: 0.35)),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                        child: _MiniMonthGrid(year: dt.year, month: dt.month, highlightDay: dt.day, accent: red, ink: ink, ink2: ink2),
                      ),
                    ),
                  ],
                ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 4. 里程碑进度 · 机械里程表（milestone_odometer）
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _buildMilestoneOdometer() {
    const p = kSkinMilestoneOdometerLightPalette;
    final amber = p.accent;
    final cream = p.ink;
    final muted = p.ink2;
    final ratio = (comp.progressRatio ?? 0.0).clamp(0.0, 1.0);
    final pct = '${(ratio * 100).toStringAsFixed(1)}%';
    final digits = comp.primaryDays.abs().toString().padLeft(comp.primaryDays < 100 ? 2 : (comp.primaryDays < 1000 ? 3 : 4), '0');
    // 优先使用条目明确目标天数，否则回退阶梯里程碑目标（如 event 自动阶梯或覆写场景）
    final targetDays = (entry.targetDays != null && entry.targetDays! > 0)
        ? entry.targetDays!
        : (comp.nextMilestoneTarget ?? 0);
    final elapsed = comp.elapsedDays ?? 0;
    final targetDateStr = comp.targetDate != null ? formatIsoDate(comp.targetDate!) : '';

    Widget digitBoxes(double bw, double bh, double fz) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < digits.length; i++) ...[
              if (i > 0) const SizedBox(width: 3.5),
              Container(
                width: bw,
                height: bh,
                decoration: BoxDecoration(
                  color: i == digits.length - 1 ? const Color(0xFF4A301C) : const Color(0xFF342E28),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: i == digits.length - 1 ? amber.withValues(alpha: 0.78) : const Color(0xFF5C5248),
                    width: 0.9,
                  ),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(height: 1, color: Colors.black.withValues(alpha: 0.7)),
                    Text(
                      digits[i],
                      style: _display(fz, i == digits.length - 1 ? const Color(0xFFF6AE58) : cream),
                    ),
                  ],
                ),
              ),
            ],
          ],
        );

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF2C2621), Color(0xFF181513)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      padding: EdgeInsets.all(_sizeMode == 'lg' ? 18 : 13),
      child: _sizeMode == 'sq'
          ? Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(child: Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: cream))),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(color: amber.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(99)),
                      child: Text(pct, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: amber, fontFamily: 'monospace')),
                    ),
                  ],
                ),
                Expanded(
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      CustomPaint(size: const Size(82, 82), painter: _GaugeArcPainter(ratio: ratio, color: amber)),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          digitBoxes(14.5, 22, 16),
                          const SizedBox(height: 3),
                          // 修复「还剩天 / 已经天 / 就是今天天」文案拼接错误，与原生保持 100% 一致
                          Text(
                            comp.directionLabel == '就是今天' ? '就是今天' : '${comp.directionLabel} · 天',
                            style: TextStyle(fontSize: 8.5, color: muted),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (targetDateStr.isNotEmpty)
                  Text('达成 $targetDateStr', style: TextStyle(fontSize: 9.5, color: muted)),
              ],
            )
          : _sizeMode == 'wide'
              ? Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(child: Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: cream))),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                          decoration: BoxDecoration(
                            color: amber.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(color: amber.withValues(alpha: 0.45), width: 0.8),
                          ),
                          child: Text('已完成 $pct', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: amber)),
                        ),
                      ],
                    ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(comp.directionLabel, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: amber)),
                            const SizedBox(height: 2),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                digitBoxes(27, 40, 29),
                                const SizedBox(width: 4),
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 3),
                                  child: Text('天', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: amber)),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFF5C5248), width: 0.8),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('已走 $elapsed 天', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: cream)),
                              Text(targetDays > 0 ? '总目标 $targetDays 天' : '自动阶梯', style: TextStyle(fontSize: 8.8, color: muted)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    Column(
                      children: [
                        CustomPaint(size: const Size(double.infinity, 14), painter: _RulerBarPainter(ratio: ratio, color: amber)),
                        const SizedBox(height: 2),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(entry.anchorDate, style: TextStyle(fontSize: 9, color: muted, fontFamily: 'monospace')),
                            Text(targetDateStr, style: TextStyle(fontSize: 9, color: muted, fontFamily: 'monospace')),
                          ],
                        ),
                      ],
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: cream)),
                              Text(targetDays > 0 ? '总程 $targetDays 天 · 已走 $elapsed 天' : '已走 $elapsed 天', style: TextStyle(fontSize: 10, color: muted)),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(color: amber.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(99), border: Border.all(color: amber.withValues(alpha: 0.45))),
                          child: Text('已完成 $pct', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: amber)),
                        ),
                      ],
                    ),
                    // 方向词置翻页格上方，右侧仅展示「天」（与原生 4×4 机械里程表保持 100% 一致）
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(comp.directionLabel, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: amber)),
                        const SizedBox(height: 4),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            digitBoxes(34, 48, 36),
                            const SizedBox(width: 6),
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text('天', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: amber)),
                            ),
                          ],
                        ),
                      ],
                    ),
                    CustomPaint(size: const Size(double.infinity, 16), painter: _RulerBarPainter(ratio: ratio, color: amber)),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('进度灯阵 (1 格 = 1%，共 100 格)', style: TextStyle(fontSize: 9.5, color: muted)),
                        const SizedBox(height: 6),
                        _HundredGridMatrix(litCount: (ratio * 100).floor().clamp(0, 100), amber: amber),
                      ],
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('起点 ${entry.anchorDate}', style: TextStyle(fontSize: 10, color: muted, fontFamily: 'monospace')),
                        Text('达成 $targetDateStr', style: TextStyle(fontSize: 10, color: amber, fontFamily: 'monospace')),
                      ],
                    ),
                  ],
                ),
    );
  }

  Widget _avatarRow({required double size, required double heartSize, required Color heartColor}) {
    if (linkedPoopers.isEmpty) {
      return Icon(Icons.favorite, size: size * 0.65, color: heartColor);
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        PooperAvatar(pooper: linkedPoopers.first, size: size),
        if (linkedPoopers.length > 1) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: Icon(Icons.favorite, size: heartSize, color: heartColor),
          ),
          PooperAvatar(pooper: linkedPoopers[1], size: size),
        ],
      ],
    );
  }
}

// ── 轻量纯矢量辅助绘制器 ────────────────────────────────────────────────────

class _AirmailDecorPainter extends CustomPainter {
  const _AirmailDecorPainter({
    required this.thick,
    required this.year,
    required this.showSeal,
    required this.stampScale,
  });
  final double thick;
  final String year;
  final bool showSeal;
  final double stampScale;

  @override
  void paint(Canvas canvas, Size size) {
    // 四边红蓝航空斜纹细框
    canvas.save();
    final border = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRect(Rect.fromLTWH(thick, thick, size.width - thick * 2, size.height - thick * 2));
    canvas.clipPath(border);
    final p = Paint();
    var x = -size.height;
    var i = 0;
    while (x < size.width + size.height) {
      p.color = i.isEven ? const Color(0xB4C4564E) : const Color(0xB4587EA4);
      final path = Path()
        ..moveTo(x, 0)
        ..lineTo(x + 6, 0)
        ..lineTo(x + 6 - size.height, size.height)
        ..lineTo(x - size.height, size.height)
        ..close();
      canvas.drawPath(path, p);
      x += 14;
      i++;
    }
    canvas.restore();

    // 右上角复古邮票与圆形邮戳
    final sx = size.width - 42 * stampScale - 8;
    const sy = 10.0;
    canvas.save();
    canvas.translate(sx + 18 * stampScale, sy + 22 * stampScale);
    canvas.rotate(-0.08);
    final r = Rect.fromCenter(center: Offset.zero, width: 32 * stampScale, height: 38 * stampScale);
    canvas.drawRect(r, Paint()..color = const Color(0xFFFFFBF4));
    canvas.drawRect(r, Paint()..color = const Color(0x55B04842)..style = PaintingStyle.stroke..strokeWidth = 1);
    canvas.drawRect(r.deflate(3.5 * stampScale), Paint()..color = const Color(0xFFF7E0DD));
    canvas.drawRect(r.deflate(3.5 * stampScale), Paint()..color = const Color(0xAAB04842)..style = PaintingStyle.stroke..strokeWidth = 0.8);
    canvas.restore();

    final pmPaint = Paint()..color = const Color(0x669E3834)..style = PaintingStyle.stroke..strokeWidth = 1.1;
    canvas.drawCircle(Offset(sx + 2, sy + 24 * stampScale), 17 * stampScale, pmPaint);
    canvas.drawCircle(Offset(sx + 2, sy + 24 * stampScale), 12.5 * stampScale, pmPaint);

    if (showSeal) {
      final sc = Offset(sx + 18 * stampScale, sy + 32 * stampScale);
      canvas.drawCircle(sc.translate(-1, 2), 11 * stampScale, Paint()..color = const Color(0x385A1A16));
      canvas.drawCircle(sc, 11 * stampScale, Paint()..color = const Color(0xFFA6302C));
      canvas.drawCircle(sc, 8.2 * stampScale, Paint()..color = const Color(0xB8E48A7E)..style = PaintingStyle.stroke..strokeWidth = 1);
    }
  }

  @override
  bool shouldRepaint(covariant _AirmailDecorPainter old) =>
      old.year != year || old.showSeal != showSeal || old.stampScale != stampScale;
}

class _HeartProgressPainter extends CustomPainter {
  const _HeartProgressPainter({required this.progress, required this.color, required this.track});
  final double progress;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, cy - 2.5, size.width, 5), const Radius.circular(3)), Paint()..color = track);
    final px = (size.width * progress.clamp(0.0, 1.0)).clamp(5.0, size.width - 5.0);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, cy - 2.5, px, 5), const Radius.circular(3)), Paint()..color = color);
    canvas.drawCircle(Offset(px, cy), 4.5, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _HeartProgressPainter old) => old.progress != progress;
}

class _VinylDiscPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFF141316));
    final gp = Paint()..style = PaintingStyle.stroke..strokeWidth = 0.8;
    for (var rr = r * 0.44; rr < r - 2; rr += 3.2) {
      gp.color = ((rr ~/ 3.2).isEven) ? const Color(0xFF2A292E) : const Color(0xFF1D1C20);
      canvas.drawCircle(c, rr, gp);
    }
    final sp = Paint()..style = PaintingStyle.stroke..strokeWidth = 6..color = Colors.white.withValues(alpha: 0.12);
    final ar = Rect.fromCircle(center: c, radius: r * 0.8);
    canvas.drawArc(ar, math.pi * 1.1, 1.0, false, sp);
    canvas.drawArc(ar, 0.35, 1.0, false, sp);
    canvas.drawCircle(c, r * 0.40, Paint()..color = const Color(0xFFA63634));
    // 唱针
    final pivot = Offset(c.dx + r * 0.82, c.dy - r * 0.78);
    canvas.drawCircle(pivot, 4, Paint()..color = const Color(0xFFD8BA86));
    canvas.drawLine(pivot, Offset(c.dx + r * 0.36, c.dy + r * 0.08), Paint()..color = const Color(0xFFE0C490)..strokeWidth = 2.2..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(covariant _VinylDiscPainter oldDelegate) => false;
}

class _MiniMonthGrid extends StatelessWidget {
  const _MiniMonthGrid({
    required this.year,
    required this.month,
    required this.highlightDay,
    required this.accent,
    required this.ink,
    required this.ink2,
  });

  final int year;
  final int month;
  final int highlightDay;
  final Color accent;
  final Color ink;
  final Color ink2;

  @override
  Widget build(BuildContext context) {
    const weeks = ['一', '二', '三', '四', '五', '六', '日'];
    final first = DateTime(year, month, 1);
    final offset = first.weekday - 1;
    final daysInMonth = DateTime(year, month + 1, 0).day;
    final cells = <Widget>[
      for (var i = 0; i < 7; i++)
        Center(child: Text(weeks[i], style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: i >= 5 ? accent : ink2))),
      for (var i = 0; i < offset; i++) const SizedBox.shrink(),
      for (var day = 1; day <= daysInMonth; day++)
        Center(
          child: day == highlightDay
              ? Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
                  alignment: Alignment.center,
                  child: Text('$day', style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: Colors.white)),
                )
              : Text(
                  '$day',
                  style: TextStyle(
                    fontSize: 9.5,
                    color: ((offset + day - 1) % 7 >= 5) ? accent : ink,
                  ),
                ),
        ),
    ];
    return GridView.count(
      crossAxisCount: 7,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      childAspectRatio: 1.85,
      children: cells,
    );
  }
}

class _GaugeArcPainter extends CustomPainter {
  const _GaugeArcPainter({required this.ratio, required this.color});
  final double ratio;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final rr = size.shortestSide / 2;
    const total = 40;
    for (var i = 0; i < total; i++) {
      final rad = (-220 + i * (260 / (total - 1))) * math.pi / 180;
      final major = i % 5 == 0;
      final rIn = rr - (major ? 7.5 : 4.5);
      final active = (i / (total - 1)) <= ratio;
      canvas.drawLine(
        Offset(c.dx + math.cos(rad) * rIn, c.dy + math.sin(rad) * rIn),
        Offset(c.dx + math.cos(rad) * rr, c.dy + math.sin(rad) * rr),
        Paint()
          ..color = active ? color : const Color(0xFF564E46)
          ..strokeWidth = major ? 2 : 1.1
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GaugeArcPainter old) => old.ratio != ratio;
}

class _RulerBarPainter extends CustomPainter {
  const _RulerBarPainter({required this.ratio, required this.color});
  final double ratio;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const ticks = 40;
    final step = size.width / ticks;
    for (var i = 0; i <= ticks; i++) {
      final tx = i * step;
      final major = i % 5 == 0;
      final th = major ? size.height * 0.65 : size.height * 0.36;
      final active = (i / ticks) <= ratio;
      canvas.drawLine(
        Offset(tx, size.height - th),
        Offset(tx, size.height),
        Paint()
          ..color = active ? color : const Color(0xFF60564C)
          ..strokeWidth = major ? 1.8 : 1.0
          ..strokeCap = StrokeCap.round,
      );
    }
    final px = size.width * ratio.clamp(0.0, 1.0);
    final tri = Path()
      ..moveTo(px, 4.5)
      ..lineTo(px - 3.5, 0)
      ..lineTo(px + 3.5, 0)
      ..close();
    canvas.drawPath(tri, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _RulerBarPainter old) => old.ratio != ratio;
}

class _HundredGridMatrix extends StatelessWidget {
  const _HundredGridMatrix({required this.litCount, required this.amber});
  final int litCount;
  final Color amber;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 20,
        mainAxisSpacing: 3,
        crossAxisSpacing: 3,
        childAspectRatio: 0.72,
      ),
      itemCount: 100,
      itemBuilder: (_, idx) {
        final col = idx < litCount
            ? amber
            : (idx == litCount && litCount < 100
                ? const Color(0xFFFFD48A)
                : const Color(0xFF403830));
        return DecoratedBox(
          decoration: BoxDecoration(
            color: col,
            borderRadius: BorderRadius.circular(2),
          ),
        );
      },
    );
  }
}
