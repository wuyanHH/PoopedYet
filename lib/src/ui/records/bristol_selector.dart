import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../domain/bristol_scale.dart';
import '../../theme/tokens.dart';
import '../widgets/settings_widgets.dart';
import '../widgets/sheet_shell.dart';

/// 布里斯托 7 型单选刻度选择器（供新建、补录、详情弹层共用）。
///
/// 设计原则：
/// - 独立于「便便感受」多选标签区，单选互斥且默认全空（快速打卡零打扰）；
/// - 7 颗等宽自适应胶囊 `1`–`7`，窄屏零溢出，再点同一颗可取消选中；
/// - 标题旁附带克制的圆形 `?` 图解入口，点开即可对照 1~7 型医学说明。
class BristolSelector extends StatelessWidget {
  const BristolSelector({
    super.key,
    required this.value,
    required this.onChanged,
    this.title = '便便形态',
  });

  /// 当前选中的分型（1~7 或 null）。
  final int? value;

  /// 选中或取消时的回调。
  final ValueChanged<int?> onChanged;

  final String title;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final activeInfo = bristolInfoOf(value);
    final activeColors =
        activeInfo != null ? bristolColorsOf(t, activeInfo.type) : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: t.ink2,
                  letterSpacing: 0.6,
                ),
              ),
              const SizedBox(width: 5),
              Semantics(
                button: true,
                label: '查看布里斯托七型说明',
                child: PressScaleTap(
                  scale: 0.90,
                  onTap: () => showBristolGuideSheet(context),
                  child: Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: t.paperDeep,
                      shape: BoxShape.circle,
                      border: Border.all(color: t.line, width: 0.8),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      LucideIcons.helpCircle,
                      size: 12,
                      color: t.ink3,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  layoutBuilder: (currentChild, previousChildren) => Stack(
                    alignment: Alignment.centerRight,
                    children: [
                      ...previousChildren,
                      ?currentChild,
                    ],
                  ),
                  child: activeInfo != null
                      ? Text(
                          activeInfo.summaryLabel,
                          key: ValueKey('bristol_summary_${activeInfo.type}'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: activeColors!.fg,
                          ),
                        )
                      : Text(
                          '可选',
                          key: const ValueKey('bristol_summary_empty'),
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: t.ink4,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
        Row(
          children: [
            for (var i = 0; i < kBristolTypes.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: _BristolTypeChip(
                  info: kBristolTypes[i],
                  selected: activeInfo?.type == kBristolTypes[i].type,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    final next = kBristolTypes[i].type;
                    onChanged(activeInfo?.type == next ? null : next);
                  },
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _BristolTypeChip extends StatelessWidget {
  const _BristolTypeChip({
    required this.info,
    required this.selected,
    required this.onTap,
  });

  final BristolTypeInfo info;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final colors = bristolColorsOf(t, info.type);

    return Semantics(
      button: true,
      selected: selected,
      label: '布里斯托${info.type}型，${info.name}，${info.shortTag}',
      child: PressScaleTap(
        scale: 0.93,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        onTap: onTap,
        child: AnimatedContainer(
          key: ValueKey('bristolChip:${info.type}'),
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          height: 36,
          decoration: BoxDecoration(
            color: selected ? colors.fg : t.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? colors.fg : t.line,
              width: selected ? 1.2 : 0.9,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // 未选态在底边保留极细语义色刻度条，让 1-2 偏干 / 3-5 理想 / 6-7 偏稀一眼可辨
              if (!selected)
                Positioned(
                  left: 7,
                  right: 7,
                  bottom: 0,
                  height: 2.5,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.fg.withValues(alpha: t.isDark ? 0.55 : 0.45),
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(2),
                      ),
                    ),
                  ),
                ),
              Text(
                '${info.type}',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: selected ? Colors.white : t.ink2,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 打卡卡片使用的极简布里斯托微徽章（仅在真选了分型时渲染）。
class BristolMiniBadge extends StatelessWidget {
  const BristolMiniBadge({super.key, required this.type});

  final int type;

  @override
  Widget build(BuildContext context) {
    final info = bristolInfoOf(type);
    if (info == null) return const SizedBox.shrink();

    final t = context.tokens;
    final colors = bristolColorsOf(t, info.type);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1.5),
      decoration: BoxDecoration(
        color: colors.bg,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: colors.border, width: 0.7),
      ),
      child: Text(
        '${info.type}型 ${info.shortTag}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w800,
          color: colors.fg,
          height: 1.15,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// 弹出布里斯托大便分类法 1~7 型完整图解说明弹层。
Future<void> showBristolGuideSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const _BristolGuideSheet(),
  );
}

class _BristolGuideSheet extends StatelessWidget {
  const _BristolGuideSheet();

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;

    return SheetShell(
      title: '布里斯托七型说明',
      subtitle: '消化科通用肠道形态参考标准（可选记录，不影响快速打卡）',
      scrollable: true,
      maxHeightFactor: 0.85,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < kBristolTypes.length; i++) ...[
              _BristolGuideRow(info: kBristolTypes[i]),
              if (i < kBristolTypes.length - 1)
                Divider(height: 1, color: t.lineSoft),
            ],
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: t.paperDeep,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(LucideIcons.info, size: 14, color: t.ink3),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '3~5 型通常代表肠道状态良好，尤其以 4 型最为理想。'
                      '如长期处于 1~2 型或 6~7 型并伴有不适，建议导出 CSV 并咨询医生。',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: t.ink3,
                        height: 1.5,
                      ),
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

class _BristolGuideRow extends StatelessWidget {
  const _BristolGuideRow({required this.info});

  final BristolTypeInfo info;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final colors = bristolColorsOf(t, info.type);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: colors.bg,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: colors.border, width: 0.9),
            ),
            alignment: Alignment.center,
            child: Text(
              '${info.type}',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: colors.fg,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      info.name,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: t.ink,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5.5,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: colors.bg,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        info.shortTag,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: colors.fg,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2.5),
                Text(
                  info.description,
                  style: TextStyle(
                    fontSize: 12,
                    color: t.ink3,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
