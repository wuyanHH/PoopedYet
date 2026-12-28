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

  /// 保留参数以兼容既有调用方；当前统一使用纯色平滑插值，避免渐变↔纯色硬切。
  final bool smoothTransition;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;

    // 统一关闭字体上下默认额外留白，确保中文在紧凑圆角方标签内严格垂直居中，
    // 且选中前后字号/字重恒定，杜绝点击勾选时发生宽度跳变与折行抖动。
    const evenBehavior = TextHeightBehavior(
      applyHeightToFirstAscent: false,
      applyHeightToLastDescent: false,
      leadingDistribution: TextLeadingDistribution.even,
    );

    return PressScaleTap(
      scale: 0.94,
      duration: const Duration(milliseconds: 110),
      curve: Curves.easeOut,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6.5),
        decoration: BoxDecoration(
          color: selected ? t.brandFill : t.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? t.brandFill : t.line,
            width: 1.0,
          ),
        ),
        child: AnimatedDefaultTextStyle(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : t.ink2,
            height: 1.0,
            letterSpacing: 0.2,
          ),
          child: Text(
            label,
            strutStyle: const StrutStyle(
              fontSize: 12.5,
              height: 1.0,
              leading: 0,
              forceStrutHeight: true,
            ),
            textHeightBehavior: evenBehavior,
          ),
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

/// 统一托管「干净标题行 + 淘宝/京东/美团同款最右贴边极简小圆箭头标签流」的组合组件，
/// 供「新建记录」「补录历史」「记录详情」共用。
///
/// 核心交互：
///   1. 标题行还原干净，右侧仅保留「+ 自定义」；
///   2. 折叠态精确排满 [maxCollapsedRows] 行（默认 2 行），一颗 `27.5×27.5` 极简小圆箭头
///      通过 `Stack` 绝对贴死在第 2 行最右边缘（0 额外占行，单手拇指一按即中）；
///   3. 展开态若末行右侧仍有空位，同样将收起箭头贴死在末行最右边缘（0 额外占行）；
///      若末行已满，则在最右端额外预留 1 行高放置收起小圆箭头，绝不遮挡标签；
///   4. 会话期内锁定标签顺序（[lockOrderDuringSession]），防止详情页「常用」模式点选时乱跳。
class RecordTopicSection extends StatefulWidget {
  const RecordTopicSection({
    super.key,
    this.title = '便便感受',
    this.subtitle,
    required this.templates,
    required this.selectedContents,
    required this.onToggleTag,
    this.onAddTopic,
    this.maxCollapsedRows = 2,
    this.smoothTransition = true,
    this.lockOrderDuringSession = true,
  });

  final String title;
  final String? subtitle;
  final List<NoteTemplate> templates;
  final Set<String> selectedContents;
  final Future<void> Function(NoteTemplate item) onToggleTag;
  final VoidCallback? onAddTopic;
  final int maxCollapsedRows;
  final bool smoothTransition;
  final bool lockOrderDuringSession;

  @override
  State<RecordTopicSection> createState() => _RecordTopicSectionState();
}

class _RecordTopicSectionState extends State<RecordTopicSection> {
  static const double _spacing = 8.0;
  static const double _runSpacing = 8.0;
  static const double _toggleBtnSize = 27.5;
  static const double _toggleReserveWidth = _toggleBtnSize + _spacing;

  static const TextStyle _chipTextStyle = TextStyle(
    fontSize: 12.5,
    fontWeight: FontWeight.w600,
    height: 1.0,
    letterSpacing: 0.2,
  );
  static const StrutStyle _chipStrutStyle = StrutStyle(
    fontSize: 12.5,
    height: 1.0,
    leading: 0,
    forceStrutHeight: true,
  );
  static const TextHeightBehavior _chipTextHeightBehavior = TextHeightBehavior(
    applyHeightToFirstAscent: false,
    applyHeightToLastDescent: false,
    leadingDistribution: TextLeadingDistribution.even,
  );

  bool _expanded = false;
  List<String>? _lockedOrderIds;

  // 标签宽度测量缓存：避免抽屉刷新或退场重建时反复创建 TextPainter 执行同步 layout()
  String? _cachedLabelsKey;
  TextScaler? _cachedTextScaler;
  TextDirection? _cachedTextDirection;
  List<double> _cachedWidths = const [];

  List<double> _resolveChipWidths(
    List<NoteTemplate> items, {
    required TextScaler textScaler,
    required TextDirection textDirection,
  }) {
    final labelsKey = items.map((e) => e.content).join('\u0000');
    if (_cachedLabelsKey == labelsKey &&
        _cachedTextScaler == textScaler &&
        _cachedTextDirection == textDirection &&
        _cachedWidths.length == items.length) {
      return _cachedWidths;
    }
    final widths = [
      for (final item in items)
        _measureChipWidth(
          item.content,
          textScaler: textScaler,
          textDirection: textDirection,
        ),
    ];
    _cachedLabelsKey = labelsKey;
    _cachedTextScaler = textScaler;
    _cachedTextDirection = textDirection;
    _cachedWidths = widths;
    return widths;
  }

  /// 解析当前会话内展示用的稳定有序列表：锁定已有 ID 顺序，新加标签顺滑追加末尾。
  List<NoteTemplate> _resolveSessionOrder(List<NoteTemplate> incoming) {
    if (!widget.lockOrderDuringSession || incoming.isEmpty) {
      return incoming;
    }

    final byId = {for (final item in incoming) item.id: item};
    if (_lockedOrderIds == null) {
      _lockedOrderIds = [for (final item in incoming) item.id];
      return incoming;
    }

    final ordered = <NoteTemplate>[];
    final seen = <String>{};
    for (final id in _lockedOrderIds!) {
      final item = byId[id];
      if (item != null && seen.add(id)) {
        ordered.add(item);
      }
    }
    for (final item in incoming) {
      if (seen.add(item.id)) {
        ordered.add(item);
        _lockedOrderIds!.add(item.id);
      }
    }
    return ordered;
  }

  double _measureChipWidth(
    String label, {
    required TextScaler textScaler,
    required TextDirection textDirection,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: _chipTextStyle),
      textDirection: textDirection,
      textScaler: textScaler,
      strutStyle: _chipStrutStyle,
      textHeightBehavior: _chipTextHeightBehavior,
      maxLines: 1,
    )..layout();
    return painter.width.ceilToDouble() + 25.5;
  }

  /// 计算全部标签按 Wrap 排布时的 `(总行数, 末行已占宽度)`。
  (int rows, double lastRowUsedX) _layoutStats(
    List<double> widths,
    double maxWidth,
  ) {
    if (widths.isEmpty) return (0, 0.0);
    var rows = 1;
    var usedX = 0.0;
    for (final w in widths) {
      final needed = usedX == 0.0 ? w : usedX + _spacing + w;
      if (needed <= maxWidth) {
        usedX = needed;
      } else {
        rows++;
        usedX = w;
      }
    }
    return (rows, usedX);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);
    final selectedTrimmed =
        widget.selectedContents.map((s) => s.trim()).toSet();
    final items = _resolveSessionOrder(widget.templates);

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width - 40.0;
        final maxRows = widget.maxCollapsedRows.clamp(1, 10);

        final widths = _resolveChipWidths(
          items,
          textScaler: textScaler,
          textDirection: textDirection,
        );

        final (totalRows, fullLastRowUsedX) = _layoutStats(widths, maxWidth);
        final canCollapse = totalRows > maxRows;

        final List<NoteTemplate> visibleItems;
        var extraBottomSpaceForCollapseBtn = false;
        var showToggle = false;

        if (!canCollapse) {
          visibleItems = items;
        } else if (_expanded) {
          visibleItems = items;
          showToggle = true;
          // 展开态若末行被标签占满放不下最右端收起小圆钮，则追加轻量底部留白避免遮挡
          extraBottomSpaceForCollapseBtn =
              fullLastRowUsedX + _toggleReserveWidth > maxWidth;
        } else {
          // 折叠态精确放满前 maxRows 行，并为第 maxRows 行最右端预留小圆箭头安全位
          final snapshots = <(int row, double usedX)>[];
          var row = 1;
          var usedX = 0.0;
          var visibleCount = 0;

          for (var i = 0; i < items.length; i++) {
            final w = widths[i];
            final needed = usedX == 0.0 ? w : usedX + _spacing + w;
            if (needed <= maxWidth) {
              usedX = needed;
            } else if (row < maxRows) {
              row++;
              usedX = w;
            } else {
              break;
            }
            visibleCount++;
            snapshots.add((row, usedX));
          }

          // 若末行右边缘侵占了绝对贴边小圆钮位置，逐项回退直至完全不重叠
          while (visibleCount > 1) {
            final lastSnap = snapshots[visibleCount - 1];
            if (lastSnap.$1 < maxRows ||
                lastSnap.$2 + _toggleReserveWidth <= maxWidth) {
              break;
            }
            visibleCount--;
          }

          final picked = items.take(visibleCount).toList();
          final pickedContents = {for (final item in picked) item.content.trim()};
          // 保护隐藏区内的已选标签：折叠态下依然可见
          for (final item in items.skip(visibleCount)) {
            final key = item.content.trim();
            if (selectedTrimmed.contains(key) && !pickedContents.contains(key)) {
              picked.add(item);
              pickedContents.add(key);
            }
          }
          visibleItems = picked;
          showToggle = items.length > visibleItems.length;
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            // 还原干净的标题行：左侧标题与副标题，右侧仅保留「+ 自定义」
            Padding(
              padding: EdgeInsets.only(bottom: items.isNotEmpty ? 8 : 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text(
                    widget.title,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: t.ink2,
                      letterSpacing: 0.6,
                    ),
                  ),
                  if (widget.subtitle != null) ...[
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        widget.subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, color: t.ink3),
                      ),
                    ),
                  ] else
                    const Spacer(),
                  if (widget.onAddTopic != null) ...[
                    const SizedBox(width: 8),
                    RecordAddTopicButton(onTap: widget.onAddTopic!),
                  ],
                ],
              ),
            ),
            if (items.isNotEmpty)
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: double.infinity,
                  child: Stack(
                    children: [
                      Padding(
                        padding: EdgeInsets.only(
                          bottom: extraBottomSpaceForCollapseBtn
                              ? _toggleBtnSize + _runSpacing
                              : 0,
                        ),
                        child: SizedBox(
                          width: double.infinity,
                          child: Wrap(
                            spacing: _spacing,
                            runSpacing: _runSpacing,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              for (final item in visibleItems)
                                RecordTopicChip(
                                  key: ValueKey('noteChip:${item.content}'),
                                  label: item.content,
                                  selected: selectedTrimmed
                                      .contains(item.content.trim()),
                                  smoothTransition: widget.smoothTransition,
                                  onTap: () => widget.onToggleTag(item),
                                ),
                            ],
                          ),
                        ),
                      ),
                      if (showToggle)
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: _CircleExpandButton(
                            key: const ValueKey('topicExpandToggle'),
                            size: _toggleBtnSize,
                            expanded: _expanded,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() => _expanded = !_expanded);
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// 第 2 行 / 末行最右端绝对贴边的极简小圆箭头按钮（淘宝/京东/美团同款）。
class _CircleExpandButton extends StatelessWidget {
  const _CircleExpandButton({
    super.key,
    required this.size,
    required this.expanded,
    required this.onTap,
  });

  final double size;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      button: true,
      label: expanded ? '收起标签' : '展开全部标签',
      child: PressScaleTap(
        scale: 0.90,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        onTap: onTap,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: t.paperDeep,
            shape: BoxShape.circle,
            border: Border.all(color: t.line, width: 0.9),
          ),
          alignment: Alignment.center,
          child: AnimatedRotation(
            turns: expanded ? 0.5 : 0.0,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: Icon(
              LucideIcons.chevronDown,
              size: 14,
              color: t.ink2,
            ),
          ),
        ),
      ),
    );
  }
}

/// 右上角「+ 自定义」轻量胶囊按钮，供「新建记录」「补录历史」「记录详情」共用。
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
        padding: const EdgeInsets.symmetric(horizontal: 8.5, vertical: 3.5),
        decoration: BoxDecoration(
          color: t.brandSoft,
          borderRadius: BorderRadius.circular(PoopRadii.pill),
          border: Border.all(
            color: t.brand.withValues(alpha: 0.18),
            width: 0.8,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(LucideIcons.plus, size: 12, color: t.brandInk),
            const SizedBox(width: 2.5),
            Text(
              '自定义',
              strutStyle: const StrutStyle(
                fontSize: 11,
                height: 1.0,
                leading: 0,
                forceStrutHeight: true,
              ),
              textHeightBehavior: const TextHeightBehavior(
                applyHeightToFirstAscent: false,
                applyHeightToLastDescent: false,
                leadingDistribution: TextLeadingDistribution.even,
              ),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: t.brandInk,
                height: 1.0,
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

/// 将记录的起止时间平移到新选中的日期 [pickedDay]，同时保留原本的时分与跨天持续时长。
///
/// 供「新建记录」与「补录历史」共用，避免跨天记录（如 23:55 -> 次日 00:05）
/// 在更改日期后被错误拍平到同一天。
({DateTime day, DateTime start, DateTime? end}) rebaseRecordTimesToDay({
  required DateTime pickedDay,
  required DateTime start,
  required DateTime? end,
}) {
  final normalizedDay = DateTime(pickedDay.year, pickedDay.month, pickedDay.day);
  final duration = end?.difference(start);
  final newStart = DateTime(
    normalizedDay.year,
    normalizedDay.month,
    normalizedDay.day,
    start.hour,
    start.minute,
  );
  final newEnd = (duration != null && !duration.isNegative)
      ? newStart.add(duration)
      : end;
  return (day: normalizedDay, start: newStart, end: newEnd);
}
