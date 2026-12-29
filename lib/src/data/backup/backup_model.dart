import 'dart:convert';
import 'dart:typed_data';

import '../../domain/bristol_scale.dart';
import '../database.dart';
import '../sync/time_sync_model.dart';
import '../tables.dart';

/// 备份数据版本号。
const int kBackupFormatVersion = 1;

/// 应用备份标识。
const String kBackupAppId = 'pooped_yet';

/// 备份元数据。
class BackupMetadata {
  const BackupMetadata({
    required this.version,
    required this.app,
    required this.createdAt,
    required this.pooperCount,
    required this.recordCount,
    required this.noteCount,
    required this.templateCount,
    this.timeEntryCount = 0,
    this.deviceInfo,
  });

  final int version;
  final String app;
  final DateTime createdAt;
  final int pooperCount;
  final int recordCount;
  final int noteCount;
  final int templateCount;
  final int timeEntryCount;
  final String? deviceInfo;

  Map<String, dynamic> toJson() => {
        'version': version,
        'app': app,
        'createdAt': createdAt.toIso8601String(),
        'pooperCount': pooperCount,
        'recordCount': recordCount,
        'noteCount': noteCount,
        'templateCount': templateCount,
        'timeEntryCount': timeEntryCount,
        if (deviceInfo != null) 'deviceInfo': deviceInfo,
      };

  factory BackupMetadata.fromJson(Map<String, dynamic> json) {
    return BackupMetadata(
      version: json['version'] as int? ?? 1,
      app: json['app'] as String? ?? kBackupAppId,
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
      pooperCount: json['pooperCount'] as int? ?? 0,
      recordCount: json['recordCount'] as int? ?? 0,
      noteCount: json['noteCount'] as int? ?? 0,
      templateCount: json['templateCount'] as int? ?? 0,
      timeEntryCount: json['timeEntryCount'] as int? ?? 0,
      deviceInfo: json['deviceInfo'] as String?,
    );
  }
}

/// 解析可选/必填 ISO 日期，避免各模型重复写 `DateTime.tryParse` 样板代码。
DateTime? _optDate(dynamic v) =>
    v is String ? DateTime.tryParse(v) : null;

DateTime _reqDate(dynamic v) => _optDate(v) ?? DateTime.now();

/// 解析更新时间戳：优先读取 `updatedAtMs` 整数，否则从备选 ISO 日期推算。
int _resolveUpdatedAtMs(
  Map<String, dynamic> json,
  List<DateTime?> fallbacks,
) {
  final raw = json['updatedAtMs'];
  if (raw is num) return raw.toInt();
  DateTime? best;
  for (final d in fallbacks) {
    if (d != null && (best == null || d.isAfter(best))) best = d;
  }
  return (best ?? DateTime.now()).toUtc().millisecondsSinceEpoch;
}

/// 屙屎人员数据备份对象。
class BackupPooper {
  const BackupPooper({
    required this.id,
    required this.name,
    this.iconKey,
    this.avatarBlobBase64,
    this.remark,
    required this.isDefault,
    this.archivedAt,
    required this.sortOrder,
    required this.createdAt,
    int? updatedAtMs,
    int? archiveUpdatedAtMs,
  })  : _customUpdatedMs = updatedAtMs,
        _customArchiveUpdatedMs = archiveUpdatedAtMs;

  final String id;
  final String name;
  final String? iconKey;
  final String? avatarBlobBase64;
  final String? remark;
  final bool isDefault;
  final DateTime? archivedAt;
  final int sortOrder;
  final DateTime createdAt;
  final int? _customUpdatedMs;
  final int? _customArchiveUpdatedMs;

  int get updatedAtMs =>
      _customUpdatedMs ??
      (archivedAt ?? createdAt).toUtc().millisecondsSinceEpoch;

  int get archiveUpdatedAtMs =>
      _customArchiveUpdatedMs ??
      (archivedAt != null ? updatedAtMs : 0);

  Uint8List? get avatarBlob {
    if (avatarBlobBase64 == null) return null;
    try {
      return base64Decode(avatarBlobBase64!);
    } catch (_) {
      return null;
    }
  }

  factory BackupPooper.fromDb(Pooper p) => BackupPooper(
        id: p.id,
        name: p.name,
        iconKey: p.iconKey,
        avatarBlobBase64:
            p.avatarBlob != null ? base64Encode(p.avatarBlob!) : null,
        remark: p.remark,
        isDefault: p.isDefault,
        archivedAt: p.archivedAt,
        sortOrder: p.sortOrder,
        createdAt: p.createdAt,
        updatedAtMs: p.updatedAtMs,
        archiveUpdatedAtMs: p.archiveUpdatedAtMs,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'iconKey': iconKey,
        'avatarBlobBase64': avatarBlobBase64,
        'remark': remark,
        'isDefault': isDefault,
        'archivedAt': archivedAt?.toIso8601String(),
        'sortOrder': sortOrder,
        'createdAt': createdAt.toIso8601String(),
        'updatedAtMs': updatedAtMs,
        'archiveUpdatedAtMs': archiveUpdatedAtMs,
      };

  Map<String, dynamic> toCloudflareJson() => {
        'id': id,
        'name': name,
        'iconKey': iconKey,
        'avatarBlobBase64': avatarBlobBase64,
        'remark': remark,
        'isDefault': isDefault,
        'archivedAtMs': archivedAt?.toUtc().millisecondsSinceEpoch,
        'sortOrder': sortOrder,
        'createdAtMs': createdAt.toUtc().millisecondsSinceEpoch,
        'updatedAtMs': updatedAtMs,
        'archiveUpdatedAtMs': archiveUpdatedAtMs,
      };

  factory BackupPooper.fromJson(Map<String, dynamic> json) {
    final archivedAt = _optDate(json['archivedAt']);
    final createdAt = _reqDate(json['createdAt']);
    final updatedMs = _resolveUpdatedAtMs(json, [archivedAt, createdAt]);
    final rawArchiveMs = json['archiveUpdatedAtMs'];
    return BackupPooper(
      id: json['id'] as String? ?? newId(),
      name: json['name'] as String? ?? '无名',
      iconKey: json['iconKey'] as String?,
      avatarBlobBase64: json['avatarBlobBase64'] as String?,
      remark: json['remark'] as String?,
      isDefault: json['isDefault'] as bool? ?? false,
      archivedAt: archivedAt,
      sortOrder: json['sortOrder'] as int? ?? 0,
      createdAt: createdAt,
      updatedAtMs: updatedMs,
      archiveUpdatedAtMs: rawArchiveMs is num
          ? rawArchiveMs.toInt()
          : (archivedAt != null ? updatedMs : 0),
    );
  }
}

/// 打卡记录数据备份对象。
class BackupRecord {
  const BackupRecord({
    required this.id,
    required this.pooperId,
    required this.startedAt,
    this.endedAt,
    required this.endUnknown,
    this.bristolType,
    required this.createdAt,
    int? updatedAtMs,
  }) : _customUpdatedMs = updatedAtMs;

  final String id;
  final String pooperId;
  final DateTime startedAt;
  final DateTime? endedAt;
  final bool endUnknown;
  final int? bristolType;
  final DateTime createdAt;
  final int? _customUpdatedMs;

  int get updatedAtMs {
    if (_customUpdatedMs != null) return _customUpdatedMs;
    var best = createdAt;
    if (startedAt.isAfter(best)) best = startedAt;
    if (endedAt != null && endedAt!.isAfter(best)) best = endedAt!;
    return best.toUtc().millisecondsSinceEpoch;
  }

  factory BackupRecord.fromDb(PoopRecord r) => BackupRecord(
        id: r.id,
        pooperId: r.pooperId,
        startedAt: r.startedAt,
        endedAt: r.endedAt,
        endUnknown: r.endUnknown,
        bristolType: sanitizeBristolType(r.bristolType),
        createdAt: r.createdAt,
        updatedAtMs: r.updatedAtMs,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'pooperId': pooperId,
        'startedAt': startedAt.toIso8601String(),
        'endedAt': endedAt?.toIso8601String(),
        'endUnknown': endUnknown,
        'bristolType': bristolType,
        'createdAt': createdAt.toIso8601String(),
        'updatedAtMs': updatedAtMs,
      };

  Map<String, dynamic> toCloudflareJson() => {
        'id': id,
        'pooperId': pooperId,
        'startedAtMs': startedAt.toUtc().millisecondsSinceEpoch,
        'endedAtMs': endedAt?.toUtc().millisecondsSinceEpoch,
        'endUnknown': endUnknown,
        'bristolType': bristolType,
        'createdAtMs': createdAt.toUtc().millisecondsSinceEpoch,
        'updatedAtMs': updatedAtMs,
      };

  factory BackupRecord.fromJson(Map<String, dynamic> json) {
    final startedAt = _reqDate(json['startedAt']);
    final endedAt = _optDate(json['endedAt']);
    final createdAt = _reqDate(json['createdAt']);
    return BackupRecord(
      id: json['id'] as String? ?? newId(),
      pooperId: json['pooperId'] as String? ?? '',
      startedAt: startedAt,
      endedAt: endedAt,
      endUnknown: json['endUnknown'] as bool? ?? false,
      bristolType: sanitizeBristolType((json['bristolType'] as num?)?.toInt()),
      createdAt: createdAt,
      updatedAtMs: _resolveUpdatedAtMs(json, [endedAt, startedAt, createdAt]),
    );
  }
}

/// 备注数据备份对象。
class BackupNote {
  const BackupNote({
    required this.id,
    required this.recordId,
    required this.content,
    required this.notedAt,
    required this.createdAt,
    int? updatedAtMs,
  }) : _customUpdatedMs = updatedAtMs;

  final String id;
  final String recordId;
  final String content;
  final DateTime notedAt;
  final DateTime createdAt;
  final int? _customUpdatedMs;

  int get updatedAtMs =>
      _customUpdatedMs ??
      (notedAt.isAfter(createdAt) ? notedAt : createdAt)
          .toUtc()
          .millisecondsSinceEpoch;

  factory BackupNote.fromDb(PoopNote n) => BackupNote(
        id: n.id,
        recordId: n.recordId,
        content: n.content,
        notedAt: n.notedAt,
        createdAt: n.createdAt,
        updatedAtMs: n.updatedAtMs,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'recordId': recordId,
        'content': content,
        'notedAt': notedAt.toIso8601String(),
        'createdAt': createdAt.toIso8601String(),
        'updatedAtMs': updatedAtMs,
      };

  Map<String, dynamic> toCloudflareJson() => {
        'id': id,
        'recordId': recordId,
        'content': content,
        'notedAtMs': notedAt.toUtc().millisecondsSinceEpoch,
        'createdAtMs': createdAt.toUtc().millisecondsSinceEpoch,
        'updatedAtMs': updatedAtMs,
      };

  factory BackupNote.fromJson(Map<String, dynamic> json) {
    final notedAt = _reqDate(json['notedAt']);
    final createdAt = _reqDate(json['createdAt']);
    return BackupNote(
      id: json['id'] as String? ?? newId(),
      recordId: json['recordId'] as String? ?? '',
      content: json['content'] as String? ?? '',
      notedAt: notedAt,
      createdAt: createdAt,
      updatedAtMs: _resolveUpdatedAtMs(json, [notedAt, createdAt]),
    );
  }
}

/// 快捷模板备份对象。
class BackupNoteTemplate {
  const BackupNoteTemplate({
    required this.id,
    required this.content,
    required this.useCount,
    required this.sortOrder,
    required this.createdAt,
    int? updatedAtMs,
  }) : _customUpdatedMs = updatedAtMs;

  final String id;
  final String content;
  final int useCount;
  final int sortOrder;
  final DateTime createdAt;
  final int? _customUpdatedMs;

  int get updatedAtMs =>
      _customUpdatedMs ?? createdAt.toUtc().millisecondsSinceEpoch;

  factory BackupNoteTemplate.fromDb(NoteTemplate t) => BackupNoteTemplate(
        id: t.id,
        content: t.content,
        useCount: t.useCount,
        sortOrder: t.sortOrder,
        createdAt: t.createdAt,
        updatedAtMs: t.updatedAtMs,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'content': content,
        'useCount': useCount,
        'sortOrder': sortOrder,
        'createdAt': createdAt.toIso8601String(),
        'updatedAtMs': updatedAtMs,
      };

  Map<String, dynamic> toCloudflareJson() => {
        'id': id,
        'content': content,
        'useCount': useCount,
        'sortOrder': sortOrder,
        'createdAtMs': createdAt.toUtc().millisecondsSinceEpoch,
        'updatedAtMs': updatedAtMs,
      };

  factory BackupNoteTemplate.fromJson(Map<String, dynamic> json) {
    final createdAt = _reqDate(json['createdAt']);
    return BackupNoteTemplate(
      id: json['id'] as String? ?? newId(),
      content: json['content'] as String? ?? '',
      useCount: json['useCount'] as int? ?? 0,
      sortOrder: json['sortOrder'] as int? ?? 0,
      createdAt: createdAt,
      updatedAtMs: _resolveUpdatedAtMs(json, [createdAt]),
    );
  }
}

/// 物理删除墓碑对象（v2 同步与备份通用）。
class BackupTombstone {
  const BackupTombstone({
    required this.entityType,
    required this.entityId,
    required this.deletedAtMs,
  });

  final String entityType;
  final String entityId;
  final int deletedAtMs;

  Map<String, dynamic> toJson() => {
        'entityType': entityType,
        'entityId': entityId,
        'deletedAtMs': deletedAtMs,
      };

  factory BackupTombstone.fromJson(Map<String, dynamic> json) {
    return BackupTombstone(
      entityType: json['entityType'] as String? ?? '',
      entityId: json['entityId'] as String? ?? '',
      deletedAtMs: (json['deletedAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

/// 完整的应用全量备份包。
class BackupData {
  const BackupData({
    required this.metadata,
    this.settings,
    required this.poopers,
    required this.records,
    required this.notes,
    required this.templates,
    this.timeEntries = const [],
  });

  final BackupMetadata metadata;
  final Map<String, dynamic>? settings;
  final List<BackupPooper> poopers;
  final List<BackupRecord> records;
  final List<BackupNote> notes;
  final List<BackupNoteTemplate> templates;

  /// 时光手帐备份列表（仅非空时输出，完全兼容旧版备份文件与同步协议）。
  final List<SyncTimeEntry> timeEntries;

  Map<String, dynamic> toJson() => {
        'metadata': metadata.toJson(),
        if (settings != null) 'settings': settings,
        'poopers': poopers.map((e) => e.toJson()).toList(),
        'records': records.map((e) => e.toJson()).toList(),
        'notes': notes.map((e) => e.toJson()).toList(),
        'templates': templates.map((e) => e.toJson()).toList(),
        if (timeEntries.isNotEmpty)
          'timeEntries': timeEntries.map((e) => e.toJson()).toList(),
      };

  String toPrettyJson() =>
      const JsonEncoder.withIndent('  ').convert(toJson());

  factory BackupData.fromJson(Map<String, dynamic> json) {
    final metaRaw = json['metadata'];
    final meta = metaRaw is Map<String, dynamic>
        ? BackupMetadata.fromJson(metaRaw)
        : BackupMetadata(
            version: 1,
            app: kBackupAppId,
            createdAt: DateTime.now(),
            pooperCount: (json['poopers'] as List?)?.length ?? 0,
            recordCount: (json['records'] as List?)?.length ?? 0,
            noteCount: (json['notes'] as List?)?.length ?? 0,
            templateCount: (json['templates'] as List?)?.length ?? 0,
            timeEntryCount: (json['timeEntries'] as List?)?.length ?? 0,
          );

    List<T> parseList<T>(String key, T Function(Map<String, dynamic>) mapper) =>
        (json[key] as List?)
            ?.whereType<Map<String, dynamic>>()
            .map(mapper)
            .toList() ??
        <T>[];

    return BackupData(
      metadata: meta,
      settings: json['settings'] is Map<String, dynamic>
          ? json['settings'] as Map<String, dynamic>
          : null,
      poopers: parseList('poopers', BackupPooper.fromJson),
      records: parseList('records', BackupRecord.fromJson),
      notes: parseList('notes', BackupNote.fromJson),
      templates: parseList('templates', BackupNoteTemplate.fromJson),
      timeEntries: parseList('timeEntries', SyncTimeEntry.fromJson)
          .where((e) => e.id.isNotEmpty && e.title.isNotEmpty)
          .toList(),
    );
  }
}
