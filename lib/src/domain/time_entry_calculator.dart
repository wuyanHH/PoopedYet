import 'dart:convert';

import '../calendar/lunar_calendar.dart';
import '../core/format.dart';
import '../data/database.dart';
import 'time_skins.g.dart';

export 'time_skins.g.dart'
    show
        TimeSkinMeta,
        TimeSkinPalette,
        kAllTimeSkins,
        kGeneralTimeWidgetSkins,
        kJournalExclusiveSkins,
        kLoveExclusiveSkins,
        kMilestoneExclusiveSkins,
        kSkinJournalCalendarLightPalette,
        kSkinLoveLetterLightPalette,
        kSkinLoveVinylLightPalette,
        kSkinMilestoneOdometerLightPalette,
        kSpecialArtTimeWidgetSkins,
        kTicketExclusiveSkins,
        kTimeSkinById,
        isSpecialArtTimeSkin,
        timeSkinLabel,
        timeSkinPalette;

/// 时光条目的方向状态。
enum TimeDirection {
  /// 已经过去（正数）。
  past,

  /// 就是今天。
  today,

  /// 尚未到来（倒数）。
  future,
}

/// 单张见面历史票根记录（收拢于 `widgetStyleJson['extras']['meetingHistory']`，零迁移全同步）。
class MeetingTicketRecord {
  const MeetingTicketRecord({
    required this.id,
    required this.dateIso,
    this.fromCity = '',
    this.toCity = '',
    this.trainNo = '',
    this.memo = '',
  });

  final String id;
  final String dateIso;
  final String fromCity;
  final String toCity;
  final String trainNo;
  final String memo;

  Map<String, dynamic> toJson() => {
        'id': id,
        'dateIso': dateIso,
        if (fromCity.isNotEmpty) 'fromCity': fromCity,
        if (toCity.isNotEmpty) 'toCity': toCity,
        if (trainNo.isNotEmpty) 'trainNo': trainNo,
        if (memo.isNotEmpty) 'memo': memo,
      };

  factory MeetingTicketRecord.fromJson(Map<String, dynamic> json) {
    return MeetingTicketRecord(
      id: (json['id'] as String?) ?? '',
      dateIso: (json['dateIso'] as String?) ?? '',
      fromCity: (json['fromCity'] as String?) ?? '',
      toCity: (json['toCity'] as String?) ?? '',
      trainNo: (json['trainNo'] as String?) ?? '',
      memo: (json['memo'] as String?) ?? '',
    );
  }
}

/// 时光手帐扩展属性（收拢于 `widgetStyleJson['extras']`，零数据库迁移、天然跨端同步）。
class TimeEntryExtras {
  const TimeEntryExtras({
    this.note = '',
    this.trainNo = '',
    this.seatNote = '',
    this.reminderEnabled = false,
    this.reminderDays = const [0, 1],
    this.reminderTime = '09:00',
    this.reminderMessage = '',
    this.meetingBaseCount = 0,
    this.meetingHistory = const [],
    this.skinAutoDark = false,
    this.scrimAuto = false,
    this.seasonalAuto = false,
    this.density = 'standard',
  });

  /// 备注 / 心愿留言。
  final String note;

  /// 见面票根自定义车次 / 航班号（如 `G1314`、`MU520`）。
  final String trainNo;

  /// 见面票根自定义席别 / 寄语（如 `二等座 · 靠窗`）。
  final String seatNote;

  /// 是否开启本地提醒。
  final bool reminderEnabled;

  /// 提前提醒天数列表（`0` = 当天，`1` = 提前 1 天，...）。
  final List<int> reminderDays;

  /// 提醒时间（`HH:mm`）。
  final String reminderTime;

  /// 自定义提醒文案（为空时自动生成暖心默认文案）。
  final String reminderMessage;

  /// 历史已见面次数起点（兼容从其他软件迁移的老情侣）。
  final int meetingBaseCount;

  /// 归档的历史见面票根列表（按时间倒序，最新在前）。
  final List<MeetingTicketRecord> meetingHistory;

  /// 是否允许通用皮肤（paper / rose / matcha / glass）随系统深色模式自动切深色色板。
  final bool skinAutoDark;

  /// 是否按裁剪后照片亮度自动计算暗角遮罩强度（`clamp(0.25 + 0.5*L, 0.25, 0.75)`）。
  final bool scrimAuto;

  /// 是否在节日/季节窗口内自动覆盖展示对应限定皮肤。
  final bool seasonalAuto;

  /// 小组件信息密度：`compact` | `standard` | `large`。
  final String density;

  /// 累计见面总次数 = 起点 + 已归档票根数。
  int get totalMeetingCount => meetingBaseCount + meetingHistory.length;

  TimeEntryExtras copyWith({
    String? note,
    String? trainNo,
    String? seatNote,
    bool? reminderEnabled,
    List<int>? reminderDays,
    String? reminderTime,
    String? reminderMessage,
    int? meetingBaseCount,
    List<MeetingTicketRecord>? meetingHistory,
    bool? skinAutoDark,
    bool? scrimAuto,
    bool? seasonalAuto,
    String? density,
  }) {
    return TimeEntryExtras(
      note: note ?? this.note,
      trainNo: trainNo ?? this.trainNo,
      seatNote: seatNote ?? this.seatNote,
      reminderEnabled: reminderEnabled ?? this.reminderEnabled,
      reminderDays: reminderDays ?? this.reminderDays,
      reminderTime: reminderTime ?? this.reminderTime,
      reminderMessage: reminderMessage ?? this.reminderMessage,
      meetingBaseCount: meetingBaseCount ?? this.meetingBaseCount,
      meetingHistory: meetingHistory ?? this.meetingHistory,
      skinAutoDark: skinAutoDark ?? this.skinAutoDark,
      scrimAuto: scrimAuto ?? this.scrimAuto,
      seasonalAuto: seasonalAuto ?? this.seasonalAuto,
      density: density ?? this.density,
    );
  }

  Map<String, dynamic> toJson() => {
        if (note.isNotEmpty) 'note': note,
        if (trainNo.isNotEmpty) 'trainNo': trainNo,
        if (seatNote.isNotEmpty) 'seatNote': seatNote,
        if (reminderEnabled) 'reminderEnabled': true,
        if (reminderDays.isNotEmpty) 'reminderDays': reminderDays,
        if (reminderTime != '09:00') 'reminderTime': reminderTime,
        if (reminderMessage.isNotEmpty) 'reminderMessage': reminderMessage,
        if (meetingBaseCount > 0) 'meetingBaseCount': meetingBaseCount,
        if (meetingHistory.isNotEmpty)
          'meetingHistory': meetingHistory.map((e) => e.toJson()).toList(),
        if (skinAutoDark) 'skinAutoDark': true,
        if (scrimAuto) 'scrimAuto': true,
        if (seasonalAuto) 'seasonalAuto': true,
        if (density != 'standard') 'density': density,
      };

  factory TimeEntryExtras.fromJson(Map<String, dynamic> json) {
    final daysRaw = json['reminderDays'];
    final days = daysRaw is List
        ? daysRaw.whereType<num>().map((e) => e.toInt()).where((d) => d >= 0).toList()
        : const [0, 1];
    final histRaw = json['meetingHistory'];
    final hist = histRaw is List
        ? histRaw
            .whereType<Map<String, dynamic>>()
            .map(MeetingTicketRecord.fromJson)
            .toList()
        : const <MeetingTicketRecord>[];
    final rawDensity = (json['density'] as String?) ?? 'standard';
    final safeDensity =
        (rawDensity == 'compact' || rawDensity == 'large') ? rawDensity : 'standard';
    return TimeEntryExtras(
      note: (json['note'] as String?) ?? '',
      trainNo: (json['trainNo'] as String?) ?? '',
      seatNote: (json['seatNote'] as String?) ?? '',
      reminderEnabled: json['reminderEnabled'] == true,
      reminderDays: days.isEmpty ? const [0] : days,
      reminderTime: (json['reminderTime'] as String?) ?? '09:00',
      reminderMessage: (json['reminderMessage'] as String?) ?? '',
      meetingBaseCount: ((json['meetingBaseCount'] as num?)?.toInt() ?? 0).clamp(0, 99999),
      meetingHistory: hist,
      skinAutoDark: json['skinAutoDark'] == true,
      scrimAuto: json['scrimAuto'] == true,
      seasonalAuto: json['seasonalAuto'] == true,
      density: safeDensity,
    );
  }
}

/// 桌面小组件装扮配置（可随 `time_entries.widgetStyleJson` 云同步）。
class TimeWidgetStyle {
  const TimeWidgetStyle({
    this.template = 'journal',
    this.skinId = 'follow_app',
    this.bgMediaHash,
    this.bgCropRect,
    this.bgCropRectSquare,
    this.scrimOpacity = 0.45,
    this.extras = const TimeEntryExtras(),
  });

  /// 模板：`love` | `journal` | `milestone` | `ticket`。
  final String template;

  /// 皮肤：`follow_app` | `paper` | `rose` | `matcha` | `starry` | `glass` | `photo`
  /// | `love_letter` | `love_vinyl` | `journal_calendar` | `milestone_odometer`
  /// | `ticket_vintage` | `ticket_modern` | `ticket_boarding`。
  final String skinId;

  /// 无损原图 SHA-256 哈希。
  final String? bgMediaHash;

  /// 4×2 宽卡归一化裁剪矩形 `[left, top, right, bottom]`，取值 `0.0 ~ 1.0`。
  final List<double>? bgCropRect;

  /// 2×2 方卡归一化裁剪矩形 `[left, top, right, bottom]`，取值 `0.0 ~ 1.0`（缺失时回落 `bgCropRect`）。
  final List<double>? bgCropRectSquare;

  /// 照片底图文字可读性暗角遮罩不透明度（`0.0 ~ 0.85`）。
  final double scrimOpacity;

  /// 扩展属性（备注 / 自定义车次 / 独立精准提醒 / 见面票根历史）。
  final TimeEntryExtras extras;

  TimeWidgetStyle copyWith({
    String? template,
    String? skinId,
    String? bgMediaHash,
    bool clearBgMedia = false,
    List<double>? bgCropRect,
    bool clearBgCropRect = false,
    List<double>? bgCropRectSquare,
    bool clearBgCropRectSquare = false,
    double? scrimOpacity,
    TimeEntryExtras? extras,
  }) {
    return TimeWidgetStyle(
      template: template ?? this.template,
      skinId: skinId ?? this.skinId,
      bgMediaHash: clearBgMedia ? null : (bgMediaHash ?? this.bgMediaHash),
      bgCropRect: clearBgCropRect ? null : (bgCropRect ?? this.bgCropRect),
      bgCropRectSquare: clearBgCropRectSquare
          ? null
          : (bgCropRectSquare ?? this.bgCropRectSquare),
      scrimOpacity: scrimOpacity ?? this.scrimOpacity,
      extras: extras ?? this.extras,
    );
  }

  Map<String, dynamic> toJson() {
    final extrasJson = extras.toJson();
    return {
      'template': template,
      'skinId': skinId,
      if (bgMediaHash != null && bgMediaHash!.isNotEmpty)
        'bgMediaHash': bgMediaHash,
      if (bgCropRect != null && bgCropRect!.length == 4)
        'bgCropRect': bgCropRect,
      if (bgCropRectSquare != null && bgCropRectSquare!.length == 4)
        'bgCropRectSquare': bgCropRectSquare,
      'scrimOpacity': scrimOpacity,
      if (extrasJson.isNotEmpty) 'extras': extrasJson,
    };
  }

  String toJsonString() => jsonEncode(toJson());

  factory TimeWidgetStyle.fromJson(Map<String, dynamic> json) {
    final cropRaw = json['bgCropRect'];
    List<double>? crop;
    if (cropRaw is List && cropRaw.length == 4) {
      crop = cropRaw.map((e) => (e as num).toDouble().clamp(0.0, 1.0)).toList();
    }
    final cropSqRaw = json['bgCropRectSquare'];
    List<double>? cropSq;
    if (cropSqRaw is List && cropSqRaw.length == 4) {
      cropSq =
          cropSqRaw.map((e) => (e as num).toDouble().clamp(0.0, 1.0)).toList();
    }
    final extrasRaw = json['extras'];
    final extras = extrasRaw is Map<String, dynamic>
        ? TimeEntryExtras.fromJson(extrasRaw)
        : const TimeEntryExtras();
    return TimeWidgetStyle(
      template: (json['template'] as String?) ?? 'journal',
      skinId: (json['skinId'] as String?) ?? 'follow_app',
      bgMediaHash: json['bgMediaHash'] as String?,
      bgCropRect: crop,
      bgCropRectSquare: cropSq,
      scrimOpacity:
          ((json['scrimOpacity'] as num?)?.toDouble() ?? 0.45).clamp(0.0, 0.85),
      extras: extras,
    );
  }

  factory TimeWidgetStyle.parse(String? raw, {String defaultTemplate = 'journal'}) {
    if (raw == null || raw.isEmpty) {
      return TimeWidgetStyle(template: defaultTemplate);
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return TimeWidgetStyle.fromJson(decoded);
      }
    } catch (_) {}
    return TimeWidgetStyle(template: defaultTemplate);
  }
}

/// 全部桌面小组件槽位模板 ID。
const List<String> kAllTimeWidgetTemplates = [
  'love',
  'journal',
  'milestone',
  'ticket',
];

/// 默认自动里程碑阶梯档位（当条目未显式设置 `targetDays` 或 `autoMilestonesJson` 时使用）。
const List<int> kDefaultAutoMilestonePresets = [
  100,
  200,
  300,
  520,
  600,
  1000,
  1314,
  2000,
  3000,
  5000,
  10000,
];

/// 指定日子类型允许选用的主题模板列表。
List<String> allowedTemplatesForKind(String kind) => switch (kind) {
      'milestone' => const ['milestone', 'journal'],
      'meeting' => const ['ticket'],
      _ => const ['love', 'journal', 'milestone'],
    };

/// 指定日子类型的默认主题模板。
String defaultTemplateForKind(String kind, {int memberCount = 0}) => switch (kind) {
      'milestone' => 'milestone',
      'meeting' => 'ticket',
      _ => memberCount >= 2 ? 'love' : 'journal',
    };

/// 指定桌面小组件槽位模板允许绑定的日子类型集合。
List<String> allowedKindsForTemplate(String template) => switch (template) {
      'love' => const ['event'],
      'milestone' => const ['event', 'milestone'],
      'ticket' => const ['meeting'],
      _ => const ['event', 'milestone'],
    };

/// 是否支持小组件实例级的独立目标天数覆盖（仅 `milestone` 里程碑进度卡生效）。
bool supportsTargetDaysOverrideForTemplate(String template) =>
    template == 'milestone';

/// 指定模板允许选用的皮肤列表（各模板专属皮肤置顶推荐，严格隔离避免跨模板错配）。
List<String> allowedSkinsForTemplate(String template) =>
    generatedAllowedSkinsForTemplate(template);

/// 指定模板的默认兜底皮肤。
String defaultSkinForTemplate(String template) =>
    template == 'ticket' ? 'ticket_modern' : 'follow_app';

/// 是否支持独立的 `days / ymd / dh` 展示格式切换（仅 `love` 与 `journal` 生效）。
bool supportsDisplayFormatForTemplate(String template) =>
    template == 'love' || template == 'journal';

/// 规范化装扮配置：保证 `template` 与 `skinId` 严格符合「日子类型 ↔ 模板 ↔ 专属皮肤」契约，
/// 旧脏数据自动回落至合法默认值，同时完整保留 `extras`、`bgMediaHash`、`bgCropRect` 与 `scrimOpacity`。
TimeWidgetStyle normalizeTimeWidgetStyle({
  required String kind,
  required TimeWidgetStyle style,
  int memberCount = 0,
}) {
  final allowedTemplates = allowedTemplatesForKind(kind);
  final nextTemplate = allowedTemplates.contains(style.template)
      ? style.template
      : defaultTemplateForKind(kind, memberCount: memberCount);
  final allowedSkins = allowedSkinsForTemplate(nextTemplate);
  final nextSkin = allowedSkins.contains(style.skinId)
      ? style.skinId
      : defaultSkinForTemplate(nextTemplate);
  if (nextTemplate == style.template && nextSkin == style.skinId) {
    return style;
  }
  return style.copyWith(template: nextTemplate, skinId: nextSkin);
}

/// 一条时光手帐计算后的不可变展示快照。
class TimeEntryComputation {
  const TimeEntryComputation({
    required this.direction,
    required this.primaryDays,
    required this.directionLabel,
    required this.years,
    required this.months,
    required this.days,
    this.dhDays,
    this.hours,
    this.targetDate,
    this.anchorDateParsed,
    this.elapsedDays,
    this.progressRatio,
    this.nextMilestoneLabel,
    this.nextMilestoneTarget,
    this.nextMilestoneLeft,
    this.nextMilestoneDate,
    this.nextMilestoneProgress,
    this.lastMetDaysAgo,
    this.upcomingTargetIsoDates = const [],
  });

  final TimeDirection direction;

  /// 大号主数字（天数绝对值，已按 `includeStartDay` 口径计算）。
  final int primaryDays;

  /// 短标签：「已过去」「就是今天」「还有」「还剩」「已超」等。
  final String directionLabel;

  /// 精确拆分年 / 月 / 日（用于 `ymd` 格式）。
  final int years;
  final int months;
  final int days;

  /// 按真实时刻差值拆解出的整数天数（仅 `anchorTime != null` 时有值，用于 `dh` 格式跨日借位）。
  final int? dhDays;

  /// 可选小时数（仅 `anchorTime != null` 时有值，用于 `dh` 格式）。
  final int? hours;

  /// 当前生效的目标公历日期（循环事件为下次发生日，milestone 为达成日，meeting 为下次见面日）。
  final DateTime? targetDate;

  /// 原始基准公历日期（milestone 的出生日、event 的起始日）。
  final DateTime? anchorDateParsed;

  /// milestone 模式：已走过天数。
  final int? elapsedDays;

  /// milestone 模式：进度 `0.0 ~ 1.0`。
  final double? progressRatio;

  /// 下一个百天/520/1000/周年里程碑预告文案（如「距 600 天还有 80 天」）。
  final String? nextMilestoneLabel;

  /// 过去正数 event 的下一个阶梯里程碑目标天数（如 300 / 520 / 600）。
  final int? nextMilestoneTarget;

  /// 距离下一个阶梯里程碑还剩天数。
  final int? nextMilestoneLeft;

  /// 下一个阶梯里程碑达成公历日期。
  final DateTime? nextMilestoneDate;

  /// 当前处于上一里程碑至下一里程碑之间的阶段进度（`0.0 ~ 1.0`）。
  final double? nextMilestoneProgress;

  /// meeting 模式：上次见面距今天数。
  final int? lastMetDaysAgo;

  /// 预计算未来 5 年的公历触发日（`yyyy-MM-dd`），供离线 Android 桌面小组件零点精准跳变。
  final List<String> upcomingTargetIsoDates;
}

/// 格式化无时区纯日期为 `yyyy-MM-dd`。
String formatIsoDate(DateTime d) => formatYmd(d);

/// 解析 `yyyy-MM-dd` 为本地纯日期（忽略时间与时区）。
DateTime? parseIsoDate(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  final parts = raw.split('-');
  if (parts.length != 3) return null;
  final y = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  final d = int.tryParse(parts[2]);
  if (y == null || m == null || d == null) return null;
  if (m < 1 || m > 12 || d < 1 || d > 31) return null;
  final parsed = DateTime(y, m, d);
  // `DateTime` 构造会把 2026-02-31 静默进位成 2026-03-03；
  // 这里回读年/月/日，不一致即视为非法日期并返回 null（B7）。
  if (parsed.year != y || parsed.month != m || parsed.day != d) return null;
  return parsed;
}

/// 解析 `HH:mm`。
(int hour, int minute)? parseTimeOfDay(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  final parts = raw.split(':');
  if (parts.length < 2) return null;
  final h = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) return null;
  return (h, m);
}

/// 以 UTC 纯日做整数天数差 `b - a`，彻底免疫夏令时 23h/25h 偏移。
int civilDaysBetween(DateTime a, DateTime b) {
  final ua = DateTime.utc(a.year, a.month, a.day);
  final ub = DateTime.utc(b.year, b.month, b.day);
  return ub.difference(ua).inDays;
}

/// 给纯日期增加整数天（通过 UTC 构造避免夏令时）。
DateTime addCivilDays(DateTime d, int delta) {
  final u = DateTime.utc(d.year, d.month, d.day).add(Duration(days: delta));
  return DateTime(u.year, u.month, u.day);
}

/// 拆分两个纯日期之间的年、月、日（总是返回非负值）。
(int years, int months, int days) _ymdDiff(DateTime a, DateTime b) {
  var start = DateTime(a.year, a.month, a.day);
  var end = DateTime(b.year, b.month, b.day);
  if (start.isAfter(end)) {
    final tmp = start;
    start = end;
    end = tmp;
  }
  var years = end.year - start.year;
  var months = end.month - start.month;
  var days = end.day - start.day;
  if (days < 0) {
    months -= 1;
    final prevMonthLastDay = DateTime(end.year, end.month, 0).day;
    days += prevMonthLastDay;
  }
  if (months < 0) {
    years -= 1;
    months += 12;
  }
  return (years, months, days);
}

/// 按真实本地时刻差值拆解「天 + 小时」，避免跨日未借位多算 24 小时。
({int dhDays, int hours})? _computeExactDh(
  DateTime targetDay,
  (int hour, int minute)? tod,
  DateTime current, {
  required bool isFuture,
}) {
  if (tod == null) return null;
  final anchorDt = DateTime(
    targetDay.year,
    targetDay.month,
    targetDay.day,
    tod.$1,
    tod.$2,
  );
  final rawMin = isFuture
      ? anchorDt.difference(current).inMinutes
      : current.difference(anchorDt).inMinutes;
  final safeMin = rawMin < 0 ? rawMin.abs() : rawMin;
  return (
    dhDays: safeMin ~/ 1440,
    hours: (safeMin % 1440) ~/ 60,
  );
}

/// 格式化精确的 `天 + 小时` 文案（未设置时分时返回 null）。
String? formatDhText(TimeEntryComputation comp) {
  if (comp.hours == null) return null;
  return '${comp.dhDays ?? comp.primaryDays}天 ${comp.hours}小时';
}

/// 解析 JSON 字符串数组为整数列表。
List<int> decodeIntList(String? raw) {
  if (raw == null || raw.isEmpty) return const [];
  try {
    final decoded = jsonDecode(raw);
    if (decoded is List) {
      return decoded.whereType<num>().map((e) => e.toInt()).toList();
    }
  } catch (_) {}
  return const [];
}

/// 默认「第 N 天」里程碑阶梯（含起点 0），与 Kotlin `TimeLiveMetrics.parseMilestonePresets` 的默认值一致。
const List<int> _kDefaultMilestoneLadderWithZero = [
  0,
  100,
  200,
  300,
  520,
  600,
  1000,
  1314,
  2000,
  3000,
  5000,
  10000,
];

/// 解析条目自定义里程碑阶梯，返回「含 0 起点、升序去重」的列表。
///
/// 口径与 Android 原生 `TimeLiveMetrics.parseMilestonePresets` 严格一致（A7）：
/// - 先过滤掉所有 `<= 0` 的值（`[0]`、`[-5]` 视为无有效自定义档位）；
/// - 过滤后为空（含空数组、非法 JSON、空串）一律回退默认阶梯，
///   避免 Dart 端出现「仅 0 档」导致里程碑目标/进度与桌面小组件分叉。
List<int> resolveMilestoneLadderWithZero(String? autoMilestonesJson) {
  final positives = decodeIntList(autoMilestonesJson).where((v) => v > 0);
  if (positives.isEmpty) return _kDefaultMilestoneLadderWithZero;
  return ({0, ...positives}.toList()..sort());
}

/// 解析 JSON 字符串数组为字符串列表。
List<String> decodeMemberIds(String? raw) {
  if (raw == null || raw.isEmpty) return const [];
  try {
    final decoded = jsonDecode(raw);
    if (decoded is List) {
      return decoded.whereType<String>().toList();
    }
  } catch (_) {}
  return const [];
}

/// 解析条目在「里程碑视角」下的最终目标天数（单一真理源，与 Android 原生端 100% 同构）。
///
/// 优先级：小组件实例覆写 `targetDaysOverride` > 条目自身 `targetDays` > 自动阶梯下一档。
int resolveMilestoneTargetDays(
  TimeEntry entry, {
  DateTime? now,
  int? targetDaysOverride,
}) {
  if (targetDaysOverride != null && targetDaysOverride > 0) {
    return targetDaysOverride.clamp(1, 365000);
  }
  if (entry.targetDays != null && entry.targetDays! > 0) {
    return entry.targetDays!.clamp(1, 365000);
  }
  final current = now ?? DateTime.now();
  final today = DateTime(current.year, current.month, current.day);
  final anchor = parseIsoDate(entry.anchorDate) ?? today;
  final elapsedRaw =
      civilDaysBetween(anchor, today) + (entry.includeStartDay ? 1 : 0);

  final customPresets = decodeIntList(entry.autoMilestonesJson)
      .where((p) => p > 0)
      .toSet()
      .toList()
    ..sort();
  final presets = customPresets.isNotEmpty
      ? customPresets
      : kDefaultAutoMilestonePresets;

  if (elapsedRaw <= 0) {
    return presets.first;
  }
  final nextIdx = presets.indexWhere((p) => p > elapsedRaw);
  if (nextIdx >= 0) {
    return presets[nextIdx];
  }
  return ((elapsedRaw ~/ 1000) + 1) * 1000;
}

/// 按「第 N 天里程碑进度」视角计算任意条目（支持 `event` 与 `milestone`，忽略 `repeatRule`）。
///
/// 例如同一条「我的生日（2001-01-15，农历每年循环）」：
/// - 走 `computeTimeEntry` 得到下次生日倒计时；
/// - 走 `computeMilestoneView` 得到出生满 10,000 天（或小组件独立指定的 30,000 天）进度。
TimeEntryComputation computeMilestoneView(
  TimeEntry entry, {
  DateTime? now,
  int? targetDaysOverride,
}) {
  final current = now ?? DateTime.now();
  final today = DateTime(current.year, current.month, current.day);
  final anchor = parseIsoDate(entry.anchorDate) ?? today;
  final targetDays = resolveMilestoneTargetDays(
    entry,
    now: current,
    targetDaysOverride: targetDaysOverride,
  );
  // 含起始日：第 1 天即基准日当天，故第 N 天 = anchor + (N - 1)
  final offset = entry.includeStartDay ? targetDays - 1 : targetDays;
  final targetDate = addCivilDays(anchor, offset);
  final elapsedRaw =
      civilDaysBetween(anchor, today) + (entry.includeStartDay ? 1 : 0);
  final elapsed = elapsedRaw.clamp(0, targetDays);
  final remaining = civilDaysBetween(today, targetDate);
  final ratio = (elapsedRaw / targetDays).clamp(0.0, 1.0);
  final (y, m, d) = _ymdDiff(today, targetDate);

  final TimeDirection dir;
  final String label;
  if (remaining > 0) {
    dir = TimeDirection.future;
    label = '还剩';
  } else if (remaining == 0) {
    dir = TimeDirection.today;
    label = '就是今天';
  } else {
    dir = TimeDirection.past;
    label = '已达成';
  }

  return TimeEntryComputation(
    direction: dir,
    primaryDays: remaining.abs(),
    directionLabel: label,
    years: y,
    months: m,
    days: d,
    targetDate: targetDate,
    anchorDateParsed: anchor,
    elapsedDays: elapsed,
    progressRatio: ratio,
    nextMilestoneTarget: targetDays,
    nextMilestoneLeft: remaining > 0 ? remaining : 0,
    nextMilestoneDate: targetDate,
    nextMilestoneProgress: ratio,
    upcomingTargetIsoDates: [formatIsoDate(targetDate)],
  );
}

/// 计算单条时光手帐的全部展示数据。
TimeEntryComputation computeTimeEntry(TimeEntry entry, {DateTime? now}) {
  final current = now ?? DateTime.now();
  final today = DateTime(current.year, current.month, current.day);
  final anchor = parseIsoDate(entry.anchorDate) ?? today;

  // 1) 见面记录模式
  if (entry.kind == 'meeting') {
    final lastMet = parseIsoDate(entry.lastMetDate);
    final nextMeet = parseIsoDate(entry.nextMeetDate);
    final rawAgo = lastMet == null ? null : civilDaysBetween(lastMet, today);
    final lastMetDaysAgo = (rawAgo != null && rawAgo >= 0) ? rawAgo : null;

    if (nextMeet != null) {
      final diff = civilDaysBetween(today, nextMeet);
      final (y, m, d) = _ymdDiff(today, nextMeet);
      if (diff > 0) {
        return TimeEntryComputation(
          direction: TimeDirection.future,
          primaryDays: diff,
          directionLabel: '距离重逢',
          years: y,
          months: m,
          days: d,
          targetDate: nextMeet,
          anchorDateParsed: lastMet ?? anchor,
          lastMetDaysAgo: lastMetDaysAgo,
          upcomingTargetIsoDates: [formatIsoDate(nextMeet)],
        );
      } else if (diff == 0) {
        return TimeEntryComputation(
          direction: TimeDirection.today,
          primaryDays: 0,
          directionLabel: '就是今天',
          years: 0,
          months: 0,
          days: 0,
          targetDate: nextMeet,
          anchorDateParsed: lastMet ?? anchor,
          lastMetDaysAgo: lastMetDaysAgo,
          upcomingTargetIsoDates: [formatIsoDate(nextMeet)],
        );
      }
    }

    // 未约下次见面（或已过期）时，回退显示「距上次见面已过 X 天」
    final base = lastMet ?? anchor;
    final passed = civilDaysBetween(base, today);
    final (y, m, d) = _ymdDiff(base, today);
    return TimeEntryComputation(
      direction: passed >= 0 ? TimeDirection.past : TimeDirection.future,
      primaryDays: passed.abs(),
      directionLabel: passed >= 0 ? '上次见面已' : '还有',
      years: y,
      months: m,
      days: d,
      targetDate: nextMeet,
      anchorDateParsed: base,
      lastMetDaysAgo: lastMetDaysAgo,
      upcomingTargetIsoDates: nextMeet != null ? [formatIsoDate(nextMeet)] : const [],
    );
  }

  // 2) 第 N 天里程碑模式（如出生满 10,000 天）
  if (entry.kind == 'milestone') {
    final targetDays = (entry.targetDays ?? 1000).clamp(1, 365000);
    // 含起始日：第 1 天即基准日当天，故第 N 天 = anchor + (N - 1)
    final offset = entry.includeStartDay ? targetDays - 1 : targetDays;
    final targetDate = addCivilDays(anchor, offset);
    final elapsedRaw = civilDaysBetween(anchor, today) +
        (entry.includeStartDay ? 1 : 0);
    final elapsed = elapsedRaw.clamp(0, targetDays);
    final remaining = civilDaysBetween(today, targetDate);
    final ratio = (elapsedRaw / targetDays).clamp(0.0, 1.0);
    final (y, m, d) = _ymdDiff(today, targetDate);

    final TimeDirection dir;
    final String label;
    if (remaining > 0) {
      dir = TimeDirection.future;
      label = '还剩';
    } else if (remaining == 0) {
      dir = TimeDirection.today;
      label = '就是今天';
    } else {
      dir = TimeDirection.past;
      label = '已达成';
    }

    return TimeEntryComputation(
      direction: dir,
      primaryDays: remaining.abs(),
      directionLabel: label,
      years: y,
      months: m,
      days: d,
      targetDate: targetDate,
      anchorDateParsed: anchor,
      elapsedDays: elapsed,
      progressRatio: ratio,
      upcomingTargetIsoDates: [formatIsoDate(targetDate)],
    );
  }

  // 3) 重要日子模式（event：自动正/倒数，支持公历/农历与年/月循环）
  final isLunar = entry.calendarType == 'lunar' &&
      entry.lunarMonth != null &&
      entry.lunarDay != null;
  final tod = parseTimeOfDay(entry.anchorTime);
  final upcoming = <String>[];

  if (entry.repeatRule == 'yearly') {
    DateTime? nextOcc;
    if (isLunar) {
      nextOcc = nextLunarOccurrence(
        lunarMonth: entry.lunarMonth!,
        lunarDay: entry.lunarDay!,
        isLeap: entry.lunarIsLeap,
        fromDate: today,
      );
      // 预计算未来 5 年的公历触发日
      final startLunarYear = solarToLunar(today).year;
      for (var y = startLunarYear; y <= startLunarYear + 5; y++) {
        final d = lunarToSolar(
          y,
          entry.lunarMonth!,
          lunarDay: entry.lunarDay!,
          isLeap: entry.lunarIsLeap,
        );
        if (d != null && !d.isBefore(today)) {
          upcoming.add(formatIsoDate(d));
        }
      }
    } else {
      for (var y = today.year; y <= today.year + 5; y++) {
        final candidate = _safeSolarDate(y, anchor.month, anchor.day);
        if (!candidate.isBefore(today)) {
          nextOcc ??= candidate;
          upcoming.add(formatIsoDate(candidate));
        }
      }
    }
    final target = nextOcc ?? today;
    final diff = civilDaysBetween(today, target);
    final (y, m, d) = _ymdDiff(today, target);
    final dh = _computeExactDh(target, tod, current, isFuture: diff > 0);
    return TimeEntryComputation(
      direction: diff == 0 ? TimeDirection.today : TimeDirection.future,
      primaryDays: diff,
      directionLabel: diff == 0 ? '就是今天' : '还有',
      years: y,
      months: m,
      days: d,
      dhDays: dh?.dhDays,
      hours: dh?.hours,
      targetDate: target,
      anchorDateParsed: anchor,
      upcomingTargetIsoDates: upcoming,
    );
  }

  if (entry.repeatRule == 'monthly') {
    DateTime? nextOcc;
    var y = today.year;
    var m = today.month;
    for (var i = 0; i < 12; i++) {
      final candidate = _safeSolarDate(y, m, anchor.day);
      if (!candidate.isBefore(today)) {
        nextOcc ??= candidate;
        upcoming.add(formatIsoDate(candidate));
      }
      m += 1;
      if (m > 12) {
        m = 1;
        y += 1;
      }
    }
    final target = nextOcc ?? today;
    final diff = civilDaysBetween(today, target);
    final (dy, dm, dd) = _ymdDiff(today, target);
    final dh = _computeExactDh(target, tod, current, isFuture: diff > 0);
    return TimeEntryComputation(
      direction: diff == 0 ? TimeDirection.today : TimeDirection.future,
      primaryDays: diff,
      directionLabel: diff == 0 ? '就是今天' : '还有',
      years: dy,
      months: dm,
      days: dd,
      dhDays: dh?.dhDays,
      hours: dh?.hours,
      targetDate: target,
      anchorDateParsed: anchor,
      upcomingTargetIsoDates: upcoming,
    );
  }

  // 非循环重要日子：自动识别过去 / 今天 / 未来
  final rawDiff = civilDaysBetween(anchor, today);
  final (y, m, d) = _ymdDiff(anchor, today);
  final dh = _computeExactDh(anchor, tod, current, isFuture: rawDiff < 0);

  final TimeDirection dir;
  final int primaryDays;
  final String label;
  String? nextMilestoneLabel;
  int? nextMilestoneTarget;
  int? nextMilestoneLeft;
  DateTime? nextMilestoneDate;
  double? nextMilestoneProgress;

  if (rawDiff > 0) {
    dir = TimeDirection.past;
    primaryDays = rawDiff + (entry.includeStartDay ? 1 : 0);
    label = '已经';
    // 与 Android 原生 TimeWidgetRenderer.kt 100% 同构的阶梯里程碑算法
    // 过滤 `<=0` 后为空则回退默认阶梯（A7，与 Kotlin 同口径）
    final rawList = resolveMilestoneLadderWithZero(entry.autoMilestonesJson);
    final nextIdx = rawList.indexWhere((t) => t > primaryDays);
    final int targetN;
    final int prevN;
    if (nextIdx >= 0) {
      targetN = rawList[nextIdx];
      prevN = nextIdx > 0 ? rawList[nextIdx - 1] : 0;
    } else {
      prevN = (primaryDays ~/ 100) * 100;
      targetN = prevN + 100;
    }
    final left = (targetN - primaryDays).clamp(0, 999999);
    final offset = targetN - (entry.includeStartDay ? 1 : 0);
    final span = (targetN - prevN) <= 0 ? 1 : (targetN - prevN);
    nextMilestoneTarget = targetN;
    nextMilestoneLeft = left;
    nextMilestoneDate = addCivilDays(anchor, offset);
    nextMilestoneProgress = ((primaryDays - prevN) / span).clamp(0.0, 1.0);
    nextMilestoneLabel = '距 $targetN 天还有 $left 天';
  } else if (rawDiff == 0) {
    dir = TimeDirection.today;
    primaryDays = entry.includeStartDay ? 1 : 0;
    label = '就是今天';
  } else {
    dir = TimeDirection.future;
    primaryDays = rawDiff.abs();
    label = '还有';
    upcoming.add(formatIsoDate(anchor));
  }

  return TimeEntryComputation(
    direction: dir,
    primaryDays: primaryDays,
    directionLabel: label,
    years: y,
    months: m,
    days: d,
    dhDays: dh?.dhDays,
    hours: dh?.hours,
    targetDate: rawDiff <= 0 ? anchor : null,
    anchorDateParsed: anchor,
    nextMilestoneLabel: nextMilestoneLabel,
    nextMilestoneTarget: nextMilestoneTarget,
    nextMilestoneLeft: nextMilestoneLeft,
    nextMilestoneDate: nextMilestoneDate,
    nextMilestoneProgress: nextMilestoneProgress,
    upcomingTargetIsoDates: upcoming,
  );
}

DateTime _safeSolarDate(int year, int month, int desiredDay) {
  final maxDay = DateTime(year, month + 1, 0).day;
  return DateTime(year, month, desiredDay > maxDay ? maxDay : desiredDay);
}

/// 见面记录卡片/票根/列表通用的三态按钮文案：
/// - 今天就是见面日 → `今天见面啦`
/// - 未来倒数中（可提前打卡或改期）→ `见面打卡`
/// - 未约下次见面 / 已过去 → `约下次见面`
String meetingActionLabel(TimeEntryComputation comp) {
  if (comp.direction == TimeDirection.today) return '今天见面啦';
  if (comp.direction == TimeDirection.future && comp.targetDate != null) {
    return '见面打卡';
  }
  return '约下次见面';
}

/// 格式化精确的 `年·月·天` 文案。
String formatYmdText(TimeEntryComputation comp) {
  final parts = <String>[];
  if (comp.years > 0) parts.add('${comp.years}年');
  if (comp.months > 0) parts.add('${comp.months}个月');
  if (comp.days > 0 || parts.isEmpty) parts.add('${comp.days}天');
  return parts.join('');
}

/// 匹配某公历日是否命中任意时光手帐的「关键日子」（纪念日当天/年度循环/里程碑达成/约定见面）。
List<({TimeEntry entry, String shortBadge})> matchCalendarDayMarkers(
  List<TimeEntry> entries,
  DateTime day,
) {
  final target = DateTime(day.year, day.month, day.day);
  final result = <({TimeEntry entry, String shortBadge})>[];
  for (final e in entries) {
    if (e.kind == 'meeting') {
      final next = parseIsoDate(e.nextMeetDate);
      if (next != null &&
          next.year == target.year &&
          next.month == target.month &&
          next.day == target.day) {
        result.add((entry: e, shortBadge: '见面 · ${e.title}'));
      }
      continue;
    }
    if (e.kind == 'milestone') {
      final anchor = parseIsoDate(e.anchorDate);
      final targetDays = e.targetDays;
      if (anchor != null && targetDays != null && targetDays > 0) {
        final offset = e.includeStartDay ? targetDays - 1 : targetDays;
        final hit = addCivilDays(anchor, offset);
        if (hit.year == target.year &&
            hit.month == target.month &&
            hit.day == target.day) {
          result.add((entry: e, shortBadge: e.title));
        }
      }
      continue;
    }
    // event
    final anchor = parseIsoDate(e.anchorDate);
    if (anchor == null) continue;
    if (e.repeatRule == 'yearly') {
      if (e.calendarType == 'lunar' &&
          e.lunarMonth != null &&
          e.lunarDay != null) {
        // 通过目标公历日所在农历年反算当年精确触发公历日，正确区分闰月与小月 30 日回退
        final ly = solarToLunar(target).year;
        final hit = lunarToSolar(
          ly,
          e.lunarMonth!,
          lunarDay: e.lunarDay!,
          isLeap: e.lunarIsLeap,
        );
        if (hit != null &&
            hit.year == target.year &&
            hit.month == target.month &&
            hit.day == target.day) {
          result.add((entry: e, shortBadge: e.title));
        }
      } else {
        final safe = _safeSolarDate(target.year, anchor.month, anchor.day);
        if (safe.month == target.month && safe.day == target.day) {
          result.add((entry: e, shortBadge: e.title));
        }
      }
    } else if (e.repeatRule == 'monthly') {
      final safe = _safeSolarDate(target.year, target.month, anchor.day);
      if (safe.day == target.day) {
        result.add((entry: e, shortBadge: e.title));
      }
    } else if (anchor.year == target.year &&
        anchor.month == target.month &&
        anchor.day == target.day) {
      result.add((entry: e, shortBadge: e.title));
    }
  }
  return result;
}

/// 将 `出发地 ⇄ 目的地` 字符串拆分为两座城市名；不含 `⇄` 时整段归入 `from`。
(String from, String to) splitRouteCities(String? raw) {
  final text = (raw ?? '').trim();
  if (text.isEmpty) return ('', '');
  if (!text.contains('⇄')) return (text, '');
  final parts = text.split('⇄');
  return (parts.first.trim(), parts.sublist(1).join('⇄').trim());
}

/// 即将触发的本地提醒计划（供 Android 原生 `AlarmManager` 调度）。
class ScheduledTimeReminder {
  const ScheduledTimeReminder({
    required this.id,
    required this.entryId,
    required this.triggerAtMs,
    required this.title,
    required this.body,
    this.fireDateIso,
    this.hour,
    this.minute,
  });

  final int id;
  final String entryId;
  final int triggerAtMs;
  final String title;
  final String body;

  /// 本地触发公历日（`yyyy-MM-dd`）与时/分：供 Android 原生端在时区变更后重算精确触发毫秒。
  final String? fireDateIso;
  final int? hour;
  final int? minute;

  Map<String, dynamic> toJson() => {
        'id': id,
        'entryId': entryId,
        'triggerAtMs': triggerAtMs,
        'title': title,
        'body': body,
        if (fireDateIso != null) 'fireDateIso': fireDateIso,
        if (hour != null) 'hour': hour,
        if (minute != null) 'minute': minute,
      };
}

/// 确定性 32 位 FNV-1a 哈希（跨 Dart 进程与版本恒定，避免 `String.hashCode` 飘移）。
int _fnv1a32(String input) {
  var hash = 0x811C9DC5;
  for (final codeUnit in input.codeUnits) {
    hash ^= codeUnit & 0xFF;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
    final hi = (codeUnit >> 8) & 0xFF;
    if (hi != 0) {
      hash ^= hi;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
  }
  return hash & 0x3FFFFFFF;
}

/// 基于全部时光手帐记录计算未来 [horizonDays] 天内的精准本地提醒列表。
///
/// - 默认预调度视野扩充至 180 天，确保用户数月不打开 App 也能准时收到提醒；
/// - 过去正数单次事件（如恋爱起始日）自动推导**下一个周年纪念日**与**下一个整数里程碑日**；
/// - 内置单条上限与总上限保护，避开 Android AlarmManager 闹钟配额上限。
List<ScheduledTimeReminder> buildUpcomingTimeReminders(
  List<TimeEntry> entries, {
  DateTime? now,
  int horizonDays = 180,
  int maxPerEntry = 16,
  int maxTotal = 48,
}) {
  final current = now ?? DateTime.now();
  final today = DateTime(current.year, current.month, current.day);
  final horizonEnd = addCivilDays(today, horizonDays);
  final out = <ScheduledTimeReminder>[];

  for (final e in entries) {
    final style = TimeWidgetStyle.parse(e.widgetStyleJson);
    final extras = style.extras;
    if (!extras.reminderEnabled || extras.reminderDays.isEmpty) continue;

    final tod = parseTimeOfDay(extras.reminderTime) ?? (9, 0);
    final comp = computeTimeEntry(e, now: current);
    final targets = <({DateTime date, String label})>[];

    if (comp.upcomingTargetIsoDates.isNotEmpty) {
      for (final iso in comp.upcomingTargetIsoDates) {
        final d = parseIsoDate(iso);
        if (d != null) targets.add((date: d, label: ''));
      }
      // 重要日子若同时开启了显式第 N 天目标，额外叠加里程碑达成日提醒，做到生日与 10,000 天共存
      if (e.kind == 'event' && e.targetDays != null && e.targetDays! > 0) {
        final msComp = computeMilestoneView(e, now: current);
        final msDate = msComp.targetDate;
        if (msDate != null &&
            !msDate.isBefore(today) &&
            !msDate.isAfter(horizonEnd) &&
            !targets.any((t) =>
                t.date.year == msDate.year &&
                t.date.month == msDate.month &&
                t.date.day == msDate.day)) {
          targets.add((date: msDate, label: '满 ${e.targetDays} 天'));
        }
      }
    } else if (e.kind == 'event' &&
        e.repeatRule == 'none' &&
        comp.direction == TimeDirection.past) {
      final anchor = parseIsoDate(e.anchorDate);
      if (anchor != null) {
        // 1) 推导下一个周年纪念日（农历必须使用 nextLunarOccurrence，避免春节前将公历年误当农历年漏发腊月提醒）
        if (e.calendarType == 'lunar' &&
            e.lunarMonth != null &&
            e.lunarDay != null) {
          final anniv = nextLunarOccurrence(
            lunarMonth: e.lunarMonth!,
            lunarDay: e.lunarDay!,
            isLeap: e.lunarIsLeap,
            fromDate: today,
          );
          if (anniv != null &&
              !anniv.isBefore(today) &&
              !anniv.isAfter(horizonEnd)) {
            final baseLunarYear = e.lunarYear ?? solarToLunar(anchor).year;
            final yearsCount = solarToLunar(anniv).year - baseLunarYear;
            targets.add((
              date: anniv,
              label: yearsCount > 0 ? '$yearsCount周年纪念日' : '纪念日',
            ));
          }
        } else {
          for (var y = today.year; y <= today.year + 1; y++) {
            final anniv = _safeSolarDate(y, anchor.month, anchor.day);
            if (!anniv.isBefore(today) && !anniv.isAfter(horizonEnd)) {
              final yearsCount = y - anchor.year;
              targets.add((
                date: anniv,
                label: yearsCount > 0 ? '$yearsCount周年纪念日' : '纪念日',
              ));
              break;
            }
          }
        }
        // 2) 推导下一个重要整数里程碑日（优先使用条目自定义阶梯）
        // 与 computeTimeEntry 共用同一阶梯解析（去掉起点 0），保证过滤后为空也回退默认阶梯
        final presets = resolveMilestoneLadderWithZero(e.autoMilestonesJson)
            .where((p) => p > 0)
            .toList();
        final primary = comp.primaryDays;
        final nextPreset = presets.firstWhere(
          (p) => p > primary,
          orElse: () => ((primary ~/ 100) + 1) * 100,
        );
        final offset = e.includeStartDay ? nextPreset - 1 : nextPreset;
        final milestoneDate = addCivilDays(anchor, offset);
        if (!milestoneDate.isBefore(today) &&
            !milestoneDate.isAfter(horizonEnd)) {
          targets.add((date: milestoneDate, label: '满 $nextPreset 天'));
        }
      }
    } else if (comp.targetDate != null && !comp.targetDate!.isBefore(today)) {
      targets.add((date: comp.targetDate!, label: ''));
    }

    var addedForEntry = 0;
    for (final target in targets) {
      final td = target.date;
      for (final leadDays in extras.reminderDays) {
        if (addedForEntry >= maxPerEntry) break;
        final fireDay = addCivilDays(td, -leadDays);
        if (fireDay.isBefore(today) || fireDay.isAfter(horizonEnd)) continue;
        final fireAt = DateTime(
          fireDay.year,
          fireDay.month,
          fireDay.day,
          tod.$1,
          tod.$2,
        );
        if (!fireAt.isAfter(current)) continue;

        final milestoneText =
            target.label.isNotEmpty ? ' · ${target.label}' : '';
        final defaultBody = leadDays == 0
            ? '就是今天啦$milestoneText · ${formatIsoDate(td)}'
            : '距离「${e.title}」$milestoneText还有 $leadDays 天（${formatIsoDate(td)}）';
        final body = extras.reminderMessage.trim().isNotEmpty
            ? extras.reminderMessage.trim()
            : defaultBody;
        final notifId = _fnv1a32('${e.id}|${formatIsoDate(td)}|$leadDays');

        out.add(
          ScheduledTimeReminder(
            id: notifId,
            entryId: e.id,
            triggerAtMs: fireAt.millisecondsSinceEpoch,
            title: leadDays == 0
                ? '时光提醒 · ${e.title}'
                : '即将到来 · ${e.title}',
            body: body,
            fireDateIso: formatIsoDate(fireDay),
            hour: tod.$1,
            minute: tod.$2,
          ),
        );
        addedForEntry++;
      }
    }
  }

  out.sort((a, b) => a.triggerAtMs.compareTo(b.triggerAtMs));
  if (out.length > maxTotal) {
    return out.sublist(0, maxTotal);
  }
  return out;
}
