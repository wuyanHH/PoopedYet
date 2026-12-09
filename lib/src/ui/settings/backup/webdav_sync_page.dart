import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../data/sync/cloudflare_sync_config.dart';
import '../../../state/backup_state.dart';
import '../../../theme/tokens.dart';
import '../../widgets/settings_widgets.dart';
import 'cloudflare_sync_panel.dart';
import 'sync_form_widgets.dart';
import 'webdav_sync_panel.dart';

/// 保持向后兼容旧路由类名引用。
typedef WebDavSyncPage = CloudSyncPage;

/// 统一「云同步」中心页面。
///
/// 支持在「Cloudflare 自建增量同步（推荐）」与「WebDAV 网盘同步 v2」之间二选一切换，
/// 切换时无损保留本地数据，避免双通道互相干扰。
class CloudSyncPage extends ConsumerStatefulWidget {
  const CloudSyncPage({super.key});

  @override
  ConsumerState<CloudSyncPage> createState() => _CloudSyncPageState();
}

class _CloudSyncPageState extends ConsumerState<CloudSyncPage> {
  /// 展示哪一个配置面板（默认跟随当前活跃通道，未配置时优先推荐 Cloudflare）。
  SyncBackendMode? _viewingTab;

  SyncBackendMode _effectiveTab(SyncBackendMode activeMode) {
    if (_viewingTab != null) return _viewingTab!;
    if (activeMode == SyncBackendMode.webdav) return SyncBackendMode.webdav;
    return SyncBackendMode.cloudflare;
  }

  Future<void> _selectBackend(SyncBackendMode mode) async {
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      if (mode != SyncBackendMode.none) {
        _viewingTab = mode;
      }
    });
    await ref.read(syncBackendModeProvider.notifier).setMode(mode);
    if (!mounted) return;
    final label = switch (mode) {
      SyncBackendMode.cloudflare => '已切换至 Cloudflare 增量同步（保留本机数据）',
      SyncBackendMode.webdav => '已切换至 WebDAV v2 同步（保留本机数据）',
      SyncBackendMode.none => '已停用自动云同步，仅在本地存储',
    };
    showSyncSnack(context, label);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final activeMode = ref.watch(syncBackendModeProvider);
    final viewingTab = _effectiveTab(activeMode);
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return SettingsScaffold(
      title: '云同步',
      child: ListView(
        padding: EdgeInsets.fromLTRB(0, 0, 0, 32 + bottomInset),
        children: [
          // ---------------- 同步方式选择 ----------------
          const SettingsSectionLabel('活跃同步通道（二选一）'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: t.lineSoft),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _ModeTabButton(
                      icon: LucideIcons.zap,
                      title: 'Cloudflare',
                      subtitle: 'D1 增量 · 推荐',
                      selected: viewingTab == SyncBackendMode.cloudflare,
                      active: activeMode == SyncBackendMode.cloudflare,
                      dimmedSelection: activeMode == SyncBackendMode.none,
                      onTap: () => _selectBackend(SyncBackendMode.cloudflare),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _ModeTabButton(
                      icon: LucideIcons.cloud,
                      title: 'WebDAV',
                      subtitle: '私有网盘 v2',
                      selected: viewingTab == SyncBackendMode.webdav,
                      active: activeMode == SyncBackendMode.webdav,
                      dimmedSelection: activeMode == SyncBackendMode.none,
                      onTap: () => _selectBackend(SyncBackendMode.webdav),
                    ),
                  ),
                  const SizedBox(width: 6),
                  _OffModeButton(
                    isOff: activeMode == SyncBackendMode.none,
                    onTap: () => _selectBackend(SyncBackendMode.none),
                  ),
                ],
              ),
            ),
          ),

          // 当处于「停用」状态时，给出醒目的全局横幅提示，明确告知自动同步已暂停且仅本地存储
          if (activeMode == SyncBackendMode.none)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 11,
                ),
                decoration: BoxDecoration(
                  color: t.paperDeep,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: t.lineSoft),
                ),
                child: Row(
                  children: [
                    Icon(LucideIcons.cloudOff, size: 17, color: t.ink2),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '云同步已停用：所有数据仅保存在本机，点击上方「Cloudflare」或「WebDAV」即可重新启用',
                        style: TextStyle(
                          fontSize: 12,
                          color: t.ink2,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

          if (viewingTab == SyncBackendMode.cloudflare)
            CloudflareSyncPanel(
              isActiveBackend: activeMode == SyncBackendMode.cloudflare,
            )
          else
            WebDavSyncPanel(
              isActiveBackend: activeMode == SyncBackendMode.webdav,
            ),
        ],
      ),
    );
  }
}

class _ModeTabButton extends StatelessWidget {
  const _ModeTabButton({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.active,
    this.dimmedSelection = false,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final bool active;

  /// 当全局处于「停用」模式时弱化底部预览 Tab 的高亮，避免用户误以为通道仍处于启用状态。
  final bool dimmedSelection;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final showBrandHighlight = selected && !dimmedSelection;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: showBrandHighlight
              ? t.brandSoft
              : t.paperDeep.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: showBrandHighlight
                ? t.brandInk.withValues(alpha: 0.45)
                : (selected ? t.lineSoft : Colors.transparent),
            width: 1.1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 16,
              color: showBrandHighlight ? t.brandInk : t.ink3,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: showBrandHighlight ? t.brandInk : t.ink,
                          ),
                        ),
                      ),
                      if (active) ...[
                        const SizedBox(width: 4),
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: t.live,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ],
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      color: showBrandHighlight
                          ? t.brandInk.withValues(alpha: 0.85)
                          : t.ink3,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OffModeButton extends StatelessWidget {
  const _OffModeButton({required this.isOff, required this.onTap});

  final bool isOff;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return GestureDetector(
      onTap: onTap,
      child: Tooltip(
        message: '停用云同步（仅本地使用）',
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 14),
          decoration: BoxDecoration(
            color: isOff ? t.ink.withValues(alpha: 0.08) : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isOff ? t.ink2.withValues(alpha: 0.55) : Colors.transparent,
              width: 1.1,
            ),
          ),
          child: Text(
            '停用',
            style: TextStyle(
              fontSize: 12,
              fontWeight: isOff ? FontWeight.w800 : FontWeight.w600,
              color: isOff ? t.ink : t.ink3,
            ),
          ),
        ),
      ),
    );
  }
}
