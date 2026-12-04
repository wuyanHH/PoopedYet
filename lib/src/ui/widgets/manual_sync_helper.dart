import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/sync/cloudflare_sync_config.dart';
import '../../state/backup_state.dart';
import '../../state/data_refresh.dart';
import '../../state/sync_state.dart';
import '../../theme/tokens.dart';

/// 判断当前是否已配置并激活了任意云同步通道（Cloudflare 或 WebDAV）。
bool isCloudSyncConfigured(WidgetRef ref) {
  final mode = ref.watch(syncBackendModeProvider);
  if (mode == SyncBackendMode.cloudflare) {
    return ref.watch(cloudflareSyncConfigProvider).isConfigured;
  }
  if (mode == SyncBackendMode.webdav) {
    return ref.watch(webDavConfigProvider).isConfigured;
  }
  return false;
}

/// 触发一次全量手动同步（拉取并合并所有远端记录、成员与模板），并刷新全部页面缓存。
///
/// 若尚未配置云同步，则退化为刷新本地记录缓存，确保界面数据最新。
Future<void> triggerManualRefreshAndSync(
  BuildContext context,
  WidgetRef ref, {
  bool showSnack = true,
}) async {
  final mode = ref.read(syncBackendModeProvider);
  final configured = switch (mode) {
    SyncBackendMode.cloudflare =>
      ref.read(cloudflareSyncConfigProvider).isConfigured,
    SyncBackendMode.webdav => ref.read(webDavConfigProvider).isConfigured,
    SyncBackendMode.none => false,
  };

  if (!configured) {
    invalidateAllRecordProviders(ref);
    if (showSnack && context.mounted) {
      _showSyncFeedback(context, '已刷新本地记录');
    }
    return;
  }

  final outcome = await ref.read(autoSyncCoordinatorProvider).run(
        reason: '手动同步',
        manual: true,
      );

  // 无论远端是否有增量变化，都强制失效一次页面缓存，保证全量视图一致
  invalidateAllRecordProviders(ref);

  if (!context.mounted || !showSnack) return;

  if (outcome == null) {
    _showSyncFeedback(context, '同步正在进行中，请稍候');
    return;
  }

  if (outcome.success) {
    unawaited(HapticFeedback.lightImpact());
    _showSyncFeedback(context, '✓ ${outcome.statusLine}');
  } else {
    unawaited(HapticFeedback.mediumImpact());
    _showSyncFeedback(context, '✗ ${outcome.message}', isError: true);
  }
}

void _showSyncFeedback(
  BuildContext context,
  String message, {
  bool isError = false,
}) {
  final t = context.tokens;
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;

  messenger.clearSnackBars();
  messenger.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: Duration(seconds: isError ? 3 : 2),
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      backgroundColor: isError ? t.danger : t.ink,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
      content: Text(
        message,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: isError ? Colors.white : t.paper,
        ),
      ),
    ),
  );
}
