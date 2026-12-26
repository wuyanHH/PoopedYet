import 'dart:async';

import 'package:flutter/widgets.dart';

/// 整分钟对齐的轻量局部刷新器。
///
/// 仅当 [hasActive] 为 `true`（即列表中存在未结束记录）时才挂载定时器，
/// 每次精确对齐下一整分钟（加 50ms 容差防止早于整分点触发）调度下一次刷新；
/// 无活跃记录时零定时器、零额外重建开销。
class ActiveMinuteTicker extends StatefulWidget {
  const ActiveMinuteTicker({
    super.key,
    required this.hasActive,
    required this.builder,
    this.shouldTick,
  });

  /// 当前视图中是否存在未结束且未标明「未记结束」的活跃记录。
  final bool hasActive;

  /// 可选实时谓词：每次跳分钟时重新校验是否仍需继续计时（如记录从 active 跨过 2 小时变为 pending）。
  final bool Function(DateTime now)? shouldTick;

  /// 构建依赖当前时间 [now] 的子树。
  final Widget Function(BuildContext context, DateTime now) builder;

  @override
  State<ActiveMinuteTicker> createState() => _ActiveMinuteTickerState();
}

class _ActiveMinuteTickerState extends State<ActiveMinuteTicker>
    with WidgetsBindingObserver {
  Timer? _timer;
  bool _isForeground = true;

  @override
  void initState() {
    super.initState();
    // 初始根据真实应用生命周期判定前后台，避免后台预构建时启动无用定时器
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _isForeground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    if (widget.hasActive && _isForeground) {
      _scheduleNextMinute();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground == _isForeground) return;
    _isForeground = foreground;
    if (!foreground) {
      // 切到后台立即停表，避免无意义的后台唤醒耗电
      _cancelTimer();
    } else if (widget.hasActive && mounted) {
      // 回到前台立即重绘最新时长；若后台期间已跨过活跃阈值则不再重启定时器
      setState(() {});
      if (widget.shouldTick?.call(DateTime.now()) ?? true) {
        _scheduleNextMinute();
      } else {
        _cancelTimer();
      }
    }
  }

  @override
  void didUpdateWidget(covariant ActiveMinuteTicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.hasActive && !oldWidget.hasActive) {
      if (_isForeground) _scheduleNextMinute();
    } else if (!widget.hasActive && oldWidget.hasActive) {
      _cancelTimer();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelTimer();
    super.dispose();
  }

  void _cancelTimer() {
    _timer?.cancel();
    _timer = null;
  }

  void _scheduleNextMinute() {
    _cancelTimer();
    if (!_isForeground || !widget.hasActive) return;
    final now = DateTime.now();
    // 额外补偿 50ms，避免系统回调早于整分钟零点几毫秒导致分钟数未跨越
    final msUntilNextMinute =
        (60 - now.second) * 1000 - now.millisecond + 50;
    final delay = Duration(
      milliseconds: msUntilNextMinute.clamp(100, 60100),
    );
    _timer = Timer(delay, () {
      if (!mounted || !widget.hasActive || !_isForeground) return;
      final tickNow = DateTime.now();
      final stillActive = widget.shouldTick?.call(tickNow) ?? true;
      setState(() {});
      if (stillActive) {
        _scheduleNextMinute();
      } else {
        // 已跨过活跃阈值（如转为 pending 待确认），触发最后一次重绘后立即停表
        _cancelTimer();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return widget.builder(context, DateTime.now());
  }
}
