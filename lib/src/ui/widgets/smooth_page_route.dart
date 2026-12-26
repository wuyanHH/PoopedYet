import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/tokens.dart';

/// 二级页面的统一路由入口。
///
/// 配合全局 [PoopPageTransitionsBuilder]（Android）与
/// [CupertinoPageTransitionsBuilder]（iOS/macOS），通过 [SmoothPageRoute]
/// 统一收敛推入与退场时钟（推入 260ms / 退场 220ms）。
/// [allowSwipeBack] 为 `false` 时（如全屏头像裁剪页），关闭预测性返回与右滑手势接管。
Route<T> smoothPageRoute<T>(
  Widget page, {
  bool allowSwipeBack = true,
}) =>
    SmoothPageRoute<T>(
      builder: (_) => page,
      allowSwipeBack: allowSwipeBack,
    );

/// 轻量快节奏且支持手势控制的二级页面路由。
///
/// 继承自 [MaterialPageRoute] 以无缝响应主题中的 [PageTransitionsTheme]，
/// 同时覆写 [transitionDuration] 与 [reverseTransitionDuration] 为 [PoopMotions]
/// 统一节奏，并允许通过 [allowSwipeBack] 精细控制边缘侧滑返回开关。
class SmoothPageRoute<T> extends MaterialPageRoute<T> {
  SmoothPageRoute({
    required super.builder,
    this.allowSwipeBack = true,
    super.settings,
    super.maintainState,
    super.fullscreenDialog,
    super.allowSnapshotting,
    super.barrierDismissible,
  });

  /// 是否允许当前路由响应系统预测性返回与应用内右滑返回手势。
  /// 全屏自由拖拽页面（如头像裁剪页）应设为 `false`。
  final bool allowSwipeBack;

  @override
  bool get popGestureEnabled => allowSwipeBack && super.popGestureEnabled;

  @override
  Duration get transitionDuration => PoopMotions.pagePushDuration;

  @override
  Duration get reverseTransitionDuration => PoopMotions.pagePopDuration;

  /// 开始应用内跟手右滑返回，唤醒底页并锁定导航手势状态。
  void startInAppDragBack() {
    navigator?.didStartUserGesture();
  }

  /// 按手指水平位移进度（0.0 = 原位，1.0 = 完全移出）同步驱动转场动画值。
  void updateInAppDragBack(double dragProgress) {
    controller?.value = (1.0 - dragProgress).clamp(0.0, 1.0);
  }

  /// 结束应用内跟手右滑返回：提交时从当前松手位置无缝继续滑出，取消时平滑回弹归位。
  void endInAppDragBack({required bool commit}) {
    final nav = navigator;
    final ctrl = controller;
    if (commit) {
      if (isCurrent && !isFirst) {
        nav?.pop();
      }
      if (ctrl != null && ctrl.isAnimating) {
        late final AnimationStatusListener listener;
        listener = (status) {
          if (status == AnimationStatus.dismissed ||
              status == AnimationStatus.completed) {
            ctrl.removeStatusListener(listener);
            nav?.didStopUserGesture();
          }
        };
        ctrl.addStatusListener(listener);
      } else {
        nav?.didStopUserGesture();
      }
      return;
    }

    if (ctrl == null || ctrl.value >= 1.0) {
      nav?.didStopUserGesture();
      return;
    }
    final remainingMs =
        (reverseTransitionDuration.inMilliseconds * (1.0 - ctrl.value))
            .round()
            .clamp(90, 220);
    ctrl
        .animateTo(
          1.0,
          duration: Duration(milliseconds: remainingMs),
          curve: Curves.easeOutCubic,
        )
        .whenComplete(() {
      nav?.didStopUserGesture();
    });
  }
}

/// 屙了么专属双模页面转场构建器（100% 基于 Flutter 公开 API）：
///
/// 1. **常规进出与未激活系统预测性返回时（含点击返回箭头、OriginOS 侧滑返回）**：
///    采用丝滑的「手账视差横滑」——前景页右进右出并带极轻左缘暖调阴影，
///    底页同步轻微左移（`-24%`）并叠 Warm Scrim 压暗，方向层级清晰；
/// 2. **应用内跟手右滑实时预览（彻底解决 OriginOS 单 Activity 不推送拖拽进度问题）**：
///    手指在页面左半屏（`x <= 45%`）向右拖动超过 10px 时，实时唤醒底页并 1:1 跟手
///    同步拖动前景页与底页视差；松手过 30% 或快速甩动即提交返回，否则弹性回弹取消；
/// 3. **Android 14+ 系统预测性返回手势激活时**：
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

  // ---- 应用内跟手右滑返回状态 ----
  bool _inAppCandidate = false;
  bool _inAppDragActive = false;
  double _dragAccumulatedDx = 0.0;

  bool get _canHandleBack =>
      widget.route.isCurrent &&
      !widget.route.isFirst &&
      widget.route.popGestureEnabled;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_predictiveBackActive) {
      widget.route.handleCancelBackGesture();
    } else if (_inAppDragActive) {
      final r = widget.route;
      if (r is SmoothPageRoute<T>) {
        r.endInAppDragBack(commit: false);
      } else {
        r.handleCancelBackGesture();
      }
    }
    super.dispose();
  }

  // ---- 系统预测性返回回调（通过 route.handle* 真正将底页从 Offstage 唤醒）----

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    if (backEvent.isButtonEvent || !_canHandleBack) return false;
    final p = backEvent.progress.clamp(0.0, 1.0);
    widget.route.handleStartBackGesture(progress: 1.0 - p);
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
    widget.route.handleCommitBackGesture();
    setState(() {
      _predictiveBackActive = false;
      _backProgress = 0.0;
    });
  }

  // ---- 应用内左半屏右滑跟手返回手势（兼容不推送连续进度的国产 ROM）----

  void _onHorizontalDragStart(DragStartDetails details, double screenWidth) {
    if (!_canHandleBack || _predictiveBackActive) {
      _inAppCandidate = false;
      return;
    }
    // 限定从屏幕左侧 45% 区域起手，既单手好触发，又避让右侧控件
    _inAppCandidate = details.globalPosition.dx <= screenWidth * 0.45;
    _dragAccumulatedDx = 0.0;
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details, double screenWidth) {
    if (!_inAppCandidate || _predictiveBackActive) return;
    final deltaDx = details.primaryDelta ?? details.delta.dx;
    _dragAccumulatedDx += deltaDx;

    if (!_inAppDragActive) {
      // 只有明显向右滑超过 10px 才接管，避免误触点击或微抖
      if (_dragAccumulatedDx <= 10.0) {
        if (_dragAccumulatedDx < -6.0) {
          _inAppCandidate = false;
        }
        return;
      }
      final r = widget.route;
      if (r is SmoothPageRoute<T>) {
        r.startInAppDragBack();
      } else {
        r.handleStartBackGesture(progress: 1.0);
      }
      setState(() => _inAppDragActive = true);
    }

    final dragProgress = (_dragAccumulatedDx / screenWidth).clamp(0.0, 1.0);
    final r = widget.route;
    if (r is SmoothPageRoute<T>) {
      r.updateInAppDragBack(dragProgress);
    } else {
      r.handleUpdateBackGestureProgress(progress: 1.0 - dragProgress);
    }
  }

  void _onHorizontalDragEnd(DragEndDetails details, double screenWidth) {
    final wasActive = _inAppDragActive;
    final dragProgress = (_dragAccumulatedDx / screenWidth).clamp(0.0, 1.0);
    final velocityX = details.velocity.pixelsPerSecond.dx;
    _inAppCandidate = false;
    _dragAccumulatedDx = 0.0;
    if (!wasActive) return;

    setState(() => _inAppDragActive = false);
    final commit = dragProgress >= 0.30 || velocityX >= 450.0;
    final r = widget.route;
    if (r is SmoothPageRoute<T>) {
      r.endInAppDragBack(commit: commit);
    } else if (commit) {
      r.handleCommitBackGesture();
    } else {
      r.handleCancelBackGesture();
    }
  }

  void _onHorizontalDragCancel() {
    final wasActive = _inAppDragActive;
    _inAppCandidate = false;
    _dragAccumulatedDx = 0.0;
    if (!wasActive) return;
    setState(() => _inAppDragActive = false);
    final r = widget.route;
    if (r is SmoothPageRoute<T>) {
      r.endInAppDragBack(commit: false);
    } else {
      r.handleCancelBackGesture();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final isDark = t.isDark;
    final screenWidth = MediaQuery.sizeOf(context).width;

    // 1. 系统预测性返回手势进行中：24dp 圆角 + 暖调投影 + 缩放偏移浮卡（底页已真实唤醒可见）
    if (_predictiveBackActive) {
      final p = _backProgress.clamp(0.0, 1.0);
      final scale = 1.0 - 0.12 * p;
      final dir = _swipeEdge == SwipeEdge.left ? 1.0 : -1.0;
      final dx = dir * screenWidth * 0.10 * p;
      final radius = 24.0 * p;

      return Transform.translate(
        offset: Offset(dx, 0),
        child: Transform.scale(
          scale: scale,
          alignment: Alignment.center,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              boxShadow: [
                BoxShadow(
                  color: (isDark ? Colors.black : const Color(0xFF2E2622))
                      .withValues(alpha: (isDark ? 0.52 : 0.20) * p),
                  blurRadius: 28.0 * p,
                  spreadRadius: 2.0 * p,
                  offset: Offset(0, 6.0 * p),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: widget.child,
            ),
          ),
        ),
      );
    }

    // 2. 常规进出与跟手右滑返回：
    //    拖拽中直接使用线性 animation 保证 1:1 绝对跟手；非拖拽时使用柔顺缓动曲线。
    final linearMode = _inAppDragActive || widget.route.popGestureInProgress;
    final primaryCurve = linearMode
        ? widget.animation
        : CurvedAnimation(
            parent: widget.animation,
            curve: const Cubic(0.22, 1.0, 0.36, 1.0),
            reverseCurve: Curves.easeOutCubic,
          );
    final secondaryCurve = linearMode
        ? widget.secondaryAnimation
        : CurvedAnimation(
            parent: widget.secondaryAnimation,
            curve: const Cubic(0.22, 1.0, 0.36, 1.0),
            reverseCurve: Curves.easeOutCubic,
          );

    final shadowColor =
        isDark ? const Color(0x52000000) : const Color(0x1C2E2622);
    final scrimColor =
        isDark ? const Color(0x42000000) : const Color(0x142E2622);

    Widget transitionChild = AnimatedBuilder(
      animation: Listenable.merge([primaryCurve, secondaryCurve]),
      builder: (context, child) {
        final showEdgeShadow =
            primaryCurve.value > 0.0 && primaryCurve.value < 1.0;
        final showScrim = secondaryCurve.value > 0.0;

        Widget content = child!;
        if (showEdgeShadow) {
          content = DecoratedBox(
            decoration: BoxDecoration(
              boxShadow: [
                BoxShadow(
                  color: shadowColor,
                  blurRadius: 18,
                  offset: const Offset(-3, 0),
                ),
              ],
            ),
            child: content,
          );
        }

        if (showScrim) {
          content = Stack(
            fit: StackFit.passthrough,
            children: [
              content,
              IgnorePointer(
                child: ColoredBox(
                  color: scrimColor.withValues(
                    alpha: scrimColor.a * secondaryCurve.value,
                  ),
                ),
              ),
            ],
          );
        }

        return SlideTransition(
          position: Tween<Offset>(
            begin: Offset.zero,
            end: const Offset(-0.24, 0.0),
          ).animate(secondaryCurve),
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(1.0, 0.0),
              end: Offset.zero,
            ).animate(primaryCurve),
            child: content,
          ),
        );
      },
      child: widget.child,
    );

    // 对所有非根路由稳定挂载应用内跟手右滑监听（不可用 popGestureEnabled 做条件拆树，
    // 否则 userGestureInProgress 置 true 后下一帧会卸载 GestureDetector 导致松手事件丢失）；
    // 是否允许接管由 _onHorizontalDragStart 内的 _canHandleBack 严格判断。
    if (!widget.route.isFirst) {
      transitionChild = GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: (d) => _onHorizontalDragStart(d, screenWidth),
        onHorizontalDragUpdate: (d) => _onHorizontalDragUpdate(d, screenWidth),
        onHorizontalDragEnd: (d) => _onHorizontalDragEnd(d, screenWidth),
        onHorizontalDragCancel: _onHorizontalDragCancel,
        child: transitionChild,
      );
    }

    return transitionChild;
  }
}
