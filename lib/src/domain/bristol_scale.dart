import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// 布里斯托大便分类法三大健康区间。
enum BristolCategory {
  /// 1~2 型：偏干 / 偏便秘倾向。
  dry('偏干'),

  /// 3~5 型：正常 / 理想区间。
  ideal('理想'),

  /// 6~7 型：偏稀 / 腹泻倾向。
  loose('偏稀');

  const BristolCategory(this.label);

  final String label;
}

/// 单个布里斯托分型元数据。
class BristolTypeInfo {
  const BristolTypeInfo({
    required this.type,
    required this.name,
    required this.shortTag,
    required this.description,
    required this.category,
  });

  /// 分型编号（1~7）。
  final int type;

  /// 精炼名称（如「光滑软」）。
  final String name;

  /// 卡片微徽章短标签（如「理想」「偏干」「偏稀」）。
  final String shortTag;

  /// 医学科普说明，用于图解弹层与选中提示。
  final String description;

  /// 所属三大健康分类。
  final BristolCategory category;

  /// 紧凑显示文案，如 `4型 · 光滑软（理想）`。
  String get summaryLabel => '$type型 · $name（$shortTag）';
}

/// 消化科通用布里斯托大便分类法 7 型标准定义。
const List<BristolTypeInfo> kBristolTypes = [
  BristolTypeInfo(
    type: 1,
    name: '硬球粒',
    shortTag: '偏干',
    description: '一颗颗硬球，难以排出（偏便秘）',
    category: BristolCategory.dry,
  ),
  BristolTypeInfo(
    type: 2,
    name: '结块条',
    shortTag: '偏干',
    description: '腊肠状但表面凹凸结块（轻度便秘）',
    category: BristolCategory.dry,
  ),
  BristolTypeInfo(
    type: 3,
    name: '裂纹条',
    shortTag: '正常',
    description: '腊肠状，表面带有裂纹（正常偏干）',
    category: BristolCategory.ideal,
  ),
  BristolTypeInfo(
    type: 4,
    name: '光滑软',
    shortTag: '理想',
    description: '光滑柔软的香蕉状（最理想）',
    category: BristolCategory.ideal,
  ),
  BristolTypeInfo(
    type: 5,
    name: '软团块',
    shortTag: '偏软',
    description: '边缘清晰的柔软团块，易排出（正常偏软）',
    category: BristolCategory.ideal,
  ),
  BristolTypeInfo(
    type: 6,
    name: '糊状块',
    shortTag: '偏稀',
    description: '边缘蓬松不齐的糊状（轻度腹泻）',
    category: BristolCategory.loose,
  ),
  BristolTypeInfo(
    type: 7,
    name: '水样稀',
    shortTag: '偏稀',
    description: '完全水样无固形物（腹泻）',
    category: BristolCategory.loose,
  ),
];

/// 规整布里斯托分型取值：仅允许 1~7，其余一律收敛为 null，杜绝脏数据落库。
int? sanitizeBristolType(int? raw) {
  if (raw == null || raw < 1 || raw > 7) return null;
  return raw;
}

/// 根据分型编号查询元数据；越界或 null 返回 null。
BristolTypeInfo? bristolInfoOf(int? type) {
  final safe = sanitizeBristolType(type);
  if (safe == null) return null;
  return kBristolTypes[safe - 1];
}

/// 基于当前主题令牌生成分型语义色（保证深浅色与五套手帐色系均通过对比度规范）。
({Color fg, Color bg, Color border}) bristolColorsOf(PoopTokens t, int type) {
  final info = bristolInfoOf(type);
  final category = info?.category ?? BristolCategory.ideal;
  return switch (category) {
    BristolCategory.dry => (
        fg: t.pending,
        bg: t.isDark
            ? const Color(0xFF332713)
            : const Color(0xFFF9F1E1),
        border: t.pending.withValues(alpha: t.isDark ? 0.42 : 0.30),
      ),
    BristolCategory.ideal => (
        fg: t.live,
        bg: t.liveSoft,
        border: t.live.withValues(alpha: t.isDark ? 0.42 : 0.30),
      ),
    BristolCategory.loose => (
        fg: t.off,
        bg: t.offSoft,
        border: t.off.withValues(alpha: t.isDark ? 0.42 : 0.30),
      ),
  };
}
