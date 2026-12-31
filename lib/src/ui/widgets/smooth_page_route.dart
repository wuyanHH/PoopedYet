import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/tokens.dart';

/// 二级页面的统一路由入口。
///
/// 配合全局 [PoopPageTransitionsBuilder]（Android）与
/// [CupertinoPageTransitionsBuilder]（iOS/macOS），通过 [SmoothPageRoute]
/// 统一收敛推入与退场时钟（推入 260ms / 退场 220ms）。
/// [allowSwipeBack] 为 `false` 时（如全屏头像裁剪页），关闭系统预测性返回接管。
Route<T> smoothPageRoute<T>(
  Widget page, {
  bool allowSwipeBack = true,
  bool instantPush = false,
}) =>
    SmoothPageRoute<T>(
      builder: (_) => page,
      allowSwipeBack: allowSwipeBack,
      instantPush: instantPush,
    );

/// 轻量快节奏且支持系统预测性返回控制的二级页面路由。
///
/// 继承自 [MaterialPageRoute] 以无缝响应主题中的 [PageTransitionsTheme]，
/// 同时覆写 [transitionDuration] 与 [reverseTransitionDuration] 为 [PoopMotions]
/// 统一节奏，并允许通过 [allowSwipeBack] 精细控制边缘返回开关。
/// 当 [instantPush] 为 `true`（如桌面小组件 Deep Link 直达目标页）时，推入零动画避免闪过首页后再二次切换，
/// 返回时仍保留完整的手账视差退场与系统预测性返回手势。
class SmoothPageRoute<T> extends MaterialPageRoute<T> {
  SmoothPageRoute({
    required super.builder,
    this.allowSwipeBack = true,
    this.instantPush = false,
    super.settings,
    super.maintainState,
    super.fullscreenDialog,
    super.allowSnapshotting,
    super.barrierDismissible,
  });

  /// 是否允许当前路由响应系统预测性返回手势。
  /// 全屏自由拖拽页面（如头像裁剪页）应设为 `false`。
  final bool allowSwipeBack;

  /// 是否无动画直接推入目标页（仅影响 push，pop 退场动画保持丝滑）。
  final bool instantPush;

  @override
  bool get popGestureEnabled => allowSwipeBack && super.popGestureEnabled;

  @override
  Duration get transitionDuration =>
      instantPush ? Duration.zero : PoopMotions.pagePushDuration;

  @override
  Duration get reverseTransitionDuration => PoopMotions.pagePopDuration;
}

/// 屙了么专属页面转场构建器（100% 基于 Flutter 公开 API）：
///
/// 仅保留常规视差横滑转场与 Android 14+ 系统预测性返回，不拦截页内横向手势，
/// 彻底避免与明细/统计左右翻页、记录卡左右滑等页内横向交互产生手势冲突：
/// 1. **常规进出与未激活系统预测性返回时**：
///    采用丝滑的「手账视差横滑」——前景页右进右出并带极轻左缘暖调阴影，
///    底页同步轻微左移（`-24%`）并叠 Warm Scrim 压暗，方向层级清晰；
/// 2. **Android 14+ 系统预测性返回手势激活时**：
///    通过 [route.handleStartBackGesture] 等公开接口真实唤醒底页，同时驱动当前页
///    **24dp 圆角 + 暖调弥散投影 + 平滑缩放（`1.0 -> 0.88`）+ 方向位移**。
class PoopPageTransitionsBuilder extends PageTransitionsBuilder {
  const PoopPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return _PoopParallaxPredictiveTransition<T>(
      route: route,
      animation: animation,
      secondaryAnimation: secondaryAnimation,
      child: child,
    );
  }
}

class _PoopParallaxPredictiveTransition<T> extends StatefulWidget {
  const _PoopParallaxPredictiveTransition({
    required this.route,
    required this.animation,
    required this.secondaryAnimation,
    required this.child,
  });

  final PageRoute<T> route;
  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final Widget child;

  @override
  State<_PoopParallaxPredictiveTransition<T>> createState() =>
      _PoopParallaxPredictiveTransitionState<T>();
}

class _PoopParallaxPredictiveTransitionState<T>
    extends State<_PoopParallaxPredictiveTransition<T>>
    with WidgetsBindingObserver {
  // ---- 系统预测性返回状态 ----
  bool _predictiveBackActive = false;
  double _backProgress = 0.0;
  SwipeEdge _swipeEdge = SwipeEdge.left;

  // 本次手势见过的最大进度；系统全程不给进度（恒为 0）时，提交后的返回动画改用缓动曲线。
  double _maxProgress = 0.0;
  bool _noProgressGesture = false;

  // 缓存缓动动画与位移插值对象，彻底消除转场每帧重建、CurvedAnimation 泄漏，
  // 以及在 build() 阶段切换 ProxyAnimation.parent 引发的同步 notifyListeners() 风险。
  static const Animation<Offset> _zeroOffset =
      AlwaysStoppedAnimation<Offset>(Offset.zero);
  static final Tween<Offset> _primaryTween =
      Tween<Offset>(begin: const Offset(1.0, 0.0), end: Offset.zero);
  static final Tween<Offset> _secondaryTween =
      Tween<Offset>(begin: Offset.zero, end: const Offset(-0.24, 0.0));

  late CurvedAnimation _primaryCurved;
  late CurvedAnimation _secondaryCurved;
  late Animation<Offset> _primaryCurvedOffset;
  late Animation<Offset> _secondaryCurvedOffset;
  late Animation<Offset> _primaryLinearOffset;
  late Animation<Offset> _secondaryLinearOffset;

  bool get _canHandleBack =>
      widget.route.isCurrent &&
      !widget.route.isFirst &&
      widget.route.popGestureEnabled;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _primaryCurved = CurvedAnimation(
      parent: widget.animation,
      curve: const Cubic(0.22, 1.0, 0.36, 1.0),
      reverseCurve: Curves.easeOutCubic,
    );
    _secondaryCurved = CurvedAnimation(
      parent: widget.secondaryAnimation,
      curve: const Cubic(0.22, 1.0, 0.36, 1.0),
      reverseCurve: Curves.easeOutCubic,
    );
    _primaryCurvedOffset = _primaryTween.animate(_primaryCurved);
    _secondaryCurvedOffset = _secondaryTween.animate(_secondaryCurved);
    _primaryLinearOffset = _primaryTween.animate(widget.animation);
    _secondaryLinearOffset = _secondaryTween.animate(widget.secondaryAnimation);
  }

  @override
  void didUpdateWidget(covariant _PoopParallaxPredictiveTransition<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation) {
      _primaryCurved.dispose();
      _primaryCurved = CurvedAnimation(
        parent: widget.animation,
        curve: const Cubic(0.22, 1.0, 0.36, 1.0),
        reverseCurve: Curves.easeOutCubic,
      );
      _primaryCurvedOffset = _primaryTween.animate(_primaryCurved);
      _primaryLinearOffset = _primaryTween.animate(widget.animation);
    }
    if (oldWidget.secondaryAnimation != widget.secondaryAnimation) {
      _secondaryCurved.dispose();
      _secondaryCurved = CurvedAnimation(
        parent: widget.secondaryAnimation,
        curve: const Cubic(0.22, 1.0, 0.36, 1.0),
        reverseCurve: Curves.easeOutCubic,
      );
      _secondaryCurvedOffset = _secondaryTween.animate(_secondaryCurved);
      _secondaryLinearOffset =
          _secondaryTween.animate(widget.secondaryAnimation);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_predictiveBackActive) {
      widget.route.handleCancelBackGesture();
    }
    _primaryCurved.dispose();
    _secondaryCurved.dispose();
    super.dispose();
  }

  // ---- 系统预测性返回回调（通过 route.handle* 真正将底页从 Offstage 唤醒）----

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    if (backEvent.isButtonEvent || !_canHandleBack) return false;
    final p = backEvent.progress.clamp(0.0, 1.0);
    widget.route.handleStartBackGesture(progress: 1.0 - p);
    _maxProgress = p;
    _noProgressGesture = false;
    setState(() {
      _predictiveBackActive = true;
      _swipeEdge = backEvent.swipeEdge;
      _backProgress = p;
    });
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) {
    if (!_predictiveBackActive || !mounted) return;
    final p = backEvent.progress.clamp(0.0, 1.0);
    widget.route.handleUpdateBackGestureProgress(progress: 1.0 - p);
    if (p > _maxProgress) _maxProgress = p;
    setState(() {
      _swipeEdge = backEvent.swipeEdge;
      _backProgress = p;
    });
  }

  @override
  void handleCancelBackGesture() {
    if (!_predictiveBackActive || !mounted) return;
    widget.route.handleCancelBackGesture();
    setState(() {
      _predictiveBackActive = false;
      _backProgress = 0.0;
    });
  }

  @override
  void handleCommitBackGesture() {
    if (!_predictiveBackActive || !mounted) return;
    _noProgressGesture = _maxProgress < 0.01;
    widget.route.handleCommitBackGesture();
    setState(() {
      _predictiveBackActive = false;
      _backProgress = 0.0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final isDark = t.isDark;
    final screenWidth = MediaQuery.sizeOf(context).width;

    final linearMode = widget.route.popGestureInProgress && !_noProgressGesture;
    final Animation<double> activePrimary = _predictiveBackActive
        ? kAlwaysCompleteAnimation
        : (linearMode ? widget.animation : _primaryCurved);
    final Animation<double> activeSecondary = _predictiveBackActive
        ? kAlwaysDismissedAnimation
        : (linearMode ? widget.secondaryAnimation : _secondaryCurved);
    final Animation<Offset> activePrimaryOffset = _predictiveBackActive
        ? _zeroOffset
        : (linearMode ? _primaryLinearOffset : _primaryCurvedOffset);
    final Animation<Offset> activeSecondaryOffset = _predictiveBackActive
        ? _zeroOffset
        : (linearMode ? _secondaryLinearOffset : _secondaryCurvedOffset);

    final shadowColor =
        isDark ? const Color(0x3D000000) : const Color(0x162E2622);
    final scrimColor =
        isDark ? const Color(0x42000000) : const Color(0x142E2622);

    // 预测性返回手势参数（未激活时恒为恒等变换，不改变 Widget 树结构）
    final p = _predictiveBackActive ? _backProgress.clamp(0.0, 1.0) : 0.0;
    final scale = 1.0 - 0.12 * p;
    final dir = _swipeEdge == SwipeEdge.left ? 1.0 : -1.0;
    final dx = _predictiveBackActive ? dir * screenWidth * 0.10 * p : 0.0;
    final radius = 24.0 * p;
    final clipActive = _predictiveBackActive && p > 0.001;

    // 保持绝对恒定的 Widget 树拓扑与 Stack 槽位顺序，彻底消除进退场与预测性返回时的
    // GlobalKey Reparenting 及 RepaintBoundary 纹理缓存销毁重建。
    return SlideTransition(
      position: activeSecondaryOffset,
      child: SlideTransition(
        position: activePrimaryOffset,
        child: Transform.translate(
          offset: Offset(dx, 0),
          child: Transform.scale(
            scale: scale,
            alignment: Alignment.center,
            child: Stack(
              clipBehavior: Clip.none,
              fit: StackFit.passthrough,
              children: [
                // 槽位 0（恒定）：14px 左侧软渐变边缘阴影，由独立 AnimatedBuilder 局部驱动
                Positioned(
                  left: -14,
                  top: 0,
                  bottom: 0,
                  width: 14,
                  child: IgnorePointer(
                    child: AnimatedBuilder(
                      animation: activePrimary,
                      builder: (context, child) {
                        final v = activePrimary.value;
                        if (_predictiveBackActive || v <= 0.0 || v >= 1.0) {
                          return const SizedBox.shrink();
                        }
                        return child!;
                      },
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                            colors: [Colors.transparent, shadowColor],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                // 槽位 1（恒定）：页面本体，永久固定在此槽位；非手势态 Clip.none 零开销
                ClipRRect(
                  borderRadius: BorderRadius.circular(radius),
                  clipBehavior: clipActive ? Clip.antiAlias : Clip.none,
                  child: RepaintBoundary(child: widget.child),
                ),
                // 槽位 2（恒定）：预测性返回时的轻量描边边界（替代整屏高斯模糊阴影）
                Positioned.fill(
                  child: IgnorePointer(
                    child: clipActive
                        ? DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(radius),
                              border: Border.all(
                                color: (isDark
                                        ? Colors.white
                                        : const Color(0xFF2E2622))
                                    .withValues(
                                        alpha: (isDark ? 0.14 : 0.12) * p),
                                width: 1.0,
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
                // 槽位 3（恒定）：底页 Warm Scrim 压暗层，由独立 AnimatedBuilder 局部驱动
                Positioned.fill(
                  child: IgnorePointer(
                    child: AnimatedBuilder(
                      animation: activeSecondary,
                      builder: (context, _) {
                        final v = activeSecondary.value;
                        if (v <= 0.0) return const SizedBox.shrink();
                        return ColoredBox(
                          color: scrimColor.withValues(alpha: scrimColor.a * v),
                        );
                      },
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
