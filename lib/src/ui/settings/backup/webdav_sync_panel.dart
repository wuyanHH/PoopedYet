import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../data/backup/backup_model.dart';
import '../../../data/backup/webdav_client.dart';
import '../../../data/backup/webdav_config.dart';
import '../../../data/sync/cloudflare_sync_config.dart';
import '../../../data/sync/sync_model.dart';
import '../../../providers.dart';
import '../../../state/backup_state.dart';
import '../../../state/settings.dart';
import '../../../state/sync_state.dart';
import '../../../theme/tokens.dart';
import '../../widgets/settings_widgets.dart';
import '../../widgets/sheet_shell.dart';
import 'sync_form_widgets.dart';

/// WebDAV v2 同步配置与远端备份历史管理面板。
class WebDavSyncPanel extends ConsumerStatefulWidget {
  const WebDavSyncPanel({super.key, required this.isActiveBackend});

  final bool isActiveBackend;

  @override
  ConsumerState<WebDavSyncPanel> createState() => _WebDavSyncPanelState();
}

class _WebDavSyncPanelState extends ConsumerState<WebDavSyncPanel> {
  late final TextEditingController _urlCtrl;
  late final TextEditingController _userCtrl;
  late final TextEditingController _passCtrl;
  late final TextEditingController _folderCtrl;
  bool _allowSelfSigned = false;
  bool _obscurePass = true;
  bool? _manuallyExpandedConfig;

  bool _testing = false;
  bool _syncing = false;
  bool _loadingRemoteFiles = false;
  List<WebDavRemoteFile> _remoteFiles = [];

  bool get _isConfigExpanded {
    final configured = ref.read(webDavConfigProvider).isConfigured;
    return _manuallyExpandedConfig ?? (!configured);
  }

  @override
  void initState() {
    super.initState();
    final cfg = ref.read(webDavConfigProvider);
    _urlCtrl = TextEditingController(text: cfg.serverUrl);
    _userCtrl = TextEditingController(text: cfg.username);
    _passCtrl = TextEditingController(text: cfg.password);
    _folderCtrl = TextEditingController(
      text: cfg.remotePath.trim().isEmpty
          ? kDefaultRemoteFolder
          : cfg.remotePath.trim(),
    );
    _allowSelfSigned = cfg.allowSelfSignedCert;

    if (cfg.isConfigured) {
      _loadRemoteFiles();
    }
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    _folderCtrl.dispose();
    super.dispose();
  }

  /// 构造配置时使用 `copyWith` 保留已有 `autoSync` 开关，防止保存/测试静默重置开关。
  WebDavConfig _buildCurrentConfig() {
    final current = ref.read(webDavConfigProvider);
    final folderText = _folderCtrl.text.trim();
    return current.copyWith(
      serverUrl: _urlCtrl.text.trim(),
      username: _userCtrl.text.trim(),
      password: _passCtrl.text,
      remotePath: folderText.isEmpty ? kDefaultRemoteFolder : folderText,
      allowSelfSignedCert: _allowSelfSigned,
    );
  }

  Future<void> _saveConfig({bool activate = true}) async {
    final cfg = _buildCurrentConfig();
    await ref.read(webDavConfigProvider.notifier).updateConfig(cfg);
    if (activate && cfg.isConfigured) {
      await ref
          .read(syncBackendModeProvider.notifier)
          .setMode(SyncBackendMode.webdav);
    }
    if (!mounted) return;
    setState(() => _manuallyExpandedConfig = false);
    showSyncSnack(context, 'WebDAV 配置已保存');
  }

  Future<void> _testConnection() async {
    setState(() => _testing = true);
    try {
      final cfg = _buildCurrentConfig();
      final client = WebDavClient(config: cfg);
      final res = await client.testConnection();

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

  Future<void> _loadRemoteFiles() async {
    final cfg = ref.read(webDavConfigProvider);
    if (!cfg.isConfigured) return;

    setState(() => _loadingRemoteFiles = true);
    try {
      final client = ref.read(webDavClientProvider);
      final list = await client.listRemoteBackups();
      list.removeWhere((f) => f.name == kSyncFileName);
      list.sort((a, b) {
        if (a.modifiedAt != null && b.modifiedAt != null) {
          return b.modifiedAt!.compareTo(a.modifiedAt!);
        }
        return b.name.compareTo(a.name);
      });
      if (mounted) {
        setState(() => _remoteFiles = list);
      }
    } catch (_) {
      // 容错处理
    } finally {
      if (mounted) setState(() => _loadingRemoteFiles = false);
    }
  }

  Future<void> _syncNow() async {
    final cfg = ref.read(webDavConfigProvider);
    if (!cfg.isConfigured) {
      showSyncSnack(context, '请先完善并保存 WebDAV 服务器配置', isError: true);
      return;
    }

    setState(() => _syncing = true);
    try {
      if (!widget.isActiveBackend) {
        await ref
            .read(syncBackendModeProvider.notifier)
            .setMode(SyncBackendMode.webdav);
      }
      final outcome = await ref.read(autoSyncCoordinatorProvider).run(
            reason: '手动同步',
            manual: true,
            modeOverride: SyncBackendMode.webdav,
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
      ref.invalidate(webDavConfigProvider);
      await _loadRemoteFiles();
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _setAutoSync(bool value) async {
    final notifier = ref.read(webDavConfigProvider.notifier);
    await notifier.updateConfig(
      ref.read(webDavConfigProvider).copyWith(autoSync: value),
    );
    if (!mounted) return;
    showSyncSnack(
      context,
      value ? '已开启自动同步' : '已关闭自动同步，仍可手动点「立即同步」',
    );
  }

  Future<void> _uploadBackupToCloud() async {
    final cfg = ref.read(webDavConfigProvider);
    if (!cfg.isConfigured) {
      showSyncSnack(context, '请先完善并保存 WebDAV 服务器配置', isError: true);
      return;
    }

    setState(() => _syncing = true);
    try {
      final db = ref.read(databaseProvider);
      final settings = ref.read(settingsProvider);
      final service = ref.read(backupServiceProvider);
      final client = ref.read(webDavClientProvider);

      final backup = await service.createBackupData(
        db: db,
        settings: settings,
        webDavConfig: ref.read(webDavConfigProvider),
      );
      final jsonStr = backup.toPrettyJson();
      final timestamp =
          DateFormat('yyyyMMdd_HHmmss').format(backup.metadata.createdAt);
      final fileName = 'pooped_yet_backup_$timestamp.json';

      await client.uploadFile(fileName: fileName, content: jsonStr);
      await ref.read(webDavConfigProvider.notifier).updateSyncResult(
            status: '已成功备份到云端 ($timestamp)',
          );
      await _loadRemoteFiles();

      if (!mounted) return;
      showSyncSnack(context, '✓ 数据已成功备份上传至 WebDAV 云端！');
    } catch (e) {
      if (mounted) showSyncSnack(context, '上传失败：$e', isError: true);
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _restoreFromRemoteFile(WebDavRemoteFile file) async {
    setState(() => _syncing = true);
    try {
      final client = ref.read(webDavClientProvider);
      final content = await client.downloadFile(fileName: file.name);
      final service = ref.read(backupServiceProvider);
      final data = service.readBackupFromJsonString(content);

      if (!mounted) return;
      final choice = await showBackupRestoreDialog(
        context,
        data: data,
        title: '从 WebDAV 恢复',
        sourceLabel: '文件：${file.name}',
      );
      if (choice == null || !mounted) return;
      await _performRestore(
        data,
        overrideAll: choice.overrideAll,
        restorePoopers: choice.selection.poopers,
        restoreRecords: choice.selection.records,
        restoreTemplates: choice.selection.templates,
        restoreSettings: choice.selection.settings,
      );
    } catch (e) {
      if (mounted) showSyncSnack(context, '拉取云端备份失败：$e', isError: true);
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _performRestore(
    BackupData data, {
    required bool overrideAll,
    required bool restorePoopers,
    required bool restoreRecords,
    required bool restoreTemplates,
    required bool restoreSettings,
  }) async {
    setState(() => _syncing = true);
    try {
      final db = ref.read(databaseProvider);
      final prefs = ref.read(sharedPrefsProvider);
      final service = ref.read(backupServiceProvider);

      await service.restoreBackupData(
        db: db,
        data: data,
        prefs: prefs,
        overrideAll: overrideAll,
        restorePoopers: restorePoopers,
        restoreRecords: restoreRecords,
        restoreTemplates: restoreTemplates,
        restoreSettings: restoreSettings,
      );

      invalidateAllSyncDataProviders(ref);
      ref.invalidate(webDavConfigProvider);

      if (!mounted) return;
      showSyncSnack(
        context,
        overrideAll ? '已按所选分类完全恢复云端备份！' : '云端所选分类增量合并完成！',
      );
    } catch (e) {
      if (mounted) showSyncSnack(context, '恢复失败：$e', isError: true);
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _deleteRemoteFile(WebDavRemoteFile file) async {
    final ok = await showPoopConfirmDialog(
      context,
      title: '删除云端备份',
      content: '确定从 WebDAV 删除备份文件「${file.name}」吗？',
      confirmLabel: '删除',
      destructive: true,
    );

    if (ok == true) {
      try {
        final client = ref.read(webDavClientProvider);
        await client.deleteRemoteFile(file.name);
        await _loadRemoteFiles();
        if (mounted) showSyncSnack(context, '已删除云端备份');
      } catch (e) {
        if (mounted) showSyncSnack(context, '删除失败：$e', isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final cfg = ref.watch(webDavConfigProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsSectionLabel('WebDAV 同步状态'),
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
                            ? '尚未配置服务器'
                            : (widget.isActiveBackend
                                ? '已启用 WebDAV 同步'
                                : '未启用（已保存 WebDAV 配置）'),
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
                            : const Icon(LucideIcons.refreshCw, size: 16),
                        label: Text(_syncing ? '正在同步...' : '立即同步'),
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
                  '• 已升级为 v2 协议：支持删除墓碑、字段更新冲突裁决与 ETag 并发锁重试\n'
                  '• 生成备份：另存一份独立时间戳存档，不改动本地数据',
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
                                ? '启动、回到前台与改动 15 秒后自动合并同步'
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

        // ---------------- 服务器配置 ----------------
        Padding(
          padding:
              const EdgeInsets.only(top: 18, left: 16, right: 16, bottom: 6),
          child: Row(
            children: [
              Text(
                '服务器配置',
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
                          label: '服务器地址 (URL)',
                          hint: '例如 https://dav.jianguoyun.com/dav/',
                          controller: _urlCtrl,
                          keyboardType: TextInputType.url,
                        ),
                        const SizedBox(height: 12),
                        SyncFormField(
                          label: '账号 / 用户名',
                          hint: 'WebDAV 登录用户名或邮箱',
                          controller: _userCtrl,
                        ),
                        const SizedBox(height: 12),
                        SyncFormField(
                          label: '密码 / 应用授权码',
                          hint: '坚果云等推荐使用应用授权密码',
                          controller: _passCtrl,
                          obscureText: _obscurePass,
                          suffixIcon: IconButton(
                            icon: Icon(
                              _obscurePass
                                  ? LucideIcons.eyeOff
                                  : LucideIcons.eye,
                              size: 17,
                              color: t.ink3,
                            ),
                            onPressed: () =>
                                setState(() => _obscurePass = !_obscurePass),
                          ),
                        ),
                        const SizedBox(height: 12),
                        SyncFormField(
                          label: '云端保存文件夹',
                          hint: '默认 $kDefaultRemoteFolder（留空自动使用默认）',
                          controller: _folderCtrl,
                          suffixIcon:
                              _folderCtrl.text.trim() != kDefaultRemoteFolder
                                  ? IconButton(
                                      tooltip: '恢复默认文件夹',
                                      icon: Icon(
                                        LucideIcons.rotateCcw,
                                        size: 16,
                                        color: t.ink3,
                                      ),
                                      onPressed: () => setState(
                                        () => _folderCtrl.text =
                                            kDefaultRemoteFolder,
                                      ),
                                    )
                                  : null,
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '允许自签名证书',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: t.ink,
                                    ),
                                  ),
                                  Text(
                                    '自建 NAS 或无公网证书时开启',
                                    style:
                                        TextStyle(fontSize: 11.5, color: t.ink3),
                                  ),
                                ],
                              ),
                            ),
                            Switch(
                              value: _allowSelfSigned,
                              onChanged: (v) =>
                                  setState(() => _allowSelfSigned = v),
                            ),
                          ],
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

        // ---------------- 云端备份历史 ----------------
        Padding(
          padding:
              const EdgeInsets.only(top: 24, left: 16, right: 16, bottom: 8),
          child: Row(
            children: [
              Text(
                '云端归档备份 (${_remoteFiles.length})',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: t.ink2,
                ),
              ),
              const Spacer(),
              if (_loadingRemoteFiles)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else ...[
                GestureDetector(
                  onTap: _syncing ? null : _uploadBackupToCloud,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(LucideIcons.cloudUpload,
                          size: 13, color: t.brandInk),
                      const SizedBox(width: 4),
                      Text(
                        '生成备份',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: t.brandInk,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                GestureDetector(
                  onTap: _loadRemoteFiles,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(LucideIcons.refreshCw, size: 13, color: t.brandInk),
                      const SizedBox(width: 4),
                      Text(
                        '刷新',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: t.brandInk,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        if (_remoteFiles.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 24),
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: t.lineSoft),
              ),
              alignment: Alignment.center,
              child: Text(
                cfg.isConfigured ? '云端目录尚无备份文件' : '请先配置并保存 WebDAV 信息',
                style: TextStyle(fontSize: 13, color: t.ink3),
              ),
            ),
          )
        else
          SettingsCard(
            children: [
              for (var i = 0; i < _remoteFiles.length; i++)
                _RemoteBackupRow(
                  file: _remoteFiles[i],
                  isLatest: i == 0,
                  onRestore: () => _restoreFromRemoteFile(_remoteFiles[i]),
                  onDelete: () => _deleteRemoteFile(_remoteFiles[i]),
                ),
            ],
          ),
      ],
    );
  }
}

class _RemoteBackupRow extends StatelessWidget {
  const _RemoteBackupRow({
    required this.file,
    required this.isLatest,
    required this.onRestore,
    required this.onDelete,
  });

  final WebDavRemoteFile file;
  final bool isLatest;
  final VoidCallback onRestore;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final hasModTime = file.modifiedAt != null;
    final modStr = hasModTime
        ? DateFormat('yyyy-MM-dd HH:mm').format(file.modifiedAt!)
        : '时间未知';
    final isFull = file.name.contains('full');

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: isLatest ? t.liveSoft : t.brandSoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              LucideIcons.cloud,
              size: 18,
              color: isLatest ? t.live : t.brandInk,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Text(
                      modStr,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: t.ink,
                      ),
                    ),
                    if (isLatest) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: t.liveSoft,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: t.live.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Text(
                          '最新',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            color: t.live,
                          ),
                        ),
                      ),
                    ],
                    if (isFull) ...[
                      const SizedBox(width: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: t.brandSoft,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: t.brandInk.withValues(alpha: 0.2),
                          ),
                        ),
                        child: Text(
                          '全量',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: t.brandInk,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 0.5,
                      ),
                      decoration: BoxDecoration(
                        color: t.paperDeep,
                        borderRadius: BorderRadius.circular(3),
                      ),
                      child: Text(
                        file.formattedSize,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: t.ink2,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        file.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: t.ink3),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          InkWell(
            onTap: onRestore,
            borderRadius: BorderRadius.circular(PoopRadii.pill),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: t.brandSoft,
                borderRadius: BorderRadius.circular(PoopRadii.pill),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(LucideIcons.cloudDownload, size: 12.5, color: t.brandInk),
                  const SizedBox(width: 3),
                  Text(
                    '恢复',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: t.brandInk,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 2),
          IconButton(
            tooltip: '删除云端备份',
            icon: Icon(LucideIcons.trash2, size: 15, color: t.ink4),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
            visualDensity: VisualDensity.compact,
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}
