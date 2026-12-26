import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/database.dart';
import '../../data/note_template_actions.dart';
import '../../providers.dart';
import '../../state/calendar_data.dart';
import '../../state/settings.dart';
import '../../theme/tokens.dart';
import '../widgets/app_notice.dart';
import '../widgets/settings_widgets.dart';

/// 便便感受管理（原排便主题）。
///
/// - 展示来自 `poop_notes` 真实记录表聚合的使用次数（导入、云同步、删改记录全链路准确）；
/// - 提供「手动 / 使用量 ↓」持久化排序切换，同步生效于新建、补录与记录详情弹层，
///   且切至「使用量 ↓」不会覆写用户原有的手动拖拽顺序 `sortOrder`；
/// - 删掉一条感受标签**不会**影响已经写下的记录 —— 那些是独立成表的实体。
class NoteTemplatePage extends ConsumerWidget {
  const NoteTemplatePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final list =
        ref.watch(noteTemplatesProvider).value ?? const <NoteTemplate>[];
    final usageCounts =
        ref.watch(noteTemplateUsageCountsProvider).value ??
            const <String, int>{};
    final sortMode = ref.watch(
      settingsProvider.select((s) => s.noteTemplateSortMode),
    );
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return SettingsScaffold(
      title: '便便感受',
      actions: [
        // 顶部新增按钮
        Tooltip(
          message: '新增便便感受标签',
          preferBelow: true,
          verticalOffset: 24,
          waitDuration: const Duration(milliseconds: 200),
          triggerMode: TooltipTriggerMode.longPress,
          child: InkWell(
            onTap: () => promptNew(context, ref),
            borderRadius: BorderRadius.circular(11),
            child: SizedBox(
              width: 40,
              height: 40,
              child: Icon(LucideIcons.plus, size: 19, color: t.brandInk),
            ),
          ),
        ),
      ],
      child: ListView(
        padding: EdgeInsets.fromLTRB(0, 0, 0, 32 + bottomInset),
        children: [
          if (list.isEmpty)
            _EmptyTemplates()
          else ...[
            // 排序控制栏：左侧显示总标签数，右侧切换「手动 / 使用量 ↓」（全局持久化联动）
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 16, 10),
              child: Row(
                children: [
                  Text(
                    '共 ${list.length} 个标签',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: t.ink3,
                    ),
                  ),
                  const Spacer(),
                  SettingsSegmented<NoteTemplateSortMode>(
                    options: const [
                      ('手动', NoteTemplateSortMode.manual),
                      ('常用', NoteTemplateSortMode.usageDesc),
                    ],
                    value: sortMode,
                    onChanged: (mode) {
                      HapticFeedback.selectionClick();
                      ref
                          .read(settingsProvider.notifier)
                          .setNoteTemplateSortMode(mode);
                    },
                  ),
                ],
              ),
            ),
            _TemplateListCard(
              templates: list,
              usageCounts: usageCounts,
              allowDrag: sortMode == NoteTemplateSortMode.manual,
              onEdit: (tpl) => edit(context, ref, tpl),
              onReorder: (ids) =>
                  ref.read(databaseProvider).reorderNoteTemplates(ids),
              onChanged: () => ref.invalidate(noteTemplatesProvider),
            ),
          ],

          if (list.isNotEmpty) ...[
            const SettingsSectionLabel('说明'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                '切换“手动 / 常用”会同步生效于新建、补录与记录详情页；'
                '常用模式按真实使用次数倒序排列，且不会覆盖已保存的手动顺序，随时可切回自由拖拽。\n'
                '使用次数根据全部历史打卡记录实时统计（含备份导入与云同步数据）；'
                '删掉一条感受不会影响已打卡的历史记录。',
                style: TextStyle(fontSize: 11.5, color: t.ink3, height: 1.6),
              ),
            ),
          ],
        ],
      ),
    );
  }

  static Future<void> promptNew(BuildContext context, WidgetRef ref) async {
    final text = await _promptText(context, title: '新建便便感受', initial: '');
    if (text == null || !context.mounted) return;
    await ref.read(databaseProvider).createNoteTemplate(text);
    if (!context.mounted) return;
    ref.invalidate(noteTemplatesProvider);
  }

  static Future<String?> _promptText(
    BuildContext context, {
    required String title,
    required String initial,
  }) =>
      showPoopInputDialog(
        context,
        title: title,
        initialText: initial,
        hintText: '比如：很顺畅、拉肚子、干硬、成型',
        maxLength: 30,
      );

  /// 供子组件复用。
  static Future<void> edit(
    BuildContext context,
    WidgetRef ref,
    NoteTemplate tpl,
  ) async {
    final text = await _promptText(
      context,
      title: '修改便便感受',
      initial: tpl.content,
    );
    if (text == null) return;
    final ok =
        await ref.read(databaseProvider).updateNoteTemplate(tpl.id, text);
    if (!context.mounted) return;
    if (!ok) {
      showAppNotice(
        context,
        tone: AppNoticeTone.warning,
        title: '已经有一条相同的便便感受了',
      );
      return;
    }
    ref.invalidate(noteTemplatesProvider);
  }
}

/// 列表卡片：手动模式下支持拖拽排序，按使用量模式下展示排名序号避免冲突。
class _TemplateListCard extends StatelessWidget {
  const _TemplateListCard({
    required this.templates,
    required this.usageCounts,
    required this.allowDrag,
    required this.onEdit,
    required this.onReorder,
    required this.onChanged,
  });

  final List<NoteTemplate> templates;
  final Map<String, int> usageCounts;
  final bool allowDrag;
  final ValueChanged<NoteTemplate> onEdit;
  final Future<void> Function(List<String> idsInOrder) onReorder;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final isDark = t.isDark;
    final cardRadius = BorderRadius.circular(PoopRadii.card);

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        borderRadius: cardRadius,
        border: Border.all(color: t.lineSoft),
        boxShadow: [
          BoxShadow(
            color: t.isDark
                ? Colors.black.withValues(alpha: 0.2)
                : const Color(0x082D1B0D),
            blurRadius: 4,
            offset: const Offset(0, 1.5),
          ),
        ],
      ),
      child: Material(
        color: t.surface,
        shape: RoundedRectangleBorder(borderRadius: cardRadius),
        clipBehavior: Clip.antiAlias,
        child: allowDrag
            ? DragBoundary(
                child: ReorderableListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  itemCount: templates.length,
                  dragBoundaryProvider: (context) =>
                      DragBoundary.forRectOf(context),
                  proxyDecorator: (child, index, animation) {
                    final tpl = (index >= 0 && index < templates.length)
                        ? templates[index]
                        : null;
                    return AnimatedBuilder(
                      animation: animation,
                      builder: (context, _) {
                        final animValue =
                            Curves.easeInOutCubic.transform(animation.value);
                        final elevation = lerpDouble(0, 12, animValue)!;
                        return Material(
                          color: t.surface,
                          shape: RoundedRectangleBorder(
                            borderRadius: cardRadius,
                            side: BorderSide(
                              color: t.brand.withValues(alpha: 0.8),
                              width: 1.5,
                            ),
                          ),
                          elevation: elevation,
                          shadowColor: isDark
                              ? Colors.black.withValues(alpha: 0.6)
                              : const Color(0x38000000),
                          clipBehavior: Clip.antiAlias,
                          child: ClipRRect(
                            borderRadius: cardRadius,
                            child: tpl != null
                                ? _TemplateRowContent(
                                    template: tpl,
                                    usageCount:
                                        usageCounts[tpl.content.trim()] ?? 0,
                                    allowDrag: true,
                                    isDragging: true,
                                    borderRadius: cardRadius,
                                  )
                                : child,
                          ),
                        );
                      },
                    );
                  },
                  onReorderItem: (oldIndex, newIndex) {
                    final ids = templates.map((p) => p.id).toList();
                    final moved = ids.removeAt(oldIndex);
                    ids.insert(newIndex, moved);
                    onReorder(ids).then((_) => onChanged());
                  },
                  itemBuilder: (context, i) {
                    final tpl = templates[i];
                    return _TemplateRow(
                      key: ValueKey(tpl.id),
                      template: tpl,
                      usageCount: usageCounts[tpl.content.trim()] ?? 0,
                      allowDrag: true,
                      index: i,
                      total: templates.length,
                      onTap: () => onEdit(tpl),
                      onChanged: onChanged,
                    );
                  },
                ),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < templates.length; i++)
                    _TemplateRow(
                      key: ValueKey(templates[i].id),
                      template: templates[i],
                      usageCount:
                          usageCounts[templates[i].content.trim()] ?? 0,
                      allowDrag: false,
                      index: i,
                      total: templates.length,
                      onTap: () => onEdit(templates[i]),
                      onChanged: onChanged,
                    ),
                ],
              ),
      ),
    );
  }
}

class _TemplateRow extends ConsumerWidget {
  const _TemplateRow({
    super.key,
    required this.template,
    required this.usageCount,
    required this.allowDrag,
    required this.index,
    required this.total,
    required this.onTap,
    required this.onChanged,
  });

  final NoteTemplate template;
  final int usageCount;
  final bool allowDrag;
  final int index;
  final int total;
  final VoidCallback onTap;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;

    final r = PoopRadii.card;
    BorderRadius rowRadius;
    if (total <= 1) {
      rowRadius = BorderRadius.circular(r);
    } else if (index == 0) {
      rowRadius = BorderRadius.vertical(top: Radius.circular(r));
    } else if (index == total - 1) {
      rowRadius = BorderRadius.vertical(bottom: Radius.circular(r));
    } else {
      rowRadius = BorderRadius.zero;
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (index > 0)
          Divider(
            height: 1,
            thickness: 1,
            color: t.lineSoft,
            indent: 16,
            endIndent: 16,
          ),
        _TemplateRowContent(
          template: template,
          usageCount: usageCount,
          allowDrag: allowDrag,
          index: index,
          borderRadius: rowRadius,
          onTap: onTap,
          onDelete: () => _confirmDelete(context, ref),
        ),
      ],
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final db = ref.read(databaseProvider);
    // 提前捕获根级 ProviderContainer：4.2s 撤销浮层存活期间用户可能已离开本页，
    // 直接通过页面 WidgetRef 调用 invalidate 会抛出 StateError 崩溃。
    final container = ProviderScope.containerOf(context, listen: false);
    final backupTpl = template;
    await db.deleteNoteTemplate(template.id);
    container.invalidate(noteTemplatesProvider);
    if (context.mounted) {
      showUndoSnackBar(
        context,
        title: '已删除便便感受「${template.content}」',
        subtitle: '若为误触，可立即恢复此项',
        onUndo: () async {
          await db.restoreNoteTemplate(backupTpl);
          container.invalidate(noteTemplatesProvider);
        },
      );
    }
  }
}

/// 每一行的核心内容，复用于普通列表与拖拽高亮代理卡片。
class _TemplateRowContent extends StatelessWidget {
  const _TemplateRowContent({
    required this.template,
    required this.usageCount,
    required this.allowDrag,
    this.index,
    this.borderRadius,
    this.onTap,
    this.onDelete,
    this.isDragging = false,
  });

  final NoteTemplate template;
  final int usageCount;
  final bool allowDrag;
  final int? index;
  final BorderRadius? borderRadius;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;
  final bool isDragging;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;

    // 统一锁定前导槽宽为 30x28：无论切换「手动」还是「常用」，右侧标签胶囊 X 坐标 0 像素跳动
    Widget leadingContent;
    if (allowDrag) {
      leadingContent = Icon(
        LucideIcons.gripVertical,
        size: 17,
        color: isDragging ? t.brandInk : t.ink4,
      );
    } else {
      final rank = (index ?? 0) + 1;
      leadingContent = Text(
        '$rank',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 12,
          fontWeight: rank <= 3 ? FontWeight.w800 : FontWeight.w600,
          color: rank <= 3 ? t.brandInk : t.ink4,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      );
    }

    Widget leading = SizedBox(
      width: 30,
      height: 28,
      child: Center(child: leadingContent),
    );
    if (allowDrag && !isDragging && index != null) {
      leading = ReorderableDragStartListener(
        index: index!,
        child: leading,
      );
    }

    final rowContent = Padding(
      padding: const EdgeInsets.fromLTRB(10, 11, 12, 11),
      child: Row(
        children: [
          // 1. 固定等宽前导位：手动模式拖拽把手 / 常用模式轻量排名序号
          leading,
          const SizedBox(width: 4),

          // 2. 标签胶囊 + 使用次数合包进单一 Expanded：彻底消除此前 Flexible 与 Spacer
          //    各占 50% 宽度导致 3 字标签被莫名截断成「拉…」的 Flex Bug
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 5.5,
                    ),
                    decoration: BoxDecoration(
                      color: t.brandSoft,
                      borderRadius: BorderRadius.circular(PoopRadii.pill),
                      border: Border.all(
                        color: t.brandInk.withValues(alpha: 0.25),
                        width: 1.0,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          LucideIcons.tag,
                          size: 12.5,
                          color: t.brandInk,
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            template.content,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: t.brandInk,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (usageCount > 0) ...[
                  const SizedBox(width: 8),
                  Text(
                    '已用 $usageCount 次',
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontSize: 11,
                      color: t.ink3,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),

          // 3. 外露的操作微按钮区：编辑 + 删除（与屙屎人列表统一）
          if (!isDragging) ...[
            SettingsIconActionButton(
              icon: LucideIcons.pencil,
              tooltip: '编辑',
              onTap: onTap ?? () {},
            ),
            const SizedBox(width: 6),
            SettingsIconActionButton(
              icon: LucideIcons.trash2,
              tooltip: '删除',
              isDanger: true,
              onTap: onDelete ?? () {},
            ),
          ],
        ],
      ),
    );

    if (isDragging) {
      return rowContent;
    }

    final effectiveRadius = borderRadius ?? BorderRadius.zero;
    return ClipRRect(
      borderRadius: effectiveRadius,
      child: InkWell(
        onTap: onTap,
        borderRadius: effectiveRadius,
        child: rowContent,
      ),
    );
  }
}

class _EmptyTemplates extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 60, 24, 0),
      child: Column(
        children: [
          Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(
              color: t.brandSoft,
              borderRadius: BorderRadius.circular(26),
            ),
            alignment: Alignment.center,
            child: Icon(LucideIcons.tags, size: 32, color: t.brandInk),
          ),
          const SizedBox(height: 14),
          Text(
            '还没有便便感受',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: t.ink,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '加几条常用的排便状态与感受标签（如很顺畅、拉肚子、便秘等），\n'
            '打卡与补录时一键点选。',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11.5, color: t.ink3, height: 1.6),
          ),
        ],
      ),
    );
  }
}
