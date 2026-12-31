import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../calendar/calendar_math.dart';
import '../../data/database.dart';
import '../../data/note_template_actions.dart';
import '../../data/record_actions.dart';
import '../../domain/record_state.dart';
import '../../providers.dart';
import '../../state/calendar_data.dart';
import '../../state/calendar_view.dart';
import '../../state/data_refresh.dart';
import '../../theme/tokens.dart';
import '../../widget/widget_snapshot_service.dart';
import '../widgets/app_notice.dart';
import '../widgets/poop_button_icon.dart';
import '../widgets/poop_date_bounds.dart';
import '../widgets/poop_date_picker_sheet.dart';
import '../widgets/pooper_picker.dart';
import '../widgets/sheet_shell.dart';
import '../widgets/time_card.dart';
import 'bristol_selector.dart';
import 'note_composer.dart';
import 'pick_datetime.dart';
import 'record_form_widgets.dart';

/// 补录一条历史记录（视觉稿 ⑧）。
///
/// 和「现在开屙」的区别：
///   - **不动默认屙屎人**，也不碰进行中的记录 —— 只是往过去插一条
///   - 日期可以选（默认是当前选中的那天，通常用户就是翻到那天才发现漏记的）
///   - 结束时间可以留空
/// [day] 为 null 时用当前选中日期。
Future<void> showBackfillSheet(BuildContext context, {DateTime? day}) {
  return showPoopSheet<void>(
    context,
    builder: (_) => BackfillSheet(initialDay: day),
  );
}

class BackfillSheet extends ConsumerStatefulWidget {
  const BackfillSheet({super.key, this.initialDay});

  /// 要补到哪一天。长按日历格进来时会带上那一格。
  final DateTime? initialDay;

  @override
  ConsumerState<BackfillSheet> createState() => _BackfillSheetState();
}

class _BackfillSheetState extends ConsumerState<BackfillSheet> {
  late DateTime _day;
  late DateTime _start;
  DateTime? _end;
  String? _pooperId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    // 默认落在"用户当前正看着的那一天" —— 他多半是翻到那天发现漏记的。
    // 时间默认 08:00：补录的场景通常是"今天早上那次忘了记"，
    // 用当前时刻反而要改更多。
    final selected = widget.initialDay ??
        ref.read(calendarViewProvider).selectedDate;
    _day = DateTime(selected.year, selected.month, selected.day);
    _start = DateTime(selected.year, selected.month, selected.day, 8);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final poopers = ref.watch(activePoopersProvider).value ?? const <Pooper>[];
    final templates =
        ref.watch(noteTemplatesProvider).value ?? const <NoteTemplate>[];

    // 默认选默认屙屎人（如果用户还没选过）
    if (_pooperId == null && poopers.isNotEmpty) {
      _pooperId = poopers
          .firstWhere(
            (p) => p.isDefault,
            orElse: () => poopers.first,
          )
          .id;
    }

    return SheetShell(
      title: '补录一条',
      subtitle: '补录不会影响默认屙屎人，也不会碰正在进行的记录',
      scrollable: true,
      bottomBar: GestureDetector(
        onTap: _canSave ? _save : null,
        child: Opacity(
          opacity: _canSave ? 1 : 0.4,
          child: Container(
            height: 50,
            decoration: BoxDecoration(
              gradient: t.brandGradient,
              borderRadius: BorderRadius.circular(16),
              boxShadow: t.brandShadow,
            ),
            alignment: Alignment.center,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const PoopButtonIcon.finish(size: 19, onDarkButton: true),
                const SizedBox(width: 8),
                Text(
                  '存 档',
                  style: displayStyle(
                    size: 15.5,
                    letterSpacing: 2,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetFieldLabel(text: '记录日期'),
            GestureDetector(
              onTap: _pickDay,
              child: Container(
                padding: const EdgeInsets.fromLTRB(13, 12, 13, 12),
                decoration: BoxDecoration(
                  color: t.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: t.lineSoft),
                ),
                child: Row(
                  children: [
                    Icon(LucideIcons.calendarDays, size: 16, color: t.ink2),
                    const SizedBox(width: 10),
                    Text(
                      '${_day.year}年${_day.month}月${_day.day}日 · '
                      '周${weekdayCn(_day)}',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: t.ink,
                      ),
                    ),
                    const Spacer(),
                    Icon(LucideIcons.chevronDown, size: 15, color: t.ink4),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),

            const SheetFieldLabel(
              text: '记录时间',
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  flex: 10,
                  child: TimeCard(
                    label: '开始时间',
                    value: hhmm(_start),
                    action: '修改',
                    icon: LucideIcons.clock,
                    onTap: () => _pickTime(isStart: true),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3.5,
                        ),
                        decoration: BoxDecoration(
                          color: _end == null ? t.liveSoft : t.brandSoft,
                          borderRadius: BorderRadius.circular(PoopRadii.pill),
                          border: Border.all(
                            color: _end == null
                                ? t.live.withValues(alpha: 0.35)
                                : t.brand.withValues(alpha: 0.3),
                            width: 0.8,
                          ),
                        ),
                        child: Text(
                          _end == null ? '未记结束' : _durLabel(),
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: _end == null ? t.ink3 : t.brandInk,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Icon(
                        LucideIcons.arrowRight,
                        size: 14,
                        color: _end == null ? t.ink4 : t.brandInk,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  flex: 10,
                  child: TimeCard(
                    label: '结束时间',
                    value: _end == null
                        ? '未填写'
                        : endLabelWithDayOffset(_start, _end!),
                    action: '修改',
                    icon: LucideIcons.flag,
                    empty: _end == null,
                    onTap: () => _pickTime(isStart: false),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Text(
                  '快捷时长',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: t.ink3,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    clipBehavior: Clip.none,
                    child: Row(
                      children: [
                        for (final mins in [5, 10, 15, 20, 30]) ...[
                          RecordQuickDurationPill(
                            minutes: mins,
                            isSelected: _end != null &&
                                minutesBetween(_start, _end!) == mins,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() {
                                final s = toMinutePrecision(_start);
                                _start = s;
                                _end = s.add(Duration(minutes: mins));
                              });
                            },
                          ),
                          const SizedBox(width: 6),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),

            const SheetFieldLabel(text: '记录对象'),
            PooperPickerRow(
              selectedId: _pooperId,
              onPick: (p) => setState(() => _pooperId = p.id),
            ),
            const SizedBox(height: 18),

            // ---------------- 便便形态（布里斯托七型） ----------------
            BristolSelector(
              value: _bristolType,
              onChanged: (v) => setState(() => _bristolType = v),
            ),
            const SizedBox(height: 18),

            // ---------------- 便便感受 ----------------
            RecordTopicSection(
              title: '便便感受',
              subtitle: '可多选',
              templates: templates,
              selectedContents: _selectedTopics,
              maxCollapsedRows: 2,
              smoothTransition: false,
              onAddTopic: () => _promptNewTopic(context, ref),
              onToggleTag: (item) async {
                setState(() {
                  if (!_selectedTopics.remove(item.content)) {
                    _selectedTopics.add(item.content);
                  }
                });
              },
            ),
            const SizedBox(height: 18),

            const SheetFieldLabel(text: '详细备注说明', trailing: '可选填'),
            // 已添加的备注列表排在上方，保证输入框始终位于最底部
            if (_pendingNotes.isNotEmpty) ...[
              for (final (i, n) in _pendingNotes.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      Icon(LucideIcons.stickyNote, size: 13, color: t.ink3),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          n,
                          style: TextStyle(fontSize: 12.5, color: t.ink2),
                        ),
                      ),
                      GestureDetector(
                        key: ValueKey('pendingNoteDelete:$i'),
                        onTap: () => setState(() => _pendingNotes.removeAt(i)),
                        child: Icon(LucideIcons.x, size: 14, color: t.ink4),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
            ],
            // 加备注输入框始终位于最底部
            NoteComposer(
              onSubmit: (text) async {
                _pendingNotes.add(text);
                setState(() {});
              },
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  /// 还没落库的备注。补录时记录还不存在，备注没地方挂，所以先攒着。
  final List<String> _pendingNotes = [];

  /// 选中的排便主题
  final Set<String> _selectedTopics = {};

  /// 选中的布里斯托分型（可选 1~7）
  int? _bristolType;

  bool get _canSave => _pooperId != null && !_saving;

  /// 补录页统一的日期边界：近 5 年 ~ 现在（禁止补到未来）。
  /// 一级「补到哪一天」与二级时间选择器共用同一份边界，避免二级「换日期」绕过限制。
  PoopDateBounds _dateBounds() {
    final now = DateTime.now();
    return PoopDateBounds(first: DateTime(now.year - 5), last: now);
  }

  Future<void> _pickDay() async {
    final picked = await showPoopDatePickerSheet(
      context,
      initialDate: _day,
      bounds: _dateBounds(),
      title: '补到哪一天',
    );
    if (picked == null || !mounted) return;
    setState(() {
      final rebased = rebaseRecordTimesToDay(
        pickedDay: picked,
        start: _start,
        end: _end,
      );
      _day = rebased.day;
      _start = rebased.start;
      _end = rebased.end;
    });
  }

  Future<void> _pickTime({required bool isStart}) async {
    final at = await pickDateTime(
      context,
      initial: isStart ? _start : (_end ?? _start.add(const Duration(minutes: 10))),
      bounds: _dateBounds(),
      baseStartTime: isStart ? null : _start,
    );
    if (at == null || !mounted) return;
    setState(() {
      if (isStart) {
        _start = at;
        // 同步更新归属日期 _day，避免在时间选择器里跨天后日期卡片与提示语仍展示旧日期
        _day = DateTime(at.year, at.month, at.day);
        // 开始时间挪到结束之后的话，把结束一并推后，别留一个"结束早于开始"
        if (_end != null && _end!.isBefore(at)) {
          _end = at.add(const Duration(minutes: 10));
        }
      } else {
        if (at.isBefore(_start)) {
          // 拒绝：结束不能早于开始。顺手把开始往前挪更符合直觉？
          // 不 —— 那会改掉用户刚设好的值。直接提示。
          showAppNotice(
            context,
            tone: AppNoticeTone.error,
            title: '结束时间不能早于开始（${hhmm(_start)}）',
          );
          return;
        }
        _end = at;
      }
    });
  }

  String _durLabel() {
    if (_end == null) return '未填写';
    final m = minutesBetween(_start, _end!);
    return m < 60 ? '$m 分钟' : '${m ~/ 60} 小时 ${m % 60} 分';
  }

  Future<void> _save() async {
    if (_saving) return;
    final id = _pooperId;
    if (id == null) return;

    if (_end != null && _end!.isBefore(_start)) {
      showAppNotice(
        context,
        tone: AppNoticeTone.error,
        title: '结束时间不能早于开始（${hhmm(_start)}）',
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final db = ref.read(databaseProvider);
      final cleanStart = toMinutePrecision(_start);
      final cleanEnd = _end == null ? null : toMinutePrecision(_end!);
      // 将记录与全部备注包入同一事务，避免中途写备注失败后重试产生重复主记录（B10）
      await db.transaction(() async {
        final rec = await db.addHistoricalRecord(
          pooperId: id,
          startedAt: cleanStart,
          endedAt: cleanEnd,
          endUnknown: cleanEnd == null,
          bristolType: _bristolType,
        );
        // 先写入排便主题（批量插入过程中跳过逐条小组件推流，全部完成后统一推送一次）
        for (final topic in _selectedTopics) {
          await db.addNote(rec.id, topic, syncWidget: false);
          await db.bumpNoteTemplate(topic);
        }
        // 再写入具体的自定义文字备注
        for (final n in _pendingNotes) {
          await db.addNote(rec.id, n, syncWidget: false);
          await db.bumpNoteTemplate(n);
        }
      });
      if (!mounted) return;
      final container = ProviderScope.containerOf(context, listen: false);
      showAppNotice(
        context,
        tone: AppNoticeTone.success,
        title: '已补录到 ${_day.month}月${_day.day}日',
      );
      Navigator.of(context).pop();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        invalidateAllRecordProviders(container);
        unawaited(WidgetSyncManager.sync(db));
      });
    } catch (e) {
      if (!mounted) return;
      showAppNotice(
        context,
        tone: AppNoticeTone.error,
        title: '补录保存失败：$e',
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _promptNewTopic(BuildContext context, WidgetRef ref) async {
    final text = await promptNewNoteTopicDialog(context);
    if (text == null || !mounted) return;
    await ref.read(databaseProvider).createNoteTemplate(text);
    if (!mounted) return;
    ref.invalidate(noteTemplatesProvider);
    setState(() {
      _selectedTopics.add(text);
    });
  }
}
