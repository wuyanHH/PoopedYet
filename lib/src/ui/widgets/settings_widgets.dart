import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../theme/tokens.dart';

/// 设置类的页面外壳：应用栏 + 可滚动内容 + 分组标题。
///
/// 设置页、屙屎人管理、默认备注管理都用它 ——
/// 各写一份的话，返回箭头的位置、标题字号、页面底色迟早各不相同。
class SettingsScaffold extends StatelessWidget {
  const SettingsScaffold({
    super.key,
    required this.title,
    required this.child,
    this.actions = const [],
    this.bottomBar,
  });

  final String title;
  final Widget child;

  /// 应用栏右侧的动作（新增、排序等）。
  final List<Widget> actions;

  /// 固定在底部的操作条（筛选页的「应用」就挂在这里）。
  ///
  /// 用 `bottomNavigationBar` 而不是 Stack 叠一层：
  /// 叠的话内容会滚到底条下面，得给列表补底部内边距，很容易忘。
  final Widget? bottomBar;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final viewInsetsBottom = MediaQuery.viewInsetsOf(context).bottom;

    return Scaffold(
      backgroundColor: t.paper,
      bottomNavigationBar: bottomBar == null
          ? null
          : Container(
              decoration: BoxDecoration(
                color: t.paper,
                border: Border(
                  top: BorderSide(color: t.lineSoft, width: 1.0),
                ),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    8,
                    16,
                    viewInsetsBottom > 0
                        ? 10.0
                        : (bottomInset > 0 ? 4.0 : 12.0),
                  ),
                  child: bottomBar,
                ),
              ),
            ),
      body: SafeArea(
        // 让滚动内容在全面屏下自然铺满至底部，避免在手势小白条处形成生硬的截断缝隙
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 8, 12, 4),
              child: Row(
                children: [
                  _BackButton(),
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                        color: t.ink,
                      ),
                    ),
                  ),
                  ...actions,
                ],
              ),
            ),
            Expanded(
              // 在设置根骨架统一注入高刷顺滑滚动物理，确保一级设置页与所有二级设置页
              // 的滚动手感与主页、历史页完全一致（不覆盖内部显式声明的 NeverScrollableScrollPhysics）
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context).copyWith(
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                ),
                child: child,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 主操作按钮（「应用」「存档」这类）。
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
  });

  final String label;
  final IconData? icon;

  /// null = 禁用（降透明度）。
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final enabled = onTap != null;

    return PressScaleTap(
      onTap: onTap,
      scale: 0.96,
      child: Opacity(
        opacity: enabled ? 1 : 0.4,
        child: Container(
          height: 48,
          decoration: BoxDecoration(
            gradient: t.brandGradient,
            borderRadius: BorderRadius.circular(14),
            boxShadow: enabled ? t.brandShadow : null,
          ),
          alignment: Alignment.center,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 17, color: Colors.white),
                const SizedBox(width: 8),
              ],
              Text(
                label,
                style: displayStyle(
                  size: 15,
                  letterSpacing: 2,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BackButton extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Tooltip(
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
    );
  }
}

/// 分组标题（「屙屎人」「日历」「数据」…）。
class SettingsSectionLabel extends StatelessWidget {
  const SettingsSectionLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          color: t.ink3,
          letterSpacing: 1.2,
        ),
      ),
    );
  }
}

/// 设置项卡片：把若干个 [SettingsRow] 装进一张白卡。
///
/// ## 这张卡为什么画得这么"素"
///
/// 它原来是「外层 `Container` 挂一圈 `blurRadius: 4` 的投影 + 内层 `Material`
/// 用 `shape` 配 `clipBehavior: Clip.antiAlias` 裁圆角」。单看一张卡没问题，
/// 但设置页一屏里就叠着 1~2 张**整卡大小**的卡，而这两笔开销都跟面积成正比：
///
/// - `BoxShadow` 的模糊要走一次离屏渲染，尺寸是整张卡片（设置页那张
///   「日历与列表」有 7 行、五百多像素高，一屏几乎就是一整张）；
/// - `Material` 一旦给了 `shape`，绘制就会退化成 `PhysicalShape`，
///   裁剪用的是 `ShapeBorderClipper` 生成的通用 `Path`，引擎认不出
///   它其实是个圆角矩形，也就走不了快速路径。
///
/// 在 release 的 Impeller 后端下这两笔钱**每帧都要重付**（它的图片层不做
/// 光栅缓存），于是设置页上下滚动就一顿一顿的。现在改成：
///
/// - 卡片层次交给 `Border.all` 的 1px 描边承担。深色模式取深一档的 [t.line]，
///   补上原先那层 20% 黑阴影的分离度；浅色模式的阴影本来就只有 3% alpha，
///   去掉之后肉眼基本无感；
/// - 圆角裁剪下沉到 `ClipRRect`（走 clipRRect 快速路径），并且**套在
///   `Material` 外面** —— InkWell 的水波纹是由 `Material` 的墨水层绘制的，
///   套在里面就裁不到它了，这也是 [SettingsRow] 里那些 `InkWell`
///   依然被裁在圆角内的原因。
class SettingsCard extends StatelessWidget {
  const SettingsCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final cardRadius = BorderRadius.circular(PoopRadii.card);

    return RepaintBoundary(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          borderRadius: cardRadius,
          border: Border.all(color: t.isDark ? t.line : t.lineSoft),
        ),
        child: ClipRRect(
          borderRadius: cardRadius,
          // 外层已有 1px 描边覆盖圆角边缘，改用 hardEdge 免除滚动时整卡抗锯齿离屏裁剪开销
          clipBehavior: Clip.hardEdge,
          child: Material(
            color: t.surface,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0)
                    Container(
                      height: 1,
                      margin: const EdgeInsets.symmetric(horizontal: 16),
                      color: t.lineSoft,
                    ),
                  children[i],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 一行设置项。
///
/// [leading] 是左边的色块图标；[trailing] 放开关、箭头或一段值文本。
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.title,
    this.subtitle,
    this.subtitleWidget,
    this.leading,
    this.leadingColor,
    this.leadingBackground,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.borderRadius,
    this.danger = false,
  });

  final String title;
  final String? subtitle;
  final Widget? subtitleWidget;
  final IconData? leading;
  final Color? leadingColor;
  final Color? leadingBackground;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final BorderRadius? borderRadius;

  /// 危险操作（删除、清空）用红字。
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final titleColor = danger ? t.danger : t.ink;
    final effectiveBackground = leadingBackground ??
        (danger ? t.danger.withValues(alpha: 0.12) : t.brandSoft);
    final effectiveColor = leadingColor ?? (danger ? t.danger : t.brandInk);

    final row = Padding(
      padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
      child: Row(
        children: [
          if (leading != null) ...[
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: effectiveBackground,
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Icon(leading, size: 16, color: effectiveColor),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: titleColor,
                  ),
                ),
                if (subtitleWidget != null) ...[
                  const SizedBox(height: 5),
                  subtitleWidget!,
                ] else if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: t.ink3,
                      height: 1.35,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 10), trailing!],
        ],
      ),
    );

    if (onTap == null && onLongPress == null) return row;
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: borderRadius,
      child: row,
    );
  }
}

/// 右侧的箭头。
class SettingsChevron extends StatelessWidget {
  const SettingsChevron({super.key});

  @override
  Widget build(BuildContext context) => Icon(
        LucideIcons.chevronRight,
        size: 17,
        color: context.tokens.ink4,
      );
}

/// 开关样式统一在这里，免得每处各写一个颜色不对的 Switch。
class SettingsSwitch extends StatelessWidget {
  const SettingsSwitch({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Switch(
      value: value,
      onChanged: onChanged,
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return Colors.white.withValues(alpha: 0.65);
        }
        return Colors.white;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        final base = selected ? t.brandFill : t.line;
        if (states.contains(WidgetState.disabled)) {
          return base.withValues(alpha: 0.42);
        }
        return base;
      }),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
  }
}

/// 分段控件滑块视觉层级：
/// - [brand]：主导航/核心切换，焦糖渐变滑块配白字；
/// - [surface]：次级筛选（如统计页周期条），白玉滑块配焦糖字，与顶栏主导航拉开层次。
enum SettingsSegmentedTone {
  brand,
  surface,
}

/// 一排分段选项（每周起始日、日历字号、统计范围、明细/统计）。
///
/// 视觉与交互规范统一：
/// - 采用统一的 [PoopMotions] 动效令牌（滑块平移 240ms easeOutCubic、文字过渡 180ms easeOutCubic）
/// - 底层为平滑物理平移的胶囊滑块与柔和暖调阴影，消除突兀生硬的生切感
/// - 支持 [tone] 切换主/次级视觉层级
/// - 支持 [expanded] 全宽等分模式（如统计页 5 档周期选择器）
/// - 支持 [indicatorProgress] 外部连续进度驱动（如 `PageView` 左右滑动时 1:1 跟手）
/// - 支持按压微缩放手感反馈，与全应用标杆控件对齐
class SettingsSegmented<T> extends StatelessWidget {
  const SettingsSegmented({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.tone = SettingsSegmentedTone.brand,
    this.expanded = false,
    this.itemHeight = 26.0,
    this.indicatorProgress,
    this.itemKeyBuilder,
  });

  /// 显示文案 -> 值。
  final List<(String, T)> options;
  final T value;
  final ValueChanged<T> onChanged;

  /// 滑块视觉层级，默认使用主品牌渐变 [SettingsSegmentedTone.brand]。
  final SettingsSegmentedTone tone;

  /// 为 true 时撑满父容器宽度，各选项等宽分布。
  final bool expanded;

  /// 单个选项槽高度，默认 26px。
  final double itemHeight;

  /// 可选外部连续滑块进度（取值 `0.0 ~ options.length - 1`）。
  /// 传入后滑块使用普通 [Align] 实时跟手定位，不与 [AnimatedAlign] 叠动画。
  final double? indicatorProgress;

  /// 可选为每个选项分配自定义 Key（便于定位与测试）。
  final Key? Function(T value)? itemKeyBuilder;

  static const double _padding = 2.5;
  static const int _maxMeasureCacheEntries = 64;

  /// 有界 LRU 测量缓存：避免 Tab 左右滑动期间每帧重复创建并 layout 多个 TextPainter。
  static final LinkedHashMap<String, double> _measureCache =
      LinkedHashMap<String, double>();

  double _measureMaxLabelWidth(
    TextScaler textScaler,
    TextDirection textDirection, {
    required bool boldText,
    String? fontFamily,
  }) {
    final keyBuf = StringBuffer()
      ..write(textDirection.name)
      ..write('\u0000')
      ..write(boldText ? 'b' : 'n')
      ..write('\u0000')
      ..write(fontFamily ?? '')
      ..write('\u0000')
      ..write(textScaler.scale(12.0).toStringAsFixed(2));
    for (final option in options) {
      keyBuf
        ..write('\u0000')
        ..write(option.$1);
    }
    final key = keyBuf.toString();
    final cached = _measureCache.remove(key);
    if (cached != null) {
      _measureCache[key] = cached;
      return cached;
    }

    final measureStyle = TextStyle(
      fontSize: 12,
      fontWeight: boldText ? FontWeight.w800 : FontWeight.w700,
      letterSpacing: 0.3,
      fontFamily: fontFamily,
    );
    var maxLabelWidth = 0.0;
    for (final option in options) {
      final tp = TextPainter(
        text: TextSpan(text: option.$1, style: measureStyle),
        maxLines: 1,
        textDirection: textDirection,
        textScaler: textScaler,
      )..layout();
      if (tp.width > maxLabelWidth) maxLabelWidth = tp.width;
      tp.dispose();
    }
    _measureCache[key] = maxLabelWidth;
    while (_measureCache.length > _maxMeasureCacheEntries) {
      _measureCache.remove(_measureCache.keys.first);
    }
    return maxLabelWidth;
  }

  @override
  Widget build(BuildContext context) {
    if (options.isEmpty) return const SizedBox.shrink();
    final t = context.tokens;
    final n = options.length;
    final selectedIndex = options.indexWhere((e) => e.$2 == value);
    final validIndex = selectedIndex >= 0 ? selectedIndex : 0;

    final double alignmentX;
    if (n <= 1) {
      alignmentX = 0.0;
    } else if (indicatorProgress != null) {
      final clamped = indicatorProgress!.clamp(0.0, (n - 1).toDouble());
      alignmentX = -1.0 + (2.0 * clamped / (n - 1));
    } else {
      alignmentX = -1.0 + (2.0 * validIndex / (n - 1));
    }

    // 通过 TextPainter 按当前真实字号缩放系数与文本方向逐项测量文案物理宽度（带 LRU 缓存），
    // 彻底杜绝按字符数硬算在「4×2 宽幅」或系统大字号下超出滑块/容器边界。
    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);
    final boldText = MediaQuery.boldTextOf(context);
    final fontFamily = DefaultTextStyle.of(context).style.fontFamily;
    final maxLabelWidth = _measureMaxLabelWidth(
      textScaler,
      textDirection,
      boldText: boldText,
      fontFamily: fontFamily,
    );
    final fixedItemWidth = (maxLabelWidth + 24.0).clamp(40.0, double.infinity);

    final isSurfaceTone = tone == SettingsSegmentedTone.surface;
    final selectedTextColor = isSurfaceTone ? t.brandInk : Colors.white;
    final sliderDecoration = isSurfaceTone
        ? BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(PoopRadii.pill),
            border: Border.all(color: t.lineSoft, width: 0.8),
            boxShadow: [
              BoxShadow(
                color: t.isDark
                    ? const Color(0x28000000)
                    : const Color(0x102D1B0D),
                blurRadius: 4,
                offset: const Offset(0, 1),
              ),
            ],
          )
        : BoxDecoration(
            gradient: t.brandGradient,
            borderRadius: BorderRadius.circular(PoopRadii.pill),
            boxShadow: t.brandShadow,
          );

    Widget buildTrack(bool effectiveExpanded) {
      final Widget ic = effectiveExpanded
          ? FractionallySizedBox(
              widthFactor: n > 0 ? 1.0 / n : 1.0,
              heightFactor: 1.0,
              child: DecoratedBox(decoration: sliderDecoration),
            )
          : Container(
              width: fixedItemWidth,
              height: itemHeight,
              decoration: sliderDecoration,
            );

      final Widget s = indicatorProgress != null
          ? Align(
              alignment: Alignment(alignmentX, 0),
              child: ic,
            )
          : AnimatedAlign(
              duration: PoopMotions.switchDuration,
              curve: PoopMotions.switchCurve,
              alignment: Alignment(alignmentX, 0),
              child: ic,
            );

      return Container(
        width: effectiveExpanded ? double.infinity : fixedItemWidth * n + _padding * 2,
        height: itemHeight + _padding * 2,
        padding: const EdgeInsets.all(_padding),
        decoration: BoxDecoration(
          color: t.paperDeep,
          borderRadius: BorderRadius.circular(PoopRadii.pill),
        ),
        child: Stack(
          children: [
            s,
            // 上层点击与文字层
            Row(
              mainAxisSize: effectiveExpanded ? MainAxisSize.max : MainAxisSize.min,
              children: [
                for (var i = 0; i < n; i++)
                  if (effectiveExpanded)
                    Expanded(
                      child: _SettingsSegmentedItem(
                        key: itemKeyBuilder?.call(options[i].$2),
                        label: options[i].$1,
                        selected: i == validIndex,
                        selectedTextColor: selectedTextColor,
                        textColorOverride: indicatorProgress != null
                            ? Color.lerp(
                                t.ink3,
                                selectedTextColor,
                                (1.0 - (indicatorProgress! - i).abs())
                                    .clamp(0.0, 1.0),
                              )
                            : null,
                        width: null,
                        height: itemHeight,
                        onTap: () => onChanged(options[i].$2),
                      ),
                    )
                  else
                    _SettingsSegmentedItem(
                      key: itemKeyBuilder?.call(options[i].$2),
                      label: options[i].$1,
                      selected: i == validIndex,
                      selectedTextColor: selectedTextColor,
                      textColorOverride: indicatorProgress != null
                          ? Color.lerp(
                              t.ink3,
                              selectedTextColor,
                              (1.0 - (indicatorProgress! - i).abs())
                                  .clamp(0.0, 1.0),
                            )
                          : null,
                      width: fixedItemWidth,
                      height: itemHeight,
                      onTap: () => onChanged(options[i].$2),
                    ),
              ],
            ),
          ],
        ),
      );
    }

    // 同时兜底两种容器场景：
    // 1. 父容器最大宽度小于自然宽度 → 自动切换为等宽 expanded 模式，绝不横向溢出；
    // 2. 父容器为紧宽度且宽于自然宽度 → 自动撑满等分，避免滑块与文字错位。
    if (expanded) return buildTrack(true);
    final naturalWidth = fixedItemWidth * n + _padding * 2;
    return LayoutBuilder(
      builder: (_, constraints) {
        final exceedsMax = constraints.maxWidth.isFinite &&
            constraints.maxWidth < naturalWidth - 0.5;
        final fillsTight = constraints.hasTightWidth &&
            constraints.maxWidth > naturalWidth + 1.0;
        final effectiveExpanded = exceedsMax || fillsTight;
        return buildTrack(effectiveExpanded);
      },
    );
  }
}

class _SettingsSegmentedItem extends StatelessWidget {
  const _SettingsSegmentedItem({
    super.key,
    required this.label,
    required this.selected,
    required this.selectedTextColor,
    required this.textColorOverride,
    required this.width,
    required this.height,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color selectedTextColor;

  /// 当由外部连续进度驱动时直接传入实时插值色，确保文字与滑块 1:1 同步渐变。
  final Color? textColorOverride;

  final double? width;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    const baseStyle = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.3,
    );

    // 无论是否全宽模式，一律使用 FittedBox(scaleDown) 兜底，
    // 彻底杜绝系统大字号或窄屏容器下文字超出单个 Tab 滑块。
    final labelWidget = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          label,
          maxLines: 1,
          softWrap: false,
        ),
      ),
    );

    return PressScaleTap(
      onTap: onTap,
      scale: 0.94,
      child: SizedBox(
        width: width,
        height: height,
        child: Center(
          child: textColorOverride != null
              ? DefaultTextStyle(
                  style: baseStyle.copyWith(color: textColorOverride),
                  child: labelWidget,
                )
              : AnimatedDefaultTextStyle(
                  duration: PoopMotions.colorDuration,
                  curve: PoopMotions.colorCurve,
                  style: baseStyle.copyWith(
                    color: selected ? selectedTextColor : t.ink3,
                  ),
                  child: labelWidget,
                ),
        ),
      ),
    );
  }
}

// ============================================================================
//  全应用通用按压缩放与弹窗原语
// ============================================================================

/// 通用按压微缩放交互容器，统一全应用按钮手感，消除重复 `_pressed` 状态样板。
class PressScaleTap extends StatefulWidget {
  const PressScaleTap({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scale = 0.95,
    this.duration = PoopMotions.pressDuration,
    this.curve = PoopMotions.pressCurve,
    this.behavior = HitTestBehavior.opaque,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;
  final Duration duration;
  final Curve curve;
  final HitTestBehavior behavior;

  @override
  State<PressScaleTap> createState() => _PressScaleTapState();
}

class _PressScaleTapState extends State<PressScaleTap> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    return GestureDetector(
      behavior: widget.behavior,
      onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
      onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
      onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: AnimatedScale(
        scale: _pressed ? widget.scale : 1.0,
        duration: widget.duration,
        curve: widget.curve,
        child: widget.child,
      ),
    );
  }
}

/// 列表行内统一样式的按压微缩放图标按钮（编辑、删除等）。
class SettingsIconActionButton extends StatelessWidget {
  const SettingsIconActionButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.isDanger = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool isDanger;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final bg = isDanger ? t.danger.withValues(alpha: 0.12) : t.brandSoft;
    final fg = isDanger ? t.danger : t.brandInk;

    return Tooltip(
      message: tooltip,
      child: PressScaleTap(
        scale: 0.9,
        onTap: onTap,
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isDanger
                  ? t.danger.withValues(alpha: 0.22)
                  : t.brandInk.withValues(alpha: 0.2),
              width: 1,
            ),
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 15, color: fg),
        ),
      ),
    );
  }
}

/// 通用手帐风格单行输入弹窗，内置 `try/finally controller.dispose()` 防内存泄漏。
Future<String?> showPoopInputDialog(
  BuildContext context, {
  required String title,
  String initialText = '',
  String hintText = '',
  String confirmLabel = '保存',
  String cancelLabel = '取消',
  int maxLength = 40,
  bool allowEmpty = false,
}) async {
  final t = context.tokens;
  final controller = TextEditingController(text: initialText);
  try {
    return await showDialog<String>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: t.paper,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: t.lineSoft),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    title,
                    style: displayStyle(
                      size: 17.5,
                      letterSpacing: 0.5,
                      color: t.ink,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: controller,
                    autofocus: true,
                    maxLength: maxLength,
                    style: TextStyle(fontSize: 14.5, color: t.ink),
                    decoration: InputDecoration(
                      hintText: hintText,
                      hintStyle: TextStyle(fontSize: 13, color: t.ink3),
                      filled: true,
                      fillColor: t.surface,
                      counterText: '',
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: t.lineSoft),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: t.lineSoft),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: t.brandInk, width: 1.5),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        child: Text(
                          cancelLabel,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: t.ink3,
                          ),
                        ),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: t.brandFill,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                        ),
                        onPressed: () {
                          final val = controller.text.trim();
                          if (!allowEmpty && val.isEmpty) {
                            Navigator.of(ctx).pop();
                            return;
                          }
                          Navigator.of(ctx).pop(val);
                        },
                        child: Text(
                          confirmLabel,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  } finally {
    controller.dispose();
  }
}
