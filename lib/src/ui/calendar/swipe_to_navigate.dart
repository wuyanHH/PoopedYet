import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// 快速轻扫的速度阈值（逻辑像素 / 秒）。
///
/// 提升至 720 px/s，避免列表滚动末尾手指微斜甩动时意外触发切页。
const double kSwipeVelocityThreshold = 720;

/// 慢速拖动的位移阈值（逻辑像素）。
///
/// 提升至 104 dp，确保用户有明确的横向拉开意图时才完成翻页切换。
const double kSwipeDistanceThreshold = 104;

/// 快速轻扫同时需要满足的最小有效同向位移（逻辑像素），防原地手腕抖动误触。
const double kMinFlingDistance = 40;

/// 滑动触发方向。
enum SwipeDirection { prev, next, none }

/// 纯函数：根据位移与初速度计算滑动方向。
///
/// 优先采信快速轻扫的速度（当设定 [minFlingDistance] 时需同时满足最小同向位移），
/// 其次采信慢速拖动的明确位移。
SwipeDirection resolveSwipe({
  required double totalDx,
  required double velocity,
  double distanceThreshold = kSwipeDistanceThreshold,
  double velocityThreshold = kSwipeVelocityThreshold,
  double minFlingDistance = 0,
}) {
  final hasMinFlingSpan = minFlingDistance <= 0 ||
      (totalDx.abs() >= minFlingDistance &&
          (totalDx == 0 || totalDx * velocity >= 0));
  final isFast = velocity.abs() >= velocityThreshold && hasMinFlingSpan;
  final isFar = totalDx.abs() >= distanceThreshold;

  if (isFast) {
    return velocity > 0 ? SwipeDirection.prev : SwipeDirection.next;
  }
  if (isFar) {
    return totalDx > 0 ? SwipeDirection.prev : SwipeDirection.next;
  }
  return SwipeDirection.none;
}

/// 给内容区域加上自然直觉的双向/水平切换手势，并实时输出轻柔跟手位移：
/// - **水平手势（左右滑）**：向左下一页，向右上一页；
/// - **垂直手势**：开启 [allowVertical] 时支持上下滑，否则仅保留水平手势；
/// - **实时跟手与弹簧回弹**：拖动过程中通过 [dragOffsetNotifier] 高性能透传位移
///   （不触发子树 rebuild）；未达到切换阈值松手时，平滑弹簧回弹到原点。
class SwipeToNavigate extends StatefulWidget {
  const SwipeToNavigate({
    super.key,
    required this.child,
    required this.onPrev,
    required this.onNext,
    this.allowVertical = false,
    this.dragOffsetNotifier,
    this.dragStartBehavior = DragStartBehavior.down,
    this.velocityThreshold = kSwipeVelocityThreshold,
    this.distanceThreshold = kSwipeDistanceThreshold,
    this.minFlingDistance = kMinFlingDistance,
  });

  final Widget child;

  /// 上一个（向右滑或向下滑）。[isVertical] 指示是否为垂直方向手势。
  final void Function({required bool isVertical}) onPrev;

  /// 下一个（向左滑或向上滑）。[isVertical] 指示是否为垂直方向手势。
  final void Function({required bool isVertical}) onNext;

  /// 是否启用垂直上下滑手势（月模式下启用，周模式下仅保留纯水平手势，避免手势竞争）。
  final bool allowVertical;

  /// 可选的实时拖动位移通知器，供外层实现零 rebuild 的跟手平移动效。
  final ValueNotifier<Offset>? dragOffsetNotifier;

  /// 水平/双向拖拽起始点判定策略。
  final DragStartBehavior dragStartBehavior;

  /// 触发快速轻扫的最小速度阈值（px/s）。
  final double velocityThreshold;

  /// 触发慢速拖动的最小位移阈值（dp）。
  final double distanceThreshold;

  /// 触发快速轻扫所需伴随的最小同向位移（dp），避免微幅抖动误判。
  final double minFlingDistance;

  @override
  State<SwipeToNavigate> createState() => _SwipeToNavigateState();
}

class _SwipeToNavigateState extends State<SwipeToNavigate>
    with SingleTickerProviderStateMixin {
  double _dx = 0;
  double _dy = 0;

  /// 当前跟手锁定轴向（null 未锁定，false 水平，true 垂直），避免斜向拖动时抖动。
  bool? _lockedVertical;

  late final AnimationController _snapBackController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );
  Animation<Offset>? _snapBackAnim;
  VoidCallback? _snapBackListener;

  @override
  void dispose() {
    _stopSnapBack();
    _snapBackController.dispose();
    super.dispose();
  }

  void _stopSnapBack() {
    _snapBackController.stop();
    final anim = _snapBackAnim;
    final listener = _snapBackListener;
    if (anim != null && listener != null) {
      anim.removeListener(listener);
    }
    _snapBackAnim = null;
    _snapBackListener = null;
  }

  void _setDragOffset(Offset offset) {
    final notifier = widget.dragOffsetNotifier;
    if (notifier != null && notifier.value != offset) {
      notifier.value = offset;
    }
  }

  void _resetDragImmediate() {
    _stopSnapBack();
    _setDragOffset(Offset.zero);
  }

  void _snapBack() {
    final notifier = widget.dragOffsetNotifier;
    if (notifier == null || notifier.value == Offset.zero) return;

    _stopSnapBack();
    final anim = Tween<Offset>(
      begin: notifier.value,
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _snapBackController,
        curve: Curves.easeOutCubic,
      ),
    );
    void listener() {
      if (!mounted) return;
      notifier.value = anim.value;
    }

    _snapBackAnim = anim;
    _snapBackListener = listener;
    anim.addListener(listener);
    _snapBackController.forward(from: 0).whenComplete(() {
      if (!mounted) return;
      _stopSnapBack();
      notifier.value = Offset.zero;
    });
  }

  /// 计算带阻尼的跟手视觉偏移（避免拖得过远露底）。
  static double _damped(double rawDelta) {
    const double factor = 0.62;
    const double maxDrag = 140.0;
    return (rawDelta * factor).clamp(-maxDrag, maxDrag);
  }

  @override
  Widget build(BuildContext context) {
    // 关键性能优化：周模式下绝不注册垂直手势识别器，将垂直滚动完全释放给下方的 ListView
    if (!widget.allowVertical) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: widget.dragStartBehavior,
        onHorizontalDragStart: (_) {
          _stopSnapBack();
          _dx = 0;
        },
        onHorizontalDragUpdate: (d) {
          _dx += d.delta.dx;
          _setDragOffset(Offset(_damped(_dx), 0));
        },
        onHorizontalDragEnd: (d) {
          final dir = resolveSwipe(
            totalDx: _dx,
            velocity: d.velocity.pixelsPerSecond.dx,
            distanceThreshold: widget.distanceThreshold,
            velocityThreshold: widget.velocityThreshold,
            minFlingDistance: widget.minFlingDistance,
          );
          if (dir == SwipeDirection.prev) {
            widget.onPrev(isVertical: false);
            _resetDragImmediate();
          } else if (dir == SwipeDirection.next) {
            widget.onNext(isVertical: false);
            _resetDragImmediate();
          } else {
            _snapBack();
          }
          _dx = 0;
        },
        onHorizontalDragCancel: () {
          _dx = 0;
          _snapBack();
        },
        child: widget.child,
      );
    }

    // 月模式下支持双向手势
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      dragStartBehavior: widget.dragStartBehavior,
      onPanStart: (_) {
        _stopSnapBack();
        _dx = 0;
        _dy = 0;
        _lockedVertical = null;
      },
      onPanUpdate: (d) {
        _dx += d.delta.dx;
        _dy += d.delta.dy;

        // 拖动超过 6px 时锁定视觉主轴，避免手指微小斜向抖动导致网格斜飘
        if (_lockedVertical == null && (_dx.abs() > 6 || _dy.abs() > 6)) {
          _lockedVertical = _dy.abs() > _dx.abs();
        }
        if (_lockedVertical == true) {
          _setDragOffset(Offset(0, _damped(_dy)));
        } else if (_lockedVertical == false) {
          _setDragOffset(Offset(_damped(_dx), 0));
        }
      },
      onPanEnd: (d) {
        final vx = d.velocity.pixelsPerSecond.dx;
        final vy = d.velocity.pixelsPerSecond.dy;

        // 优先依据主位移与速度分量综合判断手势主轴
        final isVerticalDominant =
            (_dy.abs() >= _dx.abs() || vy.abs() > vx.abs());

        var triggered = false;
        if (isVerticalDominant) {
          // 垂直手势：向上推为下一月，向下拉为上一月
          final hasMinSpan = widget.minFlingDistance <= 0 ||
              (_dy.abs() >= widget.minFlingDistance && _dy * vy >= 0);
          final isFast = vy.abs() >= widget.velocityThreshold && hasMinSpan;
          final isFar = _dy.abs() >= widget.distanceThreshold;

          if (isFast || isFar) {
            // 速度优先，位移兜底
            final isPrev = isFast ? vy > 0 : _dy > 0;
            triggered = true;
            if (isPrev) {
              widget.onPrev(isVertical: true);
            } else {
              widget.onNext(isVertical: true);
            }
          }
        } else {
          // 水平手势：向左滑为下一月/周，向右滑为上一月/周
          final dir = resolveSwipe(
            totalDx: _dx,
            velocity: vx,
            distanceThreshold: widget.distanceThreshold,
            velocityThreshold: widget.velocityThreshold,
            minFlingDistance: widget.minFlingDistance,
          );
          if (dir == SwipeDirection.prev) {
            triggered = true;
            widget.onPrev(isVertical: false);
          } else if (dir == SwipeDirection.next) {
            triggered = true;
            widget.onNext(isVertical: false);
          }
        }

        if (triggered) {
          _resetDragImmediate();
        } else {
          _snapBack();
        }

        _dx = 0;
        _dy = 0;
        _lockedVertical = null;
      },
      onPanCancel: () {
        _dx = 0;
        _dy = 0;
        _lockedVertical = null;
        _snapBack();
      },
      child: widget.child,
    );
  }
}
