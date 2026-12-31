import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../calendar/lunar_calendar.dart';
import '../../core/format.dart';
import '../../data/database.dart';
import '../../domain/time_entry_calculator.dart';
import '../../providers.dart';
import '../../state/calendar_data.dart';
import '../../theme/tokens.dart';
import '../records/pick_datetime.dart';
import '../widgets/app_notice.dart';
import '../widgets/poop_date_bounds.dart';
import '../widgets/poop_date_picker_sheet.dart';
import '../widgets/pooper_avatar.dart';
import '../widgets/settings_widgets.dart';
import '../widgets/sheet_shell.dart';
import '../widgets/smooth_page_route.dart';
import 'widget_studio_page.dart';

/// 弹出「新建 / 编辑时光手帐」底部弹层（严格复用 `showPoopSheet` + `SheetShell`）。
Future<String?> showTimeEntryEditorSheet(
  BuildContext context, {
  TimeEntry? existing,
  String initialKind = 'event',
}) {
  return showPoopSheet<String>(
    context,
    builder: (_) => _TimeEntryEditorSheet(
      existing: existing,
      initialKind: existing?.kind ?? initialKind,
    ),
  );
}

class _TimeEntryEditorSheet extends ConsumerStatefulWidget {
  const _TimeEntryEditorSheet({
    this.existing,
    required this.initialKind,
  });

  final TimeEntry? existing;
  final String initialKind;

  @override
  ConsumerState<_TimeEntryEditorSheet> createState() =>
      _TimeEntryEditorSheetState();
}

class _TimeEntryEditorSheetState extends ConsumerState<_TimeEntryEditorSheet> {
  /// 单行输入框与日期按钮的统一最小高度，确保并排时像素级严丝合缝对齐。
  static const double _singleLineFieldHeight = 46.0;

  late final TextEditingController _titleCtrl;
  late final TextEditingController _fromCityCtrl;
  late final TextEditingController _toCityCtrl;
  late final TextEditingController _trainNoCtrl;
  late final TextEditingController _seatNoteCtrl;
  late final TextEditingController _baseCountCtrl;
  late final TextEditingController _noteCtrl;
  late final TextEditingController _reminderMsgCtrl;
  late final TextEditingController _targetDaysCtrl;

  late String _kind;
  late String _calendarType;
  late DateTime _anchorDate;
  String? _anchorTime;
  late int _lunarYear;
  late int _lunarMonth;
  late int _lunarDay;
  late bool _lunarIsLeap;
  late String _repeatRule;
  late bool _includeStartDay;

  /// `event`（重要日子）模式下是否同步追踪第 N 天目标（如生日同步倒数出生满 10,000 天）。
  late bool _enableEventMilestone;
  DateTime? _lastMetDate;
  DateTime? _nextMeetDate;
  late List<String> _memberIds;
  late String _displayFormat;
  late bool _isPinned;
  late bool _reminderEnabled;
  late List<int> _reminderDays;
  late String _reminderTime;
  /// 当前条目已选皮肤 ID，用于在见面记录中按皮肤动态切换车次/影厅/线路等标签。
  late final String _currentSkinId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    final now = DateTime.now();
    _titleCtrl = TextEditingController(text: e?.title ?? '');
    final (initFrom, initTo) = splitRouteCities(e?.locationNote);
    _fromCityCtrl = TextEditingController(text: initFrom);
    _toCityCtrl = TextEditingController(text: initTo);
    final parsedStyle = TimeWidgetStyle.parse(e?.widgetStyleJson);
    _currentSkinId = parsedStyle.skinId;
    final ex = parsedStyle.extras;
    _trainNoCtrl = TextEditingController(text: ex.trainNo);
    _seatNoteCtrl = TextEditingController(text: ex.seatNote);
    _baseCountCtrl = TextEditingController(
      text: ex.meetingBaseCount > 0 ? ex.meetingBaseCount.toString() : '',
    );
    _noteCtrl = TextEditingController(text: ex.note);
    _reminderMsgCtrl = TextEditingController(text: ex.reminderMessage);
    _reminderEnabled = ex.reminderEnabled;
    _reminderDays = [...ex.reminderDays];
    _reminderTime = ex.reminderTime;
    _targetDaysCtrl = TextEditingController(
      text: (e?.targetDays ?? 10000).toString(),
    );

    _kind = widget.initialKind;
    _calendarType = e?.calendarType ?? 'solar';
    _anchorDate = parseIsoDate(e?.anchorDate) ?? DateTime(now.year, now.month, now.day);
    _anchorTime = e?.anchorTime;

    final lunarNow = solarToLunar(_anchorDate);
    _lunarYear = e?.lunarYear ?? lunarNow.year;
    _lunarMonth = e?.lunarMonth ?? lunarNow.month;
    _lunarDay = e?.lunarDay ?? lunarNow.day;
    _lunarIsLeap = e?.lunarIsLeap ?? false;

    _repeatRule = e?.repeatRule ?? 'none';
    _includeStartDay = e?.includeStartDay ?? (_kind != 'meeting');
    _enableEventMilestone = e?.kind == 'event' && (e?.targetDays ?? 0) > 0;
    _lastMetDate = parseIsoDate(e?.lastMetDate);
    _nextMeetDate = parseIsoDate(e?.nextMeetDate);
    _memberIds = decodeMemberIds(e?.memberIdsJson);
    _displayFormat = e?.displayFormat ?? 'days';
    _isPinned = e?.isPinned ?? false;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _fromCityCtrl.dispose();
    _toCityCtrl.dispose();
    _trainNoCtrl.dispose();
    _seatNoteCtrl.dispose();
    _baseCountCtrl.dispose();
    _noteCtrl.dispose();
    _reminderMsgCtrl.dispose();
    _targetDaysCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickReminderTime() async {
    final tod = parseTimeOfDay(_reminderTime) ?? (9, 0);
    final picked = await showPoopSheet<({int hour, int minute})>(
      context,
      builder: (_) => _PoopTimePickerSheet(
        initialHour: tod.$1,
        initialMinute: tod.$2,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _reminderTime = formatHmFromParts(picked.hour, picked.minute);
    });
  }

  Future<void> _handleToggleReminder(bool next) async {
    setState(() => _reminderEnabled = next);
    if (!next) return;
    try {
      const ch = MethodChannel('com.poopedyet.app/widget');
      final enabled = await ch.invokeMethod<bool>('isNotificationEnabled') ?? true;
      if (enabled || !mounted) return;
      await ch.invokeMethod('requestNotificationPermission');
      if (!mounted) return;
      final after = await ch.invokeMethod<bool>('isNotificationEnabled') ?? false;
      // 异步返回后若用户已快速切回关闭，不再误弹权限提示
      if (!after && mounted && _reminderEnabled) {
        showAppNotice(
          context,
          tone: AppNoticeTone.warning,
          title: '需要开启通知权限',
          subtitle: '请在系统设置中允许「屙了么」发送通知，以免错过重要日子',
        );
      }
    } catch (_) {
      // 非 Android 环境或测试环境下静默跳过
    }
  }

  Future<void> _pickAnchorDate() async {
    if (_kind == 'event') {
      final result = await showPoopDatePickerWithCalendar(
        context,
        initialDate: _anchorDate,
        bounds: PoopDateBounds.history,
        initialIsLunar: _calendarType == 'lunar',
        initialLunar: _calendarType == 'lunar'
            ? LunarDate(
                year: _lunarYear,
                month: _lunarMonth,
                day: _lunarDay,
                isLeap: _lunarIsLeap,
              )
            : null,
        title: '选择日期',
      );
      if (result == null || !mounted) return;
      setState(() {
        _calendarType = result.isLunar ? 'lunar' : 'solar';
        _anchorDate = DateTime(
          result.date.year,
          result.date.month,
          result.date.day,
        );
        _lunarYear = result.lunar.year;
        _lunarMonth = result.lunar.month;
        _lunarDay = result.lunar.day;
        _lunarIsLeap = result.lunar.isLeap;
      });
      return;
    }

    final picked = await showPoopDatePickerSheet(
      context,
      initialDate: _anchorDate,
      bounds: PoopDateBounds.history,
      title: '选择基准日期',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _anchorDate = DateTime(picked.year, picked.month, picked.day);
      final l = solarToLunar(_anchorDate);
      _lunarYear = l.year;
      _lunarMonth = l.month;
      _lunarDay = l.day;
      _lunarIsLeap = l.isLeap;
    });
  }

  Future<void> _pickAnchorTime() async {
    final tod = parseTimeOfDay(_anchorTime);
    final base = DateTime(
      _anchorDate.year,
      _anchorDate.month,
      _anchorDate.day,
      tod?.$1 ?? DateTime.now().hour,
      tod?.$2 ?? DateTime.now().minute,
    );
    // 显式透传 PoopDateBounds.history 边界，避免在时间弹窗内点击「换日期」时回落至默认近 5 年
    final picked = await pickDateTime(
      context,
      initial: base,
      bounds: PoopDateBounds.history,
    );
    if (picked == null || !mounted) return;
    setState(() {
      final pickedDate = DateTime(picked.year, picked.month, picked.day);
      if (pickedDate != _anchorDate) {
        _anchorDate = pickedDate;
        final l = solarToLunar(_anchorDate);
        _lunarYear = l.year;
        _lunarMonth = l.month;
        _lunarDay = l.day;
        _lunarIsLeap = l.isLeap;
      }
      _anchorTime = formatHm(picked);
    });
  }

  Future<void> _pickMeetDate({required bool isNext}) async {
    final base = (isNext ? _nextMeetDate : _lastMetDate) ?? DateTime.now();
    final picked = await showPoopDatePickerSheet(
      context,
      initialDate: base,
      bounds: isNext
          ? PoopDateBounds.history
          // 「上次见面」不允许选成未来日期，避免倒数未来重逢时出现语义矛盾
          : PoopDateBounds(first: DateTime(1900, 1, 1), last: DateTime.now()),
      title: isNext ? '约定下次见面日期' : '选择上次见面日期',
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isNext) {
        _nextMeetDate = DateTime(picked.year, picked.month, picked.day);
      } else {
        _lastMetDate = DateTime(picked.year, picked.month, picked.day);
      }
    });
  }

  /// 计算当前有效公历基准日（农历事件下实时反算对应公历日）。
  DateTime _effectiveAnchorDate() {
    if (_calendarType == 'lunar' && _kind == 'event') {
      final solar = lunarToSolar(
        _lunarYear,
        _lunarMonth,
        lunarDay: _lunarDay,
        isLeap: _lunarIsLeap,
      );
      if (solar != null) return solar;
    }
    return _anchorDate;
  }

  Future<void> _save({bool openStudioAfter = false}) async {
    // 防止同帧双击重复创建记录
    if (_saving) return;
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      showAppNotice(context, tone: AppNoticeTone.warning, title: '先起个名字吧');
      return;
    }
    int? targetDays;
    final needTargetDays =
        _kind == 'milestone' || (_kind == 'event' && _enableEventMilestone);
    if (needTargetDays) {
      targetDays = int.tryParse(_targetDaysCtrl.text.trim());
      if (targetDays == null || targetDays <= 0 || targetDays > 99999) {
        showAppNotice(
          context,
          tone: AppNoticeTone.warning,
          title: '请输入 1 ~ 99999 之间的目标天数',
        );
        return;
      }
    }

    // 农历模式下把选中的农历日期同步反算为对应公历 anchorDate 便于排序与兜底
    final effectiveAnchor = _effectiveAnchorDate();

    setState(() => _saving = true);
    try {
      final db = ref.read(databaseProvider);
      final defaultTemplate = defaultTemplateForKind(
        _kind,
        memberCount: _memberIds.length,
      );
      // 编辑已有条目时重新从库里读取最新行，避免停留在弹层期间伴侣同步来的票根/备注被旧快照覆盖
      final latestRow = widget.existing != null
          ? (await db.getTimeEntryById(widget.existing!.id) ?? widget.existing)
          : null;
      final rawStyle = TimeWidgetStyle.parse(
        latestRow?.widgetStyleJson,
        defaultTemplate: defaultTemplate,
      );
      final normalizedBase = normalizeTimeWidgetStyle(
        kind: _kind,
        style: widget.existing == null && _kind == 'meeting'
            ? rawStyle.copyWith(template: 'ticket', skinId: 'ticket_modern')
            : rawStyle,
        memberCount: _memberIds.length,
      );
      final mergedExtras = normalizedBase.extras.copyWith(
        note: _noteCtrl.text.trim(),
        trainNo: _trainNoCtrl.text.trim(),
        seatNote: _seatNoteCtrl.text.trim(),
        meetingBaseCount: int.tryParse(_baseCountCtrl.text.trim()) ?? 0,
        reminderEnabled: _reminderEnabled,
        reminderDays: _reminderDays.isEmpty ? const [0] : _reminderDays,
        reminderTime: _reminderTime,
        reminderMessage: _reminderMsgCtrl.text.trim(),
      );
      final existingStyle = normalizedBase.copyWith(extras: mergedExtras).toJsonString();

      final fromCity = _fromCityCtrl.text.trim();
      final toCity = _toCityCtrl.text.trim();
      final composedLocation = (fromCity.isNotEmpty && toCity.isNotEmpty)
          ? '$fromCity ⇄ $toCity'
          : (fromCity.isNotEmpty ? fromCity : (toCity.isNotEmpty ? toCity : null));

      final isLunarEvent = _kind == 'event' && _calendarType == 'lunar';
      final companion = TimeEntriesCompanion(
        id: widget.existing != null
            ? Value(widget.existing!.id)
            : const Value.absent(),
        title: Value(title),
        kind: Value(_kind),
        calendarType: Value(isLunarEvent ? 'lunar' : 'solar'),
        anchorDate: Value(formatIsoDate(effectiveAnchor)),
        anchorTime: Value(_kind == 'event' ? _anchorTime : null),
        lunarYear: Value(isLunarEvent ? _lunarYear : null),
        lunarMonth: Value(isLunarEvent ? _lunarMonth : null),
        lunarDay: Value(isLunarEvent ? _lunarDay : null),
        lunarIsLeap: Value(isLunarEvent ? _lunarIsLeap : false),
        repeatRule: Value(_kind == 'event' ? _repeatRule : 'none'),
        includeStartDay: Value(_includeStartDay),
        targetDays: Value(targetDays),
        lastMetDate: Value(
          _kind == 'meeting' && _lastMetDate != null
              ? formatIsoDate(_lastMetDate!)
              : null,
        ),
        nextMeetDate: Value(
          _kind == 'meeting' && _nextMeetDate != null
              ? formatIsoDate(_nextMeetDate!)
              : null,
        ),
        locationNote: Value(composedLocation),
        memberIdsJson: Value(
          _memberIds.isEmpty ? null : jsonEncode(_memberIds),
        ),
        displayFormat: Value(_displayFormat),
        isPinned: Value(_isPinned),
        widgetStyleJson: Value(existingStyle),
      );
      final id = await db.upsertTimeEntry(companion);
      final saved = await db.getTimeEntryById(id);
      if (!mounted) return;
      Navigator.of(context).pop(id);
      if (openStudioAfter && saved != null) {
        Navigator.of(context).push(
          smoothPageRoute(WidgetStudioPage(entry: saved)),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final existing = widget.existing;
    if (existing == null) return;
    final ok = await showPoopConfirmDialog(
      context,
      title: existing.isPinned
          ? '删除置顶主卡「${existing.title}」？'
          : '删除「${existing.title}」？',
      content: existing.isPinned
          ? '该记录当前固定在「时光手帐」顶部作为置顶主卡。删除后会一并移除顶部主卡并同步删除伴侣端记录，桌面小组件也将提示重新选择。'
          : '删除后会同步移除伴侣端记录，桌面小组件将提示重新选择。',
      confirmLabel: '确认删除',
      destructive: true,
    );
    if (ok != true || !mounted) return;
    await ref.read(databaseProvider).deleteTimeEntry(existing.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final poopers = ref.watch(activePoopersProvider).value ?? const <Pooper>[];

    // 实时预览第 N 天达成日（milestone 或重要日子开启「同时追踪第 N 天目标」时共用）
    String? milestonePreview;
    final showMilestoneControls =
        _kind == 'milestone' || (_kind == 'event' && _enableEventMilestone);
    if (showMilestoneControls) {
      final n = int.tryParse(_targetDaysCtrl.text.trim()) ?? 0;
      if (n > 0) {
        final offset = _includeStartDay ? n - 1 : n;
        final target = addCivilDays(_effectiveAnchorDate(), offset);
        final today = DateTime.now();
        final left = civilDaysBetween(
          DateTime(today.year, today.month, today.day),
          target,
        );
        milestonePreview = left > 0
            ? '达成日 ${formatIsoDate(target)} · 还剩 $left 天'
            : (left == 0
                ? '达成日 ${formatIsoDate(target)} · 就是今天'
                : '达成日 ${formatIsoDate(target)} · 已达成 ${left.abs()} 天');
      }
    }

    return SheetShell(
      title: widget.existing == null ? '记一个重要日子' : '编辑时光手帐',
      scrollable: true,
      bottomBar: Row(
        children: [
          if (widget.existing != null) ...[
            IconButton(
              icon: Icon(LucideIcons.trash2, size: 18, color: t.danger),
              tooltip: '删除',
              onPressed: _delete,
            ),
            const SizedBox(width: 4),
          ],
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              side: BorderSide(color: t.brand),
              foregroundColor: t.brandInk,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            icon: const Icon(LucideIcons.layoutGrid, size: 16),
            label: const Text(
              '小组件',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
            ),
            onPressed: _saving ? null : () => _save(openStudioAfter: true),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton(
              style: FilledButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                backgroundColor: t.brandFill,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: _saving ? null : () => _save(),
              child: Text(
                _saving ? '保存中…' : '保存',
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 三模式切换（强制全宽等分，滑块与文字严格居中对齐）
            SettingsSegmented<String>(
              expanded: true,
              options: const [
                ('重要日子', 'event'),
                ('第N天目标', 'milestone'),
                ('见面记录', 'meeting'),
              ],
              value: _kind,
              onChanged: (next) {
                HapticFeedback.selectionClick();
                setState(() {
                  _kind = next;
                  if (widget.existing == null) {
                    _includeStartDay = next != 'meeting';
                  }
                });
              },
            ),
            const SizedBox(height: 12),

            // ── 分组 1：基础信息（名称 / 票根双城出发与到达） ──
            _EditorGroupCard(
              children: [
                _FieldLabel(_kind == 'meeting' ? '见面标题' : '事件名称'),
                TextField(
                  controller: _titleCtrl,
                  maxLength: 40,
                  decoration: _inputDeco(
                    t,
                    hint: switch (_kind) {
                      'milestone' => '如：距离出生满 10,000 天',
                      'meeting' => '如：杭州西湖重逢',
                      _ => '如：我们在一起 / 她的生日',
                    },
                  ),
                  buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
                ),
                if (_kind == 'meeting') ...[
                  const SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const _FieldLabel('出发城市'),
                            TextField(
                              controller: _fromCityCtrl,
                              maxLength: 16,
                              decoration: _inputDeco(t, hint: '如 上海'),
                              buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(left: 6, right: 6, bottom: 6),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(99),
                          onTap: () {
                            HapticFeedback.selectionClick();
                            final tmp = _fromCityCtrl.text;
                            _fromCityCtrl.text = _toCityCtrl.text;
                            _toCityCtrl.text = tmp;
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
                            const _FieldLabel('到达城市'),
                            TextField(
                              controller: _toCityCtrl,
                              maxLength: 16,
                              decoration: _inputDeco(t, hint: '如 杭州'),
                              buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Builder(
                    builder: (_) {
                      // 按当前票根皮肤动态切换字段语义，让用户填写电影票/演唱会/地铁卡时一目了然
                      final (trainLabel, trainHint, seatLabel, seatHint) =
                          switch (_currentSkinId) {
                        'ticket_boarding' => (
                            '航班号（选填）',
                            '如 CA520',
                            '舱位 / 座位（选填）',
                            '如 头等舱 · 05A 靠窗',
                          ),
                        'ticket_cinema' => (
                            '影厅 / 场次（选填）',
                            '如 IMAX 520厅',
                            '座位（选填）',
                            '如 05排20座',
                          ),
                        'ticket_concert' => (
                            '巡演 / 专场（选填）',
                            '如 LIVE TOUR 520',
                            '区域 / 看台（选填）',
                            '如 VIP 内场前排',
                          ),
                        'ticket_metro' => (
                            '线路名（选填）',
                            '如 520号线',
                            '站点路线（选填）',
                            '如 心动站 → 重逢站',
                          ),
                        _ => (
                            '车次 / 航班（选填）',
                            '如 G520 / K520 / CA520',
                            '席别 / 票面寄语（选填）',
                            '如 二等座 · 靠窗',
                          ),
                      };
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _FieldLabel(trainLabel),
                                    TextField(
                                      controller: _trainNoCtrl,
                                      maxLength: 16,
                                      decoration: _inputDeco(t, hint: trainHint),
                                      buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                flex: 2,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const _FieldLabel('历史已见次数'),
                                    TextField(
                                      controller: _baseCountCtrl,
                                      keyboardType: TextInputType.number,
                                      decoration: _inputDeco(t, hint: '如 0', suffix: '次'),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          _FieldLabel(seatLabel),
                          TextField(
                            controller: _seatNoteCtrl,
                            maxLength: 32,
                            decoration: _inputDeco(t, hint: seatHint),
                            buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
                          ),
                        ],
                      );
                    },
                  ),
                ],
                const SizedBox(height: 14),
                const _FieldLabel('备注 / 心愿留言（选填）'),
                TextField(
                  controller: _noteCtrl,
                  maxLines: 2,
                  maxLength: 120,
                  decoration: _inputDeco(t, hint: '写下一句心愿、回忆或约定吧'),
                  buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
                ),
              ],
            ),
            const SizedBox(height: 10),

            // ── 分组 2：日期与规则 ──
            _EditorGroupCard(
              children: [
                if (_kind == 'event') ...[
                  const _FieldLabel('日期（点击可切换公历 / 农历）'),
                  _CardActionButton(
                    label: _calendarType == 'lunar'
                        ? '$_lunarYear年${LunarDate.monthLabel(_lunarMonth, isLeap: _lunarIsLeap)}${LunarDate.dayLabel(_lunarDay)}'
                        : formatIsoDate(_anchorDate),
                    trailingTag: _calendarType == 'lunar' ? '农历' : '公历',
                    icon: LucideIcons.calendar,
                    onTap: _pickAnchorDate,
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 6,
                          children: [
                            for (final opt in const [
                              ('不重复', 'none'),
                              ('每年', 'yearly'),
                              ('每月', 'monthly'),
                            ])
                              _MiniToggleChip(
                                label: opt.$1,
                                active: _repeatRule == opt.$2,
                                onTap: () => setState(() => _repeatRule = opt.$2),
                              ),
                          ],
                        ),
                      ),
                      _MiniToggleChip(
                        label: _anchorTime ?? '＋ 时分',
                        active: _anchorTime != null,
                        onTap: _pickAnchorTime,
                      ),
                    ],
                  ),
                ] else if (_kind == 'milestone') ...[
                  // 拆分为左右独立小标题，框内纯净展示 yyyy-MM-dd，彻底根除窄屏省略截断
                  const Row(
                    children: [
                      Expanded(child: _FieldLabel('基准日期')),
                      SizedBox(width: 10),
                      SizedBox(width: 118, child: _FieldLabel('目标天数')),
                    ],
                  ),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: _CardActionButton(
                            label: formatIsoDate(_anchorDate),
                            icon: LucideIcons.calendar,
                            onTap: _pickAnchorDate,
                          ),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(
                          width: 118,
                          child: TextField(
                            controller: _targetDaysCtrl,
                            maxLines: 1,
                            textAlignVertical: TextAlignVertical.center,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(5),
                            ],
                            style: TextStyle(
                              fontSize: 14,
                              height: 1.25,
                              fontWeight: FontWeight.w700,
                              color: t.ink,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                            onChanged: (_) => setState(() {}),
                            decoration: _inputDeco(t, hint: '目标天数', suffix: '天'),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final preset in const [100, 520, 1000, 1314, 10000])
                        _MiniToggleChip(
                          label: '$preset 天',
                          active: _targetDaysCtrl.text.trim() == '$preset',
                          onTap: () => setState(() {
                            _targetDaysCtrl.text = '$preset';
                          }),
                        ),
                    ],
                  ),
                  if (milestonePreview != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                      decoration: BoxDecoration(
                        color: t.brandSoft,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        milestonePreview,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: t.brandInk,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ] else ...[
                  const _FieldLabel('见面日期'),
                  Row(
                    children: [
                      Expanded(
                        child: _CardActionButton(
                          caption: '上次见面',
                          label: _lastMetDate != null ? formatIsoDate(_lastMetDate!) : '点击选择',
                          icon: LucideIcons.history,
                          onTap: () => _pickMeetDate(isNext: false),
                          onClear: _lastMetDate != null
                              ? () => setState(() => _lastMetDate = null)
                              : null,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _CardActionButton(
                          caption: '下次约定',
                          label: _nextMeetDate != null ? formatIsoDate(_nextMeetDate!) : '点击约定',
                          icon: LucideIcons.calendarHeart,
                          highlight: true,
                          onTap: () => _pickMeetDate(isNext: true),
                          onClear: _nextMeetDate != null
                              ? () => setState(() => _nextMeetDate = null)
                              : null,
                        ),
                      ),
                    ],
                  ),
                ],
                if (_kind == 'event') ...[
                  const SizedBox(height: 6),
                  Divider(height: 14, color: t.lineSoft),
                  _SwitchTile(
                    title: '同时追踪第 N 天目标',
                    subtitle: '如生日同步倒数出生满 10,000 天，无需建两条',
                    value: _enableEventMilestone,
                    onChanged: (v) => setState(() => _enableEventMilestone = v),
                  ),
                  if (_enableEventMilestone) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: _targetDaysCtrl,
                      maxLines: 1,
                      textAlignVertical: TextAlignVertical.center,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(5),
                      ],
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.25,
                        fontWeight: FontWeight.w700,
                        color: t.ink,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                      onChanged: (_) => setState(() {}),
                      decoration: _inputDeco(t, hint: '如 10000', suffix: '天'),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final preset in const [100, 520, 1000, 1314, 10000])
                          _MiniToggleChip(
                            label: '$preset 天',
                            active: _targetDaysCtrl.text.trim() == '$preset',
                            onTap: () => setState(() {
                              _targetDaysCtrl.text = '$preset';
                            }),
                          ),
                      ],
                    ),
                    if (milestonePreview != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                        decoration: BoxDecoration(
                          color: t.brandSoft,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          milestonePreview,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: t.brandInk,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ],
                ],
                if (_kind != 'meeting') ...[
                  const SizedBox(height: 6),
                  Divider(height: 14, color: t.lineSoft),
                  _SwitchTile(
                    title: '包含起始日（当天算第 1 天）',
                    subtitle: '恋爱天数 / 出生 10,000 天习惯开启',
                    value: _includeStartDay,
                    onChanged: (v) => setState(() => _includeStartDay = v),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),

            // ── 分组 3：展示与关联成员 ──
            _EditorGroupCard(
              children: [
                const _FieldLabel('默认展示格式（独立生效）'),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final fmt in const [
                      ('纯天数', 'days'),
                      ('年·月·天', 'ymd'),
                      ('天+小时', 'dh'),
                    ])
                      _MiniToggleChip(
                        label: fmt.$1,
                        active: _displayFormat == fmt.$2,
                        onTap: () => setState(() => _displayFormat = fmt.$2),
                      ),
                  ],
                ),
                if (poopers.isNotEmpty) ...[
                  Divider(height: 18, color: t.lineSoft),
                  const _FieldLabel('关联成员（最多 2 位，相恋卡展示双头像）'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final p in poopers)
                        GestureDetector(
                          onTap: () {
                            setState(() {
                              if (_memberIds.contains(p.id)) {
                                _memberIds = _memberIds.where((id) => id != p.id).toList();
                              } else if (_memberIds.length < 2) {
                                _memberIds = [..._memberIds, p.id];
                              } else {
                                _memberIds = [_memberIds.last, p.id];
                              }
                            });
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: _memberIds.contains(p.id) ? t.brandSoft : t.paper,
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(
                                color: _memberIds.contains(p.id) ? t.brand : t.line,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                PooperAvatar(pooper: p, size: 18),
                                const SizedBox(width: 6),
                                Text(
                                  p.name,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: _memberIds.contains(p.id) ? t.brandInk : t.ink2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),

            // ── 分组 4：独立本地提醒设置 ──
            _EditorGroupCard(
              children: [
                _SwitchTile(
                  title: '开启本地提醒通知',
                  subtitle: '到达提前天数时按指定时间推送暖心提醒',
                  value: _reminderEnabled,
                  onChanged: _handleToggleReminder,
                ),
                if (_reminderEnabled) ...[
                  Divider(height: 14, color: t.lineSoft),
                  const _FieldLabel('提前提醒天数（可多选）'),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final opt in const [
                        (0, '当天'),
                        (1, '提前1天'),
                        (3, '提前3天'),
                        (7, '提前7天'),
                        (30, '提前30天'),
                      ])
                        _MiniToggleChip(
                          label: opt.$2,
                          active: _reminderDays.contains(opt.$1),
                          onTap: () {
                            setState(() {
                              if (_reminderDays.contains(opt.$1)) {
                                if (_reminderDays.length > 1) {
                                  _reminderDays = _reminderDays.where((d) => d != opt.$1).toList();
                                }
                              } else {
                                _reminderDays = [..._reminderDays, opt.$1]..sort();
                              }
                            });
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _CardActionButton(
                          label: '提醒时间 $_reminderTime',
                          icon: LucideIcons.clock,
                          onTap: _pickReminderTime,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _reminderMsgCtrl,
                    maxLength: 60,
                    decoration: _inputDeco(t, hint: '自定义提醒文案（留空则自动生成）'),
                    buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration _inputDeco(PoopTokens t, {required String hint, String? suffix}) {
    return InputDecoration(
      hintText: hint,
      suffixText: suffix,
      suffixStyle: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: t.ink3,
      ),
      isDense: true,
      constraints: const BoxConstraints(minHeight: _singleLineFieldHeight),
      filled: true,
      fillColor: t.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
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
}

class _EditorGroupCard extends StatelessWidget {
  const _EditorGroupCard({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: t.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          color: context.tokens.ink2,
        ),
      ),
    );
  }
}

class _CardActionButton extends StatelessWidget {
  const _CardActionButton({
    required this.label,
    required this.icon,
    required this.onTap,
    this.caption,
    this.trailingTag,
    this.onClear,
    this.highlight = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final String? caption;

  /// 单行按钮右侧轻量历法/状态徽章（如「公历」「农历」）。
  final String? trailingTag;
  final VoidCallback? onClear;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    if (caption != null) {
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
                      caption!,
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
                        child: Icon(LucideIcons.x, size: 13, color: t.ink3),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                label,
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
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        constraints: const BoxConstraints(
          minHeight: _TimeEntryEditorSheetState._singleLineFieldHeight,
        ),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: highlight ? t.brandSoft : t.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: highlight ? t.brand : t.line),
        ),
        child: Row(
          children: [
            Icon(icon, size: 15, color: highlight ? t.brandInk : t.ink2),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: highlight ? t.brandInk : t.ink,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            if (trailingTag != null) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: t.brandSoft,
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: t.brand.withValues(alpha: 0.4)),
                ),
                child: Text(
                  trailingTag!,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: t.brandInk,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MiniToggleChip extends StatelessWidget {
  const _MiniToggleChip({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(99),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: active ? t.brandSoft : t.surface,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: active ? t.brand : t.line),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: active ? t.brandInk : t.ink2,
          ),
        ),
      ),
    );
  }
}

class _SwitchTile extends StatelessWidget {
  const _SwitchTile({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: t.ink)),
                Text(subtitle, style: TextStyle(fontSize: 11, color: t.ink3)),
              ],
            ),
          ),
          Switch.adaptive(
            value: value,
            activeTrackColor: t.brandFill,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

/// 手帐风时/分双列滚轮时间选择器（统一复用 `showPoopSheet` + `SheetShell`）。
class _PoopTimePickerSheet extends StatefulWidget {
  const _PoopTimePickerSheet({
    required this.initialHour,
    required this.initialMinute,
  });

  final int initialHour;
  final int initialMinute;

  @override
  State<_PoopTimePickerSheet> createState() => _PoopTimePickerSheetState();
}

class _PoopTimePickerSheetState extends State<_PoopTimePickerSheet> {
  late int _hour;
  late int _minute;
  late final FixedExtentScrollController _hourCtrl;
  late final FixedExtentScrollController _minuteCtrl;

  @override
  void initState() {
    super.initState();
    _hour = widget.initialHour.clamp(0, 23);
    _minute = widget.initialMinute.clamp(0, 59);
    _hourCtrl = FixedExtentScrollController(initialItem: _hour);
    _minuteCtrl = FixedExtentScrollController(initialItem: _minute);
  }

  @override
  void dispose() {
    _hourCtrl.dispose();
    _minuteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return SheetShell(
      title: '选择提醒时间',
      subtitle: formatHmFromParts(_hour, _minute),
      bottomBar: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton(
              style: FilledButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                backgroundColor: t.brandFill,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.of(context).pop((
                hour: _hour,
                minute: _minute,
              )),
              child: const Text('确定'),
            ),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: SizedBox(
          height: 170,
          child: Row(
            children: [
              Expanded(
                child: ListWheelScrollView.useDelegate(
                  controller: _hourCtrl,
                  itemExtent: 38,
                  physics: const FixedExtentScrollPhysics(),
                  onSelectedItemChanged: (idx) => setState(() => _hour = idx),
                  childDelegate: ListWheelChildBuilderDelegate(
                    childCount: 24,
                    builder: (_, i) => Center(
                      child: Text(
                        '${pad2(i)} 时',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: i == _hour ? FontWeight.w800 : FontWeight.w500,
                          color: i == _hour ? t.brandInk : t.ink2,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Text(
                ':',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: t.brandInk,
                ),
              ),
              Expanded(
                child: ListWheelScrollView.useDelegate(
                  controller: _minuteCtrl,
                  itemExtent: 38,
                  physics: const FixedExtentScrollPhysics(),
                  onSelectedItemChanged: (idx) => setState(() => _minute = idx),
                  childDelegate: ListWheelChildBuilderDelegate(
                    childCount: 60,
                    builder: (_, i) => Center(
                      child: Text(
                        '${pad2(i)} 分',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: i == _minute ? FontWeight.w800 : FontWeight.w500,
                          color: i == _minute ? t.brandInk : t.ink2,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
