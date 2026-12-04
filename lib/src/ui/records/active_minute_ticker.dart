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
  });

  /// 当前视图中是否存在未结束且未标明「未记结束」的活跃记录。
  final bool hasActive;

  /// 构建依赖当前时间 [now] 的子树。
  final Widget Function(BuildContext context, DateTime now) builder;

  @override
  State<ActiveMinuteTicker> createState() => _ActiveMinuteTickerState();
}

class _ActiveMinuteTickerState extends State<ActiveMinuteTicker> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.hasActive) {
      _scheduleNextMinute();
    }
  }

  @override
  void didUpdateWidget(covariant ActiveMinuteTicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.hasActive && !oldWidget.hasActive) {
      _scheduleNextMinute();
    } else if (!widget.hasActive && oldWidget.hasActive) {
      _cancelTimer();
    }
  }

  @override
  void dispose() {
    _cancelTimer();
    super.dispose();
  }

  void _cancelTimer() {
    _timer?.cancel();
    _timer = null;
  }

  void _scheduleNextMinute() {
    _cancelTimer();
    final now = DateTime.now();
    // 额外补偿 50ms，避免系统回调早于整分钟零点几毫秒导致分钟数未跨越
    final msUntilNextMinute =
        (60 - now.second) * 1000 - now.millisecond + 50;
    final delay = Duration(
      milliseconds: msUntilNextMinute.clamp(100, 60100),
    );
    _timer = Timer(delay, () {
      if (!mounted || !widget.hasActive) return;
      setState(() {});
      _scheduleNextMinute();
    });
  }

  @override
  Widget build(BuildContext context) {
    return widget.builder(context, DateTime.now());
  }
}
