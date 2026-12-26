import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../calendar/calendar_math.dart';
import '../../theme/tokens.dart';
import '../widgets/sheet_shell.dart';

/// 弹出符合暖奶油手账焦糖美学的高颜值一体化时间选择器。
Future<DateTime?> pickDateTime(
  BuildContext context, {
  required DateTime initial,
  DateTime? firstDate,
  DateTime? lastDate,
  DateTime? baseStartTime,
  VoidCallback? onClear,
}) {
  return showModalBottomSheet<DateTime>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => _CustomDateTimePickerSheet(
      initial: initial,
      firstDate: firstDate,
      lastDate: lastDate,
      baseStartTime: baseStartTime,
      onClear: onClear,
    ),
  );
}

class _CustomDateTimePickerSheet extends StatefulWidget {
  const _CustomDateTimePickerSheet({
    required this.initial,
    this.firstDate,
    this.lastDate,
    this.baseStartTime,
    this.onClear,
  });

  final DateTime initial;
  final DateTime? firstDate;
  final DateTime? lastDate;
  final DateTime? baseStartTime;
  final VoidCallback? onClear;

  @override
  State<_CustomDateTimePickerSheet> createState() =>
      _CustomDateTimePickerSheetState();
}

class _CustomDateTimePickerSheetState
    extends State<_CustomDateTimePickerSheet> {
  late DateTime _selectedDay;
  late int _selectedHour;
  late int _selectedMinute;

  late final FixedExtentScrollController _hourController;
  late final FixedExtentScrollController _minuteController;

  static const double _itemExtent = 40.0;

  @override
  void initState() {
    super.initState();
    _selectedDay = DateTime(
      widget.initial.year,
      widget.initial.month,
      widget.initial.day,
    );
    _selectedHour = widget.initial.hour;
    _selectedMinute = widget.initial.minute;

    _hourController =
        FixedExtentScrollController(initialItem: _selectedHour);
    _minuteController =
        FixedExtentScrollController(initialItem: _selectedMinute);
  }

  @override
  void dispose() {
    _hourController.dispose();
    _minuteController.dispose();
    super.dispose();
  }

  void _scrollToTime(int hour, int minute) {
    setState(() {
      _selectedHour = hour.clamp(0, 23);
      _selectedMinute = minute.clamp(0, 59);
    });
    if (_hourController.hasClients) {
      _hourController.animateToItem(
        _selectedHour,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
    if (_minuteController.hasClients) {
      _minuteController.animateToItem(
        _selectedMinute,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
    HapticFeedback.selectionClick();
  }

  void _applyBaseOffset(int minutes) {
    final base = widget.baseStartTime;
    if (base == null) return;
    final target = base.add(Duration(minutes: minutes));
    final targetDay = DateTime(target.year, target.month, target.day);
    if (targetDay != _selectedDay) {
      setState(() => _selectedDay = targetDay);
    }
    _scrollToTime(target.hour, target.minute);
  }

  void _adjustMinutes(int delta) {
    final dt = DateTime(
      _selectedDay.year,
      _selectedDay.month,
      _selectedDay.day,
      _selectedHour,
      _selectedMinute,
    ).add(Duration(minutes: delta));
    // 若跨零点加减（如 00:03 点 -5 分钟），同步更新 _selectedDay，避免跳回当天 23:58 变未来时间
    final targetDay = DateTime(dt.year, dt.month, dt.day);
    if (targetDay != _selectedDay) {
      setState(() => _selectedDay = targetDay);
    }
    _scrollToTime(dt.hour, dt.minute);
  }

  Future<void> _changeDate() async {
    final now = DateTime.now();
    final first = widget.firstDate ?? DateTime(now.year - 5);
    final last = widget.lastDate ?? DateTime(now.year + 2, 12, 31);
    final clampedInitial = _selectedDay.isBefore(first)
        ? first
        : (_selectedDay.isAfter(last) ? last : _selectedDay);

    final picked = await showDatePicker(
      context: context,
      initialDate: clampedInitial,
      firstDate: first,
      lastDate: last,
      helpText: '选择记录所属日期',
      cancelText: '取消',
      confirmText: '确定',
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedDay = DateTime(picked.year, picked.month, picked.day);
      });
      unawaited(HapticFeedback.selectionClick());
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final hasBaseStart = widget.baseStartTime != null;

    return SheetShell(
      title: '调整记录时间',
      subtitle: hasBaseStart ? '时分双滚轮微调 · 可基于开始时间一键快捷加时' : '时分双滚轮精密微调，一次确认保存',
      scrollable: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ---------------- 1. 顶部日期徽标与快捷改日期 ----------------
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _changeDate,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: t.paperDeep,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: t.lineSoft),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: t.brandSoft,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        LucideIcons.calendarDays,
                        size: 15,
                        color: t.brandInk,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '${_selectedDay.year}年${_selectedDay.month}月${_selectedDay.day}日 · 周${weekdayCn(_selectedDay)}',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: t.ink,
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3.5,
                      ),
                      decoration: BoxDecoration(
                        color: t.surface,
                        borderRadius: BorderRadius.circular(PoopRadii.pill),
                        border: Border.all(color: t.lineSoft),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '换日期',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: t.ink2,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(LucideIcons.chevronRight, size: 12, color: t.ink3),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),

            // ---------------- 2. 双滚轮时间选择器（核心交互中心，不再重复展示静态大看板） ----------------
            Container(
              height: 148,
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: t.lineSoft),
                boxShadow: [
                  BoxShadow(
                    color: t.isDark
                        ? Colors.black.withValues(alpha: 0.2)
                        : const Color(0x0A2D1B0D),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // 滚轮正中焦糖高光选中条
                  Container(
                    height: _itemExtent,
                    margin: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(
                      color: t.brandSoft.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: t.brandInk.withValues(alpha: 0.40),
                        width: 1.2,
                      ),
                    ),
                  ),

                  // 中间冒号分割符
                  IgnorePointer(
                    child: Center(
                      child: Text(
                        ':',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                          color: t.brandInk,
                          height: 1.0,
                        ),
                      ),
                    ),
                  ),

                  // 上下自然渐变遮罩虚化
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              t.surface.withValues(alpha: 0.90),
                              t.surface.withValues(alpha: 0.0),
                              t.surface.withValues(alpha: 0.0),
                              t.surface.withValues(alpha: 0.90),
                            ],
                            stops: const [0.0, 0.26, 0.74, 1.0],
                          ),
                        ),
                      ),
                    ),
                  ),

                  // 双滚轮
                  Row(
                    children: [
                      // 小时滚轮 (00 ~ 23)
                      Expanded(
                        child: ListWheelScrollView.useDelegate(
                          controller: _hourController,
                          itemExtent: _itemExtent,
                          perspective: 0.003,
                          physics: const FixedExtentScrollPhysics(),
                          onSelectedItemChanged: (idx) {
                            setState(() => _selectedHour = idx);
                            HapticFeedback.selectionClick();
                          },
                          childDelegate: ListWheelChildBuilderDelegate(
                            childCount: 24,
                            builder: (context, i) {
                              final isSelected = i == _selectedHour;
                              return Center(
                                child: Text(
                                  i.toString().padLeft(2, '0'),
                                  style: TextStyle(
                                    fontSize: isSelected ? 24 : 16,
                                    fontWeight: isSelected
                                        ? FontWeight.w800
                                        : FontWeight.w500,
                                    color: isSelected ? t.brandInk : t.ink3,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures()
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      const SizedBox(width: 24), // 为冒号留出空间
                      // 分钟滚轮 (00 ~ 59)
                      Expanded(
                        child: ListWheelScrollView.useDelegate(
                          controller: _minuteController,
                          itemExtent: _itemExtent,
                          perspective: 0.003,
                          physics: const FixedExtentScrollPhysics(),
                          onSelectedItemChanged: (idx) {
                            setState(() => _selectedMinute = idx);
                            HapticFeedback.selectionClick();
                          },
                          childDelegate: ListWheelChildBuilderDelegate(
                            childCount: 60,
                            builder: (context, i) {
                              final isSelected = i == _selectedMinute;
                              return Center(
                                child: Text(
                                  i.toString().padLeft(2, '0'),
                                  style: TextStyle(
                                    fontSize: isSelected ? 24 : 16,
                                    fontWeight: isSelected
                                        ? FontWeight.w800
                                        : FontWeight.w500,
                                    color: isSelected ? t.brandInk : t.ink3,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures()
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // ---------------- 3. 贴合如厕真实场景的加时药丸 ----------------
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                _PresetChip(
                  label: '设为现在',
                  icon: LucideIcons.rotateCcw,
                  onTap: () {
                    final now = DateTime.now();
                    final today = DateTime(now.year, now.month, now.day);
                    if (today != _selectedDay) {
                      setState(() => _selectedDay = today);
                    }
                    _scrollToTime(now.hour, now.minute);
                  },
                ),
                if (widget.onClear != null)
                  _PresetChip(
                    label: '清除结束时间',
                    icon: LucideIcons.trash2,
                    isDanger: true,
                    onTap: () {
                      HapticFeedback.mediumImpact();
                      widget.onClear!();
                      Navigator.of(context).pop();
                    },
                  ),
                if (hasBaseStart) ...[
                  // 针对结束时间：在开始时间上添加对应分钟数，跨零点时同步更新 _selectedDay
                  _PresetChip(
                    label: '5分钟',
                    onTap: () => _applyBaseOffset(5),
                  ),
                  _PresetChip(
                    label: '10分钟',
                    onTap: () => _applyBaseOffset(10),
                  ),
                  _PresetChip(
                    label: '15分钟',
                    onTap: () => _applyBaseOffset(15),
                  ),
                  _PresetChip(
                    label: '20分钟',
                    onTap: () => _applyBaseOffset(20),
                  ),
                  _PresetChip(
                    label: '30分钟',
                    onTap: () => _applyBaseOffset(30),
                  ),
                ] else ...[
                  // 针对开始时间微调：提供往前推算常用区间
                  _PresetChip(
                    label: '-5分钟',
                    onTap: () => _adjustMinutes(-5),
                  ),
                  _PresetChip(
                    label: '-10分钟',
                    onTap: () => _adjustMinutes(-10),
                  ),
                  _PresetChip(
                    label: '-15分钟',
                    onTap: () => _adjustMinutes(-15),
                  ),
                  _PresetChip(
                    label: '-30分钟',
                    onTap: () => _adjustMinutes(-30),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 18),

            // ---------------- 5. 一键确认保存 ----------------
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                final result = DateTime(
                  _selectedDay.year,
                  _selectedDay.month,
                  _selectedDay.day,
                  _selectedHour,
                  _selectedMinute,
                );
                HapticFeedback.mediumImpact();
                Navigator.of(context).pop(result);
              },
              child: Container(
                height: 48,
                decoration: BoxDecoration(
                  gradient: t.brandGradient,
                  borderRadius: BorderRadius.circular(15),
                  boxShadow: t.brandShadow,
                ),
                alignment: Alignment.center,
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(LucideIcons.check, size: 18, color: Colors.white),
                    SizedBox(width: 8),
                    Text(
                      '确 认 时 间',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

class _PresetChip extends StatefulWidget {
  const _PresetChip({
    required this.label,
    required this.onTap,
    this.icon,
    this.isDanger = false,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final bool isDanger;

  @override
  State<_PresetChip> createState() => _PresetChipState();
}

class _PresetChipState extends State<_PresetChip> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final bg = widget.isDanger
        ? (t.isDark ? const Color(0x30D32F2F) : const Color(0x18D32F2F))
        : t.paperDeep;
    final borderColor = widget.isDanger
        ? (t.isDark ? const Color(0x60D32F2F) : const Color(0x40D32F2F))
        : t.lineSoft;
    final textColor = widget.isDanger ? t.danger : t.ink2;
    final iconColor = widget.isDanger ? t.danger : t.brandInk;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? 0.92 : 1.0,
        duration: PoopMotions.pressDuration,
        curve: PoopMotions.pressCurve,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5.5),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(PoopRadii.pill),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.icon != null) ...[
                Icon(widget.icon, size: 12, color: iconColor),
                const SizedBox(width: 4),
              ],
              Text(
                widget.label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: textColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
