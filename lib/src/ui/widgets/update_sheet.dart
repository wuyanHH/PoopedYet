import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/update/apk_downloader.dart';
import '../../data/update/app_version.dart';
import '../../data/update/changelog_parser.dart';
import '../../data/update/update_model.dart';
import '../../data/update/update_service.dart';
import '../../theme/tokens.dart';
import 'changelog_markdown.dart';
import 'settings_widgets.dart';
import 'sheet_shell.dart';
import 'update_install_action.dart';

/// 检查更新底部抽屉。
///
/// 统一复用 [showPoopSheet] 与 [SheetShell] 手帐风底部弹层外壳：
/// - 顶部展示版本跃迁、架构匹配与更新分类摘要；
/// - 中部展示富文本更新日志（单一滚动层，不嵌套第二层滚动）；
/// - 底部固定操作栏（[SheetShell.bottomBar]）统一收拢主操作与「稍后再说」，
///   并由 [SheetShell] 唯一托管小白条安全区。
class UpdateSheet extends ConsumerStatefulWidget {
  const UpdateSheet({
    super.key,
    required this.releaseInfo,
    required this.deviceAbi,
  });

  final UpdateReleaseInfo releaseInfo;
  final String deviceAbi;

  /// 弹出检查更新抽屉。
  static Future<void> show(
    BuildContext context, {
    required UpdateReleaseInfo releaseInfo,
    required String deviceAbi,
  }) {
    return showPoopSheet<void>(
      context,
      builder: (ctx) => UpdateSheet(
        releaseInfo: releaseInfo,
        deviceAbi: deviceAbi,
      ),
    );
  }

  @override
  ConsumerState<UpdateSheet> createState() => _UpdateSheetState();
}

class _UpdateSheetState extends ConsumerState<UpdateSheet> {
  bool _showAllAssets = false;

  /// 正文仅在初始化时解析一次，避免下载进度高频刷新触发重复解析。
  late final List<ChangelogBlock> _blocks;
  late final ChangelogSummary _summary;

  @override
  void initState() {
    super.initState();
    _blocks = parseChangelogBlocks(widget.releaseInfo.changelog);
    _summary = summarizeChangelog(_blocks);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final r = widget.releaseInfo;
    final dateStr = r.publishedAt != null
        ? DateFormat('yyyy年MM月dd日').format(r.publishedAt!)
        : '最新发布';
    final recommended = r.recommendedAsset;
    final otherAssets = r.assets.where((a) => a != recommended).toList();

    return SheetShell(
      title: '发现新版本',
      subtitle: '$dateStr · 本机 ${widget.deviceAbi}',
      scrollable: true,
      maxHeightFactor: 0.86,
      // 底部按钮栏独立 Consumer 订阅下载进度，避免 120ms 刷新重排上方富文本日志。
      bottomBar: Consumer(
        builder: (context, downloadRef, _) => _buildBottomBar(
          context,
          t,
          downloadRef,
          r,
          recommended,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _versionCard(t, r, recommended, otherAssets),
            // 仅状态面板局部监听下载进度，与正文更新日志完全解耦。
            // 移除外层 AnimatedSize，避免与底部操作栏高度突变反向拉扯造成先塌后弹的抽搐。
            Consumer(
              builder: (context, downloadRef, _) {
                final download = downloadRef.watch(updateDownloadProvider);
                final belongsHere =
                    download.release?.versionName == r.versionName;
                if (belongsHere && download.isDownloading) {
                  return Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: _progressPanel(t, download),
                  );
                }
                if (belongsHere &&
                    download.isCompleted &&
                    (download.filePath ?? '').isNotEmpty) {
                  return Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: _completedPanel(t, download),
                  );
                }
                if (belongsHere && download.isFailed) {
                  return Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: _failedPanel(t, download),
                  );
                }
                return const SizedBox.shrink();
              },
            ),
            const SizedBox(height: 16),
            SheetFieldLabel(
              text: '更新内容',
              action: r.htmlUrl.isNotEmpty
                  ? InkWell(
                      onTap: () => UpdateService.openUrl(r.htmlUrl),
                      borderRadius: BorderRadius.circular(PoopRadii.pill),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '发布页',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: t.brandInk,
                              ),
                            ),
                            const SizedBox(width: 3),
                            Icon(
                              LucideIcons.externalLink,
                              size: 12,
                              color: t.brandInk,
                            ),
                          ],
                        ),
                      ),
                    )
                  : null,
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: t.isDark ? t.line : t.lineSoft,
                ),
              ),
              child: ChangelogMarkdown(
                blocks: _blocks,
                onOpenLink: (url) => UpdateService.openUrl(url),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 版本跃迁、安装包匹配信息与可选其他架构折叠区。
  Widget _versionCard(
    PoopTokens t,
    UpdateReleaseInfo r,
    ReleaseAssetInfo? recommended,
    List<ReleaseAssetInfo> otherAssets,
  ) {
    final subtitle = recommended != null
        ? '已智能匹配 ${recommended.archType} · ${recommended.formattedSize}'
        : '本平台暂未提供安装包，可前往发布页查看';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(PoopRadii.card),
        border: Border.all(color: t.isDark ? t.line : t.lineSoft),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: t.brandSoft,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  LucideIcons.sparkles,
                  size: 18,
                  color: t.brandInk,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: t.paperDeep,
                            borderRadius: BorderRadius.circular(PoopRadii.pill),
                          ),
                          child: Text(
                            'v$kAppVersion',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: t.ink2,
                            ),
                          ),
                        ),
                        Icon(
                          LucideIcons.arrowRight,
                          size: 12,
                          color: t.ink3,
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: t.brandFill,
                            borderRadius: BorderRadius.circular(PoopRadii.pill),
                          ),
                          child: Text(
                            'v${r.versionName}',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: t.ink3,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (!_summary.isEmpty) ...[
            const SizedBox(height: 10),
            ChangelogAspectChips(summary: _summary),
          ],
          if (otherAssets.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(height: 1, color: t.lineSoft),
            InkWell(
              onTap: () => setState(() => _showAllAssets = !_showAllAssets),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 2),
                child: Row(
                  children: [
                    Icon(LucideIcons.layers, size: 13.5, color: t.brandInk),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '其他架构安装包 (${otherAssets.length})',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: t.ink2,
                        ),
                      ),
                    ),
                    Icon(
                      _showAllAssets
                          ? LucideIcons.chevronUp
                          : LucideIcons.chevronDown,
                      size: 15,
                      color: t.ink3,
                    ),
                  ],
                ),
              ),
            ),
            AnimatedSize(
              duration: PoopMotions.switchDuration,
              curve: PoopMotions.switchCurve,
              alignment: Alignment.topCenter,
              child: _showAllAssets
                  ? Consumer(
                      builder: (context, downloadRef, _) {
                        final download =
                            downloadRef.watch(updateDownloadProvider);
                        final belongsHere =
                            download.release?.versionName == r.versionName;
                        final busy = belongsHere && download.isDownloading;
                        return Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Column(
                            children: [
                              for (final asset in otherAssets)
                                _assetRow(
                                  t,
                                  asset,
                                  r,
                                  download,
                                  belongsHere: belongsHere,
                                  busy: busy,
                                ),
                            ],
                          ),
                        );
                      },
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ],
      ),
    );
  }

  /// 其他架构安装包单行选项。
  Widget _assetRow(
    PoopTokens t,
    ReleaseAssetInfo asset,
    UpdateReleaseInfo release,
    UpdateDownloadState download, {
    required bool belongsHere,
    required bool busy,
  }) {
    final isCurrent = belongsHere &&
        download.asset?.name == asset.name &&
        (download.isDownloading || download.isCompleted);
    final inApp = UpdateDownloadController.supportsInAppInstall;

    return InkWell(
      onTap: busy
          ? null
          : () {
              if (inApp) {
                ref.read(updateDownloadProvider.notifier).start(
                      release: release,
                      asset: asset,
                    );
              } else {
                UpdateService.openUrl(asset.downloadUrl);
                Navigator.of(context).pop();
              }
            },
      borderRadius: BorderRadius.circular(10),
      child: Opacity(
        opacity: busy && !isCurrent ? 0.55 : 1,
        child: Container(
          margin: const EdgeInsets.only(top: 6),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: isCurrent ? t.brandSoft : t.paperDeep,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isCurrent
                  ? t.brand.withValues(alpha: 0.35)
                  : t.lineSoft,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${asset.archType} (${asset.formattedSize})',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: isCurrent ? t.brandInk : t.ink,
                  ),
                ),
              ),
              Icon(
                inApp ? LucideIcons.download : LucideIcons.externalLink,
                size: 14,
                color: t.brandInk,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 下载中进度面板。
  Widget _progressPanel(PoopTokens t, UpdateDownloadState download) {
    return Container(
      padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
      decoration: BoxDecoration(
        color: t.brandSoft.withValues(alpha: t.isDark ? 0.55 : 0.5),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: t.brand.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.cloudDownload, size: 15, color: t.brandInk),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '正在下载 ${download.asset?.archType ?? ''} 安装包',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: t.ink,
                  ),
                ),
              ),
              Text(
                '${download.percent}%',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: t.brandInk,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(PoopRadii.pill),
            child: LinearProgressIndicator(
              value: download.totalBytes > 0 ? download.progress : null,
              minHeight: 6,
              backgroundColor: t.paper.withValues(alpha: t.isDark ? 0.45 : 0.8),
              valueColor: AlwaysStoppedAnimation<Color>(t.brandFill),
            ),
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              Flexible(
                child: Text(
                  '${download.formattedReceived} / ${download.formattedTotal}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: t.ink3),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                download.receivedBytes <= 0 && download.speedBytesPerSec <= 0
                    ? '正在连接服务器…'
                    : '${download.formattedSpeed} · 剩余 ${download.formattedRemaining}',
                style: TextStyle(fontSize: 11, color: t.ink3),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 已下载完成提示面板。
  Widget _completedPanel(PoopTokens t, UpdateDownloadState download) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      decoration: BoxDecoration(
        color: t.liveSoft,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: t.live.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.circleCheck, size: 16, color: t.live),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '安装包已就绪（${download.formattedTotal}），点击下方按钮即可安装',
              style: TextStyle(fontSize: 12, color: t.ink, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }

  /// 下载失败提示面板。
  Widget _failedPanel(PoopTokens t, UpdateDownloadState download) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      decoration: BoxDecoration(
        color: t.offSoft,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: t.off.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.triangleAlert, size: 16, color: t.off),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              download.errorMessage ?? '下载失败，请稍后重试',
              style: TextStyle(fontSize: 12, color: t.ink, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }

  /// 底部固定按钮栏。
  ///
  /// 注意：底部小白条安全区由 [SheetShell.bottomBar] 唯一托管，这里严禁重复叠加 padding。
  Widget _buildBottomBar(
    BuildContext context,
    PoopTokens t,
    WidgetRef downloadRef,
    UpdateReleaseInfo r,
    ReleaseAssetInfo? recommended,
  ) {
    final download = downloadRef.watch(updateDownloadProvider);
    final controller = downloadRef.read(updateDownloadProvider.notifier);

    // 仅当全局下载任务属于当前版本时，才接管按钮状态，避免张冠李戴。
    final belongsHere = download.release?.versionName == r.versionName;
    final downloading = belongsHere && download.isDownloading;
    final completed = belongsHere &&
        download.isCompleted &&
        (download.filePath ?? '').isNotEmpty;
    final failed = belongsHere && download.isFailed;
    final inApp = UpdateDownloadController.supportsInAppInstall;

    if (downloading) {
      return Row(
        key: const ValueKey('update-actions-downloading'),
        spacing: 10,
        children: [
          Expanded(
            flex: 2,
            child: _SecondaryActionButton(
              icon: LucideIcons.x,
              label: '取消下载',
              height: 46,
              radius: 14,
              onTap: () => controller.cancel(),
            ),
          ),
          Expanded(
            flex: 3,
            child: _PrimaryActionButton(
              icon: LucideIcons.minimize2,
              label: '后台下载',
              onTap: () {
                controller.expandBanner();
                Navigator.of(context).pop();
              },
            ),
          ),
        ],
      );
    }

    if (completed) {
      return Row(
        key: const ValueKey('update-actions-completed'),
        spacing: 10,
        children: [
          Expanded(
            flex: 2,
            child: _SecondaryActionButton(
              icon: LucideIcons.rotateCw,
              label: '重新下载',
              height: 46,
              radius: 14,
              onTap: () {
                final targetAsset = download.asset ?? recommended;
                if (targetAsset != null) {
                  controller.start(release: r, asset: targetAsset);
                }
              },
            ),
          ),
          Expanded(
            flex: 3,
            child: _PrimaryActionButton(
              icon: LucideIcons.packagePlus,
              label: '立即安装',
              onTap: () => installDownloadedApk(context, downloadRef),
            ),
          ),
        ],
      );
    }

    // 待下载 / 失败重试 / 前往发布页。
    final IconData primaryIcon;
    final String primaryLabel;
    if (inApp && recommended != null) {
      if (failed) {
        primaryIcon = LucideIcons.rotateCw;
        primaryLabel = '重试下载';
      } else {
        primaryIcon = LucideIcons.download;
        primaryLabel = '立即下载 · ${recommended.archType}';
      }
    } else {
      primaryIcon = LucideIcons.externalLink;
      primaryLabel = '前往发布页';
    }

    void onPrimaryTap() {
      final targetAsset = failed
          ? (download.asset ?? recommended)
          : recommended;
      if (inApp && targetAsset != null) {
        controller.start(release: r, asset: targetAsset);
      } else {
        UpdateService.openUrl(r.htmlUrl);
        Navigator.of(context).pop();
      }
    }

    final primaryButton = _PrimaryActionButton(
      icon: primaryIcon,
      label: primaryLabel,
      onTap: onPrimaryTap,
    );

    return Row(
      key: ValueKey('update-actions-simple-${failed ? 'failed' : 'idle'}'),
      spacing: 10,
      children: [
        Expanded(
          flex: 2,
          child: _SecondaryActionButton(
            icon: LucideIcons.clock,
            label: '稍后再说',
            height: 46,
            radius: 14,
            onTap: () => Navigator.of(context).pop(),
          ),
        ),
        Expanded(
          flex: 3,
          child: primaryButton,
        ),
      ],
    );
  }
}

/// 抽屉底部品牌渐变主操作按钮（单行 FittedBox 缩放防窄屏/大字号溢出）。
class _PrimaryActionButton extends StatelessWidget {
  const _PrimaryActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return PressScaleTap(
      scale: 0.97,
      onTap: onTap,
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          gradient: t.brandGradient,
          borderRadius: BorderRadius.circular(14),
          boxShadow: t.brandShadow,
        ),
        alignment: Alignment.center,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: Colors.white),
              const SizedBox(width: 7),
              Text(
                label,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  letterSpacing: 0.3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 抽屉底部次要描边按钮（单行 FittedBox 缩放防窄屏/大字号溢出）。
class _SecondaryActionButton extends StatelessWidget {
  const _SecondaryActionButton({
    required this.icon,
    required this.label,
    required this.height,
    required this.radius,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final double height;
  final double radius;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return PressScaleTap(
      scale: 0.97,
      onTap: onTap,
      child: Container(
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: t.line),
        ),
        alignment: Alignment.center,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14.5, color: t.ink2),
              const SizedBox(width: 6),
              Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: t.ink2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
