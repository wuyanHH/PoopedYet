import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../theme/tokens.dart';

/// 统一的手帐风底部弹层展示入口（单一来源）。
///
/// 集中收敛透明背景、全高可控、安全区避让与统一进退场动效时长（240ms / 200ms），
/// 禁止在业务页面直接裸调 `showModalBottomSheet` 重复编写参数样板。
Future<T?> showPoopSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool isDismissible = true,
  bool enableDrag = true,
}) {
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    useSafeArea: true,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    sheetAnimationStyle: const AnimationStyle(
      duration: Duration(milliseconds: 240),
      reverseDuration: Duration(milliseconds: 200),
    ),
    builder: builder,
  );
}

/// 所有底部弹层的统一外壳：拖拽把手 + 标题 + 关闭按钮 + 圆角顶。
///
/// 抽出来是因为年月选择器、周选择器、记录详情、记一次都要这一套。
/// 各写一份的话，圆角/内边距/关闭按钮的位置迟早会各不相同。
class SheetShell extends StatelessWidget {
  const SheetShell({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.scrollable = false,
    this.maxHeightFactor = 0.85,
    this.bottomBar,
  });

  final String title;

  /// 标题下面的一行小字（可选）。
  final String? subtitle;

  final Widget child;

  /// 内容超高时是否允许滚动。
  ///
  /// 记录详情弹层内容很长（人 + 时间 + 备注列表 + 输入框 + 按钮），
  /// 手机上必然超高，必须能滚。
  final bool scrollable;

  /// 最高占屏幕的比例。默认 0.85，留出舒适视觉间距与防超出保护。
  final double maxHeightFactor;

  /// 吸附固定在弹层底部的操作栏（不参与内容滚动，确保不被长内容遮挡，自带系统小白条安全区避让）。
  final Widget? bottomBar;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    // 细粒度订阅 MediaQuery，避免无关配置变化引发整棵表单重建
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final topPadding = MediaQuery.paddingOf(context).top;
    final viewInsetsBottom = MediaQuery.viewInsetsOf(context).bottom;
    final screenHeight = MediaQuery.sizeOf(context).height;

    // 计算弹层的最大允许高度（扣除键盘与顶部安全区，防超出屏幕顶部）
    final availableHeight =
        (screenHeight - topPadding - viewInsetsBottom).clamp(180.0, screenHeight);
    final maxSheetHeight =
        (availableHeight * maxHeightFactor).clamp(180.0, availableHeight);

    // 底部安全间距：键盘弹起时由外层 padding 统一避让，键盘未弹起时仅给系统手势横条留出紧凑舒适间距
    final effectiveBottomSpacing = bottomBar == null
        ? (bottomPadding > 0 ? bottomPadding + 4.0 : 12.0)
        : 0.0;

    // 直接使用 Padding 跟随系统键盘逐帧避让，消除叠加 AnimatedPadding 引起的退出掉帧
    return Padding(
      padding: EdgeInsets.only(bottom: viewInsetsBottom),
      child: RepaintBoundary(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: maxSheetHeight,
            minHeight: 180.0, // 兜底最小高度，彻底根除虚拟机/模拟器环境下内容高度塌陷为0导致变灰不见的严重bug
          ),
          // 去除全屏面积 32px 高斯模糊投影，改用前景层均匀 1px 圆角描边与 hardEdge 裁剪，
          // 配合 RepaintBoundary 让 Impeller 退场下滑直接复用 GPU 缓存纹理，且描边不被 t.paper 遮盖。
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(PoopRadii.sheet),
            ),
            clipBehavior: Clip.hardEdge,
            child: Material(
              color: t.paper,
              elevation: 0,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(PoopRadii.sheet),
                  ),
                  border: Border.all(
                    color: t.isDark ? t.line : t.lineSoft,
                    width: 1.0,
                  ),
                ),
                child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 10),
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: t.line,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 12, 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            style: displayStyle(
                              size: 17,
                              letterSpacing: 0.4,
                              color: t.ink,
                            ),
                          ),
                          if (subtitle != null) ...[
                            const SizedBox(height: 3),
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
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(LucideIcons.x, size: 18, color: t.ink2),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ),
              if (scrollable)
                Flexible(
                  fit: FlexFit.loose,
                  child: SingleChildScrollView(
                    physics: const ClampingScrollPhysics(),
                    child: Padding(
                      padding: EdgeInsets.only(bottom: effectiveBottomSpacing),
                      child: child,
                    ),
                  ),
                )
              else
                Padding(
                  padding: EdgeInsets.only(bottom: effectiveBottomSpacing),
                  child: child,
                ),
              if (bottomBar != null)
                Container(
                  decoration: BoxDecoration(
                    color: t.paper,
                    border: Border(
                      top: BorderSide(color: t.lineSoft, width: 1.0),
                    ),
                  ),
                  padding: EdgeInsets.fromLTRB(
                    20,
                    10,
                    20,
                    bottomPadding > 0 ? bottomPadding + 4.0 : 14.0,
                  ),
                  child: bottomBar!,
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

/// 弹层里的小节标签（「谁在屙」「时间」「备注」…）。
class SheetFieldLabel extends StatelessWidget {
  const SheetFieldLabel({
    super.key,
    required this.text,
    this.trailing,
    this.action,
    this.bottomPadding = 8,
  });

  final String text;

  /// 附属提示信息，如「2 条」「时长 14 分钟」「可多选」。
  final String? trailing;

  /// 可选右侧自定义操作控件（如「+ 自定义感受」胶囊）；
  /// 传入时 [trailing] 将紧随 [text] 展示在左侧并保留呼吸间距，[action] 靠右对齐。
  final Widget? action;

  /// 底部留白，默认 8px。
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomPadding),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            text,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: t.ink2,
              letterSpacing: 0.6,
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            Expanded(
              child: Align(
                alignment:
                    action != null ? Alignment.centerLeft : Alignment.centerRight,
                child: Text(
                  trailing!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: t.ink3),
                ),
              ),
            ),
          ] else if (action != null)
            const Spacer(),
          if (action != null) ...[
            const SizedBox(width: 8),
            action!,
          ],
        ],
      ),
    );
  }
}

/// 弹层底部的次要按钮（描边、无填充）。
class SheetGhostButton extends StatelessWidget {
  const SheetGhostButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.danger = false,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onTap;

  /// 危险操作（删除）用红色描边 + 红字。
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final color = danger ? t.danger : t.ink2;
    final enabled = onTap != null;

    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: Opacity(
          opacity: enabled ? 1 : 0.4,
          child: Container(
            height: 46,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: danger ? t.danger : t.line),
            ),
            alignment: Alignment.center,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 15, color: color),
                  const SizedBox(width: 7),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 统一的手帐风格二次确认弹窗，替代各处样式割裂的原生 AlertDialog。
Future<bool?> showPoopConfirmDialog(
  BuildContext context, {
  required String title,
  required String content,
  String cancelLabel = '取消',
  String confirmLabel = '确定',
  bool destructive = false,
  IconData? icon,
  bool confirmEnabled = true,
}) {
  final t = context.tokens;
  return showDialog<bool>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: t.paper,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: t.lineSoft, width: 1),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (icon != null) ...[
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: destructive
                            ? t.danger.withValues(alpha: 0.12)
                            : t.brandSoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        icon,
                        size: 18,
                        color: destructive ? t.danger : t.brandInk,
                      ),
                    ),
                    const SizedBox(width: 11),
                  ],
                  Expanded(
                    child: Text(
                      title,
                      style: displayStyle(size: 17, color: t.ink),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Flexible(
                child: SingleChildScrollView(
                  child: Text(
                    content,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: t.ink2,
                      height: 1.5,
                    ),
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
                    onPressed: () => Navigator.of(ctx).pop(false),
                    child: Text(
                      cancelLabel,
                      style: TextStyle(
                        color: t.ink3,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      backgroundColor: destructive ? t.danger : t.brandFill,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: t.line,
                      disabledForegroundColor: t.ink3,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: confirmEnabled
                        ? () => Navigator.of(ctx).pop(true)
                        : null,
                    child: Text(
                      confirmLabel,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
