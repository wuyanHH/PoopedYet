import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../data/sync/cloudflare_sync_client.dart';
import '../../../data/sync/cloudflare_sync_config.dart';
import '../../../state/backup_state.dart';
import '../../../state/sync_state.dart';
import '../../../theme/tokens.dart';
import '../../widgets/settings_widgets.dart';
import 'sync_form_widgets.dart';

/// Cloudflare Workers + D1 多端增量同步配置与状态面板。
class CloudflareSyncPanel extends ConsumerStatefulWidget {
  const CloudflareSyncPanel({super.key, required this.isActiveBackend});

  final bool isActiveBackend;

  @override
  ConsumerState<CloudflareSyncPanel> createState() =>
      _CloudflareSyncPanelState();
}

class _CloudflareSyncPanelState extends ConsumerState<CloudflareSyncPanel> {
  late final TextEditingController _urlCtrl;
  late final TextEditingController _tokenCtrl;
  bool _obscureToken = true;
  bool? _manuallyExpandedConfig;
  bool _testing = false;
  bool _syncing = false;
  bool _showDeployGuide = false;

  @override
  void initState() {
    super.initState();
    final cfg = ref.read(cloudflareSyncConfigProvider);
    _urlCtrl = TextEditingController(text: cfg.endpointUrl);
    _tokenCtrl = TextEditingController(text: cfg.syncToken);
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _tokenCtrl.dispose();
    super.dispose();
  }

  bool get _isConfigExpanded {
    final configured = ref.read(cloudflareSyncConfigProvider).isConfigured;
    return _manuallyExpandedConfig ?? (!configured);
  }

  CloudflareSyncConfig _buildCurrentConfig() {
    final current = ref.read(cloudflareSyncConfigProvider);
    return current.copyWith(
      endpointUrl: _urlCtrl.text.trim(),
      syncToken: _tokenCtrl.text.trim(),
    );
  }

  Future<void> _saveConfig({bool activate = true}) async {
    final cfg = _buildCurrentConfig();
    await ref.read(cloudflareSyncConfigProvider.notifier).updateConfig(cfg);
    if (activate && cfg.isConfigured) {
      await ref
          .read(syncBackendModeProvider.notifier)
          .setMode(SyncBackendMode.cloudflare);
    }
    if (!mounted) return;
    setState(() => _manuallyExpandedConfig = false);
    showSyncSnack(context, 'Cloudflare 同步配置已保存');
  }

  Future<void> _testConnection() async {
    setState(() => _testing = true);
    try {
      final cfg = _buildCurrentConfig();
      final client = CloudflareSyncClient(config: cfg);
      final res = await client.ping();
      if (!mounted) return;
      if (res.success) {
        // 仅展示连通性测试结果，不静默触发保存或切换通道，避免覆盖测试成功提示
        showSyncSnack(context, '✓ ${res.message}');
      } else {
        showSyncSnack(context, '✗ ${res.message}', isError: true);
      }
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _syncNow() async {
    final cfg = ref.read(cloudflareSyncConfigProvider);
    if (!cfg.isConfigured) {
      showSyncSnack(context, '请先填写并保存域名地址与同步密钥', isError: true);
      return;
    }

    setState(() => _syncing = true);
    try {
      // 如果点击了立即同步，确保当前通道为 Cloudflare
      if (!widget.isActiveBackend) {
        await ref
            .read(syncBackendModeProvider.notifier)
            .setMode(SyncBackendMode.cloudflare);
      }
      final outcome = await ref.read(autoSyncCoordinatorProvider).run(
            reason: '手动同步',
            manual: true,
            modeOverride: SyncBackendMode.cloudflare,
          );
      if (!mounted) return;

      if (outcome == null) {
        showSyncSnack(context, '同步未执行：上一次同步还在进行中', isError: true);
        return;
      }

      showSyncSnack(
        context,
        outcome.success ? '✓ ${outcome.statusLine}' : '✗ ${outcome.message}',
        isError: !outcome.success,
      );
      invalidateAllSyncDataProviders(ref);
      ref.invalidate(cloudflareSyncConfigProvider);
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _setAutoSync(bool value) async {
    final current = ref.read(cloudflareSyncConfigProvider);
    await ref
        .read(cloudflareSyncConfigProvider.notifier)
        .updateConfig(current.copyWith(autoSync: value));
    if (!mounted) return;
    showSyncSnack(
      context,
      value ? '已开启自动同步（2秒极速推送）' : '已关闭自动同步，仍可随时手动同步',
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final cfg = ref.watch(cloudflareSyncConfigProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. 同步状态卡
        const SettingsSectionLabel('Cloudflare 实时增量同步'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: widget.isActiveBackend && cfg.isConfigured
                    ? t.brandInk.withValues(alpha: 0.35)
                    : t.lineSoft,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        // 仅当配置完整且当前通道处于启用态时亮起绿色指示灯
                        color: (widget.isActiveBackend && cfg.isConfigured)
                            ? t.live
                            : t.ink4,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        !cfg.isConfigured
                            ? '尚未配置域名与密钥'
                            : (widget.isActiveBackend
                                ? '已启用 · 服务端版本 #${cfg.lastServerSeq}'
                                : '未启用（已保存配置 · 版本 #${cfg.lastServerSeq}）'),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: t.ink,
                        ),
                      ),
                    ),
                    if (cfg.lastSyncAt != null)
                      Text(
                        DateFormat('MM-dd HH:mm').format(cfg.lastSyncAt!),
                        style: TextStyle(fontSize: 12, color: t.ink3),
                      ),
                  ],
                ),
                if (cfg.lastSyncStatus != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    cfg.lastSyncStatus!,
                    style: TextStyle(fontSize: 12, color: t.ink2),
                  ),
                ],
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: t.brandFill,
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: _syncing || _testing ? null : _syncNow,
                        icon: _syncing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(LucideIcons.zap, size: 16),
                        label: Text(_syncing ? '正在同步...' : '立即增量同步'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed:
                          _testing || _syncing ? null : _testConnection,
                      child: _testing
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('测试连接'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '• 基于 D1 事务与墓碑传播：支持多端并发改名、编辑时间与物理删除不复活\n'
                  '• 变更 2 秒内增量推送，切后台自动补推未完成队列',
                  style: TextStyle(fontSize: 11, color: t.ink3, height: 1.5),
                ),
                const SizedBox(height: 10),
                Divider(height: 1, thickness: 0.8, color: t.lineSoft),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '自动同步',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: widget.isActiveBackend ? t.ink : t.ink3,
                            ),
                          ),
                          Text(
                            widget.isActiveBackend
                                ? '新增、修改、删除或切换前后台时自动静默同步'
                                : '当前通道未启用，自动同步已暂停',
                            style: TextStyle(fontSize: 11.5, color: t.ink3),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: widget.isActiveBackend && cfg.autoSync,
                      onChanged: widget.isActiveBackend ? _setAutoSync : null,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),

        // 2. 配置表单
        Padding(
          padding:
              const EdgeInsets.only(top: 18, left: 16, right: 16, bottom: 6),
          child: Row(
            children: [
              Text(
                '服务连接配置',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: t.ink2,
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: () => setState(
                  () => _manuallyExpandedConfig = !_isConfigExpanded,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _isConfigExpanded ? '收起配置' : '展开修改',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: t.brandInk,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      _isConfigExpanded
                          ? LucideIcons.chevronUp
                          : LucideIcons.chevronDown,
                      size: 14,
                      color: t.brandInk,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeInOutCubic,
          child: _isConfigExpanded
              ? Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: t.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: t.lineSoft),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SyncFormField(
                          label: '域名 / Worker 地址',
                          hint: '例如 https://sync.yourdomain.com',
                          controller: _urlCtrl,
                          keyboardType: TextInputType.url,
                        ),
                        const SizedBox(height: 12),
                        SyncFormField(
                          label: '共享同步密钥 (SYNC_TOKEN)',
                          hint: '与 Cloudflare Secret 设置的密钥保持一致',
                          controller: _tokenCtrl,
                          obscureText: _obscureToken,
                          suffixIcon: IconButton(
                            icon: Icon(
                              _obscureToken
                                  ? LucideIcons.eyeOff
                                  : LucideIcons.eye,
                              size: 17,
                              color: t.ink3,
                            ),
                            onPressed: () =>
                                setState(() => _obscureToken = !_obscureToken),
                          ),
                        ),
                        const SizedBox(height: 14),
                        FilledButton.tonal(
                          onPressed: () => _saveConfig(activate: true),
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text('保存并设为当前同步通道'),
                        ),
                      ],
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),

        // 3. 折叠部署说明
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          child: Container(
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: t.lineSoft),
            ),
            child: Column(
              children: [
                ListTile(
                  dense: true,
                  leading: Icon(LucideIcons.terminal, size: 17, color: t.brandInk),
                  title: Text(
                    '如何部署个人 Cloudflare D1 同步后端？',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: t.ink,
                    ),
                  ),
                  trailing: Icon(
                    _showDeployGuide
                        ? LucideIcons.chevronUp
                        : LucideIcons.chevronDown,
                    size: 16,
                    color: t.ink3,
                  ),
                  onTap: () =>
                      setState(() => _showDeployGuide = !_showDeployGuide),
                ),
                if (_showDeployGuide)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                    child: Text(
                      '后端源码已内置在仓库 `cloudflare/` 目录中（无需自有服务器）：\n'
                      '1. 运行 `npx wrangler d1 create poopedyet-sync-db` 并填入 wrangler.jsonc；\n'
                      '2. 运行 `npx wrangler d1 execute poopedyet-sync-db --remote --file=./schema.sql`；\n'
                      '3. 运行 `npx wrangler secret put SYNC_TOKEN` 设置共享密码；\n'
                      '4. 运行 `npx wrangler deploy` 并绑定你的域名后填入上方即可多端共用。',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: t.ink2,
                        height: 1.55,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
