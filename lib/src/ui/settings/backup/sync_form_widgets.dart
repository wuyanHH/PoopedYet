import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../data/backup/backup_model.dart';
import '../../../state/data_refresh.dart';
import '../../../state/settings.dart';
import '../../../theme/tokens.dart';
import '../../widgets/app_notice.dart';
import '../../widgets/sheet_shell.dart';

/// 备份/同步恢复时的分类勾选结果。
class BackupCategorySelection {
  const BackupCategorySelection({
    required this.poopers,
    required this.records,
    required this.templates,
    required this.settings,
    this.timeEntries = true,
  });

  final bool poopers;
  final bool records;
  final bool templates;
  final bool settings;
  final bool timeEntries;
}

/// 刷新同步/恢复相关的全部 UI 缓存 Provider（含首页日历、当日列表、历史记录与详情页）。
void invalidateAllSyncDataProviders(WidgetRef ref) {
  invalidateAllRecordProviders(ref);
  ref.invalidate(settingsProvider);
}

/// 统一轻提示条。
void showSyncSnack(
  BuildContext context,
  String message, {
  bool isError = false,
}) {
  showAppNotice(
    context,
    tone: isError ? AppNoticeTone.error : AppNoticeTone.success,
    title: message,
  );
}

/// 同步配置页通用输入框。
class SyncFormField extends StatelessWidget {
  const SyncFormField({
    super.key,
    required this.label,
    required this.hint,
    required this.controller,
    this.obscureText = false,
    this.suffixIcon,
    this.keyboardType,
  });

  final String label;
  final String hint;
  final TextEditingController controller;
  final bool obscureText;
  final Widget? suffixIcon;
  final TextInputType? keyboardType;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: t.ink2,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: t.paperDeep,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  obscureText: obscureText,
                  keyboardType: keyboardType,
                  style: TextStyle(fontSize: 13.5, color: t.ink),
                  decoration: InputDecoration(
                    hintText: hint,
                    hintStyle: TextStyle(fontSize: 12.5, color: t.ink4),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
              ?suffixIcon,
            ],
          ),
        ),
      ],
    );
  }
}

/// 备份/恢复分类勾选行，供云端恢复与本地备份页面共同复用。
class BackupCategoryCheckboxRow extends StatelessWidget {
  const BackupCategoryCheckboxRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.checked,
    this.enabled = true,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool checked;
  final bool enabled;
  final ValueChanged<bool?> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final effectiveTitleColor = enabled ? t.ink : t.ink4;
    final effectiveSubColor = enabled ? t.ink3 : t.ink4.withValues(alpha: 0.6);
    final effectiveIconColor =
        enabled ? (checked ? t.brandInk : t.ink3) : t.ink4;

    return InkWell(
      onTap: enabled ? () => onChanged(!checked) : null,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8.5),
        child: Row(
          children: [
            Icon(icon, size: 16, color: effectiveIconColor),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: effectiveTitleColor,
                    ),
                  ),
                  const SizedBox(height: 1.5),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 11, color: effectiveSubColor),
                  ),
                ],
              ),
            ),
            Checkbox(
              value: checked,
              onChanged: enabled ? onChanged : null,
              activeColor: t.brandInk,
              checkColor: Colors.white,
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ],
        ),
      ),
    );
  }
}

/// 可折叠的同步配置表单卡片，供 Cloudflare 与 WebDAV 配置面板共同复用。
class CollapsibleSyncConfigCard extends StatelessWidget {
  const CollapsibleSyncConfigCard({
    super.key,
    required this.title,
    required this.expanded,
    required this.onToggle,
    required this.child,
  });

  final String title;
  final bool expanded;
  final VoidCallback onToggle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding:
              const EdgeInsets.only(top: 18, left: 16, right: 16, bottom: 6),
          child: Row(
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: t.ink2,
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: onToggle,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      expanded ? '收起配置' : '展开修改',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: t.brandInk,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      expanded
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
          child: expanded
              ? Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: t.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: t.lineSoft),
                    ),
                    child: child,
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

/// 统一备份导出分类选择弹窗，直接返回 [BackupCategorySelection]。
Future<BackupCategorySelection?> showBackupExportCategoryDialog(
  BuildContext context,
) {
  final t = context.tokens;
  var poopers = true;
  var records = true;
  var templates = true;
  var settings = true;
  var timeEntries = true;

  return showDialog<BackupCategorySelection>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        final hasAny =
            poopers || records || templates || settings || timeEntries;

        return Dialog(
          backgroundColor: t.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: t.lineSoft),
          ),
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: t.brandSoft,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          LucideIcons.download,
                          size: 18,
                          color: t.brandInk,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '选择备份导出分类',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: t.ink,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '请勾选本次需要打包导出的数据分类：',
                    style: TextStyle(fontSize: 12.5, color: t.ink3),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    decoration: BoxDecoration(
                      color: t.paperDeep,
                      borderRadius: BorderRadius.circular(12),
                      border:
                          Border.all(color: t.lineSoft.withValues(alpha: 0.6)),
                    ),
                    child: Column(
                      children: [
                        BackupCategoryCheckboxRow(
                          icon: LucideIcons.users,
                          title: '屙屎人员名单',
                          subtitle: '包含所有成员头像、昵称与默认人',
                          checked: poopers,
                          onChanged: (v) =>
                              setDialogState(() => poopers = v ?? true),
                        ),
                        Divider(height: 1, thickness: 0.8, color: t.lineSoft),
                        BackupCategoryCheckboxRow(
                          icon: LucideIcons.clock,
                          title: '打卡记录与备注',
                          subtitle: '包含如厕起止时间、时长与记录备注',
                          checked: records,
                          onChanged: (v) =>
                              setDialogState(() => records = v ?? true),
                        ),
                        Divider(height: 1, thickness: 0.8, color: t.lineSoft),
                        BackupCategoryCheckboxRow(
                          icon: LucideIcons.tags,
                          title: '便便感受标签',
                          subtitle: '包含常用打卡模板标签与排序',
                          checked: templates,
                          onChanged: (v) =>
                              setDialogState(() => templates = v ?? true),
                        ),
                        Divider(height: 1, thickness: 0.8, color: t.lineSoft),
                        BackupCategoryCheckboxRow(
                          icon: LucideIcons.calendarHeart,
                          title: '时光手帐与纪念日',
                          subtitle: '包含纪念日、里程碑与见面票根墙',
                          checked: timeEntries,
                          onChanged: (v) =>
                              setDialogState(() => timeEntries = v ?? true),
                        ),
                        Divider(height: 1, thickness: 0.8, color: t.lineSoft),
                        BackupCategoryCheckboxRow(
                          icon: LucideIcons.slidersHorizontal,
                          title: '应用偏好设置',
                          subtitle: '包含周起始日、日历字号与主题外观',
                          checked: settings,
                          onChanged: (v) =>
                              setDialogState(() => settings = v ?? true),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(null),
                        child: Text('取消', style: TextStyle(color: t.ink3)),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: t.brandInk,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(PoopRadii.pill),
                          ),
                        ),
                        onPressed: hasAny
                            ? () => Navigator.of(ctx).pop(
                                  BackupCategorySelection(
                                    poopers: poopers,
                                    records: records,
                                    templates: templates,
                                    settings: settings,
                                    timeEntries: timeEntries,
                                  ),
                                )
                            : null,
                        child: const Text('开始导出'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// 统一恢复分类选择对话框，返回用户勾选的分类与覆盖模式。
Future<({BackupCategorySelection selection, bool overrideAll})?>
    showBackupRestoreDialog(
  BuildContext context, {
  required BackupData data,
  required String title,
  required String sourceLabel,
  IconData headerIcon = LucideIcons.cloudDownload,
}) {
  final t = context.tokens;
  final meta = data.metadata;
  final createdStr = DateFormat('yyyy-MM-dd HH:mm').format(meta.createdAt);

  var restorePoopers = data.poopers.isNotEmpty;
  var restoreRecords = data.records.isNotEmpty || data.notes.isNotEmpty;
  var restoreTemplates = data.templates.isNotEmpty;
  var restoreSettings = data.settings != null;
  var restoreTimeEntries = data.timeEntries.isNotEmpty;
  var confirmingOverride = false;

  return showDialog<({BackupCategorySelection selection, bool overrideAll})>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        final hasAnySelected = (restorePoopers && data.poopers.isNotEmpty) ||
            (restoreRecords &&
                (data.records.isNotEmpty || data.notes.isNotEmpty)) ||
            (restoreTemplates && data.templates.isNotEmpty) ||
            (restoreTimeEntries && data.timeEntries.isNotEmpty) ||
            (restoreSettings && data.settings != null);

        return Dialog(
          backgroundColor: t.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: t.lineSoft),
          ),
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: t.brandSoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(headerIcon, size: 18, color: t.brandInk),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: t.ink,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: t.paperDeep,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          sourceLabel,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: t.ink2,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        createdStr,
                        style: TextStyle(fontSize: 11, color: t.ink3),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '请勾选需要恢复的数据分类：',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: t.ink2,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  decoration: BoxDecoration(
                    color: t.paperDeep,
                    borderRadius: BorderRadius.circular(12),
                    border:
                        Border.all(color: t.lineSoft.withValues(alpha: 0.6)),
                  ),
                  child: Column(
                    children: [
                      BackupCategoryCheckboxRow(
                        icon: LucideIcons.users,
                        title: '屙屎人员名单',
                        subtitle: data.poopers.isEmpty
                            ? '未包含成员数据'
                            : '共 ${meta.pooperCount} 位成员',
                        checked: restorePoopers && data.poopers.isNotEmpty,
                        enabled: data.poopers.isNotEmpty,
                        onChanged: (v) =>
                            setDialogState(() => restorePoopers = v ?? true),
                      ),
                      Divider(height: 1, thickness: 0.8, color: t.lineSoft),
                      BackupCategoryCheckboxRow(
                        icon: LucideIcons.clock,
                        title: '打卡记录与备注',
                        subtitle: (data.records.isEmpty && data.notes.isEmpty)
                            ? '未包含打卡数据'
                            : '共 ${meta.recordCount} 条记录，${meta.noteCount} 条备注',
                        checked: restoreRecords &&
                            (data.records.isNotEmpty || data.notes.isNotEmpty),
                        enabled:
                            data.records.isNotEmpty || data.notes.isNotEmpty,
                        onChanged: (v) =>
                            setDialogState(() => restoreRecords = v ?? true),
                      ),
                      Divider(height: 1, thickness: 0.8, color: t.lineSoft),
                      BackupCategoryCheckboxRow(
                        icon: LucideIcons.tags,
                        title: '便便感受标签',
                        subtitle: data.templates.isEmpty
                            ? '未包含标签数据'
                            : '共 ${meta.templateCount} 条常用模板',
                        checked: restoreTemplates && data.templates.isNotEmpty,
                        enabled: data.templates.isNotEmpty,
                        onChanged: (v) =>
                            setDialogState(() => restoreTemplates = v ?? true),
                      ),
                      Divider(height: 1, thickness: 0.8, color: t.lineSoft),
                      BackupCategoryCheckboxRow(
                        icon: LucideIcons.calendarHeart,
                        title: '时光手帐与纪念日',
                        subtitle: data.timeEntries.isEmpty
                            ? '未包含时光手帐数据'
                            : '共 ${data.timeEntries.length} 条记录',
                        checked:
                            restoreTimeEntries && data.timeEntries.isNotEmpty,
                        enabled: data.timeEntries.isNotEmpty,
                        onChanged: (v) => setDialogState(
                          () => restoreTimeEntries = v ?? true,
                        ),
                      ),
                      Divider(height: 1, thickness: 0.8, color: t.lineSoft),
                      BackupCategoryCheckboxRow(
                        icon: LucideIcons.slidersHorizontal,
                        title: '应用偏好设置',
                        subtitle: data.settings == null
                            ? '未包含设置数据'
                            : '包含周起始日、日历字号与主题',
                        checked: restoreSettings && data.settings != null,
                        enabled: data.settings != null,
                        onChanged: (v) =>
                            setDialogState(() => restoreSettings = v ?? true),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '• 增量合并：保留当前手机数据，补齐缺失项\n'
                  '• 彻底覆盖：仅清空所选分类并完全还原备份数据',
                  style: TextStyle(fontSize: 11.5, color: t.ink3, height: 1.4),
                ),
                const SizedBox(height: 16),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 6,
                  runSpacing: 8,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: Text('取消', style: TextStyle(color: t.ink3)),
                    ),
                    FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        backgroundColor: t.brandSoft,
                        foregroundColor: t.brandInk,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(PoopRadii.pill),
                        ),
                      ),
                      onPressed: hasAnySelected
                          ? () => Navigator.of(ctx).pop((
                                selection: BackupCategorySelection(
                                  poopers: restorePoopers,
                                  records: restoreRecords,
                                  templates: restoreTemplates,
                                  settings: restoreSettings,
                                  timeEntries: restoreTimeEntries,
                                ),
                                overrideAll: false,
                              ))
                          : null,
                      child: const Text('增量合并'),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: t.danger,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(PoopRadii.pill),
                        ),
                      ),
                      onPressed: hasAnySelected
                          ? () async {
                              if (confirmingOverride) return;
                              confirmingOverride = true;
                              try {
                                // 彻底覆盖属于破坏性操作，必须二次确认后再清空所选分类
                                final confirmed = await showPoopConfirmDialog(
                                  ctx,
                                  title: '确认彻底覆盖所选数据？',
                                  content:
                                      '所选分类中的当前本地数据将被清空并完全替换为备份内容，此操作无法撤销。建议先导出本地备份。',
                                  cancelLabel: '返回',
                                  confirmLabel: '确认覆盖',
                                  destructive: true,
                                );
                                if (confirmed != true || !ctx.mounted) return;
                                Navigator.of(ctx).pop((
                                  selection: BackupCategorySelection(
                                    poopers: restorePoopers,
                                    records: restoreRecords,
                                    templates: restoreTemplates,
                                    settings: restoreSettings,
                                    timeEntries: restoreTimeEntries,
                                  ),
                                  overrideAll: true,
                                ));
                              } finally {
                                confirmingOverride = false;
                              }
                            }
                          : null,
                      child: const Text('彻底覆盖'),
                    ),
                  ],
                ),
              ],
            ),
            ),
          ),
        );
      },
    ),
  );
}
