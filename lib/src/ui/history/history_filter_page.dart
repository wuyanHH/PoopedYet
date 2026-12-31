import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../calendar/calendar_math.dart';
import '../../data/database.dart';
import '../../domain/history_filter.dart';
import '../../state/calendar_data.dart';
import '../../state/history.dart';
import '../../state/settings.dart';
import '../../theme/tokens.dart';
import '../widgets/poop_date_bounds.dart';
import '../widgets/poop_date_picker_sheet.dart';
import '../widgets/pooper_avatar.dart';
import '../widgets/settings_widgets.dart';
import '../widgets/sheet_shell.dart';

/// 以底部抽屉形式弹出「搜索与筛选」，与全 App 筛选/偏好抽屉视觉统一。
Future<void> showHistoryFilterSheet(BuildContext context) {
  return showPoopSheet<void>(
    context,
    builder: (_) => const _HistoryFilterSheet(),
  );
}

/// 搜索与筛选（视觉稿 ⑦）。
///
/// **先攒好条件、点「应用」才生效** —— 和记录详情那种"改一下立刻落库"刻意不同。
/// 筛选是纯查询、完全可逆，边打字边刷结果只会让列表一直跳，
/// 用户反而看不清自己在筛什么。
///
/// 例外是顶部历史页那条按人的 chips：那边点一下就生效，
/// 因为"只看阿狗的"是最常用的筛选，值得一步可达。
class HistoryFilterPage extends ConsumerStatefulWidget {
  const HistoryFilterPage({super.key});

  @override
  ConsumerState<HistoryFilterPage> createState() => _HistoryFilterPageState();
}

class _HistoryFilterPageState extends ConsumerState<HistoryFilterPage> {
  late final TextEditingController _kw;
  late Set<String> _pooperIds;
  late HistoryRecordStatus _status;
  DateTime? _from;
  DateTime? _to;

  @override
  void initState() {
    super.initState();
    // 从**当前生效的条件**出发，而不是从空白出发 ——
    // 用户进来多半是想"再改一点"，不是"从头来过"。
    final f = ref.read(historyFilterProvider);
    _kw = TextEditingController(text: f.keyword);
    _pooperIds = {...f.pooperIds};
    _status = f.status;
    _from = f.from;
    _to = f.to;
  }

  @override
  void dispose() {
    _kw.dispose();
    super.dispose();
  }

  /// 攒着的条件（归一化过，保证 from <= to）。
  HistoryFilter get _draft => HistoryFilter(
        pooperIds: _pooperIds,
        keyword: _kw.text,
        from: _from,
        to: _to,
        status: _status,
      ).normalized();

  void _reset() => setState(() {
        _kw.clear();
        _pooperIds = {};
        _status = HistoryRecordStatus.all;
        _from = null;
        _to = null;
      });

  void _apply() {
    ref.read(historyFilterProvider.notifier).apply(_draft);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final all = ref.watch(allPoopersProvider).value ?? const <Pooper>[];
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return SettingsScaffold(
      title: '搜索与筛选',
      actions: [
        // 仅局部监听输入文本变化驱动「重置」可用状态，避免打字触发整页重建
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _kw,
          builder: (_, val, _) {
            final isEmpty = val.text.trim().isEmpty &&
                _pooperIds.isEmpty &&
                _status == HistoryRecordStatus.all &&
                _from == null &&
                _to == null;
            return TextButton(
              onPressed: isEmpty ? null : _reset,
              child: Text(
                '重置',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: isEmpty ? t.ink4 : t.ink2,
                ),
              ),
            );
          },
        ),
      ],
      bottomBar: PrimaryButton(
        label: '应 用',
        icon: LucideIcons.check,
        onTap: _apply,
      ),
      child: ListView(
        padding: EdgeInsets.fromLTRB(0, 0, 0, 24 + bottomInset),
        children: [
          // ---------------- 关键词 ----------------
          const SettingsSectionLabel('关键词'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _kw,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _apply(),
              style: TextStyle(fontSize: 15, color: t.ink),
              decoration: InputDecoration(
                hintText: '搜便便感受（如很顺畅）、备注或成员',
                hintStyle: TextStyle(fontSize: 13.5, color: t.ink3),
                prefixIcon: Icon(LucideIcons.search, size: 17, color: t.ink3),
                suffixIcon: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _kw,
                  builder: (_, val, _) {
                    if (val.text.isEmpty) return const SizedBox.shrink();
                    return Tooltip(
                      message: '清空关键词',
                      preferBelow: false,
                      verticalOffset: 20,
                      triggerMode: TooltipTriggerMode.longPress,
                      child: IconButton(
                        onPressed: _kw.clear,
                        icon: Icon(LucideIcons.x, size: 16, color: t.ink3),
                      ),
                    );
                  },
                ),
                filled: true,
                fillColor: t.surface,
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
                border: _border(t.line),
                enabledBorder: _border(t.line),
                focusedBorder: _border(t.brandInk, width: 1.5),
              ),
            ),
          ),

          // ---------------- 时间范围（单一区间选择器，从根源杜绝开始晚于结束） ----------------
          SettingsSectionLabel(
            '时间范围${_from != null || _to != null ? ' · 含首尾两天' : ''}',
          ),
          SettingsCard(
            children: [
              _DateRangeRow(
                from: _from,
                to: _to,
                onPickRange: (range) => setState(() {
                  _from = range.start;
                  _to = range.end;
                }),
                onClear: () => setState(() {
                  _from = null;
                  _to = null;
                }),
              ),
            ],
          ),
          _QuickRanges(
            from: _from,
            to: _to,
            onPick: (from, to) => setState(() {
              _from = from;
              _to = to;
            }),
          ),

          // ---------------- 记录状态 ----------------
          SettingsSectionLabel(
            '记录状态${_status == HistoryRecordStatus.all ? ' · 全部' : ' · ${_status.label}'}',
          ),
          _StatusChipsRow(
            selected: _status,
            onChanged: (next) => setState(() => _status = next),
          ),

          // ---------------- 打卡成员 ----------------
          SettingsSectionLabel(
            '打卡成员${_pooperIds.isEmpty ? ' · 全部' : ' · 已选 ${_pooperIds.length}'}',
          ),
          if (all.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                '还没有添加成员',
                style: TextStyle(fontSize: 12.5, color: t.ink3),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final p in all)
                    _PooperChip(
                      pooper: p,
                      selected: _pooperIds.contains(p.id),
                      onTap: () => setState(() {
                        if (!_pooperIds.remove(p.id)) _pooperIds.add(p.id);
                      }),
                    ),
                ],
              ),
            ),
          if (_pooperIds.isNotEmpty) ...[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                '一个都不选 = 不限（看所有人）',
                style: TextStyle(fontSize: 11.5, color: t.ink3),
              ),
            ),
          ],
        ],
      ),
    );
  }

  static OutlineInputBorder _border(Color c, {double width = 1}) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: c, width: width),
      );
}

/// 底部抽屉版「搜索与筛选」，复用 `SheetShell` 的统一标题栏、滚动区与底部按钮栏。
class _HistoryFilterSheet extends ConsumerStatefulWidget {
  const _HistoryFilterSheet();

  @override
  ConsumerState<_HistoryFilterSheet> createState() => _HistoryFilterSheetState();
}

class _HistoryFilterSheetState extends ConsumerState<_HistoryFilterSheet> {
  late final TextEditingController _kw;
  late Set<String> _pooperIds;
  late HistoryRecordStatus _status;
  DateTime? _from;
  DateTime? _to;

  @override
  void initState() {
    super.initState();
    final f = ref.read(historyFilterProvider);
    _kw = TextEditingController(text: f.keyword);
    _pooperIds = {...f.pooperIds};
    _status = f.status;
    _from = f.from;
    _to = f.to;
  }

  @override
  void dispose() {
    _kw.dispose();
    super.dispose();
  }

  HistoryFilter get _draft => HistoryFilter(
        pooperIds: _pooperIds,
        keyword: _kw.text,
        from: _from,
        to: _to,
        status: _status,
      ).normalized();

  void _reset() => setState(() {
        _kw.clear();
        _pooperIds = {};
        _status = HistoryRecordStatus.all;
        _from = null;
        _to = null;
      });

  void _apply() {
    ref.read(historyFilterProvider.notifier).apply(_draft);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final all = ref.watch(allPoopersProvider).value ?? const <Pooper>[];

    return SheetShell(
      title: '搜索与筛选',
      scrollable: true,
      bottomBar: ValueListenableBuilder<TextEditingValue>(
        valueListenable: _kw,
        builder: (_, val, _) {
          final isEmpty = val.text.trim().isEmpty &&
              _pooperIds.isEmpty &&
              _status == HistoryRecordStatus.all &&
              _from == null &&
              _to == null;
          return Row(
            children: [
              OutlinedButton(
                onPressed: isEmpty ? null : _reset,
                style: OutlinedButton.styleFrom(
                  foregroundColor: isEmpty ? t.ink4 : t.ink2,
                  side: BorderSide(color: t.line),
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text(
                  '重置',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _apply,
                  style: FilledButton.styleFrom(
                    backgroundColor: t.brandFill,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: const Icon(LucideIcons.check, size: 16),
                  label: const Text(
                    '应 用',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          );
        },
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 0, 0, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const SettingsSectionLabel('关键词'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: _kw,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _apply(),
                style: TextStyle(fontSize: 14.5, color: t.ink),
                decoration: InputDecoration(
                  hintText: '搜便便感受（如很顺畅）、备注或成员',
                  hintStyle: TextStyle(fontSize: 13, color: t.ink3),
                  prefixIcon: Icon(LucideIcons.search, size: 17, color: t.ink3),
                  suffixIcon: ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _kw,
                    builder: (_, val, _) {
                      if (val.text.isEmpty) return const SizedBox.shrink();
                      return IconButton(
                        onPressed: _kw.clear,
                        icon: Icon(LucideIcons.x, size: 16, color: t.ink3),
                      );
                    },
                  ),
                  filled: true,
                  fillColor: t.surface,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  border: _HistoryFilterPageState._border(t.line),
                  enabledBorder: _HistoryFilterPageState._border(t.line),
                  focusedBorder: _HistoryFilterPageState._border(t.brandInk, width: 1.5),
                ),
              ),
            ),
            SettingsSectionLabel(
              '时间范围${_from != null || _to != null ? ' · 含首尾两天' : ''}',
            ),
            SettingsCard(
              children: [
                _DateRangeRow(
                  from: _from,
                  to: _to,
                  onPickRange: (range) => setState(() {
                    _from = range.start;
                    _to = range.end;
                  }),
                  onClear: () => setState(() {
                    _from = null;
                    _to = null;
                  }),
                ),
              ],
            ),
            _QuickRanges(
              from: _from,
              to: _to,
              onPick: (from, to) => setState(() {
                _from = from;
                _to = to;
              }),
            ),
            SettingsSectionLabel(
              '记录状态${_status == HistoryRecordStatus.all ? ' · 全部' : ' · ${_status.label}'}',
            ),
            _StatusChipsRow(
              selected: _status,
              onChanged: (next) => setState(() => _status = next),
            ),
            SettingsSectionLabel(
              '打卡成员${_pooperIds.isEmpty ? ' · 全部' : ' · 已选 ${_pooperIds.length}'}',
            ),
            if (all.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(
                  '还没有添加成员',
                  style: TextStyle(fontSize: 12.5, color: t.ink3),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final p in all)
                      _PooperChip(
                        pooper: p,
                        selected: _pooperIds.contains(p.id),
                        onTap: () => setState(() {
                          if (!_pooperIds.remove(p.id)) _pooperIds.add(p.id);
                        }),
                      ),
                  ],
                ),
              ),
            if (_pooperIds.isNotEmpty) ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(
                  '一个都不选 = 不限（看所有人）',
                  style: TextStyle(fontSize: 11.5, color: t.ink3),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 记录状态筛选胶囊组（全部 / 已完成 / 进行中 / 未记结束）。
class _StatusChipsRow extends StatelessWidget {
  const _StatusChipsRow({
    required this.selected,
    required this.onChanged,
  });

  final HistoryRecordStatus selected;
  final ValueChanged<HistoryRecordStatus> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final status in HistoryRecordStatus.values)
            _QuickRangeChip(
              key: ValueKey('filterStatus:${status.name}'),
              label: status.label,
              selected: selected == status,
              onTap: () => onChanged(status),
            ),
        ],
      ),
    );
  }
}

/// 快捷时间范围：今天 / 最近 7 天 / 本周 / 本月 / 不限。
///
/// 大多数筛选都是这几个区间，点一下比打开日历快得多，且自动高亮当前命中的选项。
class _QuickRanges extends ConsumerWidget {
  const _QuickRanges({
    required this.from,
    required this.to,
    required this.onPick,
  });

  final DateTime? from;
  final DateTime? to;
  final void Function(DateTime? from, DateTime? to) onPick;

  bool _sameRange(DateTime? a1, DateTime? a2, DateTime? b1, DateTime? b2) {
    if (a1 == null && a2 == null) return b1 == null && b2 == null;
    if (a1 == null || a2 == null || b1 == null || b2 == null) return false;
    return isSameDay(a1, b1) && isSameDay(a2, b2);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = DateTime.now();
    final weekStart = ref.watch(settingsProvider).weekStart;
    final thisWeekFirstDay = weekDaysOf(today, weekStart).first;

    final options = <(String, DateTime?, DateTime?)>[
      ('今天', today, today),
      // 使用 addDays 而非 Duration(days: 6)，免疫 DST 切换日偏移
      ('最近 7 天', addDays(today, -6), today),
      ('本周', thisWeekFirstDay, today),
      ('本月', DateTime(today.year, today.month, 1), today),
      ('不限', null, null),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 10, 24, 0),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (label, f, t) in options)
            _QuickRangeChip(
              key: ValueKey('filterQuickRange:$label'),
              label: label,
              selected: _sameRange(from, to, f, t),
              onTap: () => onPick(f, t),
            ),
        ],
      ),
    );
  }
}

class _QuickRangeChip extends StatelessWidget {
  const _QuickRangeChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return PressScaleTap(
      onTap: onTap,
      scale: 0.94,
      child: AnimatedContainer(
        duration: PoopMotions.colorDuration,
        curve: PoopMotions.colorCurve,
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? t.brandSoft : t.paperDeep,
          borderRadius: BorderRadius.circular(PoopRadii.pill),
          border: Border.all(
            color: selected ? t.brandInk : Colors.transparent,
            width: 1.2,
          ),
        ),
        child: AnimatedDefaultTextStyle(
          duration: PoopMotions.colorDuration,
          curve: PoopMotions.colorCurve,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: selected ? t.brandInk : t.ink2,
          ),
          child: Text(label),
        ),
      ),
    );
  }
}

/// 单行合并的日期区间选择器：使用统一手帐风 `showPoopDateRangePickerSheet` 确保 start <= end。
class _DateRangeRow extends StatelessWidget {
  const _DateRangeRow({
    required this.from,
    required this.to,
    required this.onPickRange,
    required this.onClear,
  });

  final DateTime? from;
  final DateTime? to;
  final ValueChanged<DateTimeRange> onPickRange;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final hasValue = from != null || to != null;
    return SettingsRow(
      leading: LucideIcons.calendarRange,
      title: '日期区间',
      subtitle: formatPoopDateRangeSummary(from, to),
      trailing: !hasValue
          ? const SettingsChevron()
          : Tooltip(
              message: '清空日期区间',
              preferBelow: false,
              verticalOffset: 20,
              waitDuration: const Duration(milliseconds: 200),
              triggerMode: TooltipTriggerMode.longPress,
              child: InkResponse(
                key: const ValueKey('filterClearDateRange'),
                onTap: onClear,
                radius: 20,
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Icon(LucideIcons.x, size: 16, color: t.ink3),
                ),
              ),
            ),
      onTap: () async {
        final now = DateTime.now();
        final today = startOfDay(now);
        final first = DateTime(today.year - 10);
        final last = today;

        DateTimeRange? initialRange;
        if (from != null && to != null) {
          initialRange = DateTimeRange(start: from!, end: to!);
        } else if (from != null) {
          initialRange = DateTimeRange(start: from!, end: last);
        } else if (to != null) {
          initialRange = DateTimeRange(start: to!, end: to!);
        }

        final picked = await showPoopDateRangePickerSheet(
          context,
          initialRange: initialRange,
          bounds: PoopDateBounds(first: first, last: last),
          title: '选择日期区间',
          onClear: hasValue ? onClear : null,
        );
        if (picked != null && context.mounted) onPickRange(picked);
      },
    );
  }
}

class _PooperChip extends StatelessWidget {
  const _PooperChip({
    required this.pooper,
    required this.selected,
    required this.onTap,
  });

  final Pooper pooper;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return PressScaleTap(
      onTap: onTap,
      scale: 0.94,
      child: AnimatedContainer(
        duration: PoopMotions.colorDuration,
        curve: PoopMotions.colorCurve,
        padding: const EdgeInsets.fromLTRB(6, 5, 12, 5),
        decoration: BoxDecoration(
          color: selected ? t.brandSoft : t.surface,
          borderRadius: BorderRadius.circular(PoopRadii.pill),
          border: Border.all(
            color: selected ? t.brandInk : t.lineSoft,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            PooperAvatar(
              pooper: pooper,
              size: 24,
              radius: 8,
              iconSize: 13,
              dimmed: pooper.archivedAt != null,
            ),
            const SizedBox(width: 7),
            Text(
              pooper.name,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                color: selected ? t.brandInk : t.ink2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
