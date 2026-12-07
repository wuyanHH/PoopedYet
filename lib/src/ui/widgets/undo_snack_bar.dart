import 'package:flutter/material.dart';

import 'app_notice.dart';

/// 弹出全局统一精致的「撤销」悬浮通知卡片。
///
/// 底层统一委托给 [showAppNotice]，支持自定义语义色调 [tone] 与左侧图标 [icon]。
void showUndoSnackBar(
  BuildContext context, {
  required String title,
  String subtitle = '若为误触，可立即恢复此记录',
  AppNoticeTone tone = AppNoticeTone.destructive,
  IconData? icon,
  String actionLabel = '撤销',
  required VoidCallback onUndo,
}) {
  showAppNotice(
    context,
    title: title,
    subtitle: subtitle,
    tone: tone,
    icon: icon,
    actionLabel: actionLabel,
    onAction: onUndo,
  );
}
