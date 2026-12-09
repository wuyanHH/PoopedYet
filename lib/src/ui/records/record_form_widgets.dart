import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/database.dart';
import '../../theme/tokens.dart';
import '../widgets/poop_button_icon.dart';
import '../widgets/settings_widgets.dart';

/// 便便感受主题选择胶囊，供「新建记录」「补录历史」与「记录详情」共用。
class RecordTopicChip extends StatelessWidget {
  const RecordTopicChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.smoothTransition = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// 是否使用纯色平滑插值过渡（详情弹层避免渐变↔纯色硬切）。
  final bool smoothTransition;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;

    return PressScaleTap(
      scale: 0.94,
      duration: const Duration(milliseconds: 110),
      curve: Curves.easeOut,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 170),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          gradient: (!smoothTransition && selected)
              ? LinearGradient(
                  colors: [t.brand, t.brandFill],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                )
              : null,
          color: (smoothTransition || !selected)
              ? (selected ? t.brandFill : t.paperDeep)
              : null,
          borderRadius: BorderRadius.circular(PoopRadii.pill),
          border: Border.all(
            color: selected
                ? (smoothTransition ? t.brandFill : Colors.transparent)
                : t.lineSoft,
            width: 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: t.brandFill.withValues(alpha: selected ? 0.3 : 0),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: AnimatedDefaultTextStyle(
          duration: const Duration(milliseconds: 170),
          curve: Curves.easeOutCubic,
          style: TextStyle(
            fontSize: 13,
            fontWeight: smoothTransition
                ? FontWeight.w700
                : (selected ? FontWeight.w800 : FontWeight.w600),
            color: selected ? Colors.white : t.ink,
            letterSpacing: 0.2,
          ),
          child: Text(label),
        ),
      ),
    );
  }
}

/// 一键快捷时长回推/递增胶囊（+5分、+10分、+15分等），供「新建记录」与「补录历史」共用。
class RecordQuickDurationPill extends StatelessWidget {
  const RecordQuickDurationPill({
    super.key,
    required this.minutes,
    required this.isSelected,
    required this.onTap,
  });

  final int minutes;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return PressScaleTap(
      scale: 0.92,
      onTap: onTap,
      child: AnimatedContainer(
        duration: PoopMotions.colorDuration,
        curve: PoopMotions.colorCurve,
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
        decoration: BoxDecoration(
          color: isSelected ? t.brandSoft : t.paperDeep,
          borderRadius: BorderRadius.circular(PoopRadii.pill),
          border: Border.all(
            color:
                isSelected ? t.brandInk.withValues(alpha: 0.6) : t.lineSoft,
            width: isSelected ? 1.2 : 0.8,
          ),
        ),
        child: Text(
          '+$minutes分',
          style: TextStyle(
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
            color: isSelected ? t.brandInk : t.ink2,
          ),
        ),
      ),
    );
  }
}

/// 记录表单底部统一渐变主操作按钮。
class RecordPrimaryButton extends StatelessWidget {
  const RecordPrimaryButton({
    super.key,
    required this.label,
    required this.onTap,
    this.isFinishIcon = true,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool isFinishIcon;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return PressScaleTap(
      scale: 0.96,
      onTap: loading ? null : onTap,
      child: Container(
        height: 48,
        decoration: BoxDecoration(
          gradient: t.brandGradient,
          borderRadius: BorderRadius.circular(14),
          boxShadow: t.brandShadow,
        ),
        alignment: Alignment.center,
        child: loading
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: Colors.white,
                ),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (isFinishIcon)
                    const PoopButtonIcon.finish(size: 19, onDarkButton: true)
                  else
                    const PoopButtonIcon.start(size: 19, onDarkButton: true),
                  const SizedBox(width: 8),
                  Text(
                    label,
                    style: displayStyle(
                      size: 15,
                      letterSpacing: 2,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// 支持紧凑折叠与平滑展开收起的排便主题网格，供「新建记录」「补录历史」「记录详情」共用。
class RecordTopicGrid extends StatefulWidget {
  const RecordTopicGrid({
    super.key,
    required this.templates,
    required this.selectedContents,
    required this.onToggleTag,
    this.pinSelectedToTop = false,
    this.collapseThreshold = 8,
    this.smoothTransition = true,
  });

  final List<NoteTemplate> templates;
  final Set<String> selectedContents;
  final Future<void> Function(NoteTemplate item) onToggleTag;
  final bool pinSelectedToTop;
  final int collapseThreshold;
  final bool smoothTransition;

  @override
  State<RecordTopicGrid> createState() => _RecordTopicGridState();
}

class _RecordTopicGridState extends State<RecordTopicGrid> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final items = widget.pinSelectedToTop
        ? ([...widget.templates]..sort((a, b) {
            final aSel = widget.selectedContents.contains(a.content);
            final bSel = widget.selectedContents.contains(b.content);
            if (aSel != bSel) return aSel ? -1 : 1;
            return a.sortOrder.compareTo(b.sortOrder);
          }))
        : widget.templates;

    // 仅当隐藏项不少于 2 个时才启用折叠，避免出现「为了藏 1 个标签多放 1 颗展开按钮」的冗余交互。
    final canCollapse = items.length > widget.collapseThreshold + 1;
    final List<NoteTemplate> visibleItems;
    if (!canCollapse || _expanded) {
      visibleItems = items;
    } else {
      final baseTake = widget.collapseThreshold.clamp(1, items.length);
      final picked = <NoteTemplate>[];
      final pickedContents = <String>{};
      for (var i = 0; i < baseTake; i++) {
        picked.add(items[i]);
        pickedContents.add(items[i].content);
      }
      // 保证已选中的感受在折叠态下也始终可见，不会被隐藏到折叠区里。
      for (final item in items.skip(baseTake)) {
        if (widget.selectedContents.contains(item.content) &&
            !pickedContents.contains(item.content)) {
          picked.add(item);
          pickedContents.add(item.content);
        }
      }
      visibleItems = (items.length - picked.length <= 1) ? items : picked;
    }

    final hiddenCount = items.length - visibleItems.length;
    final showToggle = canCollapse && (_expanded || hiddenCount > 1);

    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topLeft,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final item in visibleItems)
            RecordTopicChip(
              key: ValueKey('noteChip:${item.content}'),
              label: item.content,
              selected: widget.selectedContents.contains(item.content),
              smoothTransition: widget.smoothTransition,
              onTap: () => widget.onToggleTag(item),
            ),
          if (showToggle)
            _TopicExpandToggleChip(
              expanded: _expanded,
              hiddenCount: hiddenCount,
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => _expanded = !_expanded);
              },
            ),
        ],
      ),
    );
  }
}

/// 紧跟在感受胶囊流末尾的内联展开/收起轻量胶囊：
/// - 与 [RecordTopicChip] 严格保持同等行高与圆角，零裁剪遮罩、零突兀换行；
/// - 采用轻量透明描边样式，视觉重心让位给上方的实际感受选项。
class _TopicExpandToggleChip extends StatelessWidget {
  const _TopicExpandToggleChip({
    required this.expanded,
    required this.hiddenCount,
    required this.onTap,
  });

  final bool expanded;
  final int hiddenCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final label = expanded ? '收起' : '更多 ($hiddenCount)';

    return PressScaleTap(
      scale: 0.94,
      duration: const Duration(milliseconds: 110),
      curve: Curves.easeOut,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: t.paper.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(PoopRadii.pill),
          border: Border.all(
            color: t.line,
            width: 1.0,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              strutStyle: const StrutStyle(
                fontSize: 13,
                forceStrutHeight: true,
              ),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: t.ink3,
                letterSpacing: 0.2,
              ),
            ),
            const SizedBox(width: 3),
            AnimatedRotation(
              turns: expanded ? 0.5 : 0.0,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: Icon(
                LucideIcons.chevronDown,
                size: 14,
                color: t.ink3,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 右上角「+ 自定义感受」轻量胶囊按钮，供「新建记录」「补录历史」「记录详情」共用。
class RecordAddTopicButton extends StatelessWidget {
  const RecordAddTopicButton({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return PressScaleTap(
      scale: 0.94,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
        decoration: BoxDecoration(
          color: t.brandSoft,
          borderRadius: BorderRadius.circular(PoopRadii.pill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.plus, size: 12, color: t.brandInk),
            const SizedBox(width: 3),
            Text(
              '自定义感受',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: t.brandInk,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 弹出“自定义便便感受”输入对话框，返回去空白后的内容；取消返回 null。
Future<String?> promptNewNoteTopicDialog(BuildContext context) =>
    showPoopInputDialog(
      context,
      title: '自定义便便感受',
      hintText: '比如：很顺畅、拉肚子、干硬',
      confirmLabel: '添加并选用',
      maxLength: 20,
    );
