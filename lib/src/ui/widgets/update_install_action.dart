import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/update/apk_downloader.dart';
import 'app_notice.dart';
import 'sheet_shell.dart';

/// 拉起系统安装器，并把「安装不了」的四种原因分别翻译成人话。
///
/// 单独抽出来是因为更新抽屉和迷你下载条都要用同一套行为 ——
/// 复制两份的话，总有一天会出现「弹窗里会引导授权、进度条里只会报错」的分叉。
Future<void> installDownloadedApk(BuildContext context, WidgetRef ref) async {
  final controller = ref.read(updateDownloadProvider.notifier);
  final outcome = await controller.install();
  if (!context.mounted) return;

  switch (outcome) {
    case ApkInstallOutcome.launched:
      // 系统安装界面已经盖上来，这里什么都不用做。
      break;

    case ApkInstallOutcome.needsPermission:
      final go = await _promptUnknownSources(context);
      if (go == true) {
        await controller.openInstallPermissionSettings();
      }

    case ApkInstallOutcome.notFound:
      _toast(context, '安装包已不存在，请重新下载');
      controller.reset();

    case ApkInstallOutcome.noInstaller:
      _toast(context, '系统里没有找到安装器，无法自动安装');

    case ApkInstallOutcome.failed:
      _toast(context, '无法拉起安装界面，请在文件管理器里手动打开安装包');
  }
}

/// 「安装未知应用」授权引导。
///
/// Android 8.0 起这是一道用户必须亲自点头的门，应用只能把设置页推到他面前。
/// 文案里点明是哪个开关，免得用户在设置里翻半天。
Future<bool?> _promptUnknownSources(BuildContext context) {
  return showPoopConfirmDialog(
    context,
    title: '还差一步授权',
    content: '系统要求先允许「屙了么」安装应用。点击下方按钮进入设置，'
        '打开「允许来自此来源的应用」后返回即可继续安装。',
    cancelLabel: '稍后',
    confirmLabel: '去授权',
    icon: LucideIcons.shieldCheck,
  );
}

void _toast(BuildContext context, String text) {
  showAppNotice(
    context,
    tone: AppNoticeTone.error,
    title: text,
  );
}
