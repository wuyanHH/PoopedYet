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

/// 给内容区域加上自然直觉的水平切换手势，并实时输出轻柔跟手位移：
/// - **水平手势（左右滑）**：向左下一页，向右上一页；
/// - **实时跟手与弹簧回弹**：拖动过程中通过 [dragOffsetNotifier] 高性能透传位移
///   （不触发子树 rebuild）；未达到切换阈值松手时，平滑弹簧回弹到原点。
class SwipeToNavigate extends StatefulWidget {
  const SwipeToNavigate({
    super.key,
    required this.child,
    required this.onPrev,
    required this.onNext,
    this.dragOffsetNotifier,
    this.dragStartBehavior = DragStartBehavior.down,
    this.velocityThreshold = kSwipeVelocityThreshold,
    this.distanceThreshold = kSwipeDistanceThreshold,
    this.minFlingDistance = kMinFlingDistance,
  });

  final Widget child;

  /// 上一个（向右滑）。
  final void Function({required bool isVertical}) onPrev;

  /// 下一个（向左滑）。
  final void Function({required bool isVertical}) onNext;

  /// 可选的实时拖动位移通知器，供外层实现零 rebuild 的跟手平移动效。
  final ValueNotifier<Offset>? dragOffsetNotifier;

  /// 水平拖拽起始点判定策略。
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

  late final AnimationController _snapBackController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );
  Animation<Offset>? _snapBackAnim;
  CurvedAnimation? _snapBackCurved;
  VoidCallback? _snapBackListener;
  int _snapBackGen = 0;

  @override
  void dispose() {
    _stopSnapBack();
    _snapBackController.dispose();
    super.dispose();
  }

  void _stopSnapBack() {
    _snapBackGen++;
    _snapBackController.stop();
    final anim = _snapBackAnim;
    final listener = _snapBackListener;
    if (anim != null && listener != null) {
      anim.removeListener(listener);
    }
    _snapBackCurved?.dispose();
    _snapBackCurved = null;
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
    final gen = _snapBackGen;
    final curved = CurvedAnimation(
      parent: _snapBackController,
      curve: Curves.easeOutCubic,
    );
    final anim = Tween<Offset>(
      begin: notifier.value,
      end: Offset.zero,
    ).animate(curved);
    void listener() {
      if (!mounted) return;
      notifier.value = anim.value;
    }

    _snapBackCurved = curved;
    _snapBackAnim = anim;
    _snapBackListener = listener;
    anim.addListener(listener);
    _snapBackController.forward(from: 0).whenComplete(() {
      // 仅当本轮回弹未被新手势打断时才归零，防止连续快滑误清新一轮位移
      if (!mounted || gen != _snapBackGen) return;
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
    // 仅注册水平手势识别器，将垂直滚动完全释放给下方的 ListView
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
}
