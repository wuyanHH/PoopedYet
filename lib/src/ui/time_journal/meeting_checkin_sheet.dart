import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/database.dart';
import '../../domain/time_entry_calculator.dart';
import '../../providers.dart';
import '../../theme/tokens.dart';
import '../widgets/app_notice.dart';
import '../widgets/poop_date_bounds.dart';
import '../widgets/poop_date_picker_sheet.dart';
import '../widgets/settings_widgets.dart';
import '../widgets/sheet_shell.dart';

/// 弹出轻量「见面打卡 / 约定下次见面 / 补录票根」底部抽屉。
///
/// - `backfillMode == true`：补录过往历史票根（不覆写当前 `lastMetDate`）。
/// - `backfillMode == false`：顶部提供「记录本次重逢 | 约定/改期下次」切换，
///   仅改期时**不会**误增见面次数或伪造票根。
Future<bool?> showMeetingCheckInSheet(
  BuildContext context,
  TimeEntry entry, {
  bool backfillMode = false,
}) {
  return showPoopSheet<bool>(
    context,
    builder: (_) => _MeetingCheckInSheet(
      entry: entry,
      backfillMode: backfillMode,
    ),
  );
}

class _MeetingCheckInSheet extends ConsumerStatefulWidget {
  const _MeetingCheckInSheet({
    required this.entry,
    required this.backfillMode,
  });

  final TimeEntry entry;
  final bool backfillMode;

  @override
  ConsumerState<_MeetingCheckInSheet> createState() =>
      _MeetingCheckInSheetState();
}

class _MeetingCheckInSheetState extends ConsumerState<_MeetingCheckInSheet> {
  late final TextEditingController _fromCtrl;
  late final TextEditingController _toCtrl;
  late final TextEditingController _trainCtrl;
  late final TextEditingController _memoCtrl;

  late DateTime _metDate;
  DateTime? _nextDate;

  /// `false` = 记录本次重逢（归档票根+次数+1）；`true` = 仅约定/修改下次见面日期（不加次数）。
  late bool _scheduleOnly;
  bool _nextDateExplicitlyCleared = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final comp = computeTimeEntry(widget.entry);
    final (from, to) = splitRouteCities(widget.entry.locationNote);
    final style = TimeWidgetStyle.parse(widget.entry.widgetStyleJson, defaultTemplate: 'ticket');
    _fromCtrl = TextEditingController(text: from);
    _toCtrl = TextEditingController(text: to);
    _trainCtrl = TextEditingController(text: style.extras.trainNo);
    _memoCtrl = TextEditingController();
    final now = DateTime.now();
    _metDate = DateTime(now.year, now.month, now.day);
    final existingNext = parseIsoDate(widget.entry.nextMeetDate);
    // 若当前没有未来的见面约定（past），默认落在「约定/改期下次」避免误打卡加次数
    _scheduleOnly = !widget.backfillMode && comp.direction == TimeDirection.past;
    // 记录本次重逢时，若原约定日已到来或已过期（<= 本次打卡日），不再回填旧日期，
    // 防止提交后绕过数据库自动清空逻辑而永久卡在「就是今天 · 0 天」。
    _nextDate = (!_scheduleOnly &&
            !widget.backfillMode &&
            existingNext != null &&
            !existingNext.isAfter(_metDate))
        ? null
        : existingNext;
  }

  @override
  void dispose() {
    _fromCtrl.dispose();
    _toCtrl.dispose();
    _trainCtrl.dispose();
    _memoCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickMetDate() async {
    final picked = await showPoopDatePickerSheet(
      context,
      initialDate: _metDate,
      bounds: PoopDateBounds(first: DateTime(1900, 1, 1), last: DateTime.now()),
      title: '选择见面日期',
    );
    if (picked != null && mounted) {
      setState(() => _metDate = DateTime(picked.year, picked.month, picked.day));
    }
  }

  Future<void> _pickNextDate() async {
    final picked = await showPoopDatePickerSheet(
      context,
      initialDate: _nextDate ?? addCivilDays(DateTime.now(), 14),
      bounds: PoopDateBounds.history,
      title: '约定下次重逢日期',
    );
    if (picked != null && mounted) {
      setState(() {
        _nextDate = DateTime(picked.year, picked.month, picked.day);
        _nextDateExplicitlyCleared = false;
      });
    }
  }

  Future<void> _submit() async {
    // 防止同帧双击重复提交或重复归档票根
    if (_saving) return;
    if (_scheduleOnly && !widget.backfillMode && _nextDate == null) {
      showAppNotice(context, tone: AppNoticeTone.warning, title: '先选一个下次见面的日期吧');
      return;
    }
    setState(() => _saving = true);
    try {
      final db = ref.read(databaseProvider);
      final fromCity = _fromCtrl.text.trim();
      final toCity = _toCtrl.text.trim();
      final composedRoute = (fromCity.isNotEmpty && toCity.isNotEmpty)
          ? '$fromCity ⇄ $toCity'
          : (fromCity.isNotEmpty ? fromCity : (toCity.isNotEmpty ? toCity : null));

      if (widget.backfillMode) {
        // 保存瞬间从库里读取最新行再追加票根，防止覆盖伴侣同步来的新票根/备注
        final latest = await db.getTimeEntryById(widget.entry.id) ?? widget.entry;
        final style = TimeWidgetStyle.parse(
          latest.widgetStyleJson,
          defaultTemplate: 'ticket',
        );
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        final rec = MeetingTicketRecord(
          id: 'tk_${nowMs}_${style.extras.meetingHistory.length}',
          dateIso: formatIsoDate(_metDate),
          fromCity: fromCity,
          toCity: toCity,
          trainNo: _trainCtrl.text.trim(),
          memo: _memoCtrl.text.trim(),
        );
        final updated = [rec, ...style.extras.meetingHistory]
          ..sort((a, b) => b.dateIso.compareTo(a.dateIso));
        await db.updateTimeEntryExtras(
          widget.entry.id,
          style.extras.copyWith(meetingHistory: updated),
        );
      } else if (_scheduleOnly) {
        // 基于最新行合并车次与下次见面日期，防止覆盖停留期间同步进来的其它字段与票根
        final latest = await db.getTimeEntryById(widget.entry.id) ?? widget.entry;
        final baseStyle = TimeWidgetStyle.parse(
          latest.widgetStyleJson,
          defaultTemplate: 'ticket',
        );
        final nextStyle = baseStyle.copyWith(
          extras: baseStyle.extras.copyWith(trainNo: _trainCtrl.text.trim()),
        );
        await db.upsertTimeEntry(
          TimeEntriesCompanion(
            id: Value(latest.id),
            title: Value(latest.title),
            kind: Value(latest.kind),
            calendarType: Value(latest.calendarType),
            anchorDate: Value(latest.anchorDate),
            anchorTime: Value(latest.anchorTime),
            lunarYear: Value(latest.lunarYear),
            lunarMonth: Value(latest.lunarMonth),
            lunarDay: Value(latest.lunarDay),
            lunarIsLeap: Value(latest.lunarIsLeap),
            repeatRule: Value(latest.repeatRule),
            includeStartDay: Value(latest.includeStartDay),
            targetDays: Value(latest.targetDays),
            lastMetDate: Value(latest.lastMetDate),
            nextMeetDate: Value(formatIsoDate(_nextDate!)),
            locationNote: Value(composedRoute),
            memberIdsJson: Value(latest.memberIdsJson),
            displayFormat: Value(latest.displayFormat),
            isPinned: Value(latest.isPinned),
            widgetStyleJson: Value(nextStyle.toJsonString()),
          ),
        );
      } else {
        await db.recordTimeMeeting(
          id: widget.entry.id,
          metDateIso: formatIsoDate(_metDate),
          nextMeetDateIso: _nextDate != null ? formatIsoDate(_nextDate!) : null,
          updateNextMeetDate: _nextDate != null || _nextDateExplicitlyCleared,
          fromCity: fromCity,
          toCity: toCity,
          trainNo: _trainCtrl.text.trim(),
          memo: _memoCtrl.text.trim(),
          appendHistory: true,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
      showAppNotice(
        context,
        tone: AppNoticeTone.success,
        title: widget.backfillMode
            ? '已补录一张历史票根'
            : (_scheduleOnly
                ? '已更新下次见面日期'
                : (_nextDate != null ? '打卡成功，已归档票根并约好下次' : '打卡成功，已归档一张票根')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final style = TimeWidgetStyle.parse(
      widget.entry.widgetStyleJson,
      defaultTemplate: 'ticket',
    );
    final nextNum = style.extras.totalMeetingCount + 1;

    final sheetTitle = widget.backfillMode
        ? '补录过往见面票根'
        : (_scheduleOnly ? '约定下次见面' : '见面打卡 · 第 $nextNum 次重逢');
    final btnLabel = _saving
        ? '保存中…'
        : (widget.backfillMode
            ? '归档这张票根'
            : (_scheduleOnly ? '保存下次约定' : '确认打卡并收进票根墙'));

    return SheetShell(
      title: sheetTitle,
      scrollable: true,
      bottomBar: FilledButton(
        style: FilledButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          backgroundColor: t.brandFill,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(44),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        onPressed: _saving ? null : _submit,
        child: Text(btnLabel, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!widget.backfillMode) ...[
              SettingsSegmented<bool>(
                expanded: true,
                options: const [
                  ('记录本次重逢', false),
                  ('约定 / 改期下次', true),
                ],
                value: _scheduleOnly,
                onChanged: (v) {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _scheduleOnly = v;
                    if (v && _nextDate == null && !_nextDateExplicitlyCleared) {
                      final existingNext =
                          parseIsoDate(widget.entry.nextMeetDate);
                      if (existingNext != null &&
                          existingNext.isAfter(_metDate)) {
                        _nextDate = existingNext;
                      }
                    }
                  });
                },
              ),
              const SizedBox(height: 14),
            ],

            // 双行舒展日期卡（完整显示 yyyy-MM-dd，绝不截断）
            if (_scheduleOnly && !widget.backfillMode)
              _TwoLineDateCard(
                icon: LucideIcons.calendarHeart,
                caption: '下次见面日期',
                valueText: _nextDate != null ? formatIsoDate(_nextDate!) : '点击选择日期',
                highlight: true,
                onTap: _pickNextDate,
              )
            else
              Row(
                children: [
                  Expanded(
                    child: _TwoLineDateCard(
                      icon: LucideIcons.calendarCheck,
                      caption: '本次见面日期',
                      valueText: formatIsoDate(_metDate),
                      onTap: _pickMetDate,
                    ),
                  ),
                  if (!widget.backfillMode) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: _TwoLineDateCard(
                        icon: LucideIcons.calendarHeart,
                        caption: '顺手约下次（选填）',
                        valueText: _nextDate != null ? formatIsoDate(_nextDate!) : '点击约定',
                        highlight: true,
                        onTap: _pickNextDate,
                        onClear: _nextDate != null
                            ? () => setState(() {
                                  _nextDate = null;
                                  _nextDateExplicitlyCleared = true;
                                })
                            : null,
                      ),
                    ),
                  ],
                ],
              ),
            const SizedBox(height: 14),

            // 双城路线（各自小标题 + 短 hint）
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('出发城市', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: t.ink2)),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _fromCtrl,
                        decoration: _deco(t, '如 北京'),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 6, right: 6, bottom: 7),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(99),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      final tmp = _fromCtrl.text;
                      _fromCtrl.text = _toCtrl.text;
                      _toCtrl.text = tmp;
                    },
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: t.brandSoft,
                        shape: BoxShape.circle,
                        border: Border.all(color: t.brand.withValues(alpha: 0.45)),
                      ),
                      child: Icon(LucideIcons.arrowLeftRight, size: 15, color: t.brandInk),
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('到达城市', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: t.ink2)),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _toCtrl,
                        decoration: _deco(t, '如 上海'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            Builder(
              builder: (_) {
                final curSkin = TimeWidgetStyle.parse(widget.entry.widgetStyleJson).skinId;
                final (lbl, hint) = switch (curSkin) {
                  'ticket_boarding' => ('航班号（选填）', '如 CA520'),
                  'ticket_cinema' => ('影厅 / 场次（选填）', '如 IMAX 520厅'),
                  'ticket_concert' => ('巡演 / 专场（选填）', '如 LIVE TOUR 520'),
                  'ticket_metro' => ('线路名（选填）', '如 520号线'),
                  _ => ('车次 / 航班（选填）', '如 G520 / K520 / CA520'),
                };
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(lbl, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: t.ink2)),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _trainCtrl,
                      decoration: _deco(t, hint),
                    ),
                  ],
                );
              },
            ),

            if (!_scheduleOnly || widget.backfillMode) ...[
              const SizedBox(height: 14),
              Text('一句话重逢回忆（选填）', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: t.ink2)),
              const SizedBox(height: 6),
              TextField(
                controller: _memoCtrl,
                maxLines: 2,
                maxLength: 80,
                decoration: _deco(t, '记录一下重逢的小瞬间吧'),
                buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
              ),
            ],
          ],
        ),
      ),
    );
  }

  InputDecoration _deco(PoopTokens t, String hint) => InputDecoration(
        hintText: hint,
        filled: true,
        fillColor: t.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: t.line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: t.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: t.brandFill, width: 1.4),
        ),
      );
}

class _TwoLineDateCard extends StatelessWidget {
  const _TwoLineDateCard({
    required this.icon,
    required this.caption,
    required this.valueText,
    required this.onTap,
    this.onClear,
    this.highlight = false,
  });

  final IconData icon;
  final String caption;
  final String valueText;
  final VoidCallback onTap;
  final VoidCallback? onClear;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: highlight ? t.brandSoft : t.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: highlight ? t.brand : t.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 13, color: highlight ? t.brandInk : t.ink3),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    caption,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: highlight ? t.brandInk : t.ink3,
                    ),
                  ),
                ),
                if (onClear != null)
                  GestureDetector(
                    onTap: onClear,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Icon(
                        LucideIcons.x,
                        size: 13,
                        color: highlight ? t.brandInk : t.ink3,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              valueText,
              maxLines: 1,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: highlight ? t.brandInk : t.ink,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
