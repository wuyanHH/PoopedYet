import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../theme/tokens.dart';

/// 操作通知的语义色调。
enum AppNoticeTone {
  /// 普通提示（品牌暖棕）。
  info,

  /// 成功 / 完成（翠绿）。
  success,

  /// 温和提醒 / 归档（暖琥珀）。
  warning,

  /// 错误 / 校验失败（朱砂红）。
  error,

  /// 破坏性删除（朱砂红 + 垃圾桶图标）。
  destructive,
}

/// 通知位置作用域：供带有右下角悬浮按钮（如首页「开屙」按钮）的页面声明预留区域，
/// 让轻提示精准停靠在悬浮按钮左侧空位，而带操作按钮的富通知平滑悬浮覆盖于底部之上，
/// 彻底避免被双层 FAB 顶到屏幕半空中。
class AppNoticeScope extends InheritedWidget {
  const AppNoticeScope({
    super.key,
    this.hasRightFab = false,
    this.rightFabReservedWidth = 112.0,
    this.bottomBaseOffset = 16.0,
    required super.child,
  });

  final bool hasRightFab;
  final double rightFabReservedWidth;
  final double bottomBaseOffset;

  static AppNoticeScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<AppNoticeScope>();
  }

  @override
  bool updateShouldNotify(AppNoticeScope oldWidget) {
    return hasRightFab != oldWidget.hasRightFab ||
        rightFabReservedWidth != oldWidget.rightFabReservedWidth ||
        bottomBaseOffset != oldWidget.bottomBaseOffset;
  }
}

OverlayEntry? _activeNoticeEntry;

/// 主动关闭当前正在展示的全局操作通知。
void dismissAppNotice() {
  _activeNoticeEntry?.remove();
  _activeNoticeEntry = null;
}

/// 全局统一操作通知弹窗（基于 root Overlay 悬浮渲染）。
///
/// 视觉与交互规范：
/// 1. 与手帐白玉卡片（`t.surface`）和暖调弥散阴影同源，彻底消除原生黑底白字割裂感；
/// 2. 首页轻提示（无副标题且无操作按钮）自动停靠在右下角「开屙」按钮左侧空位并与其等高齐平；
/// 3. 带「撤销」等操作按钮或双行富信息通知统一贴底悬浮，不被双层 FAB 顶高；
/// 4. 支持左/右滑动关闭，支持键盘弹出时自动避让。
void showAppNotice(
  BuildContext context, {
  required String title,
  String? subtitle,
  AppNoticeTone tone = AppNoticeTone.info,
  IconData? icon,
  String? actionLabel,
  IconData? actionIcon,
  VoidCallback? onAction,
  Duration? duration,
  bool? dockBesideFab,
}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;

  final tokens = context.tokens;
  final scope = AppNoticeScope.maybeOf(context);
  final media = MediaQuery.maybeOf(context);
  final safeBottom = media?.padding.bottom ?? 0.0;
  final keyboardBottom = media?.viewInsets.bottom ?? 0.0;

  final hasAction = onAction != null && actionLabel != null;
  final hasSubtitle = subtitle != null && subtitle.trim().isNotEmpty;
  final isCompact = !hasAction && !hasSubtitle;
  final shouldDockBesideFab =
      (scope?.hasRightFab ?? false) &&
      keyboardBottom == 0 &&
      isCompact &&
      (dockBesideFab ?? true);

  final effectiveBottom = keyboardBottom > 0
      ? keyboardBottom + 12.0
      : safeBottom + (scope?.bottomBaseOffset ?? 16.0);

  final effectiveDuration = duration ??
      (hasAction
          ? const Duration(milliseconds: 4200)
          : (tone == AppNoticeTone.error || tone == AppNoticeTone.destructive
              ? const Duration(milliseconds: 3200)
              : const Duration(milliseconds: 2400)));

  // 同一时刻仅保留一条通知
  dismissAppNotice();

  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _AppNoticeOverlay(
      title: title,
      subtitle: hasSubtitle ? subtitle.trim() : null,
      tone: tone,
      icon: icon,
      actionLabel: actionLabel,
      actionIcon: actionIcon,
      onAction: onAction,
      tokens: tokens,
      leftInset: 16.0,
      rightInset:
          shouldDockBesideFab ? (scope?.rightFabReservedWidth ?? 112.0) : 16.0,
      bottomOffset: effectiveBottom,
      isCompact: isCompact,
      duration: effectiveDuration,
      onDismissed: () {
        if (identical(_activeNoticeEntry, entry)) {
          _activeNoticeEntry?.remove();
          _activeNoticeEntry = null;
        }
      },
    ),
  );

  _activeNoticeEntry = entry;
  overlay.insert(entry);
}

class _AppNoticeOverlay extends StatefulWidget {
  const _AppNoticeOverlay({
    required this.title,
    required this.subtitle,
    required this.tone,
    required this.icon,
    required this.actionLabel,
    required this.actionIcon,
    required this.onAction,
    required this.tokens,
    required this.leftInset,
    required this.rightInset,
    required this.bottomOffset,
    required this.isCompact,
    required this.duration,
    required this.onDismissed,
  });

  final String title;
  final String? subtitle;
  final AppNoticeTone tone;
  final IconData? icon;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;
  final PoopTokens tokens;
  final double leftInset;
  final double rightInset;
  final double bottomOffset;
  final bool isCompact;
  final Duration duration;
  final VoidCallback onDismissed;

  @override
  State<_AppNoticeOverlay> createState() => _AppNoticeOverlayState();
}

class _AppNoticeOverlayState extends State<_AppNoticeOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fade;
  late final Animation<Offset> _slide;
  Timer? _autoDismissTimer;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      reverseDuration: const Duration(milliseconds: 170),
    );
    _fade = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _slide = Tween<Offset>(
      begin: const Offset(0, 0.32),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _controller,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      ),
    );
    _controller.forward();
    _autoDismissTimer = Timer(widget.duration, _dismiss);
  }

  @override
  void dispose() {
    _autoDismissTimer?.cancel();
    _autoDismissTimer = null;
    _controller.dispose();
    super.dispose();
  }

  Future<void> _dismiss() async {
    if (_closing || !mounted) return;
    _closing = true;
    _autoDismissTimer?.cancel();
    _autoDismissTimer = null;
    try {
      await _controller.reverse();
    } catch (_) {}
    if (mounted) {
      widget.onDismissed();
    }
  }

  void _handleAction() {
    if (_closing) return;
    HapticFeedback.mediumImpact();
    final callback = widget.onAction;
    _closing = true;
    _autoDismissTimer?.cancel();
    _autoDismissTimer = null;
    widget.onDismissed();
    callback?.call();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    final (accentColor, defaultIcon) = switch (widget.tone) {
      AppNoticeTone.info => (t.brandFill, LucideIcons.info),
      AppNoticeTone.success => (const Color(0xFF1E8E5A), LucideIcons.check),
      AppNoticeTone.warning => (const Color(0xFFC27803), LucideIcons.alertTriangle),
      AppNoticeTone.error => (t.danger, LucideIcons.circleAlert),
      AppNoticeTone.destructive => (t.danger, LucideIcons.trash2),
    };
    final effectiveIcon = widget.icon ?? defaultIcon;
    final hasAction = widget.onAction != null && widget.actionLabel != null;

    return Positioned(
      left: widget.leftInset,
      right: widget.rightInset,
      bottom: widget.bottomOffset,
      child: Material(
        type: MaterialType.transparency,
        child: FadeTransition(
          opacity: _fade,
          child: SlideTransition(
            position: _slide,
            child: Dismissible(
              key: ValueKey('app_notice_${widget.title}_${widget.hashCode}'),
              direction: DismissDirection.horizontal,
              onDismissed: (_) {
                _autoDismissTimer?.cancel();
                _autoDismissTimer = null;
                widget.onDismissed();
              },
              child: GestureDetector(
                onVerticalDragUpdate: (details) {
                  if (details.delta.dy > 6) {
                    unawaited(_dismiss());
                  }
                },
                child: Container(
                  constraints: BoxConstraints(
                    minHeight: widget.isCompact ? 44 : 56,
                  ),
                  padding: widget.isCompact
                      ? const EdgeInsets.fromLTRB(10, 8, 12, 8)
                      : const EdgeInsets.fromLTRB(14, 12, 12, 12),
                  decoration: BoxDecoration(
                    color: t.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: t.lineSoft.withValues(alpha: t.isDark ? 0.42 : 0.85),
                      width: 1.0,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: t.isDark
                            ? Colors.black.withValues(alpha: 0.40)
                            : const Color(0x1C4A2810),
                        blurRadius: 18,
                        spreadRadius: -2,
                        offset: const Offset(0, 8),
                      ),
                      BoxShadow(
                        color: t.isDark
                            ? Colors.black.withValues(alpha: 0.22)
                            : const Color(0x0C000000),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: widget.isCompact ? 28 : 36,
                        height: widget.isCompact ? 28 : 36,
                        decoration: BoxDecoration(
                          color: accentColor.withValues(
                            alpha: t.isDark ? 0.22 : 0.11,
                          ),
                          borderRadius: BorderRadius.circular(
                            widget.isCompact ? 9 : 11,
                          ),
                          border: Border.all(
                            color: accentColor.withValues(
                              alpha: t.isDark ? 0.42 : 0.24,
                            ),
                            width: 1.0,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          effectiveIcon,
                          size: widget.isCompact ? 15 : 17,
                          color: accentColor,
                        ),
                      ),
                      SizedBox(width: widget.isCompact ? 9 : 12),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.title,
                              maxLines: widget.subtitle == null ? 2 : 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: t.ink,
                                fontSize: widget.isCompact ? 13 : 14,
                                fontWeight: widget.isCompact
                                    ? FontWeight.w700
                                    : FontWeight.w800,
                                height: 1.25,
                                letterSpacing: 0.15,
                              ),
                            ),
                            if (widget.subtitle != null) ...[
                              const SizedBox(height: 2),
                              Text(
                                widget.subtitle!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: t.ink3,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (hasAction) ...[
                        const SizedBox(width: 10),
                        _NoticeActionButton(
                          tokens: t,
                          label: widget.actionLabel!,
                          icon: widget.actionIcon ?? LucideIcons.undo2,
                          onTap: _handleAction,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NoticeActionButton extends StatefulWidget {
  const _NoticeActionButton({
    required this.tokens,
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final PoopTokens tokens;
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  State<_NoticeActionButton> createState() => _NoticeActionButtonState();
}

class _NoticeActionButtonState extends State<_NoticeActionButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;

    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? 0.92 : 1.0,
        duration: PoopMotions.pressDuration,
        curve: PoopMotions.pressCurve,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: math.max(12, 14),
            vertical: 7.5,
          ),
          decoration: BoxDecoration(
            color: t.brandFill,
            borderRadius: BorderRadius.circular(PoopRadii.pill),
            boxShadow: [
              BoxShadow(
                color: t.brandFill.withValues(alpha: 0.32),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                widget.icon,
                size: 13.5,
                color: Colors.white,
              ),
              const SizedBox(width: 4.5),
              Text(
                widget.label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
