import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui show Image;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/database.dart';
import '../../domain/time_entry_calculator.dart';
import '../../theme/tokens.dart';
import '../widgets/pooper_avatar.dart';
import 'time_special_theme_card.dart';

/// 常见城市 → 三字机场代码映射（与 Android 原生 `TimeWidgetRenderer.kt` 100% 同构）。
const Map<String, String> _kCityAirportCodes = {
  '北京': 'PEK', '上海': 'SHA', '广州': 'CAN', '深圳': 'SZX',
  '成都': 'CTU', '杭州': 'HGH', '重庆': 'CKG', '西安': 'XIY',
  '昆明': 'KMG', '南京': 'NKG', '武汉': 'WUH', '长沙': 'CSX',
  '厦门': 'XMN', '青岛': 'TAO', '大连': 'DLC', '三亚': 'SYX',
  '海口': 'HAK', '郑州': 'CGO', '沈阳': 'SHE', '哈尔滨': 'HRB',
  '天津': 'TSN', '贵阳': 'KWE', '南宁': 'NNG', '福州': 'FOC',
  '合肥': 'HFE', '济南': 'TNA', '太原': 'TYN', '南昌': 'KHN',
  '长春': 'CGQ', '兰州': 'LHW', '拉萨': 'LXA', '乌鲁木齐': 'URC',
  '珠海': 'ZUH', '宁波': 'NGB', '无锡': 'WUX', '温州': 'WNZ',
  '丽江': 'LJG', '大理': 'DLU', '西双版纳': 'JHG', '桂林': 'KWL',
  '张家界': 'DYG', '泉州': 'JJN', '佛山': 'FUO', '惠州': 'HUZ',
  '扬州': 'YTY', '徐州': 'XUZ', '烟台': 'YNT', '威海': 'WEH',
  '常州': 'CZX', '南通': 'NTG', '盐城': 'YNZ', '义乌': 'YIW',
  '台州': 'HYN', '舟山': 'HSN', '赣州': 'KOW', '宜昌': 'YIH',
  '襄阳': 'XFN', '遵义': 'ZYI', '绵阳': 'MIG', '宜宾': 'YBP',
  '泸州': 'LZO', '湛江': 'ZHA', '揭阳': 'SWA', '呼和浩特': 'HET',
  '银川': 'INC', '西宁': 'XNN', '喀什': 'KHG',
  '香港': 'HKG', '澳门': 'MFM', '台北': 'TPE', '东京': 'TYO',
  '首尔': 'SEL', '新加坡': 'SIN', '伦敦': 'LON', '纽约': 'NYC',
  '巴黎': 'PAR',
};

String _cityAirportCode(String city, String fallback) {
  final cleaned = city.trim().replaceFirst(RegExp(r'市$'), '');
  return _kCityAirportCodes[cleaned] ?? fallback;
}

String _formatGroupedInt(int value) {
  final s = value.abs().toString();
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  return value < 0 ? '-$buf' : buf.toString();
}

String _formatLoveTopPill(TimeEntry entry) {
  if (entry.calendarType == 'lunar' &&
      entry.lunarMonth != null &&
      entry.lunarDay != null &&
      entry.lunarMonth! >= 1 &&
      entry.lunarMonth! <= 12 &&
      entry.lunarDay! >= 1 &&
      entry.lunarDay! <= 30) {
    const monthNames = [
      '正月', '二月', '三月', '四月', '五月', '六月',
      '七月', '八月', '九月', '十月', '冬月', '腊月',
    ];
    const dayNames = [
      '初一', '初二', '初三', '初四', '初五', '初六', '初七', '初八', '初九', '初十',
      '十一', '十二', '十三', '十四', '十五', '十六', '十七', '十八', '十九', '二十',
      '廿一', '廿二', '廿三', '廿四', '廿五', '廿六', '廿七', '廿八', '廿九', '三十',
    ];
    final leap = entry.lunarIsLeap ? '闰' : '';
    return '农历 $leap${monthNames[entry.lunarMonth! - 1]}${dayNames[entry.lunarDay! - 1]}';
  }
  if (entry.repeatRule == 'yearly' && entry.anchorDate.length >= 10) {
    return '每年 · ${entry.anchorDate.substring(5, 10)}';
  }
  if (entry.repeatRule == 'monthly' && entry.anchorDate.length >= 10) {
    return '每月 · ${entry.anchorDate.substring(8, 10)}日';
  }
  return entry.anchorDate;
}

/// 高保真时光卡片渲染组件（装扮台、时光详情页、高清海报分享页、小组件管理画廊 100% 同源复用）。
///
/// 视觉蓝图与 Android 原生 `TimeWidgetRenderer.kt` 严格 1:1 对齐：
/// - `love`：3 层高密度相恋时光卡（双头像+始于胶囊 / 超大天数+下个里程碑小卡 / 阶段进度条+达成日）；
/// - `journal`：和纸胶带手帐卡（宽卡左右横排 / 方卡居中竖排）；
/// - `milestone`：里程碑进度卡（宽卡进度条 / 方卡弧形进度环）；
/// - `ticket` 双模式专属区分：
///   1. **真车票 / 航空登机牌专属版面**（`ticket_modern` 新式蓝票 / `ticket_vintage` 老式红票 / `ticket_boarding` 航空机票）：
///      完整圆角矩形无撕口、无中缝虚线，三段垂直均布 + 矢量铁路箭头/小飞机航线 + 无白底真 `5201314` 条形码/二维码；
///   2. **手帐撕口票根**（其余 7 套通用皮肤）：左右半圆撕口 + 中缝小卡口 + 垂直打孔虚线 + 副券存根。
class TimeCardPreview extends StatelessWidget {
  const TimeCardPreview({
    super.key,
    required this.entry,
    required this.style,
    required this.linkedPoopers,
    this.isWide = true,
    this.isLarge = false,
    this.bgFile,
    this.width,
    this.height = 152,
    this.targetDaysOverride,
  });

  final TimeEntry entry;
  final TimeWidgetStyle style;
  final List<Pooper> linkedPoopers;
  final bool isWide;
  /// 是否为 4×4 大卡预览尺寸（专属艺术皮肤会展开时间轴 / 迷你月历 / 百格灯阵等详情）。
  final bool isLarge;
  final File? bgFile;
  final double? width;
  final double height;

  /// 小组件实例级目标天数覆盖（仅 `milestone` 模板生效）。
  final int? targetDaysOverride;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final effectiveStyle = normalizeTimeWidgetStyle(
      kind: entry.kind,
      style: style,
      memberCount: linkedPoopers.length,
    );
    final comp = effectiveStyle.template == 'milestone'
        ? computeMilestoneView(entry, targetDaysOverride: targetDaysOverride)
        : computeTimeEntry(entry);
    final w = width ?? (isLarge ? 300.0 : (isWide ? 316.0 : 168.0));
    final h = isLarge ? (width ?? 300.0) : height;
    // 桌面小组件预览卡片与固定像素的原生 Canvas/RemoteViews 1:1 对齐，
    // 在预览卡内部锁定 textScaler，防止系统 1.5x/2.0x 大字号把固定高度宽卡撑爆。
    final mq = MediaQuery.of(context);
    return MediaQuery(
      data: mq.copyWith(textScaler: TextScaler.noScaling),
      child: _buildPreviewCard(context, t, effectiveStyle, comp, w, h),
    );
  }

  Widget _buildPreviewCard(
    BuildContext context,
    PoopTokens t,
    TimeWidgetStyle effectiveStyle,
    TimeEntryComputation comp,
    double w,
    double h,
  ) {
    // 专属艺术主题直接委派给高保真 TimeSpecialThemeCard（与 Android Canvas 1:1 同构）
    if (isSpecialArtTimeSkin(effectiveStyle.skinId)) {
      final lunarText = entry.calendarType == 'lunar' ? _formatLoveTopPill(entry) : '';
      return TimeSpecialThemeCard(
        entry: entry,
        style: effectiveStyle,
        comp: comp,
        linkedPoopers: linkedPoopers,
        width: w,
        height: h,
        isWide: isWide,
        isLarge: isLarge,
        lunarLabel: lunarText,
      );
    }
    final isTicket = effectiveStyle.template == 'ticket';
    final isVintage = isTicket && effectiveStyle.skinId == 'ticket_vintage';
    final isModern = isTicket && effectiveStyle.skinId == 'ticket_modern';
    final isBoarding = isTicket && effectiveStyle.skinId == 'ticket_boarding';
    final isTrainStyle = isVintage || isModern || isBoarding;

    final decodeWidth = (w * MediaQuery.devicePixelRatioOf(context))
        .round()
        .clamp(320, 1600);
    final activeCropRect = isWide
        ? effectiveStyle.bgCropRect
        : (effectiveStyle.bgCropRectSquare ?? effectiveStyle.bgCropRect);
    final hasPhotoBg = effectiveStyle.skinId == 'photo' && bgFile != null;
    final useDarkSkin = effectiveStyle.extras.skinAutoDark && t.isDark;

    Widget inner = Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: _skinGradient(t, effectiveStyle.skinId, isDark: useDarkSkin),
        border: (isTicket && !isTrainStyle)
            ? null
            : Border.all(
                color: _skinBorder(t, effectiveStyle.skinId, isDark: useDarkSkin),
                width: 1.2,
              ),
      ),
      child: Stack(
        children: [
          // 精确归一化裁剪原图底层（与 Android 原生 drawCroppedPhoto 100% 同构）
          if (hasPhotoBg)
            Positioned.fill(
              child: _CroppedBgPhotoLayer(
                file: bgFile!,
                cropRect: activeCropRect,
                scrimOpacity: effectiveStyle.scrimOpacity,
                decodeWidth: decodeWidth,
              ),
            ),
          // 真火车票 / 航空登机牌专属底层（无撕口、无中缝虚线）
          if (isTrainStyle)
            Positioned.fill(
              child: CustomPaint(
                painter: _TrainTicketDecorPainter(
                  isWide: isWide,
                  skinId: effectiveStyle.skinId,
                  ink: _skinInk(t, effectiveStyle.skinId, isDark: useDarkSkin),
                  bpBrandText: isBoarding && isWide
                      ? (effectiveStyle.extras.trainNo.trim().isNotEmpty
                          ? '${effectiveStyle.extras.trainNo.trim()} · BOARDING PASS'
                          : 'BOARDING PASS · 爱意航空')
                      : '',
                  bpStubTopText: isBoarding && isWide
                      ? (effectiveStyle.extras.totalMeetingCount > 0
                          ? '第${effectiveStyle.extras.totalMeetingCount}次'
                          : '登机口 520')
                      : '',
                ),
              ),
            )
          // 手帐撕口票根底层（仅通用皮肤）：中缝打孔虚线与外描边
          else if (isTicket)
            Positioned.fill(
              child: CustomPaint(
                painter: _StubTicketDecorPainter(
                  isWide: isWide,
                  ink: _skinInk(t, effectiveStyle.skinId, isDark: useDarkSkin),
                  border: _skinBorder(t, effectiveStyle.skinId, isDark: useDarkSkin),
                ),
              ),
            ),
          // 手帐模板顶部和纸胶带
          if (effectiveStyle.template == 'journal')
            Align(
              alignment: Alignment.topCenter,
              child: Container(
                width: isWide ? 72 : 52,
                height: 11,
                decoration: BoxDecoration(
                  color: _skinTape(t, effectiveStyle.skinId, isDark: useDarkSkin),
                  borderRadius: const BorderRadius.vertical(bottom: Radius.circular(6)),
                ),
              ),
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              isBoarding && isWide
                  ? 14
                  : (isTrainStyle && isWide ? 16 : (isTicket && isWide ? 18 : 14)),
              isBoarding && isWide ? 0 : (isTrainStyle && isWide ? 11 : 12),
              isBoarding && isWide
                  ? 14
                  : (isTrainStyle && isWide ? 16 : (isTicket && isWide ? 16 : 14)),
              isBoarding && isWide
                  ? 6
                  : (isTrainStyle
                      ? (isWide ? (isVintage ? 20 : 22) : 16)
                      : (isTicket && isWide ? 14 : 12)),
            ),
            child: _buildContent(t, effectiveStyle, comp),
          ),
        ],
      ),
    );

    // 仅「手帐撕口票根」切割左右半圆撕口；「登机牌」仅在 67% 处切割上下小缺口。
    if (isBoarding && isWide) {
      return PhysicalShape(
        clipper: const _BoardingPassClipper(),
        clipBehavior: Clip.antiAlias,
        color: Colors.transparent,
        elevation: 6,
        shadowColor: Colors.black.withValues(alpha: 0.16),
        child: inner,
      );
    }
    if (isTicket && !isTrainStyle) {
      return PhysicalShape(
        clipper: _TicketNotchClipper(hasNotches: isWide),
        clipBehavior: Clip.antiAlias,
        color: Colors.transparent,
        elevation: 6,
        shadowColor: Colors.black.withValues(alpha: 0.22),
        child: inner,
      );
    }

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.14),
            blurRadius: 16,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: inner,
      ),
    );
  }

  /// Flutter 预览侧解析皮肤色板：`material_you` 无法在非原生画布取壁纸色，平滑回退 `follow_app`。
  TimeSkinPalette? _resolvePalette(String skinId, {required bool isDark}) {
    if (skinId == 'follow_app' || skinId == 'material_you') return null;
    return timeSkinPalette(skinId, isDark: isDark);
  }

  LinearGradient _skinGradient(PoopTokens t, String skinId, {bool isDark = false}) {
    final p = _resolvePalette(skinId, isDark: isDark);
    if (p != null) {
      return LinearGradient(
        colors: [p.bgStart, p.bgEnd],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );
    }
    return LinearGradient(
      colors: [t.surface, t.paperDeep],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );
  }

  Color _skinBorder(PoopTokens t, String skinId, {bool isDark = false}) {
    return _resolvePalette(skinId, isDark: isDark)?.border ?? t.line;
  }

  Color _skinInk(PoopTokens t, String skinId, {bool isDark = false}) {
    return _resolvePalette(skinId, isDark: isDark)?.ink ?? t.ink;
  }

  Color _skinInk2(PoopTokens t, String skinId, {bool isDark = false}) {
    return _resolvePalette(skinId, isDark: isDark)?.ink2 ?? t.ink2;
  }

  Color _skinAccent(PoopTokens t, String skinId, {bool isDark = false}) {
    return _resolvePalette(skinId, isDark: isDark)?.accent ?? t.brandInk;
  }

  Color _skinTape(PoopTokens t, String skinId, {bool isDark = false}) {
    return _resolvePalette(skinId, isDark: isDark)?.tape ??
        t.brandInk.withValues(alpha: 0.42);
  }

  Widget _buildContent(
    PoopTokens t,
    TimeWidgetStyle s,
    TimeEntryComputation comp,
  ) {
    final useDarkSkin = s.extras.skinAutoDark && t.isDark;
    final ink = _skinInk(t, s.skinId, isDark: useDarkSkin);
    final ink2 = _skinInk2(t, s.skinId, isDark: useDarkSkin);
    final accent = _skinAccent(t, s.skinId, isDark: useDarkSkin);
    return switch (s.template) {
      'ticket' => s.skinId == 'ticket_boarding'
          ? (isWide
              ? _buildBoardingPass(s, comp, ink, ink2, accent)
              : _buildTrainTicket(s, comp, ink, ink2, accent))
          : (s.skinId == 'ticket_modern' || s.skinId == 'ticket_vintage')
              ? _buildTrainTicket(s, comp, ink, ink2, accent)
              : _buildStubTicket(s, comp, ink, ink2, accent),
      'love' => _buildLove(comp, ink, ink2, accent),
      'milestone' => _buildMilestone(comp, ink, ink2, accent),
      _ => _buildJournal(comp, ink, ink2, accent),
    };
  }

  Widget _buildLove(TimeEntryComputation comp, Color ink, Color ink2, Color accent) {
    final hasMilestone = (comp.nextMilestoneTarget ?? 0) > 0;
    final progress = (comp.nextMilestoneProgress ?? 0.0).clamp(0.0, 1.0);
    final pctText = '${(progress * 100).toStringAsFixed(1)}%';
    final topPill = _formatLoveTopPill(entry);
    final ymd = formatYmdText(comp);
    final subText = (entry.displayFormat == 'dh' && comp.hours != null)
        ? '${comp.dhDays ?? comp.primaryDays}天 ${comp.hours}小时'
        : (hasMilestone && ymd.replaceAll(' ', '') != '${comp.primaryDays}天'
            ? ymd
            : '');

    if (!isWide) {
      // 2×2 方卡：上段放大版双头像+标题 / 中段权重撑开居中大数字 / 底段贴底辅助信息（与原生桌面 100% 同构）
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (linkedPoopers.isNotEmpty) ...[
                PooperAvatar(pooper: linkedPoopers.first, size: 36),
                if (linkedPoopers.length > 1) ...[
                  const SizedBox(width: 4),
                  Icon(LucideIcons.heart, size: 14, color: accent),
                  const SizedBox(width: 4),
                  PooperAvatar(pooper: linkedPoopers[1], size: 36),
                ],
              ] else
                Icon(LucideIcons.heart, size: 22, color: accent),
            ],
          ),
          const SizedBox(height: 3),
          Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: ink)),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text('${comp.primaryDays}', style: displayStyle(size: 38, color: ink)),
                  const SizedBox(width: 3),
                  Text('天', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: accent)),
                ],
              ),
            ),
          ),
          if (subText.isNotEmpty || hasMilestone)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (subText.isNotEmpty)
                  Text(subText, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: ink2)),
                if (hasMilestone)
                  Text(
                    '距 ${comp.nextMilestoneTarget} 天还剩 ${comp.nextMilestoneLeft} 天',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: accent),
                  ),
              ],
            ),
        ],
      );
    }

    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        // 顶行：放大版双头像(38dp，对应原生 40dp) + 爱心 + 标题 + 日期胶囊
        Row(
          children: [
            if (linkedPoopers.isNotEmpty) ...[
              PooperAvatar(pooper: linkedPoopers.first, size: 38),
              if (linkedPoopers.length > 1) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Icon(LucideIcons.heart, size: 13, color: accent),
                ),
                PooperAvatar(pooper: linkedPoopers[1], size: 38),
              ],
              const SizedBox(width: 8),
            ] else ...[
              Icon(LucideIcons.heart, size: 18, color: accent),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: ink)),
            ),
            if (topPill.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(topPill, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: accent)),
              ),
          ],
        ),
        // 中行：方向词与超大数字同行底部对齐，释放垂直高度给顶行大头像
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          comp.directionLabel,
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: accent, height: 1.0),
                        ),
                        const SizedBox(width: 4),
                        Text('${comp.primaryDays}', style: displayStyle(size: 38, color: ink)),
                        const SizedBox(width: 3),
                        Text('天', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: accent)),
                      ],
                    ),
                    if (subText.isNotEmpty)
                      Text(subText, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: ink2)),
                  ],
                ),
              ),
              if (hasMilestone)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('下个里程碑 · ${comp.nextMilestoneTarget}天', style: TextStyle(fontSize: 9.5, color: ink2)),
                      const SizedBox(height: 2),
                      Text(
                        '还剩 ${comp.nextMilestoneLeft} 天',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: accent),
                      ),
                    ],
                  ),
                )
              else if (comp.targetDate != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(entry.repeatRule != 'none' ? '下次日期' : '目标日期', style: TextStyle(fontSize: 9.5, color: ink2)),
                      const SizedBox(height: 2),
                      Text(
                        formatIsoDate(comp.targetDate!),
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: accent),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (hasMilestone)
          Column(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 5.5,
                  backgroundColor: ink.withValues(alpha: 0.12),
                  valueColor: AlwaysStoppedAnimation(accent),
                ),
              ),
              const SizedBox(height: 3),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '距 ${comp.nextMilestoneTarget} 天 · $pctText',
                    style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: accent),
                  ),
                  Text(
                    comp.nextMilestoneDate != null ? '${formatIsoDate(comp.nextMilestoneDate!)} 达成' : '',
                    style: TextStyle(fontSize: 9.5, color: ink2),
                  ),
                ],
              ),
            ],
          ),
      ],
    );
  }

  /// 真·航空登机牌双联宽卡（67% 主联 + 33% 副联存根，上下撕口 + 三字码 + 3 栏格 + 无白底条形码）。
  Widget _buildBoardingPass(
    TimeWidgetStyle s,
    TimeEntryComputation comp,
    Color ink,
    Color ink2,
    Color accent,
  ) {
    final (fromRaw, toRaw) = splitRouteCities(entry.locationNote);
    final from = fromRaw.isNotEmpty ? fromRaw : entry.title;
    final to = toRaw;
    final hasRoute = to.isNotEmpty;
    final extras = s.extras;
    final customTrain = extras.trainNo.trim();
    final flightNo = _resolveTicketBrandNo('ticket_boarding', customTrain);
    final seatText = _resolveTicketSeatNote('ticket_boarding', extras.seatNote, compactBoarding: true);
    final meetCount = extras.totalMeetingCount;
    final targetDateStr = comp.targetDate != null
        ? formatIsoDate(comp.targetDate!)
        : '待定';
    final maxCityLen = math.max(from.length, to.length);
    final stationFontSize = maxCityLen <= 2 ? 19.0 : (maxCityLen == 3 ? 16.0 : 14.0);

    return Column(
      children: [
        // 顶带文字已由 _TrainTicketDecorPainter 与左侧小飞机共用 headerH * 0.50 中线精准绘制，此处仅留 28dp 占位
        const SizedBox(height: 28),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Expanded(
                  flex: 67,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 10, bottom: 18),
                    child: Column(
                      children: [
                        Expanded(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _cityAirportCode(from, '出发'),
                                    style: const TextStyle(
                                      fontSize: 8.5,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF6B829B),
                                      letterSpacing: 0.7,
                                    ),
                                  ),
                                  Text(
                                    from,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: stationFontSize, fontWeight: FontWeight.w900, color: ink),
                                  ),
                                ],
                              ),
                              if (hasRoute) ...[
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 6),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          flightNo,
                                          style: TextStyle(fontSize: 9.0, fontWeight: FontWeight.w800, color: accent, height: 1.0),
                                        ),
                                        const SizedBox(height: 1),
                                        CustomPaint(
                                          size: const Size(44, 11),
                                          painter: _FlightRoutePainter(color: accent),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      _cityAirportCode(to, '抵达'),
                                      style: const TextStyle(
                                        fontSize: 8.5,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFF6B829B),
                                        letterSpacing: 0.7,
                                      ),
                                    ),
                                    Text(
                                      to,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: stationFontSize, fontWeight: FontWeight.w900, color: ink),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                        Row(
                          children: [
                            Expanded(
                              flex: 118,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('起飞', style: TextStyle(fontSize: 8.0, color: Color(0xFF6B829B))),
                                  Text(targetDateStr, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: ink)),
                                ],
                              ),
                            ),
                            Expanded(
                              flex: 68,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('登机口', style: TextStyle(fontSize: 8.0, color: Color(0xFF6B829B))),
                                  Text(meetCount > 0 ? '$meetCount' : '520', maxLines: 1, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: ink)),
                                ],
                              ),
                            ),
                            Expanded(
                              flex: 114,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('舱位', style: TextStyle(fontSize: 8.0, color: Color(0xFF6B829B))),
                                  Text(seatText, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: ink)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  flex: 33,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 10),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          comp.directionLabel,
                          style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: ink2),
                        ),
                        const SizedBox(height: 1),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text('${comp.primaryDays}', style: displayStyle(size: 32, color: ink)),
                            const SizedBox(width: 2),
                            Text('天', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: accent)),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(vertical: 4.5),
                          decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(99)),
                          alignment: Alignment.center,
                          child: Text(
                            meetingActionLabel(comp),
                            style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Colors.white),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// 模式 A：真火车票 / 航空登机牌专属版面（完整圆角无撕口、无中缝虚线）。
  Widget _buildTrainTicket(
    TimeWidgetStyle s,
    TimeEntryComputation comp,
    Color ink,
    Color ink2,
    Color accent,
  ) {
    final (fromRaw, toRaw) = splitRouteCities(entry.locationNote);
    final from = fromRaw.isNotEmpty ? fromRaw : entry.title;
    final to = toRaw;
    final hasRoute = to.isNotEmpty;
    final isVintage = s.skinId == 'ticket_vintage';
    final isModern = s.skinId == 'ticket_modern';
    final isBoarding = s.skinId == 'ticket_boarding';
    final extras = s.extras;
    final customTrain = extras.trainNo.trim();
    final trainNo = _resolveTicketBrandNo(s.skinId, customTrain);
    final seatText = _resolveTicketSeatNote(s.skinId, extras.seatNote);
    final meetCount = extras.totalMeetingCount;
    // 老式红票与新式蓝票票号永久保留 05201314 浪漫编码，不再被 meetCount 覆盖
    final serialText = isBoarding
        ? (trainNo != 'CA520' ? '$trainNo · BOARDING PASS' : 'CA520 · 爱意航空')
        : (isVintage ? 'C05201314' : 'B05201314');
    final gateText = meetCount > 0
        ? '第$meetCount次重逢'
        : (isBoarding ? '登机口:520' : '检票口:520');
    final serialColor = isBoarding
        ? Colors.white
        : (isVintage ? const Color(0xFFB82D26) : const Color(0xFFC6362F));

    if (!isWide) {
      return Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                isBoarding ? trainNo : serialText,
                style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w800, color: serialColor),
              ),
              Text(
                isBoarding ? gateText : trainNo,
                style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: isBoarding ? Colors.white : accent),
              ),
            ],
          ),
          Text(
            hasRoute ? '$from · $to' : from,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: ink),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text('${comp.primaryDays}', style: displayStyle(size: 36, color: ink)),
              const SizedBox(width: 2),
              Text('天', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: accent)),
            ],
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 5),
            decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(99)),
            alignment: Alignment.center,
            child: Text(
              meetingActionLabel(comp),
              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white),
            ),
          ),
        ],
      );
    }

    final isCountingFuture = comp.direction == TimeDirection.future && comp.targetDate != null;
    final lastMetDesc = switch (comp.lastMetDaysAgo) {
      final int d when d > 0 => '上次 $d天前',
      0 when !isCountingFuture => '上次见面：今天',
      _ => '',
    };
    final targetDateStr = comp.targetDate != null
        ? formatIsoDate(comp.targetDate!)
        : entry.anchorDate;
    final dateSuffix = isBoarding ? '起飞' : '开';
    final metaLine = lastMetDesc.isNotEmpty
        ? '$targetDateStr $dateSuffix · $lastMetDesc'
        : '$targetDateStr $dateSuffix';
    final maxCityLen = math.max(from.length, to.length);
    final stationFontSize = maxCityLen <= 2 ? 20.0 : (maxCityLen == 3 ? 16.5 : 14.5);

    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        // 顶行：朱红票号 / 航空顶带 + 检票口/登机口信息
        Row(
          children: [
            if (isBoarding) ...[
              const SizedBox(width: 18),
            ],
            Expanded(
              child: Text(
                (isBoarding || hasRoute) ? serialText : '$serialText · $trainNo',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10,
                  color: serialColor,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(width: 6),
            if (!isVintage)
              Text(
                gateText,
                style: TextStyle(
                  fontSize: 9.5,
                  color: isBoarding ? Colors.white : ink2,
                  fontWeight: FontWeight.w700,
                ),
              ),
          ],
        ),
        // 中行：大站名 + 车次/矢量铁路箭头 + 右侧垂直居中大号倒数
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      from,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: stationFontSize, fontWeight: FontWeight.w900, color: ink),
                    ),
                  ),
                  if (hasRoute) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            trainNo,
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: accent,
                              height: 1.0,
                            ),
                          ),
                          const SizedBox(height: 2),
                          CustomPaint(
                            size: const Size(52, 12),
                            painter: isBoarding
                                ? _FlightRoutePainter(color: accent)
                                : _RailwayArrowPainter(color: ink.withValues(alpha: 0.85)),
                          ),
                        ],
                      ),
                    ),
                    Flexible(
                      child: Text(
                        to,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: stationFontSize, fontWeight: FontWeight.w900, color: ink),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(comp.directionLabel, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: ink2)),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text('${comp.primaryDays}', style: displayStyle(size: 32, color: ink)),
                    const SizedBox(width: 2),
                    Text('天', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: accent)),
                  ],
                ),
              ],
            ),
          ],
        ),
        // 底行：开车日/席别 + 紧凑「今天见面啦」按钮（新式蓝票按钮位于二维码左侧，零重叠）
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(bottom: isVintage ? 8 : 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      metaLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 9.8, color: ink, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 1.5),
                    Text(
                      seatText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 9.2, color: ink2),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            Padding(
              padding: EdgeInsets.only(right: (isModern || isBoarding) ? 46 : 0),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 5.5),
                decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(99)),
                child: Text(
                  meetingActionLabel(comp),
                  style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// 与 Android 原生 `TimeWidgetRenderer.resolveTicketBrandNo` 100% 同构的 520 车次/航班语义适配。
  static final _railTrainRegex = RegExp(r'^[GDCTZKgdctzk]\d{1,5}次?$');
  static final _flightNoRegex = RegExp(r'^[A-Za-z]{2}\d{3,4}$');
  static const _railSeatKeywords = ['二等座', '一等座', '商务座', '硬卧', '软卧', '硬座', '无座'];
  static const _flightSeatKeywords = ['头等舱', '经济舱', '公务舱'];

  static String _resolveTicketBrandNo(String skinId, String customTrain) {
    final raw = customTrain.trim();
    return switch (skinId) {
      'ticket_boarding' => () {
          if (raw.isEmpty) return 'CA520';
          if (_railTrainRegex.hasMatch(raw)) {
            final digits = raw.replaceAll(RegExp(r'\D'), '');
            return digits.isNotEmpty ? 'CA$digits' : 'CA520';
          }
          return raw;
        }(),
      'ticket_vintage' => (raw.isEmpty ||
              _flightNoRegex.hasMatch(raw) ||
              raw.toUpperCase() == 'G520')
          ? 'K520次'
          : raw,
      'ticket_modern' => (raw.isEmpty ||
              _flightNoRegex.hasMatch(raw) ||
              raw.toUpperCase() == 'K520' ||
              raw.toUpperCase() == 'K520次')
          ? 'G520'
          : raw,
      _ => raw.isNotEmpty ? raw : '520次 · 直达重逢',
    };
  }

  static String _resolveTicketSeatNote(
    String skinId,
    String customSeat, {
    bool compactBoarding = false,
  }) {
    final raw = customSeat.trim();
    final hasRailKw = _railSeatKeywords.any(raw.contains);
    final hasFlightKw = _flightSeatKeywords.any(raw.contains);
    return switch (skinId) {
      'ticket_boarding' => (raw.isEmpty || hasRailKw)
          ? (compactBoarding ? '头等舱 05A' : '头等舱 · 05A 靠窗')
          : raw,
      'ticket_vintage' => (raw.isEmpty || hasFlightKw) ? '硬卧 · 爱意专属' : raw,
      'ticket_modern' => (raw.isEmpty || hasFlightKw) ? '二等座 · 靠窗' : raw,
      _ => raw.isNotEmpty ? raw : '记得带好心情',
    };
  }

  /// 模式 B：通用手帐撕口票根（左右半圆撕口 + 中缝虚线 + 副券存根）。
  Widget _buildStubTicket(
    TimeWidgetStyle s,
    TimeEntryComputation comp,
    Color ink,
    Color ink2,
    Color accent,
  ) {
    final (fromRaw, toRaw) = splitRouteCities(entry.locationNote);
    final from = fromRaw.isNotEmpty ? fromRaw : entry.title;
    final to = toRaw;
    final hasRoute = to.isNotEmpty;
    final extras = s.extras;
    final trainNo = _resolveTicketBrandNo(s.skinId, extras.trainNo);
    final seatText = _resolveTicketSeatNote(s.skinId, extras.seatNote);
    final meetCount = extras.totalMeetingCount;
    final serialText = meetCount > 0 ? '第$meetCount次重逢' : 'NEXT MEETING';

    if (!isWide) {
      return Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            extras.trainNo.trim().isEmpty ? '520次' : trainNo,
            style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: accent, letterSpacing: 0.4),
          ),
          Text(
            hasRoute ? '$from · $to' : from,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: ink),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text('${comp.primaryDays}', style: displayStyle(size: 36, color: ink)),
              const SizedBox(width: 2),
              Text('天', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: accent)),
            ],
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 5),
            decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(99)),
            alignment: Alignment.center,
            child: Text(
              meetingActionLabel(comp),
              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white),
            ),
          ),
        ],
      );
    }

    final isCountingFuture = comp.direction == TimeDirection.future && comp.targetDate != null;
    final lastMetDesc = switch (comp.lastMetDaysAgo) {
      final int d when d > 0 => '上次 $d天前',
      0 when !isCountingFuture => '上次见面：今天',
      _ => '',
    };
    final targetDateStr = comp.targetDate != null
        ? formatIsoDate(comp.targetDate!)
        : entry.anchorDate;
    final metaLine = lastMetDesc.isNotEmpty
        ? '$targetDateStr · $lastMetDesc'
        : targetDateStr;
    final maxCityLen = math.max(from.length, to.length);
    final stationFontSize = maxCityLen <= 2 ? 18.0 : (maxCityLen == 3 ? 15.5 : 13.5);

    return Row(
      children: [
        Expanded(
          flex: 635,
          child: Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  serialText,
                  style: TextStyle(fontSize: 9.2, color: accent, fontWeight: FontWeight.w800, letterSpacing: 0.4),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        from,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: stationFontSize, fontWeight: FontWeight.w900, color: ink),
                      ),
                    ),
                    if (hasRoute) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              trainNo,
                              style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w800, color: accent, height: 1.0),
                            ),
                            const SizedBox(height: 2),
                            CustomPaint(
                              size: const Size(38, 7),
                              painter: _RailwayArrowPainter(color: accent),
                            ),
                          ],
                        ),
                      ),
                      Flexible(
                        child: Text(
                          to,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: stationFontSize, fontWeight: FontWeight.w900, color: ink),
                        ),
                      ),
                    ],
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(metaLine, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 9.8, color: ink2)),
                    const SizedBox(height: 1.5),
                    Text(seatText, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 9.2, color: ink2)),
                  ],
                ),
              ],
            ),
          ),
        ),
        Expanded(
          flex: 365,
          child: Padding(
            padding: const EdgeInsets.only(left: 10),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(comp.directionLabel, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: ink2)),
                const SizedBox(height: 2),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text('${comp.primaryDays}', style: displayStyle(size: 34, color: ink)),
                    const SizedBox(width: 2),
                    Text('天', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: accent)),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(99)),
                  alignment: Alignment.center,
                  child: Text(
                    meetingActionLabel(comp),
                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMilestone(TimeEntryComputation comp, Color ink, Color ink2, Color accent) {
    final progress = (comp.progressRatio ?? 0.0).clamp(0.0, 1.0);
    final pct = (progress * 100).toStringAsFixed(1);

    if (!isWide) {
      return Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: ink)),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: AspectRatio(
                aspectRatio: 1,
                child: CustomPaint(
                  painter: _MilestoneRingPainter(
                    progress: progress,
                    trackColor: ink.withValues(alpha: 0.14),
                    fillColor: accent,
                  ),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${comp.primaryDays}',
                          style: displayStyle(
                            size: '${comp.primaryDays}'.length >= 5 ? 24 : 30,
                            color: ink,
                          ),
                        ),
                        Text(
                          '天',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: accent,
                            height: 1.0,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Text(
            progress >= 1.0 ? '已达成 100%' : '已完成 $pct%',
            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: accent),
          ),
        ],
      );
    }

    final totalDays = comp.nextMilestoneTarget ?? entry.targetDays ?? 0;
    final elapsedDays = comp.elapsedDays ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                entry.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: ink),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                progress >= 1.0 ? '已达成 100%' : '已完成 $pct%',
                style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: accent),
              ),
            ),
          ],
        ),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      comp.directionLabel,
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: accent, height: 1.0),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text('${comp.primaryDays}', style: displayStyle(size: 38, color: ink)),
                        const SizedBox(width: 3),
                        Text('天', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: accent)),
                      ],
                    ),
                  ],
                ),
              ),
              if (totalDays > 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        elapsedDays > 0 ? '已走 ${_formatGroupedInt(elapsedDays)} 天' : '尚未开始',
                        style: TextStyle(fontSize: 9.5, color: ink2),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '共 ${_formatGroupedInt(totalDays)} 天',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: accent),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 7,
            backgroundColor: ink.withValues(alpha: 0.14),
            valueColor: AlwaysStoppedAnimation(accent),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('${entry.anchorDate} 起', style: TextStyle(fontSize: 10, color: ink2)),
            Text(comp.targetDate != null ? '${formatIsoDate(comp.targetDate!)} 达成' : '', style: TextStyle(fontSize: 10, color: ink2)),
          ],
        ),
      ],
    );
  }

  Widget _buildJournal(TimeEntryComputation comp, Color ink, Color ink2, Color accent) {
    final footText = (entry.displayFormat == 'dh' && comp.hours != null)
        ? '${comp.dhDays ?? comp.primaryDays}天 ${comp.hours}小时'
        : (entry.displayFormat == 'ymd'
            ? formatYmdText(comp)
            : (comp.targetDate != null ? formatIsoDate(comp.targetDate!) : entry.anchorDate));

    if (isWide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: ink),
                ),
                const SizedBox(height: 6),
                Text(
                  footText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: ink2, fontFeatures: const [FontFeature.tabularFigures()]),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(comp.directionLabel, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: accent)),
              const SizedBox(height: 2),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text('${comp.primaryDays}', style: displayStyle(size: 42, color: ink)),
                  const SizedBox(width: 3),
                  Text('天', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: accent)),
                ],
              ),
            ],
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Column(
          children: [
            const SizedBox(height: 6),
            Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: ink)),
            const SizedBox(height: 2),
            Text(comp.directionLabel, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: ink2)),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text('${comp.primaryDays}', style: displayStyle(size: 40, color: ink)),
            const SizedBox(width: 3),
            Text('天', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: accent)),
          ],
        ),
        Column(
          children: [
            CustomPaint(
              size: const Size(double.infinity, 2),
              painter: _DashedHLinePainter(color: ink.withValues(alpha: 0.22)),
            ),
            const SizedBox(height: 5),
            Text(
              footText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10.5, color: ink2, fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ],
        ),
      ],
    );
  }
}

/// 裁出真·登机牌 67% 副联处上下小半圆撕口的 Clipper（无左右撕口）。
class _BoardingPassClipper extends CustomClipper<Path> {
  const _BoardingPassClipper();

  @override
  Path getClip(Size size) {
    final outer = Path()
      ..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(24)));
    final splitX = size.width * 0.67;
    const r = 6.0;
    final topSmall = Path()..addOval(Rect.fromCircle(center: Offset(splitX, 0), radius: r));
    final botSmall = Path()..addOval(Rect.fromCircle(center: Offset(splitX, size.height), radius: r));
    var p = Path.combine(PathOperation.difference, outer, topSmall);
    p = Path.combine(PathOperation.difference, p, botSmall);
    return p;
  }

  @override
  bool shouldReclip(covariant _BoardingPassClipper oldClipper) => false;
}

/// 裁出通用手帐票根左右半圆撕口 + 中缝上下小半圆卡口的 Clipper。
class _TicketNotchClipper extends CustomClipper<Path> {
  const _TicketNotchClipper({required this.hasNotches});
  final bool hasNotches;

  @override
  Path getClip(Size size) {
    final outer = Path()
      ..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(22)));
    if (!hasNotches) return outer;
    const r = 10.0;
    final left = Path()..addOval(Rect.fromCircle(center: Offset(0, size.height / 2), radius: r));
    final right = Path()..addOval(Rect.fromCircle(center: Offset(size.width, size.height / 2), radius: r));
    final splitX = size.width * 0.635;
    final topSmall = Path()..addOval(Rect.fromCircle(center: Offset(splitX, 0), radius: 5.5));
    final botSmall = Path()..addOval(Rect.fromCircle(center: Offset(splitX, size.height), radius: 5.5));
    var p = Path.combine(PathOperation.difference, outer, left);
    p = Path.combine(PathOperation.difference, p, right);
    p = Path.combine(PathOperation.difference, p, topSmall);
    p = Path.combine(PathOperation.difference, p, botSmall);
    return p;
  }

  @override
  bool shouldReclip(covariant _TicketNotchClipper oldClipper) => oldClipper.hasNotches != hasNotches;
}

/// 经典中国铁路单边细长矢量箭头（水平杆 + 右端上扬单边锐锋，杜绝 Emoji 回退）。
class _RailwayArrowPainter extends CustomPainter {
  const _RailwayArrowPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final midY = size.height * 0.72;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    final stroke = Paint()
      ..color = color
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    canvas.drawLine(Offset(0, midY), Offset(size.width - 1, midY), stroke);
    final head = Path()
      ..moveTo(size.width - 11.5, midY - 4.2)
      ..lineTo(size.width, midY)
      ..lineTo(size.width - 9.0, midY)
      ..close();
    canvas.drawPath(head, paint);
  }

  @override
  bool shouldRepaint(covariant _RailwayArrowPainter oldDelegate) => oldDelegate.color != color;
}

/// 航空登机牌航线绘制器：虚线航迹 + 实心矢量朝右小飞机 + 虚线航迹。
class _FlightRoutePainter extends CustomPainter {
  const _FlightRoutePainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final dashP = Paint()
      ..color = color.withValues(alpha: 0.60)
      ..strokeWidth = 1.2
      ..isAntiAlias = true;
    final gap = size.height * 0.55;
    final leftEnd = size.width / 2 - gap;
    final rightStart = size.width / 2 + gap;
    for (double x = 0; x < leftEnd; x += 5) {
      canvas.drawLine(Offset(x, cy), Offset(math.min(x + 2.8, leftEnd), cy), dashP);
    }
    for (double x = rightStart; x < size.width; x += 5) {
      canvas.drawLine(Offset(x, cy), Offset(math.min(x + 2.8, size.width), cy), dashP);
    }
    _drawPlaneSilhouette(canvas, Offset(size.width / 2, cy), size.height * 0.85, color);
  }

  @override
  bool shouldRepaint(covariant _FlightRoutePainter oldDelegate) => oldDelegate.color != color;
}

/// 朝右对称小飞机剪影（纯矢量 Path，无 Emoji 依赖）。
void _drawPlaneSilhouette(Canvas canvas, Offset center, double size, Color color) {
  final s = size / 24.0;
  final cx = center.dx;
  final cy = center.dy;
  final path = Path()
    ..moveTo(cx + 12 * s, cy)
    ..lineTo(cx + 4 * s, cy - 2 * s)
    ..lineTo(cx - 2 * s, cy - 10 * s)
    ..lineTo(cx - 5 * s, cy - 10 * s)
    ..lineTo(cx - 1.5 * s, cy - 2 * s)
    ..lineTo(cx - 8 * s, cy - 1.6 * s)
    ..lineTo(cx - 11 * s, cy - 5.2 * s)
    ..lineTo(cx - 12.5 * s, cy - 5.2 * s)
    ..lineTo(cx - 10.5 * s, cy)
    ..lineTo(cx - 12.5 * s, cy + 5.2 * s)
    ..lineTo(cx - 11 * s, cy + 5.2 * s)
    ..lineTo(cx - 8 * s, cy + 1.6 * s)
    ..lineTo(cx - 1.5 * s, cy + 2 * s)
    ..lineTo(cx - 5 * s, cy + 10 * s)
    ..lineTo(cx - 2 * s, cy + 10 * s)
    ..lineTo(cx + 4 * s, cy + 2 * s)
    ..close();
  canvas.drawPath(
    path,
    Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true,
  );
}

/// 真火车票 / 航空登机牌专属底层绘制器（完整圆角无撕口、无中缝虚线）。
class _TrainTicketDecorPainter extends CustomPainter {
  const _TrainTicketDecorPainter({
    required this.isWide,
    required this.skinId,
    required this.ink,
    this.bpBrandText = '',
    this.bpStubTopText = '',
  });

  final bool isWide;
  final String skinId;
  final Color ink;
  final String bpBrandText;
  final String bpStubTopText;

  /// 标准 QR Code Version 1-M（21×21，Numeric Mode 编码 `"5201314"`，已通过 OpenCV 解码验证）。
  static const _qrBits = [
    '111111101011101111111',
    '100000100010101000001',
    '101110101111101011101',
    '101110100010001011101',
    '101110100010101011101',
    '100000101100001000001',
    '111111101010101111111',
    '000000000011000000000',
    '101000110111100100101',
    '011011000010000000000',
    '101110100110001001010',
    '010101011010100010000',
    '110000111010001001111',
    '000000001011011101101',
    '111111101111110110100',
    '100000100011011100010',
    '101110100011111111111',
    '101110100010000000000',
    '101110101100001001111',
    '100000100100100010010',
    '111111101000001001111',
  ];

  /// 标准 Code 128C/B 条空宽度串（ISO/IEC 15417，编码 `"5201314"`，共 90 模块、49 位）。
  static const _barcodeWidths =
      '2112322133112221222123211141312212312123212331112';

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    if (skinId == 'ticket_vintage') {
      // 极浅斜向菱形防伪网纹
      final gridP = Paint()
        ..color = const Color(0xFFA82820).withValues(alpha: 0.075)
        ..strokeWidth = 0.8;
      for (double x = -h; x < w + h; x += 14) {
        canvas.drawLine(Offset(x, 0), Offset(x + h, h), gridP);
        canvas.drawLine(Offset(x + h, 0), Offset(x, h), gridP);
      }
      // 底部柔和淡朱红收边带
      canvas.drawRect(
        Rect.fromLTWH(0, h - 10, w, 10),
        Paint()..color = const Color(0xFFC25B53).withValues(alpha: 0.55),
      );
      if (isWide) {
        // 顶右复古红线圆形「爱」印章
        final stampCenter = Offset(w - 28, 18);
        final stampPaint = Paint()
          ..color = const Color(0xFFA82820).withValues(alpha: 0.78)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2;
        canvas.drawCircle(stampCenter, 8.5, stampPaint);
        final tp = TextPainter(
          text: const TextSpan(
            text: '爱',
            style: TextStyle(
              fontSize: 9.0,
              fontWeight: FontWeight.w800,
              color: Color(0xCCA82820),
              height: 1.0,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, stampCenter - Offset(tp.width / 2, tp.height / 2));

        // 底部淡朱红带正上方真实可扫 Code 128C/B 条形码（无白底自然印在红纸上，编码 "5201314"）
        const unit = 0.90;
        final bcP = Paint()
          ..color = const Color(0xFF23100E)
          ..isAntiAlias = false;
        var bx = 16.0;
        final byTop = h - 10 - 4 - 13;
        final byBot = byTop + 13;
        for (var i = 0; i < _barcodeWidths.length; i++) {
          final bw = (_barcodeWidths.codeUnitAt(i) - 48) * unit;
          if (i % 2 == 0) {
            canvas.drawRect(Rect.fromLTRB(bx, byTop, bx + bw, byBot), bcP);
          }
          bx += bw;
        }
      }
    } else if (skinId == 'ticket_boarding') {
      // 真·登机牌：航空深海蓝渐变顶带 + 香槟金细线 + 67% 撕联虚线 + 极淡航线弧线水印 + 主联底部无白底 Code 128 条形码
      const headerH = 28.0;
      canvas.drawRect(
        Rect.fromLTWH(0, 0, w, headerH),
        Paint()
          ..shader = const LinearGradient(
            colors: [Color(0xFF0F3B6C), Color(0xFF1D60A6)],
          ).createShader(Rect.fromLTWH(0, 0, w, headerH)),
      );
      canvas.drawRect(
        Rect.fromLTWH(0, headerH, w, 1.4),
        Paint()..color = const Color(0xFFD4A44A),
      );
      final arcP = Paint()
        ..color = const Color(0xFF12457A).withValues(alpha: 0.048)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0;
      canvas.drawCircle(Offset(w * 0.44, h * 0.80), 76, arcP);
      canvas.drawCircle(Offset(w * 0.44, h * 0.80), 52, arcP);

      if (isWide) {
        final splitX = w * 0.67;
        const headerCy = headerH * 0.50;
        _drawPlaneSilhouette(canvas, const Offset(18, headerCy), 9.5, Colors.white);

        // 顶带文字与左侧小飞机共用 headerCy 中线绘制，确保 1:1 绝对居中
        if (bpBrandText.isNotEmpty) {
          final bt = TextPainter(
            text: TextSpan(
              text: bpBrandText,
              style: const TextStyle(
                fontSize: 8.8,
                fontWeight: FontWeight.w800,
                color: Colors.white,
                letterSpacing: 0.5,
                height: 1.0,
              ),
            ),
            textDirection: TextDirection.ltr,
            maxLines: 1,
          )..layout(maxWidth: splitX - 36);
          bt.paint(canvas, Offset(28, headerCy - bt.height / 2));
        }
        if (bpStubTopText.isNotEmpty) {
          final st = TextPainter(
            text: TextSpan(
              text: bpStubTopText,
              style: const TextStyle(
                fontSize: 8.8,
                fontWeight: FontWeight.w800,
                color: Colors.white,
                height: 1.0,
              ),
            ),
            textDirection: TextDirection.ltr,
            maxLines: 1,
          )..layout(maxWidth: w - splitX - 18);
          st.paint(canvas, Offset(splitX + 10, headerCy - st.height / 2));
        }

        final dashP = Paint()
          ..color = const Color(0xFF134B84).withValues(alpha: 0.34)
          ..strokeWidth = 1.1;
        for (double y = headerH + 4; y < h - 7; y += 6.5) {
          canvas.drawLine(Offset(splitX, y), Offset(splitX, math.min(y + 3.5, h - 7)), dashP);
        }

        // 主联左下方真实可扫 Code 128C/B 条形码（无白底直接印在珍珠白卡纸上，编码 "5201314"）
        const unit = 0.90;
        final bcP = Paint()
          ..color = const Color(0xFF0D2238)
          ..isAntiAlias = false;
        var bx = 14.0;
        final byTop = h - 6 - 11;
        final byBot = byTop + 11;
        for (var i = 0; i < _barcodeWidths.length; i++) {
          final bw = (_barcodeWidths.codeUnitAt(i) - 48) * unit;
          if (i % 2 == 0) {
            canvas.drawRect(Rect.fromLTRB(bx, byTop, bx + bw, byBot), bcP);
          }
          bx += bw;
        }
      }
    } else {
      // 新式蓝票极淡高铁流线斜光带
      final stripe = Path()
        ..moveTo(w * 0.44, 0)
        ..lineTo(w * 0.60, 0)
        ..lineTo(w * 0.42, h)
        ..lineTo(w * 0.26, h)
        ..close();
      canvas.drawPath(stripe, Paint()..color = const Color(0xFF125C94).withValues(alpha: 0.065));

      final bandH = isWide ? 16.0 : 10.0;
      canvas.drawRect(
        Rect.fromLTWH(0, h - bandH, w, bandH),
        Paint()..color = const Color(0xFF4F9ED0).withValues(alpha: 0.72),
      );
      if (isWide) {
        final tp = TextPainter(
          text: const TextSpan(
            text: '仅供两人重逢检票使用',
            style: TextStyle(
              fontSize: 7.5,
              fontWeight: FontWeight.w700,
              color: Color(0xEEFFFFFF),
              letterSpacing: 0.8,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(16, h - bandH + (bandH - tp.height) / 2));

        // 右下角真实可扫 QR Version 1-M 二维码（无白底直接印在高铁蓝票上，编码 "5201314"）
        const cell = 1.8;
        final qrSize = _qrBits.length * cell;
        final qx = w - 14 - qrSize;
        final qy = h - bandH - 6 - qrSize;
        final qrP = Paint()
          ..color = const Color(0xFF10283B)
          ..isAntiAlias = false;
        for (var r = 0; r < _qrBits.length; r++) {
          final row = _qrBits[r];
          for (var c = 0; c < row.length; c++) {
            if (row[c] == '1') {
              canvas.drawRect(
                Rect.fromLTWH(qx + c * cell, qy + r * cell, cell, cell),
                qrP,
              );
            }
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TrainTicketDecorPainter old) =>
      old.isWide != isWide ||
      old.skinId != skinId ||
      old.ink != ink ||
      old.bpBrandText != bpBrandText ||
      old.bpStubTopText != bpStubTopText;
}

/// 通用手帐撕口票根底层（仅画垂直打孔虚线与柔和外描边）。
class _StubTicketDecorPainter extends CustomPainter {
  const _StubTicketDecorPainter({
    required this.isWide,
    required this.ink,
    required this.border,
  });

  final bool isWide;
  final Color ink;
  final Color border;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (isWide) {
      final splitX = w * 0.635;
      final dashP = Paint()
        ..color = ink.withValues(alpha: 0.25)
        ..strokeWidth = 1.2;
      for (double y = 10; y < h - 10; y += 8) {
        canvas.drawLine(Offset(splitX, y), Offset(splitX, math.min(y + 4.2, h - 10)), dashP);
      }
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(22)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = border,
    );
  }

  @override
  bool shouldRepaint(covariant _StubTicketDecorPainter old) =>
      old.isWide != isWide || old.ink != ink || old.border != border;
}

class _MilestoneRingPainter extends CustomPainter {
  const _MilestoneRingPainter({
    required this.progress,
    required this.trackColor,
    required this.fillColor,
  });

  final double progress;
  final Color trackColor;
  final Color fillColor;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 7.0;
    final rect = Offset(stroke / 2, stroke / 2) & Size(size.width - stroke, size.height - stroke);
    final trackP = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    final fillP = Paint()
      ..color = fillColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2, false, trackP);
    if (progress > 0) {
      canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * progress.clamp(0.0, 1.0), false, fillP);
    }
  }

  @override
  bool shouldRepaint(covariant _MilestoneRingPainter old) =>
      old.progress != progress || old.fillColor != fillColor || old.trackColor != trackColor;
}

class _DashedHLinePainter extends CustomPainter {
  const _DashedHLinePainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.2;
    for (double x = 0; x < size.width; x += 8) {
      canvas.drawLine(Offset(x, size.height / 2), Offset(math.min(x + 4, size.width), size.height / 2), p);
    }
  }

  @override
  bool shouldRepaint(covariant _DashedHLinePainter old) => old.color != color;
}

/// 精确按归一化裁剪矩形 `[l, t, r, b]` 渲染卡片原图背景的底层组件。
///
/// 数学模型与 Android 原生 `TimeWidgetRenderer.drawCroppedPhoto` 100% 同构：
/// 先按归一化子区裁出感兴趣区域，再按容器真实宽高比做 `cover` 居中裁切，最后叠加暗角遮罩。
class _CroppedBgPhotoLayer extends StatefulWidget {
  const _CroppedBgPhotoLayer({
    required this.file,
    required this.cropRect,
    required this.scrimOpacity,
    required this.decodeWidth,
  });

  final File file;
  final List<double>? cropRect;
  final double scrimOpacity;
  final int decodeWidth;

  @override
  State<_CroppedBgPhotoLayer> createState() => _CroppedBgPhotoLayerState();
}

class _CroppedBgPhotoLayerState extends State<_CroppedBgPhotoLayer> {
  ImageStream? _stream;
  ImageStreamListener? _listener;
  ui.Image? _image;

  int? _lastModifiedMs;

  @override
  void initState() {
    super.initState();
    _captureStamp();
    _resolveImage();
  }

  void _captureStamp() {
    try {
      _lastModifiedMs = widget.file.lastModifiedSync().millisecondsSinceEpoch;
    } catch (_) {
      _lastModifiedMs = null;
    }
  }

  @override
  void didUpdateWidget(covariant _CroppedBgPhotoLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    int? nextMs;
    try {
      nextMs = widget.file.lastModifiedSync().millisecondsSinceEpoch;
    } catch (_) {
      nextMs = null;
    }
    if (oldWidget.file.path != widget.file.path ||
        oldWidget.decodeWidth != widget.decodeWidth ||
        nextMs != _lastModifiedMs) {
      _lastModifiedMs = nextMs;
      _detachListener();
      _resolveImage();
    }
  }

  @override
  void dispose() {
    _detachListener();
    super.dispose();
  }

  void _detachListener() {
    if (_stream != null && _listener != null) {
      _stream!.removeListener(_listener!);
    }
    _stream = null;
    _listener = null;
  }

  void _resolveImage() {
    final provider = ResizeImage.resizeIfNeeded(
      widget.decodeWidth,
      null,
      FileImage(widget.file),
    );
    final stream = provider.resolve(const ImageConfiguration());
    final listener = ImageStreamListener(
      (info, _) {
        if (!mounted) return;
        setState(() {
          _image = info.image;
        });
      },
      onError: (_, _) {
        if (!mounted) return;
        setState(() {
          _image = null;
        });
      },
    );
    _stream = stream;
    _listener = listener;
    stream.addListener(listener);
  }

  @override
  Widget build(BuildContext context) {
    final img = _image;
    if (img == null) {
      return ColoredBox(
        color: Colors.black.withValues(alpha: widget.scrimOpacity * 0.6),
      );
    }
    return CustomPaint(
      painter: _CroppedBgPhotoPainter(
        image: img,
        cropRect: widget.cropRect,
        scrimOpacity: widget.scrimOpacity,
      ),
    );
  }
}

class _CroppedBgPhotoPainter extends CustomPainter {
  const _CroppedBgPhotoPainter({
    required this.image,
    required this.cropRect,
    required this.scrimOpacity,
  });

  final ui.Image image;
  final List<double>? cropRect;
  final double scrimOpacity;

  @override
  void paint(Canvas canvas, Size size) {
    final srcW = image.width.toDouble();
    final srcH = image.height.toDouble();
    double regL = 0, regT = 0, regR = srcW, regB = srcH;
    final cr = cropRect;
    if (cr != null && cr.length == 4) {
      final l = cr[0].clamp(0.0, 1.0) * srcW;
      final t = cr[1].clamp(0.0, 1.0) * srcH;
      final r = cr[2].clamp(0.0, 1.0) * srcW;
      final b = cr[3].clamp(0.0, 1.0) * srcH;
      if (r > l + 4 && b > t + 4) {
        regL = l;
        regT = t;
        regR = r;
        regB = b;
      }
    }

    final regW = regR - regL;
    final regH = regB - regT;
    final targetAspect = size.width / size.height;
    final regAspect = regW / regH;
    final Rect srcRect;
    if (regAspect > targetAspect) {
      final cw = regH * targetAspect;
      final left = regL + (regW - cw) / 2;
      srcRect = Rect.fromLTWH(left, regT, cw, regH);
    } else {
      final ch = regW / targetAspect;
      final top = regT + (regH - ch) / 2;
      srcRect = Rect.fromLTWH(regL, top, regW, ch);
    }

    canvas.drawImageRect(
      image,
      srcRect,
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.medium,
    );
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = Colors.black.withValues(alpha: scrimOpacity),
    );
  }

  @override
  bool shouldRepaint(covariant _CroppedBgPhotoPainter old) =>
      old.image != image ||
      old.scrimOpacity != scrimOpacity ||
      old.cropRect?.join(',') != cropRect?.join(',');
}
