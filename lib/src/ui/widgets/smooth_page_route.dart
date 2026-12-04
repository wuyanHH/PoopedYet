import 'package:flutter/material.dart';

import '../../theme/tokens.dart';

/// 二级页面的统一路由入口。
///
/// 配合全局 [PredictiveBackPageTransitionsBuilder]（Android）与
/// [CupertinoPageTransitionsBuilder]（iOS/macOS），通过 [SmoothPageRoute]
/// 统一收敛推入与退场时钟（推入 260ms / 退场 220ms）。
/// [allowSwipeBack] 为 `false` 时（如全屏头像裁剪页），关闭预测性返回手势接管。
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
/// 继承自 [MaterialPageRoute] 以无缝响应主题中的 [CupertinoPageTransitionsBuilder]，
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

  /// 是否允许当前路由响应边缘右滑返回手势。
  /// 全屏自由拖拽页面（如头像裁剪页）应设为 `false`。
  final bool allowSwipeBack;

  @override
  bool get popGestureEnabled => allowSwipeBack && super.popGestureEnabled;

  @override
  Duration get transitionDuration => PoopMotions.pagePushDuration;

  @override
  Duration get reverseTransitionDuration => PoopMotions.pagePopDuration;
}
