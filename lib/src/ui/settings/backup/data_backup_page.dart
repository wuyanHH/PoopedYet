import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../data/backup/backup_model.dart';
import '../../../data/backup/backup_service.dart';
import '../../../domain/history_filter.dart';
import '../../../providers.dart';
import '../../../state/backup_state.dart';
import '../../../state/calendar_data.dart';
import '../../../state/history.dart';
import '../../../state/settings.dart';
import '../../../theme/tokens.dart';
import '../../widgets/app_notice.dart';
import '../../widgets/settings_widgets.dart';
import '../../widgets/sheet_shell.dart';
import 'sync_form_widgets.dart';

/// 本地数据备份与恢复页面。
class DataBackupPage extends ConsumerStatefulWidget {
  const DataBackupPage({super.key});

  @override
  ConsumerState<DataBackupPage> createState() => _DataBackupPageState();
}

class _DataBackupPageState extends ConsumerState<DataBackupPage> {
  bool _loading = false;
  List<LocalBackupFileInfo> _localBackups = [];

  @override
  void initState() {
    super.initState();
    _loadLocalBackups();
  }

  Future<void> _loadLocalBackups() async {
    final service = ref.read(backupServiceProvider);
    final list = await service.listLocalBackups();
    if (mounted) {
      setState(() => _localBackups = list);
    }
  }

  void _refreshAllProviders() {
    invalidateAllSyncDataProviders(ref);
  }

  // ==========================================================================
  //  导出动作（支持按分类精确勾选，弹窗统一复用 sync_form_widgets）
  // ==========================================================================

  Future<void> _exportToFile() async {
    if (_loading) return;
    final filter = await showBackupExportCategoryDialog(context);
    if (filter == null || !mounted || _loading) return;

    setState(() => _loading = true);
    try {
      final db = ref.read(databaseProvider);
      final settings = ref.read(settingsProvider);
      final service = ref.read(backupServiceProvider);
      final webDavConfig = ref.read(webDavConfigProvider);

      final data = await service.createBackupData(
        db: db,
        settings: settings,
        webDavConfig: webDavConfig,
        incognitoMode: ref.read(sharedPrefsProvider).getBool('pref_incognito_mode'),
        includePoopers: filter.poopers,
        includeRecords: filter.records,
        includeTemplates: filter.templates,
        includeSettings: filter.settings,
        includeTimeEntries: filter.timeEntries,
      );
      final file = await service.exportToFile(data);
      await _loadLocalBackups();

      if (!mounted) return;
      final fileName = file.path.split(Platform.pathSeparator).last;
      showAppNotice(
        context,
        tone: AppNoticeTone.success,
        title: '已成功导出备份文件',
        subtitle: fileName,
        actionLabel: '分享',
        actionIcon: LucideIcons.share2,
        onAction: () => service.shareBackupFile(file.path),
      );
    } catch (e) {
      if (mounted) _showSnack('导出失败：$e', isError: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _shareLocalFile(LocalBackupFileInfo item) async {
    if (_loading) return;
    try {
      final service = ref.read(backupServiceProvider);
      await service.shareBackupFile(
        item.file.path,
        title: '分享备份文件：${item.name}',
      );
    } catch (e) {
      if (mounted) _showSnack('分享失败：$e', isError: true);
    }
  }

  Future<void> _copyJsonToClipboard() async {
    if (_loading) return;
    final filter = await showBackupExportCategoryDialog(context);
    if (filter == null || !mounted || _loading) return;

    setState(() => _loading = true);
    try {
      final db = ref.read(databaseProvider);
      final settings = ref.read(settingsProvider);
      final service = ref.read(backupServiceProvider);
      final webDavConfig = ref.read(webDavConfigProvider);

      final data = await service.createBackupData(
        db: db,
        settings: settings,
        webDavConfig: webDavConfig,
        incognitoMode: ref.read(sharedPrefsProvider).getBool('pref_incognito_mode'),
        includePoopers: filter.poopers,
        includeRecords: filter.records,
        includeTemplates: filter.templates,
        includeSettings: filter.settings,
        includeTimeEntries: filter.timeEntries,
      );
      await service.copyToClipboard(data);

      if (!mounted) return;
      _showSnack('备份 JSON 已复制到剪贴板，可粘贴保存');
    } catch (e) {
      if (mounted) _showSnack('复制失败：$e', isError: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ==========================================================================
  //  导入动作（深浅色完美适配 + 按分类精确恢复）
  // ==========================================================================
  // ==========================================================================

  Future<void> _importFromFilePicker() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final service = ref.read(backupServiceProvider);
      final content = await service.pickBackupFileContent();
      if (!mounted) return;
      if (content == null) {
        return; // 用户取消选择
      }
      final data = service.readBackupFromJsonString(content);
      setState(() => _loading = false);
      await _showRestoreDialog(data, sourceLabel: '外部导入文件');
    } catch (e) {
      if (mounted) _showSnack('解析失败：所选文件非有效备份 JSON', isError: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _importFromClipboard() async {
    if (_loading) return;
    setState(() => _loading = true);
    final service = ref.read(backupServiceProvider);
    try {
      final data = await service.readFromClipboard();
      if (!mounted) return;
      if (data == null) {
        _showSnack('剪贴板中未找到有效备份数据文本', isError: true);
        return;
      }
      setState(() => _loading = false);
      await _showRestoreDialog(data, sourceLabel: '剪贴板');
    } catch (e) {
      if (mounted) _showSnack('解析失败：格式非有效备份 JSON', isError: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _importFromFile(LocalBackupFileInfo item) async {
    if (_loading) return;
    setState(() => _loading = true);
    final service = ref.read(backupServiceProvider);
    try {
      final data = await service.readBackupFromFile(item.file);
      if (!mounted) return;
      setState(() => _loading = false);
      await _showRestoreDialog(data, sourceLabel: item.name);
    } catch (e) {
      if (mounted) _showSnack('读取失败：$e', isError: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _showRestoreDialog(
    BackupData data, {
    required String sourceLabel,
  }) async {
    final choice = await showBackupRestoreDialog(
      context,
      data: data,
      title: '恢复备份数据',
      sourceLabel: '来源：$sourceLabel',
      headerIcon: LucideIcons.archiveRestore,
    );
    if (choice == null || !mounted) return;
    await _performRestore(
      data,
      overrideAll: choice.overrideAll,
      restorePoopers: choice.selection.poopers,
      restoreRecords: choice.selection.records,
      restoreTemplates: choice.selection.templates,
      restoreSettings: choice.selection.settings,
      restoreTimeEntries: choice.selection.timeEntries,
    );
  }

  Future<void> _performRestore(
    BackupData data, {
    required bool overrideAll,
    bool restorePoopers = true,
    bool restoreRecords = true,
    bool restoreTemplates = true,
    bool restoreSettings = true,
    bool restoreTimeEntries = true,
  }) async {
    if (_loading) return;
    setState(() => _loading = true);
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
        restoreTimeEntries: restoreTimeEntries,
      );

      _refreshAllProviders();
      ref.invalidate(webDavConfigProvider);

      if (!mounted) return;
      _showSnack(overrideAll ? '已按所选分类彻底覆盖恢复！' : '已按所选分类增量合并完成！');
    } catch (e) {
      if (mounted) _showSnack('恢复失败：$e', isError: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _deleteLocalFile(LocalBackupFileInfo item) async {
    if (_loading) return;
    final ok = await showPoopConfirmDialog(
      context,
      title: '删除本地备份',
      content: '确定删除备份文件「${item.name}」吗？',
      confirmLabel: '删除',
      destructive: true,
    );

    if (ok == true) {
      if (!mounted || _loading) return;
      setState(() => _loading = true);
      try {
        final service = ref.read(backupServiceProvider);
        await service.deleteLocalBackup(item.file);
        await _loadLocalBackups();
        if (mounted) _showSnack('已删除本地备份');
      } catch (e) {
        if (mounted) _showSnack('删除失败：$e', isError: true);
      } finally {
        if (mounted) setState(() => _loading = false);
      }
    }
  }

  void _showSnack(String msg, {bool isError = false}) {
    showAppNotice(
      context,
      tone: isError ? AppNoticeTone.error : AppNoticeTone.info,
      title: msg,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final poopers = ref.watch(allPoopersProvider).value ?? const [];
    final templates = ref.watch(noteTemplatesProvider).value ?? const [];
    final recordCount =
        ref.watch(historyCountProvider(const HistoryFilter())).value;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return SettingsScaffold(
      title: '数据备份与恢复',
      child: ListView(
        padding: EdgeInsets.fromLTRB(0, 0, 0, 32 + bottomInset),
        children: [
          // ---------------- 当前设备数据现状 ----------------
          const SettingsSectionLabel('当前数据统计'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: t.isDark ? t.line : t.lineSoft),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _StatColumn(
                      label: '打卡记录',
                      value: recordCount == null ? '—' : '$recordCount',
                      unit: '条',
                    ),
                  ),
                  Container(width: 1, height: 32, color: t.lineSoft),
                  Expanded(
                    child: _StatColumn(
                      label: '屙屎人员',
                      value: '${poopers.length}',
                      unit: '人',
                    ),
                  ),
                  Container(width: 1, height: 32, color: t.lineSoft),
                  Expanded(
                    child: _StatColumn(
                      label: '常用模板',
                      value: '${templates.length}',
                      unit: '条',
                    ),
                  ),
                  Container(width: 1, height: 32, color: t.lineSoft),
                  Expanded(
                    child: _StatColumn(
                      label: '本地备份',
                      value: '${_localBackups.length}',
                      unit: '份',
                    ),
                  ),
                ],
              ),
            ),
          ),

          // ---------------- 导出备份 ----------------
          const SettingsSectionLabel('导出备份'),
          SettingsCard(
            children: [
              SettingsRow(
                leading: LucideIcons.download,
                leadingColor: t.brandInk,
                leadingBackground: t.brandSoft,
                title: '生成并保存本地文件',
                subtitle: '保存到本地备份目录，生成独立 JSON 文件',
                trailing: _loading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const SettingsChevron(),
                onTap: _loading ? null : _exportToFile,
              ),
              SettingsRow(
                leading: LucideIcons.copy,
                leadingColor: t.brandInk,
                leadingBackground: t.brandSoft,
                title: '复制备份 JSON 到剪贴板',
                subtitle: '文本格式，方便直接粘贴到微信/备忘录保存',
                trailing: const SettingsChevron(),
                onTap: _loading ? null : _copyJsonToClipboard,
              ),
            ],
          ),

          // ---------------- 导入恢复 ----------------
          const SettingsSectionLabel('恢复与导入'),
          SettingsCard(
            children: [
              SettingsRow(
                leading: LucideIcons.folderOpen,
                leadingColor: t.brandInk,
                leadingBackground: t.brandSoft,
                title: '从本地文件选取导入',
                subtitle: '调起系统文件管理器选取 .json 备份文件并恢复',
                trailing: const SettingsChevron(),
                onTap: _loading ? null : _importFromFilePicker,
              ),
              SettingsRow(
                leading: LucideIcons.clipboardPaste,
                leadingColor: t.brandInk,
                leadingBackground: t.brandSoft,
                title: '从剪贴板粘贴导入',
                subtitle: '读取剪贴板的 JSON 备份文本并恢复',
                trailing: const SettingsChevron(),
                onTap: _loading ? null : _importFromClipboard,
              ),
            ],
          ),

          // ---------------- 本地历史备份文件列表 ----------------
          SettingsSectionLabel('本地备份文件 (${_localBackups.length})'),
          if (_localBackups.isEmpty)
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
                  '暂无本地备份文件，点击上方即可创建',
                  style: TextStyle(fontSize: 13, color: t.ink3),
                ),
              ),
            )
          else
            SettingsCard(
              children: [
                for (final item in _localBackups)
                  _LocalBackupRow(
                    item: item,
                    enabled: !_loading,
                    onRestore: () => _importFromFile(item),
                    onShare: () => _shareLocalFile(item),
                    onDelete: () => _deleteLocalFile(item),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _StatColumn extends StatelessWidget {
  const _StatColumn({
    required this.label,
    required this.value,
    required this.unit,
  });

  final String label;
  final String value;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 11.5, color: t.ink3, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: t.brandInk,
              ),
            ),
            const SizedBox(width: 2),
            Text(
              unit,
              style: TextStyle(fontSize: 11, color: t.ink3),
            ),
          ],
        ),
      ],
    );
  }
}

class _LocalBackupRow extends StatelessWidget {
  const _LocalBackupRow({
    required this.item,
    required this.enabled,
    required this.onRestore,
    required this.onShare,
    required this.onDelete,
  });

  final LocalBackupFileInfo item;
  final bool enabled;
  final VoidCallback onRestore;
  final VoidCallback onShare;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final meta = item.metadata;
    final subtitle = meta != null
        ? '${item.formattedDate} · ${meta.recordCount}条记录 · ${item.formattedSize}'
        : '${item.formattedDate} · ${item.formattedSize}';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: t.brandSoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(LucideIcons.fileArchive, size: 18, color: t.brandInk),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: t.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 11, color: t.ink3),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          // 紧凑型微操作按钮组（分享、应用恢复、删除，紧密相邻不散漫）
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 1. 分享按钮
              _CompactActionButton(
                icon: LucideIcons.share2,
                color: t.ink2,
                backgroundColor: t.paperDeep,
                tooltip: '分享此备份文件',
                onTap: enabled ? onShare : null,
              ),
              const SizedBox(width: 5),
              // 2. 应用/恢复按钮（采用清晰有力的恢复/应用语义图标）
              _CompactActionButton(
                icon: LucideIcons.archiveRestore,
                color: t.brandInk,
                backgroundColor: t.brandSoft,
                tooltip: '应用并恢复此备份',
                onTap: enabled ? onRestore : null,
              ),
              const SizedBox(width: 5),
              // 3. 删除按钮
              _CompactActionButton(
                icon: LucideIcons.trash2,
                color: t.ink4,
                backgroundColor: t.paperDeep,
                tooltip: '删除备份文件',
                onTap: enabled ? onDelete : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 紧凑微按钮组件，避免默认 IconButton 冗余的 48px padding 导致按钮间距过大
class _CompactActionButton extends StatelessWidget {
  const _CompactActionButton({
    required this.icon,
    required this.color,
    required this.backgroundColor,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final Color backgroundColor;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Opacity(
      opacity: enabled ? 1.0 : 0.45,
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onTap,
            child: Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              child: Icon(icon, size: 16, color: color),
            ),
          ),
        ),
      ),
    );
  }
}
