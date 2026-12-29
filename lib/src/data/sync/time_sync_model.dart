import 'dart:convert';

import 'package:drift/drift.dart';

import '../database.dart';
import '../tables.dart';

/// 独立于排便 v2 同步文件的时光手帐同步文件名。
///
/// 刻意与 `pooped_yet_sync.json` 分离：旧版伴侣手机读写排便数据时完全不受影响，
/// 不会触发协议版本阻断或未知字段覆盖清空。
const String kTimeSyncFileName = 'pooped_yet_time_sync.json';

/// 时光手帐可序列化同步实体。
class SyncTimeEntry {
  const SyncTimeEntry({
    required this.id,
    required this.title,
    required this.kind,
    required this.calendarType,
    required this.anchorDate,
    this.anchorTime,
    this.lunarYear,
    this.lunarMonth,
    this.lunarDay,
    this.lunarIsLeap = false,
    required this.repeatRule,
    required this.includeStartDay,
    this.targetDays,
    this.autoMilestonesJson,
    this.lastMetDate,
    this.nextMeetDate,
    this.locationNote,
    this.memberIdsJson,
    required this.displayFormat,
    required this.isPinned,
    this.widgetStyleJson,
    required this.sortOrder,
    required this.createdAtMs,
    required this.updatedAtMs,
  });

  final String id;
  final String title;
  final String kind;
  final String calendarType;
  final String anchorDate;
  final String? anchorTime;
  final int? lunarYear;
  final int? lunarMonth;
  final int? lunarDay;
  final bool lunarIsLeap;
  final String repeatRule;
  final bool includeStartDay;
  final int? targetDays;
  final String? autoMilestonesJson;
  final String? lastMetDate;
  final String? nextMeetDate;
  final String? locationNote;
  final String? memberIdsJson;
  final String displayFormat;
  final bool isPinned;
  final String? widgetStyleJson;
  final int sortOrder;
  final int createdAtMs;
  final int updatedAtMs;

  String? get bgMediaHash {
    final raw = widgetStyleJson;
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final h = decoded['bgMediaHash'];
        if (h is String && h.isNotEmpty) return h;
      }
    } catch (_) {}
    return null;
  }

  factory SyncTimeEntry.fromDb(TimeEntry row) => SyncTimeEntry(
        id: row.id,
        title: row.title,
        kind: row.kind,
        calendarType: row.calendarType,
        anchorDate: row.anchorDate,
        anchorTime: row.anchorTime,
        lunarYear: row.lunarYear,
        lunarMonth: row.lunarMonth,
        lunarDay: row.lunarDay,
        lunarIsLeap: row.lunarIsLeap,
        repeatRule: row.repeatRule,
        includeStartDay: row.includeStartDay,
        targetDays: row.targetDays,
        autoMilestonesJson: row.autoMilestonesJson,
        lastMetDate: row.lastMetDate,
        nextMeetDate: row.nextMeetDate,
        locationNote: row.locationNote,
        memberIdsJson: row.memberIdsJson,
        displayFormat: row.displayFormat,
        isPinned: row.isPinned,
        widgetStyleJson: row.widgetStyleJson,
        sortOrder: row.sortOrder,
        createdAtMs: row.createdAt.toUtc().millisecondsSinceEpoch,
        updatedAtMs: row.updatedAtMs,
      );

  TimeEntriesCompanion toCompanion() => TimeEntriesCompanion(
        id: Value(id),
        title: Value(title),
        kind: Value(kind),
        calendarType: Value(calendarType),
        anchorDate: Value(anchorDate),
        anchorTime: Value(anchorTime),
        lunarYear: Value(lunarYear),
        lunarMonth: Value(lunarMonth),
        lunarDay: Value(lunarDay),
        lunarIsLeap: Value(lunarIsLeap),
        repeatRule: Value(repeatRule),
        includeStartDay: Value(includeStartDay),
        targetDays: Value(targetDays),
        autoMilestonesJson: Value(autoMilestonesJson),
        lastMetDate: Value(lastMetDate),
        nextMeetDate: Value(nextMeetDate),
        locationNote: Value(locationNote),
        memberIdsJson: Value(memberIdsJson),
        displayFormat: Value(displayFormat),
        isPinned: Value(isPinned),
        widgetStyleJson: Value(widgetStyleJson),
        sortOrder: Value(sortOrder),
        createdAt: Value(DateTime.fromMillisecondsSinceEpoch(createdAtMs, isUtc: true).toLocal()),
        updatedAtMs: Value(updatedAtMs),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'kind': kind,
        'calendarType': calendarType,
        'anchorDate': anchorDate,
        if (anchorTime != null) 'anchorTime': anchorTime,
        if (lunarYear != null) 'lunarYear': lunarYear,
        if (lunarMonth != null) 'lunarMonth': lunarMonth,
        if (lunarDay != null) 'lunarDay': lunarDay,
        'lunarIsLeap': lunarIsLeap,
        'repeatRule': repeatRule,
        'includeStartDay': includeStartDay,
        if (targetDays != null) 'targetDays': targetDays,
        if (autoMilestonesJson != null) 'autoMilestonesJson': autoMilestonesJson,
        if (lastMetDate != null) 'lastMetDate': lastMetDate,
        if (nextMeetDate != null) 'nextMeetDate': nextMeetDate,
        if (locationNote != null) 'locationNote': locationNote,
        if (memberIdsJson != null) 'memberIdsJson': memberIdsJson,
        'displayFormat': displayFormat,
        'isPinned': isPinned,
        if (widgetStyleJson != null) 'widgetStyleJson': widgetStyleJson,
        'sortOrder': sortOrder,
        'createdAtMs': createdAtMs,
        'updatedAtMs': updatedAtMs,
      };

  factory SyncTimeEntry.fromJson(Map<String, dynamic> json) => SyncTimeEntry(
        id: json['id'] as String? ?? '',
        title: json['title'] as String? ?? '',
        kind: json['kind'] as String? ?? 'event',
        calendarType: json['calendarType'] as String? ?? 'solar',
        anchorDate: json['anchorDate'] as String? ?? '2025-01-01',
        anchorTime: json['anchorTime'] as String?,
        lunarYear: (json['lunarYear'] as num?)?.toInt(),
        lunarMonth: (json['lunarMonth'] as num?)?.toInt(),
        lunarDay: (json['lunarDay'] as num?)?.toInt(),
        lunarIsLeap: json['lunarIsLeap'] as bool? ?? false,
        repeatRule: json['repeatRule'] as String? ?? 'none',
        includeStartDay: json['includeStartDay'] as bool? ?? true,
        targetDays: (json['targetDays'] as num?)?.toInt(),
        autoMilestonesJson: json['autoMilestonesJson'] as String?,
        lastMetDate: json['lastMetDate'] as String?,
        nextMeetDate: json['nextMeetDate'] as String?,
        locationNote: json['locationNote'] as String?,
        memberIdsJson: json['memberIdsJson'] as String?,
        displayFormat: json['displayFormat'] as String? ?? 'days',
        isPinned: json['isPinned'] as bool? ?? false,
        widgetStyleJson: json['widgetStyleJson'] as String?,
        sortOrder: (json['sortOrder'] as num?)?.toInt() ?? 0,
        createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? nowEpochMs(),
        updatedAtMs: (json['updatedAtMs'] as num?)?.toInt() ?? 0,
      );
}

/// 时光手帐墓碑项。
class SyncTimeTombstone {
  const SyncTimeTombstone({
    required this.entityId,
    required this.deletedAtMs,
  });

  final String entityId;
  final int deletedAtMs;

  Map<String, dynamic> toJson() => {
        'entityId': entityId,
        'deletedAtMs': deletedAtMs,
      };

  factory SyncTimeTombstone.fromJson(Map<String, dynamic> json) =>
      SyncTimeTombstone(
        entityId: json['entityId'] as String? ?? '',
        deletedAtMs: (json['deletedAtMs'] as num?)?.toInt() ?? 0,
      );
}

/// WebDAV 独立时光手帐同步信封。
class TimeSyncEnvelope {
  const TimeSyncEnvelope({
    required this.entries,
    required this.tombstones,
    this.revision = 0,
  });

  final List<SyncTimeEntry> entries;
  final List<SyncTimeTombstone> tombstones;
  final int revision;

  Map<String, dynamic> toJson() => {
        'version': 1,
        'revision': revision,
        'timeEntries': entries.map((e) => e.toJson()).toList(),
        'tombstones': tombstones.map((t) => t.toJson()).toList(),
      };

  String toPrettyJson() => const JsonEncoder.withIndent('  ').convert(toJson());

  factory TimeSyncEnvelope.decode(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('时光手帐同步文件格式不正确');
    }
    final entriesRaw = decoded['timeEntries'] as List? ?? const [];
    final tombsRaw = decoded['tombstones'] as List? ?? const [];
    return TimeSyncEnvelope(
      revision: (decoded['revision'] as num?)?.toInt() ?? 0,
      entries: entriesRaw
          .whereType<Map<String, dynamic>>()
          .map(SyncTimeEntry.fromJson)
          .where((e) => e.id.isNotEmpty && e.title.isNotEmpty)
          .toList(),
      tombstones: tombsRaw
          .whereType<Map<String, dynamic>>()
          .map(SyncTimeTombstone.fromJson)
          .where((t) => t.entityId.isNotEmpty)
          .toList(),
    );
  }
}

/// 执行纯内存 LWW + 墓碑双向合并。
({
  List<SyncTimeEntry> mergedEntries,
  List<SyncTimeTombstone> mergedTombstones,
  List<SyncTimeEntry> toUpsertLocal,
  List<String> toDeleteLocal,
  bool remoteChanged,
}) mergeTimeEntries({
  required List<SyncTimeEntry> localEntries,
  required List<SyncTimeTombstone> localTombs,
  required List<SyncTimeEntry> remoteEntries,
  required List<SyncTimeTombstone> remoteTombs,
}) {
  final tombMap = <String, int>{};
  for (final t in [...localTombs, ...remoteTombs]) {
    final prev = tombMap[t.entityId] ?? 0;
    if (t.deletedAtMs > prev) tombMap[t.entityId] = t.deletedAtMs;
  }

  final localMap = {for (final e in localEntries) e.id: e};
  final remoteMap = {for (final e in remoteEntries) e.id: e};
  final allIds = {...localMap.keys, ...remoteMap.keys};

  final merged = <SyncTimeEntry>[];
  final toUpsertLocal = <SyncTimeEntry>[];
  final toDeleteLocal = <String>[];
  var remoteChanged = false;

  for (final id in allIds) {
    final l = localMap[id];
    final r = remoteMap[id];
    final tombMs = tombMap[id] ?? 0;

    SyncTimeEntry? winner;
    if (l != null && r != null) {
      winner = l.updatedAtMs >= r.updatedAtMs ? l : r;
    } else {
      winner = l ?? r;
    }

    if (winner == null) continue;
    if (tombMs >= winner.updatedAtMs) {
      // 被墓碑击败
      if (l != null) toDeleteLocal.add(id);
      if (r != null) remoteChanged = true;
      continue;
    }

    merged.add(winner);
    if (l == null || winner.updatedAtMs > l.updatedAtMs) {
      toUpsertLocal.add(winner);
    }
    if (r == null || winner.updatedAtMs > r.updatedAtMs) {
      remoteChanged = true;
    }
  }

  // 检查是否有新的本地墓碑需要推向远端
  final remoteTombMap = {for (final t in remoteTombs) t.entityId: t.deletedAtMs};
  for (final e in tombMap.entries) {
    if ((remoteTombMap[e.key] ?? 0) < e.value) {
      remoteChanged = true;
      break;
    }
  }

  merged.sort((a, b) => a.id.compareTo(b.id));
  final mergedTombs = [
    for (final e in tombMap.entries)
      SyncTimeTombstone(entityId: e.key, deletedAtMs: e.value),
  ]..sort((a, b) => a.entityId.compareTo(b.entityId));

  return (
    mergedEntries: merged,
    mergedTombstones: mergedTombs,
    toUpsertLocal: toUpsertLocal,
    toDeleteLocal: toDeleteLocal,
    remoteChanged: remoteChanged,
  );
}
