// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'database.dart';

// ignore_for_file: type=lint
class $PoopersTable extends Poopers with TableInfo<$PoopersTable, Pooper> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PoopersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    clientDefault: newId,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    additionalChecks: GeneratedColumn.checkTextLength(
      minTextLength: 1,
      maxTextLength: 40,
    ),
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _iconKeyMeta = const VerificationMeta(
    'iconKey',
  );
  @override
  late final GeneratedColumn<String> iconKey = GeneratedColumn<String>(
    'icon_key',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _avatarBlobMeta = const VerificationMeta(
    'avatarBlob',
  );
  @override
  late final GeneratedColumn<Uint8List> avatarBlob = GeneratedColumn<Uint8List>(
    'avatar_blob',
    aliasedName,
    true,
    type: DriftSqlType.blob,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _remarkMeta = const VerificationMeta('remark');
  @override
  late final GeneratedColumn<String> remark = GeneratedColumn<String>(
    'remark',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _isDefaultMeta = const VerificationMeta(
    'isDefault',
  );
  @override
  late final GeneratedColumn<bool> isDefault = GeneratedColumn<bool>(
    'is_default',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_default" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _archivedAtMeta = const VerificationMeta(
    'archivedAt',
  );
  @override
  late final GeneratedColumn<DateTime> archivedAt = GeneratedColumn<DateTime>(
    'archived_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sortOrderMeta = const VerificationMeta(
    'sortOrder',
  );
  @override
  late final GeneratedColumn<int> sortOrder = GeneratedColumn<int>(
    'sort_order',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    clientDefault: DateTime.now,
  );
  static const VerificationMeta _updatedAtMsMeta = const VerificationMeta(
    'updatedAtMs',
  );
  @override
  late final GeneratedColumn<int> updatedAtMs = GeneratedColumn<int>(
    'updated_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    clientDefault: nowEpochMs,
  );
  static const VerificationMeta _archiveUpdatedAtMsMeta =
      const VerificationMeta('archiveUpdatedAtMs');
  @override
  late final GeneratedColumn<int> archiveUpdatedAtMs = GeneratedColumn<int>(
    'archive_updated_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    iconKey,
    avatarBlob,
    remark,
    isDefault,
    archivedAt,
    sortOrder,
    createdAt,
    updatedAtMs,
    archiveUpdatedAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'poopers';
  @override
  VerificationContext validateIntegrity(
    Insertable<Pooper> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('icon_key')) {
      context.handle(
        _iconKeyMeta,
        iconKey.isAcceptableOrUnknown(data['icon_key']!, _iconKeyMeta),
      );
    }
    if (data.containsKey('avatar_blob')) {
      context.handle(
        _avatarBlobMeta,
        avatarBlob.isAcceptableOrUnknown(data['avatar_blob']!, _avatarBlobMeta),
      );
    }
    if (data.containsKey('remark')) {
      context.handle(
        _remarkMeta,
        remark.isAcceptableOrUnknown(data['remark']!, _remarkMeta),
      );
    }
    if (data.containsKey('is_default')) {
      context.handle(
        _isDefaultMeta,
        isDefault.isAcceptableOrUnknown(data['is_default']!, _isDefaultMeta),
      );
    }
    if (data.containsKey('archived_at')) {
      context.handle(
        _archivedAtMeta,
        archivedAt.isAcceptableOrUnknown(data['archived_at']!, _archivedAtMeta),
      );
    }
    if (data.containsKey('sort_order')) {
      context.handle(
        _sortOrderMeta,
        sortOrder.isAcceptableOrUnknown(data['sort_order']!, _sortOrderMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    }
    if (data.containsKey('updated_at_ms')) {
      context.handle(
        _updatedAtMsMeta,
        updatedAtMs.isAcceptableOrUnknown(
          data['updated_at_ms']!,
          _updatedAtMsMeta,
        ),
      );
    }
    if (data.containsKey('archive_updated_at_ms')) {
      context.handle(
        _archiveUpdatedAtMsMeta,
        archiveUpdatedAtMs.isAcceptableOrUnknown(
          data['archive_updated_at_ms']!,
          _archiveUpdatedAtMsMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Pooper map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Pooper(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      iconKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}icon_key'],
      ),
      avatarBlob: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}avatar_blob'],
      ),
      remark: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}remark'],
      ),
      isDefault: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_default'],
      )!,
      archivedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}archived_at'],
      ),
      sortOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sort_order'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at_ms'],
      )!,
      archiveUpdatedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}archive_updated_at_ms'],
      )!,
    );
  }

  @override
  $PoopersTable createAlias(String alias) {
    return $PoopersTable(attachedDatabase, alias);
  }
}

class Pooper extends DataClass implements Insertable<Pooper> {
  final String id;
  final String name;

  /// 内置 Lucide 图标名（如 `dog`）。与 [avatarBlob] 二选一，都为 null 时用姓名首字。
  final String? iconKey;

  /// 上传头像的 96px 缩略图，**直接入库**。
  ///
  /// 不存文件路径：重装 App 或换机恢复后路径会失效，头像集体变默认，
  /// 用户会以为数据丢了。几十 KB 一张，几百个人也才几 MB。
  final Uint8List? avatarBlob;

  /// 备注，如"起床后、午饭后各一次"。
  final String? remark;

  /// 全局最多一个为 true。由 `ux_default_pooper` 部分唯一索引强制。
  final bool isDefault;

  /// 有值 = 已归档。历史记录原样保留，但不再出现在选择器里。
  final DateTime? archivedAt;
  final int sortOrder;
  final DateTime createdAt;

  /// 最后一次业务修改时间戳（UTC 毫秒），用于 v2 多端增量同步 LWW 裁决。
  final int updatedAtMs;

  /// 最后一次归档/取消归档变更时间戳（UTC 毫秒），与资料编辑解耦，独立裁决归档状态。
  final int archiveUpdatedAtMs;
  const Pooper({
    required this.id,
    required this.name,
    this.iconKey,
    this.avatarBlob,
    this.remark,
    required this.isDefault,
    this.archivedAt,
    required this.sortOrder,
    required this.createdAt,
    required this.updatedAtMs,
    required this.archiveUpdatedAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['name'] = Variable<String>(name);
    if (!nullToAbsent || iconKey != null) {
      map['icon_key'] = Variable<String>(iconKey);
    }
    if (!nullToAbsent || avatarBlob != null) {
      map['avatar_blob'] = Variable<Uint8List>(avatarBlob);
    }
    if (!nullToAbsent || remark != null) {
      map['remark'] = Variable<String>(remark);
    }
    map['is_default'] = Variable<bool>(isDefault);
    if (!nullToAbsent || archivedAt != null) {
      map['archived_at'] = Variable<DateTime>(archivedAt);
    }
    map['sort_order'] = Variable<int>(sortOrder);
    map['created_at'] = Variable<DateTime>(createdAt);
    map['updated_at_ms'] = Variable<int>(updatedAtMs);
    map['archive_updated_at_ms'] = Variable<int>(archiveUpdatedAtMs);
    return map;
  }

  PoopersCompanion toCompanion(bool nullToAbsent) {
    return PoopersCompanion(
      id: Value(id),
      name: Value(name),
      iconKey: iconKey == null && nullToAbsent
          ? const Value.absent()
          : Value(iconKey),
      avatarBlob: avatarBlob == null && nullToAbsent
          ? const Value.absent()
          : Value(avatarBlob),
      remark: remark == null && nullToAbsent
          ? const Value.absent()
          : Value(remark),
      isDefault: Value(isDefault),
      archivedAt: archivedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(archivedAt),
      sortOrder: Value(sortOrder),
      createdAt: Value(createdAt),
      updatedAtMs: Value(updatedAtMs),
      archiveUpdatedAtMs: Value(archiveUpdatedAtMs),
    );
  }

  factory Pooper.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Pooper(
      id: serializer.fromJson<String>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      iconKey: serializer.fromJson<String?>(json['iconKey']),
      avatarBlob: serializer.fromJson<Uint8List?>(json['avatarBlob']),
      remark: serializer.fromJson<String?>(json['remark']),
      isDefault: serializer.fromJson<bool>(json['isDefault']),
      archivedAt: serializer.fromJson<DateTime?>(json['archivedAt']),
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      updatedAtMs: serializer.fromJson<int>(json['updatedAtMs']),
      archiveUpdatedAtMs: serializer.fromJson<int>(json['archiveUpdatedAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'name': serializer.toJson<String>(name),
      'iconKey': serializer.toJson<String?>(iconKey),
      'avatarBlob': serializer.toJson<Uint8List?>(avatarBlob),
      'remark': serializer.toJson<String?>(remark),
      'isDefault': serializer.toJson<bool>(isDefault),
      'archivedAt': serializer.toJson<DateTime?>(archivedAt),
      'sortOrder': serializer.toJson<int>(sortOrder),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'updatedAtMs': serializer.toJson<int>(updatedAtMs),
      'archiveUpdatedAtMs': serializer.toJson<int>(archiveUpdatedAtMs),
    };
  }

  Pooper copyWith({
    String? id,
    String? name,
    Value<String?> iconKey = const Value.absent(),
    Value<Uint8List?> avatarBlob = const Value.absent(),
    Value<String?> remark = const Value.absent(),
    bool? isDefault,
    Value<DateTime?> archivedAt = const Value.absent(),
    int? sortOrder,
    DateTime? createdAt,
    int? updatedAtMs,
    int? archiveUpdatedAtMs,
  }) => Pooper(
    id: id ?? this.id,
    name: name ?? this.name,
    iconKey: iconKey.present ? iconKey.value : this.iconKey,
    avatarBlob: avatarBlob.present ? avatarBlob.value : this.avatarBlob,
    remark: remark.present ? remark.value : this.remark,
    isDefault: isDefault ?? this.isDefault,
    archivedAt: archivedAt.present ? archivedAt.value : this.archivedAt,
    sortOrder: sortOrder ?? this.sortOrder,
    createdAt: createdAt ?? this.createdAt,
    updatedAtMs: updatedAtMs ?? this.updatedAtMs,
    archiveUpdatedAtMs: archiveUpdatedAtMs ?? this.archiveUpdatedAtMs,
  );
  Pooper copyWithCompanion(PoopersCompanion data) {
    return Pooper(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      iconKey: data.iconKey.present ? data.iconKey.value : this.iconKey,
      avatarBlob: data.avatarBlob.present
          ? data.avatarBlob.value
          : this.avatarBlob,
      remark: data.remark.present ? data.remark.value : this.remark,
      isDefault: data.isDefault.present ? data.isDefault.value : this.isDefault,
      archivedAt: data.archivedAt.present
          ? data.archivedAt.value
          : this.archivedAt,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAtMs: data.updatedAtMs.present
          ? data.updatedAtMs.value
          : this.updatedAtMs,
      archiveUpdatedAtMs: data.archiveUpdatedAtMs.present
          ? data.archiveUpdatedAtMs.value
          : this.archiveUpdatedAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Pooper(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('iconKey: $iconKey, ')
          ..write('avatarBlob: $avatarBlob, ')
          ..write('remark: $remark, ')
          ..write('isDefault: $isDefault, ')
          ..write('archivedAt: $archivedAt, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAtMs: $updatedAtMs, ')
          ..write('archiveUpdatedAtMs: $archiveUpdatedAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    iconKey,
    $driftBlobEquality.hash(avatarBlob),
    remark,
    isDefault,
    archivedAt,
    sortOrder,
    createdAt,
    updatedAtMs,
    archiveUpdatedAtMs,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Pooper &&
          other.id == this.id &&
          other.name == this.name &&
          other.iconKey == this.iconKey &&
          $driftBlobEquality.equals(other.avatarBlob, this.avatarBlob) &&
          other.remark == this.remark &&
          other.isDefault == this.isDefault &&
          other.archivedAt == this.archivedAt &&
          other.sortOrder == this.sortOrder &&
          other.createdAt == this.createdAt &&
          other.updatedAtMs == this.updatedAtMs &&
          other.archiveUpdatedAtMs == this.archiveUpdatedAtMs);
}

class PoopersCompanion extends UpdateCompanion<Pooper> {
  final Value<String> id;
  final Value<String> name;
  final Value<String?> iconKey;
  final Value<Uint8List?> avatarBlob;
  final Value<String?> remark;
  final Value<bool> isDefault;
  final Value<DateTime?> archivedAt;
  final Value<int> sortOrder;
  final Value<DateTime> createdAt;
  final Value<int> updatedAtMs;
  final Value<int> archiveUpdatedAtMs;
  final Value<int> rowid;
  const PoopersCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.iconKey = const Value.absent(),
    this.avatarBlob = const Value.absent(),
    this.remark = const Value.absent(),
    this.isDefault = const Value.absent(),
    this.archivedAt = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAtMs = const Value.absent(),
    this.archiveUpdatedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PoopersCompanion.insert({
    this.id = const Value.absent(),
    required String name,
    this.iconKey = const Value.absent(),
    this.avatarBlob = const Value.absent(),
    this.remark = const Value.absent(),
    this.isDefault = const Value.absent(),
    this.archivedAt = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAtMs = const Value.absent(),
    this.archiveUpdatedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : name = Value(name);
  static Insertable<Pooper> custom({
    Expression<String>? id,
    Expression<String>? name,
    Expression<String>? iconKey,
    Expression<Uint8List>? avatarBlob,
    Expression<String>? remark,
    Expression<bool>? isDefault,
    Expression<DateTime>? archivedAt,
    Expression<int>? sortOrder,
    Expression<DateTime>? createdAt,
    Expression<int>? updatedAtMs,
    Expression<int>? archiveUpdatedAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (iconKey != null) 'icon_key': iconKey,
      if (avatarBlob != null) 'avatar_blob': avatarBlob,
      if (remark != null) 'remark': remark,
      if (isDefault != null) 'is_default': isDefault,
      if (archivedAt != null) 'archived_at': archivedAt,
      if (sortOrder != null) 'sort_order': sortOrder,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAtMs != null) 'updated_at_ms': updatedAtMs,
      if (archiveUpdatedAtMs != null)
        'archive_updated_at_ms': archiveUpdatedAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PoopersCompanion copyWith({
    Value<String>? id,
    Value<String>? name,
    Value<String?>? iconKey,
    Value<Uint8List?>? avatarBlob,
    Value<String?>? remark,
    Value<bool>? isDefault,
    Value<DateTime?>? archivedAt,
    Value<int>? sortOrder,
    Value<DateTime>? createdAt,
    Value<int>? updatedAtMs,
    Value<int>? archiveUpdatedAtMs,
    Value<int>? rowid,
  }) {
    return PoopersCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      iconKey: iconKey ?? this.iconKey,
      avatarBlob: avatarBlob ?? this.avatarBlob,
      remark: remark ?? this.remark,
      isDefault: isDefault ?? this.isDefault,
      archivedAt: archivedAt ?? this.archivedAt,
      sortOrder: sortOrder ?? this.sortOrder,
      createdAt: createdAt ?? this.createdAt,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      archiveUpdatedAtMs: archiveUpdatedAtMs ?? this.archiveUpdatedAtMs,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (iconKey.present) {
      map['icon_key'] = Variable<String>(iconKey.value);
    }
    if (avatarBlob.present) {
      map['avatar_blob'] = Variable<Uint8List>(avatarBlob.value);
    }
    if (remark.present) {
      map['remark'] = Variable<String>(remark.value);
    }
    if (isDefault.present) {
      map['is_default'] = Variable<bool>(isDefault.value);
    }
    if (archivedAt.present) {
      map['archived_at'] = Variable<DateTime>(archivedAt.value);
    }
    if (sortOrder.present) {
      map['sort_order'] = Variable<int>(sortOrder.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (updatedAtMs.present) {
      map['updated_at_ms'] = Variable<int>(updatedAtMs.value);
    }
    if (archiveUpdatedAtMs.present) {
      map['archive_updated_at_ms'] = Variable<int>(archiveUpdatedAtMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PoopersCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('iconKey: $iconKey, ')
          ..write('avatarBlob: $avatarBlob, ')
          ..write('remark: $remark, ')
          ..write('isDefault: $isDefault, ')
          ..write('archivedAt: $archivedAt, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAtMs: $updatedAtMs, ')
          ..write('archiveUpdatedAtMs: $archiveUpdatedAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PoopRecordsTable extends PoopRecords
    with TableInfo<$PoopRecordsTable, PoopRecord> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PoopRecordsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    clientDefault: newId,
  );
  static const VerificationMeta _pooperIdMeta = const VerificationMeta(
    'pooperId',
  );
  @override
  late final GeneratedColumn<String> pooperId = GeneratedColumn<String>(
    'pooper_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES poopers (id) ON DELETE RESTRICT',
    ),
  );
  static const VerificationMeta _startedAtMeta = const VerificationMeta(
    'startedAt',
  );
  @override
  late final GeneratedColumn<DateTime> startedAt = GeneratedColumn<DateTime>(
    'started_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _endedAtMeta = const VerificationMeta(
    'endedAt',
  );
  @override
  late final GeneratedColumn<DateTime> endedAt = GeneratedColumn<DateTime>(
    'ended_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _endUnknownMeta = const VerificationMeta(
    'endUnknown',
  );
  @override
  late final GeneratedColumn<bool> endUnknown = GeneratedColumn<bool>(
    'end_unknown',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("end_unknown" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _bristolTypeMeta = const VerificationMeta(
    'bristolType',
  );
  @override
  late final GeneratedColumn<int> bristolType = GeneratedColumn<int>(
    'bristol_type',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    clientDefault: DateTime.now,
  );
  static const VerificationMeta _updatedAtMsMeta = const VerificationMeta(
    'updatedAtMs',
  );
  @override
  late final GeneratedColumn<int> updatedAtMs = GeneratedColumn<int>(
    'updated_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    clientDefault: nowEpochMs,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    pooperId,
    startedAt,
    endedAt,
    endUnknown,
    bristolType,
    createdAt,
    updatedAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'poop_records';
  @override
  VerificationContext validateIntegrity(
    Insertable<PoopRecord> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('pooper_id')) {
      context.handle(
        _pooperIdMeta,
        pooperId.isAcceptableOrUnknown(data['pooper_id']!, _pooperIdMeta),
      );
    } else if (isInserting) {
      context.missing(_pooperIdMeta);
    }
    if (data.containsKey('started_at')) {
      context.handle(
        _startedAtMeta,
        startedAt.isAcceptableOrUnknown(data['started_at']!, _startedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_startedAtMeta);
    }
    if (data.containsKey('ended_at')) {
      context.handle(
        _endedAtMeta,
        endedAt.isAcceptableOrUnknown(data['ended_at']!, _endedAtMeta),
      );
    }
    if (data.containsKey('end_unknown')) {
      context.handle(
        _endUnknownMeta,
        endUnknown.isAcceptableOrUnknown(data['end_unknown']!, _endUnknownMeta),
      );
    }
    if (data.containsKey('bristol_type')) {
      context.handle(
        _bristolTypeMeta,
        bristolType.isAcceptableOrUnknown(
          data['bristol_type']!,
          _bristolTypeMeta,
        ),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    }
    if (data.containsKey('updated_at_ms')) {
      context.handle(
        _updatedAtMsMeta,
        updatedAtMs.isAcceptableOrUnknown(
          data['updated_at_ms']!,
          _updatedAtMsMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PoopRecord map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PoopRecord(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      pooperId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}pooper_id'],
      )!,
      startedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}started_at'],
      )!,
      endedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}ended_at'],
      ),
      endUnknown: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}end_unknown'],
      )!,
      bristolType: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}bristol_type'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at_ms'],
      )!,
    );
  }

  @override
  $PoopRecordsTable createAlias(String alias) {
    return $PoopRecordsTable(attachedDatabase, alias);
  }
}

class PoopRecord extends DataClass implements Insertable<PoopRecord> {
  final String id;

  /// ⚠ **故意不用 `KeyAction.cascade`。**
  ///
  /// 用 `restrict`：万一有人写了 `DELETE FROM poopers`，数据库会直接报错，
  /// 而不是把历史记录一起悄悄删掉。数据丢失应该是响亮的失败，不是静默的成功。
  /// 真要彻底删除，走设置页的「危险操作」，它会先明确删掉记录再删人。
  final String pooperId;

  /// 开始时间。**必填**，也是这条记录归属哪一天的依据（跨零点按开始时间归属）。
  final DateTime startedAt;

  /// 结束时间。**非必填** —— 这是需求里明确要求的。
  ///
  /// 但"没有结束时间"**不等于**"正在屙"，见 [endUnknown]。
  final DateTime? endedAt;

  /// 用户明确表示"没记结束时间"。
  ///
  /// 不加这个字段的话，"没有结束时间"会被当成"还在进行中"，
  /// 于是忘点一次结束，那条记录就永远挂着，还会被唯一索引挡住下一次记录。
  ///
  /// 不变式：`endedAt != null ⇒ endUnknown == false`。
  final bool endUnknown;

  /// 布里斯托大便分类法分型（可选，`1..7` 或 `NULL`）。
  ///
  /// 1~2 偏干 / 3~5 正常理想 / 6~7 偏稀。留空不影响快速打卡体验，
  /// 旧版备份与未升级的同步端缺省时统一按 `NULL` 兼容处理。
  final int? bristolType;
  final DateTime createdAt;

  /// 最后一次业务修改时间戳（UTC 毫秒），用于 v2 多端增量同步 LWW 裁决。
  final int updatedAtMs;
  const PoopRecord({
    required this.id,
    required this.pooperId,
    required this.startedAt,
    this.endedAt,
    required this.endUnknown,
    this.bristolType,
    required this.createdAt,
    required this.updatedAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['pooper_id'] = Variable<String>(pooperId);
    map['started_at'] = Variable<DateTime>(startedAt);
    if (!nullToAbsent || endedAt != null) {
      map['ended_at'] = Variable<DateTime>(endedAt);
    }
    map['end_unknown'] = Variable<bool>(endUnknown);
    if (!nullToAbsent || bristolType != null) {
      map['bristol_type'] = Variable<int>(bristolType);
    }
    map['created_at'] = Variable<DateTime>(createdAt);
    map['updated_at_ms'] = Variable<int>(updatedAtMs);
    return map;
  }

  PoopRecordsCompanion toCompanion(bool nullToAbsent) {
    return PoopRecordsCompanion(
      id: Value(id),
      pooperId: Value(pooperId),
      startedAt: Value(startedAt),
      endedAt: endedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(endedAt),
      endUnknown: Value(endUnknown),
      bristolType: bristolType == null && nullToAbsent
          ? const Value.absent()
          : Value(bristolType),
      createdAt: Value(createdAt),
      updatedAtMs: Value(updatedAtMs),
    );
  }

  factory PoopRecord.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PoopRecord(
      id: serializer.fromJson<String>(json['id']),
      pooperId: serializer.fromJson<String>(json['pooperId']),
      startedAt: serializer.fromJson<DateTime>(json['startedAt']),
      endedAt: serializer.fromJson<DateTime?>(json['endedAt']),
      endUnknown: serializer.fromJson<bool>(json['endUnknown']),
      bristolType: serializer.fromJson<int?>(json['bristolType']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      updatedAtMs: serializer.fromJson<int>(json['updatedAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'pooperId': serializer.toJson<String>(pooperId),
      'startedAt': serializer.toJson<DateTime>(startedAt),
      'endedAt': serializer.toJson<DateTime?>(endedAt),
      'endUnknown': serializer.toJson<bool>(endUnknown),
      'bristolType': serializer.toJson<int?>(bristolType),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'updatedAtMs': serializer.toJson<int>(updatedAtMs),
    };
  }

  PoopRecord copyWith({
    String? id,
    String? pooperId,
    DateTime? startedAt,
    Value<DateTime?> endedAt = const Value.absent(),
    bool? endUnknown,
    Value<int?> bristolType = const Value.absent(),
    DateTime? createdAt,
    int? updatedAtMs,
  }) => PoopRecord(
    id: id ?? this.id,
    pooperId: pooperId ?? this.pooperId,
    startedAt: startedAt ?? this.startedAt,
    endedAt: endedAt.present ? endedAt.value : this.endedAt,
    endUnknown: endUnknown ?? this.endUnknown,
    bristolType: bristolType.present ? bristolType.value : this.bristolType,
    createdAt: createdAt ?? this.createdAt,
    updatedAtMs: updatedAtMs ?? this.updatedAtMs,
  );
  PoopRecord copyWithCompanion(PoopRecordsCompanion data) {
    return PoopRecord(
      id: data.id.present ? data.id.value : this.id,
      pooperId: data.pooperId.present ? data.pooperId.value : this.pooperId,
      startedAt: data.startedAt.present ? data.startedAt.value : this.startedAt,
      endedAt: data.endedAt.present ? data.endedAt.value : this.endedAt,
      endUnknown: data.endUnknown.present
          ? data.endUnknown.value
          : this.endUnknown,
      bristolType: data.bristolType.present
          ? data.bristolType.value
          : this.bristolType,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAtMs: data.updatedAtMs.present
          ? data.updatedAtMs.value
          : this.updatedAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PoopRecord(')
          ..write('id: $id, ')
          ..write('pooperId: $pooperId, ')
          ..write('startedAt: $startedAt, ')
          ..write('endedAt: $endedAt, ')
          ..write('endUnknown: $endUnknown, ')
          ..write('bristolType: $bristolType, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAtMs: $updatedAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    pooperId,
    startedAt,
    endedAt,
    endUnknown,
    bristolType,
    createdAt,
    updatedAtMs,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PoopRecord &&
          other.id == this.id &&
          other.pooperId == this.pooperId &&
          other.startedAt == this.startedAt &&
          other.endedAt == this.endedAt &&
          other.endUnknown == this.endUnknown &&
          other.bristolType == this.bristolType &&
          other.createdAt == this.createdAt &&
          other.updatedAtMs == this.updatedAtMs);
}

class PoopRecordsCompanion extends UpdateCompanion<PoopRecord> {
  final Value<String> id;
  final Value<String> pooperId;
  final Value<DateTime> startedAt;
  final Value<DateTime?> endedAt;
  final Value<bool> endUnknown;
  final Value<int?> bristolType;
  final Value<DateTime> createdAt;
  final Value<int> updatedAtMs;
  final Value<int> rowid;
  const PoopRecordsCompanion({
    this.id = const Value.absent(),
    this.pooperId = const Value.absent(),
    this.startedAt = const Value.absent(),
    this.endedAt = const Value.absent(),
    this.endUnknown = const Value.absent(),
    this.bristolType = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PoopRecordsCompanion.insert({
    this.id = const Value.absent(),
    required String pooperId,
    required DateTime startedAt,
    this.endedAt = const Value.absent(),
    this.endUnknown = const Value.absent(),
    this.bristolType = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : pooperId = Value(pooperId),
       startedAt = Value(startedAt);
  static Insertable<PoopRecord> custom({
    Expression<String>? id,
    Expression<String>? pooperId,
    Expression<DateTime>? startedAt,
    Expression<DateTime>? endedAt,
    Expression<bool>? endUnknown,
    Expression<int>? bristolType,
    Expression<DateTime>? createdAt,
    Expression<int>? updatedAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (pooperId != null) 'pooper_id': pooperId,
      if (startedAt != null) 'started_at': startedAt,
      if (endedAt != null) 'ended_at': endedAt,
      if (endUnknown != null) 'end_unknown': endUnknown,
      if (bristolType != null) 'bristol_type': bristolType,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAtMs != null) 'updated_at_ms': updatedAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PoopRecordsCompanion copyWith({
    Value<String>? id,
    Value<String>? pooperId,
    Value<DateTime>? startedAt,
    Value<DateTime?>? endedAt,
    Value<bool>? endUnknown,
    Value<int?>? bristolType,
    Value<DateTime>? createdAt,
    Value<int>? updatedAtMs,
    Value<int>? rowid,
  }) {
    return PoopRecordsCompanion(
      id: id ?? this.id,
      pooperId: pooperId ?? this.pooperId,
      startedAt: startedAt ?? this.startedAt,
      endedAt: endedAt ?? this.endedAt,
      endUnknown: endUnknown ?? this.endUnknown,
      bristolType: bristolType ?? this.bristolType,
      createdAt: createdAt ?? this.createdAt,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (pooperId.present) {
      map['pooper_id'] = Variable<String>(pooperId.value);
    }
    if (startedAt.present) {
      map['started_at'] = Variable<DateTime>(startedAt.value);
    }
    if (endedAt.present) {
      map['ended_at'] = Variable<DateTime>(endedAt.value);
    }
    if (endUnknown.present) {
      map['end_unknown'] = Variable<bool>(endUnknown.value);
    }
    if (bristolType.present) {
      map['bristol_type'] = Variable<int>(bristolType.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (updatedAtMs.present) {
      map['updated_at_ms'] = Variable<int>(updatedAtMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PoopRecordsCompanion(')
          ..write('id: $id, ')
          ..write('pooperId: $pooperId, ')
          ..write('startedAt: $startedAt, ')
          ..write('endedAt: $endedAt, ')
          ..write('endUnknown: $endUnknown, ')
          ..write('bristolType: $bristolType, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAtMs: $updatedAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PoopNotesTable extends PoopNotes
    with TableInfo<$PoopNotesTable, PoopNote> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PoopNotesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    clientDefault: newId,
  );
  static const VerificationMeta _recordIdMeta = const VerificationMeta(
    'recordId',
  );
  @override
  late final GeneratedColumn<String> recordId = GeneratedColumn<String>(
    'record_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES poop_records (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _contentMeta = const VerificationMeta(
    'content',
  );
  @override
  late final GeneratedColumn<String> content = GeneratedColumn<String>(
    'content',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _notedAtMeta = const VerificationMeta(
    'notedAt',
  );
  @override
  late final GeneratedColumn<DateTime> notedAt = GeneratedColumn<DateTime>(
    'noted_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    clientDefault: DateTime.now,
  );
  static const VerificationMeta _updatedAtMsMeta = const VerificationMeta(
    'updatedAtMs',
  );
  @override
  late final GeneratedColumn<int> updatedAtMs = GeneratedColumn<int>(
    'updated_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    clientDefault: nowEpochMs,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    recordId,
    content,
    notedAt,
    createdAt,
    updatedAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'poop_notes';
  @override
  VerificationContext validateIntegrity(
    Insertable<PoopNote> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('record_id')) {
      context.handle(
        _recordIdMeta,
        recordId.isAcceptableOrUnknown(data['record_id']!, _recordIdMeta),
      );
    } else if (isInserting) {
      context.missing(_recordIdMeta);
    }
    if (data.containsKey('content')) {
      context.handle(
        _contentMeta,
        content.isAcceptableOrUnknown(data['content']!, _contentMeta),
      );
    } else if (isInserting) {
      context.missing(_contentMeta);
    }
    if (data.containsKey('noted_at')) {
      context.handle(
        _notedAtMeta,
        notedAt.isAcceptableOrUnknown(data['noted_at']!, _notedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_notedAtMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    }
    if (data.containsKey('updated_at_ms')) {
      context.handle(
        _updatedAtMsMeta,
        updatedAtMs.isAcceptableOrUnknown(
          data['updated_at_ms']!,
          _updatedAtMsMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PoopNote map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PoopNote(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      recordId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}record_id'],
      )!,
      content: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}content'],
      )!,
      notedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}noted_at'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at_ms'],
      )!,
    );
  }

  @override
  $PoopNotesTable createAlias(String alias) {
    return $PoopNotesTable(attachedDatabase, alias);
  }
}

class PoopNote extends DataClass implements Insertable<PoopNote> {
  final String id;

  /// 备注**属于**记录，记录没了备注也没意义，所以这里用 CASCADE 是对的。
  final String recordId;
  final String content;

  /// 这条备注写下的时刻（"实时的时间"）。
  final DateTime notedAt;
  final DateTime createdAt;

  /// 最后一次业务修改时间戳（UTC 毫秒），用于 v2 多端增量同步 LWW 裁决。
  final int updatedAtMs;
  const PoopNote({
    required this.id,
    required this.recordId,
    required this.content,
    required this.notedAt,
    required this.createdAt,
    required this.updatedAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['record_id'] = Variable<String>(recordId);
    map['content'] = Variable<String>(content);
    map['noted_at'] = Variable<DateTime>(notedAt);
    map['created_at'] = Variable<DateTime>(createdAt);
    map['updated_at_ms'] = Variable<int>(updatedAtMs);
    return map;
  }

  PoopNotesCompanion toCompanion(bool nullToAbsent) {
    return PoopNotesCompanion(
      id: Value(id),
      recordId: Value(recordId),
      content: Value(content),
      notedAt: Value(notedAt),
      createdAt: Value(createdAt),
      updatedAtMs: Value(updatedAtMs),
    );
  }

  factory PoopNote.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PoopNote(
      id: serializer.fromJson<String>(json['id']),
      recordId: serializer.fromJson<String>(json['recordId']),
      content: serializer.fromJson<String>(json['content']),
      notedAt: serializer.fromJson<DateTime>(json['notedAt']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      updatedAtMs: serializer.fromJson<int>(json['updatedAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'recordId': serializer.toJson<String>(recordId),
      'content': serializer.toJson<String>(content),
      'notedAt': serializer.toJson<DateTime>(notedAt),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'updatedAtMs': serializer.toJson<int>(updatedAtMs),
    };
  }

  PoopNote copyWith({
    String? id,
    String? recordId,
    String? content,
    DateTime? notedAt,
    DateTime? createdAt,
    int? updatedAtMs,
  }) => PoopNote(
    id: id ?? this.id,
    recordId: recordId ?? this.recordId,
    content: content ?? this.content,
    notedAt: notedAt ?? this.notedAt,
    createdAt: createdAt ?? this.createdAt,
    updatedAtMs: updatedAtMs ?? this.updatedAtMs,
  );
  PoopNote copyWithCompanion(PoopNotesCompanion data) {
    return PoopNote(
      id: data.id.present ? data.id.value : this.id,
      recordId: data.recordId.present ? data.recordId.value : this.recordId,
      content: data.content.present ? data.content.value : this.content,
      notedAt: data.notedAt.present ? data.notedAt.value : this.notedAt,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAtMs: data.updatedAtMs.present
          ? data.updatedAtMs.value
          : this.updatedAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PoopNote(')
          ..write('id: $id, ')
          ..write('recordId: $recordId, ')
          ..write('content: $content, ')
          ..write('notedAt: $notedAt, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAtMs: $updatedAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, recordId, content, notedAt, createdAt, updatedAtMs);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PoopNote &&
          other.id == this.id &&
          other.recordId == this.recordId &&
          other.content == this.content &&
          other.notedAt == this.notedAt &&
          other.createdAt == this.createdAt &&
          other.updatedAtMs == this.updatedAtMs);
}

class PoopNotesCompanion extends UpdateCompanion<PoopNote> {
  final Value<String> id;
  final Value<String> recordId;
  final Value<String> content;
  final Value<DateTime> notedAt;
  final Value<DateTime> createdAt;
  final Value<int> updatedAtMs;
  final Value<int> rowid;
  const PoopNotesCompanion({
    this.id = const Value.absent(),
    this.recordId = const Value.absent(),
    this.content = const Value.absent(),
    this.notedAt = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PoopNotesCompanion.insert({
    this.id = const Value.absent(),
    required String recordId,
    required String content,
    required DateTime notedAt,
    this.createdAt = const Value.absent(),
    this.updatedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : recordId = Value(recordId),
       content = Value(content),
       notedAt = Value(notedAt);
  static Insertable<PoopNote> custom({
    Expression<String>? id,
    Expression<String>? recordId,
    Expression<String>? content,
    Expression<DateTime>? notedAt,
    Expression<DateTime>? createdAt,
    Expression<int>? updatedAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (recordId != null) 'record_id': recordId,
      if (content != null) 'content': content,
      if (notedAt != null) 'noted_at': notedAt,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAtMs != null) 'updated_at_ms': updatedAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PoopNotesCompanion copyWith({
    Value<String>? id,
    Value<String>? recordId,
    Value<String>? content,
    Value<DateTime>? notedAt,
    Value<DateTime>? createdAt,
    Value<int>? updatedAtMs,
    Value<int>? rowid,
  }) {
    return PoopNotesCompanion(
      id: id ?? this.id,
      recordId: recordId ?? this.recordId,
      content: content ?? this.content,
      notedAt: notedAt ?? this.notedAt,
      createdAt: createdAt ?? this.createdAt,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (recordId.present) {
      map['record_id'] = Variable<String>(recordId.value);
    }
    if (content.present) {
      map['content'] = Variable<String>(content.value);
    }
    if (notedAt.present) {
      map['noted_at'] = Variable<DateTime>(notedAt.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (updatedAtMs.present) {
      map['updated_at_ms'] = Variable<int>(updatedAtMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PoopNotesCompanion(')
          ..write('id: $id, ')
          ..write('recordId: $recordId, ')
          ..write('content: $content, ')
          ..write('notedAt: $notedAt, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAtMs: $updatedAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $NoteTemplatesTable extends NoteTemplates
    with TableInfo<$NoteTemplatesTable, NoteTemplate> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $NoteTemplatesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    clientDefault: newId,
  );
  static const VerificationMeta _contentMeta = const VerificationMeta(
    'content',
  );
  @override
  late final GeneratedColumn<String> content = GeneratedColumn<String>(
    'content',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _useCountMeta = const VerificationMeta(
    'useCount',
  );
  @override
  late final GeneratedColumn<int> useCount = GeneratedColumn<int>(
    'use_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _sortOrderMeta = const VerificationMeta(
    'sortOrder',
  );
  @override
  late final GeneratedColumn<int> sortOrder = GeneratedColumn<int>(
    'sort_order',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    clientDefault: DateTime.now,
  );
  static const VerificationMeta _updatedAtMsMeta = const VerificationMeta(
    'updatedAtMs',
  );
  @override
  late final GeneratedColumn<int> updatedAtMs = GeneratedColumn<int>(
    'updated_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    clientDefault: nowEpochMs,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    content,
    useCount,
    sortOrder,
    createdAt,
    updatedAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'note_templates';
  @override
  VerificationContext validateIntegrity(
    Insertable<NoteTemplate> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('content')) {
      context.handle(
        _contentMeta,
        content.isAcceptableOrUnknown(data['content']!, _contentMeta),
      );
    } else if (isInserting) {
      context.missing(_contentMeta);
    }
    if (data.containsKey('use_count')) {
      context.handle(
        _useCountMeta,
        useCount.isAcceptableOrUnknown(data['use_count']!, _useCountMeta),
      );
    }
    if (data.containsKey('sort_order')) {
      context.handle(
        _sortOrderMeta,
        sortOrder.isAcceptableOrUnknown(data['sort_order']!, _sortOrderMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    }
    if (data.containsKey('updated_at_ms')) {
      context.handle(
        _updatedAtMsMeta,
        updatedAtMs.isAcceptableOrUnknown(
          data['updated_at_ms']!,
          _updatedAtMsMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  NoteTemplate map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return NoteTemplate(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      content: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}content'],
      )!,
      useCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}use_count'],
      )!,
      sortOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sort_order'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at_ms'],
      )!,
    );
  }

  @override
  $NoteTemplatesTable createAlias(String alias) {
    return $NoteTemplatesTable(attachedDatabase, alias);
  }
}

class NoteTemplate extends DataClass implements Insertable<NoteTemplate> {
  final String id;
  final String content;

  /// 用过几次。用来排序和显示"常用"。
  final int useCount;
  final int sortOrder;
  final DateTime createdAt;

  /// 最后一次业务修改时间戳（UTC 毫秒），用于 v2 多端增量同步 LWW 裁决。
  final int updatedAtMs;
  const NoteTemplate({
    required this.id,
    required this.content,
    required this.useCount,
    required this.sortOrder,
    required this.createdAt,
    required this.updatedAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['content'] = Variable<String>(content);
    map['use_count'] = Variable<int>(useCount);
    map['sort_order'] = Variable<int>(sortOrder);
    map['created_at'] = Variable<DateTime>(createdAt);
    map['updated_at_ms'] = Variable<int>(updatedAtMs);
    return map;
  }

  NoteTemplatesCompanion toCompanion(bool nullToAbsent) {
    return NoteTemplatesCompanion(
      id: Value(id),
      content: Value(content),
      useCount: Value(useCount),
      sortOrder: Value(sortOrder),
      createdAt: Value(createdAt),
      updatedAtMs: Value(updatedAtMs),
    );
  }

  factory NoteTemplate.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return NoteTemplate(
      id: serializer.fromJson<String>(json['id']),
      content: serializer.fromJson<String>(json['content']),
      useCount: serializer.fromJson<int>(json['useCount']),
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      updatedAtMs: serializer.fromJson<int>(json['updatedAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'content': serializer.toJson<String>(content),
      'useCount': serializer.toJson<int>(useCount),
      'sortOrder': serializer.toJson<int>(sortOrder),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'updatedAtMs': serializer.toJson<int>(updatedAtMs),
    };
  }

  NoteTemplate copyWith({
    String? id,
    String? content,
    int? useCount,
    int? sortOrder,
    DateTime? createdAt,
    int? updatedAtMs,
  }) => NoteTemplate(
    id: id ?? this.id,
    content: content ?? this.content,
    useCount: useCount ?? this.useCount,
    sortOrder: sortOrder ?? this.sortOrder,
    createdAt: createdAt ?? this.createdAt,
    updatedAtMs: updatedAtMs ?? this.updatedAtMs,
  );
  NoteTemplate copyWithCompanion(NoteTemplatesCompanion data) {
    return NoteTemplate(
      id: data.id.present ? data.id.value : this.id,
      content: data.content.present ? data.content.value : this.content,
      useCount: data.useCount.present ? data.useCount.value : this.useCount,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAtMs: data.updatedAtMs.present
          ? data.updatedAtMs.value
          : this.updatedAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('NoteTemplate(')
          ..write('id: $id, ')
          ..write('content: $content, ')
          ..write('useCount: $useCount, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAtMs: $updatedAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, content, useCount, sortOrder, createdAt, updatedAtMs);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is NoteTemplate &&
          other.id == this.id &&
          other.content == this.content &&
          other.useCount == this.useCount &&
          other.sortOrder == this.sortOrder &&
          other.createdAt == this.createdAt &&
          other.updatedAtMs == this.updatedAtMs);
}

class NoteTemplatesCompanion extends UpdateCompanion<NoteTemplate> {
  final Value<String> id;
  final Value<String> content;
  final Value<int> useCount;
  final Value<int> sortOrder;
  final Value<DateTime> createdAt;
  final Value<int> updatedAtMs;
  final Value<int> rowid;
  const NoteTemplatesCompanion({
    this.id = const Value.absent(),
    this.content = const Value.absent(),
    this.useCount = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  NoteTemplatesCompanion.insert({
    this.id = const Value.absent(),
    required String content,
    this.useCount = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : content = Value(content);
  static Insertable<NoteTemplate> custom({
    Expression<String>? id,
    Expression<String>? content,
    Expression<int>? useCount,
    Expression<int>? sortOrder,
    Expression<DateTime>? createdAt,
    Expression<int>? updatedAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (content != null) 'content': content,
      if (useCount != null) 'use_count': useCount,
      if (sortOrder != null) 'sort_order': sortOrder,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAtMs != null) 'updated_at_ms': updatedAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  NoteTemplatesCompanion copyWith({
    Value<String>? id,
    Value<String>? content,
    Value<int>? useCount,
    Value<int>? sortOrder,
    Value<DateTime>? createdAt,
    Value<int>? updatedAtMs,
    Value<int>? rowid,
  }) {
    return NoteTemplatesCompanion(
      id: id ?? this.id,
      content: content ?? this.content,
      useCount: useCount ?? this.useCount,
      sortOrder: sortOrder ?? this.sortOrder,
      createdAt: createdAt ?? this.createdAt,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (content.present) {
      map['content'] = Variable<String>(content.value);
    }
    if (useCount.present) {
      map['use_count'] = Variable<int>(useCount.value);
    }
    if (sortOrder.present) {
      map['sort_order'] = Variable<int>(sortOrder.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (updatedAtMs.present) {
      map['updated_at_ms'] = Variable<int>(updatedAtMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('NoteTemplatesCompanion(')
          ..write('id: $id, ')
          ..write('content: $content, ')
          ..write('useCount: $useCount, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAtMs: $updatedAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $HolidaysTable extends Holidays with TableInfo<$HolidaysTable, Holiday> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $HolidaysTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _dateMeta = const VerificationMeta('date');
  @override
  late final GeneratedColumn<String> date = GeneratedColumn<String>(
    'date',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _isOffDayMeta = const VerificationMeta(
    'isOffDay',
  );
  @override
  late final GeneratedColumn<bool> isOffDay = GeneratedColumn<bool>(
    'is_off_day',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_off_day" IN (0, 1))',
    ),
  );
  @override
  List<GeneratedColumn> get $columns => [date, name, isOffDay];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'holidays';
  @override
  VerificationContext validateIntegrity(
    Insertable<Holiday> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('date')) {
      context.handle(
        _dateMeta,
        date.isAcceptableOrUnknown(data['date']!, _dateMeta),
      );
    } else if (isInserting) {
      context.missing(_dateMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    }
    if (data.containsKey('is_off_day')) {
      context.handle(
        _isOffDayMeta,
        isOffDay.isAcceptableOrUnknown(data['is_off_day']!, _isOffDayMeta),
      );
    } else if (isInserting) {
      context.missing(_isOffDayMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {date};
  @override
  Holiday map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Holiday(
      date: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}date'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      ),
      isOffDay: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_off_day'],
      )!,
    );
  }

  @override
  $HolidaysTable createAlias(String alias) {
    return $HolidaysTable(attachedDatabase, alias);
  }
}

class Holiday extends DataClass implements Insertable<Holiday> {
  /// `YYYY-MM-DD`
  final String date;
  final String? name;
  final bool isOffDay;
  const Holiday({required this.date, this.name, required this.isOffDay});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['date'] = Variable<String>(date);
    if (!nullToAbsent || name != null) {
      map['name'] = Variable<String>(name);
    }
    map['is_off_day'] = Variable<bool>(isOffDay);
    return map;
  }

  HolidaysCompanion toCompanion(bool nullToAbsent) {
    return HolidaysCompanion(
      date: Value(date),
      name: name == null && nullToAbsent ? const Value.absent() : Value(name),
      isOffDay: Value(isOffDay),
    );
  }

  factory Holiday.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Holiday(
      date: serializer.fromJson<String>(json['date']),
      name: serializer.fromJson<String?>(json['name']),
      isOffDay: serializer.fromJson<bool>(json['isOffDay']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'date': serializer.toJson<String>(date),
      'name': serializer.toJson<String?>(name),
      'isOffDay': serializer.toJson<bool>(isOffDay),
    };
  }

  Holiday copyWith({
    String? date,
    Value<String?> name = const Value.absent(),
    bool? isOffDay,
  }) => Holiday(
    date: date ?? this.date,
    name: name.present ? name.value : this.name,
    isOffDay: isOffDay ?? this.isOffDay,
  );
  Holiday copyWithCompanion(HolidaysCompanion data) {
    return Holiday(
      date: data.date.present ? data.date.value : this.date,
      name: data.name.present ? data.name.value : this.name,
      isOffDay: data.isOffDay.present ? data.isOffDay.value : this.isOffDay,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Holiday(')
          ..write('date: $date, ')
          ..write('name: $name, ')
          ..write('isOffDay: $isOffDay')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(date, name, isOffDay);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Holiday &&
          other.date == this.date &&
          other.name == this.name &&
          other.isOffDay == this.isOffDay);
}

class HolidaysCompanion extends UpdateCompanion<Holiday> {
  final Value<String> date;
  final Value<String?> name;
  final Value<bool> isOffDay;
  final Value<int> rowid;
  const HolidaysCompanion({
    this.date = const Value.absent(),
    this.name = const Value.absent(),
    this.isOffDay = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  HolidaysCompanion.insert({
    required String date,
    this.name = const Value.absent(),
    required bool isOffDay,
    this.rowid = const Value.absent(),
  }) : date = Value(date),
       isOffDay = Value(isOffDay);
  static Insertable<Holiday> custom({
    Expression<String>? date,
    Expression<String>? name,
    Expression<bool>? isOffDay,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (date != null) 'date': date,
      if (name != null) 'name': name,
      if (isOffDay != null) 'is_off_day': isOffDay,
      if (rowid != null) 'rowid': rowid,
    });
  }

  HolidaysCompanion copyWith({
    Value<String>? date,
    Value<String?>? name,
    Value<bool>? isOffDay,
    Value<int>? rowid,
  }) {
    return HolidaysCompanion(
      date: date ?? this.date,
      name: name ?? this.name,
      isOffDay: isOffDay ?? this.isOffDay,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (date.present) {
      map['date'] = Variable<String>(date.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (isOffDay.present) {
      map['is_off_day'] = Variable<bool>(isOffDay.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('HolidaysCompanion(')
          ..write('date: $date, ')
          ..write('name: $name, ')
          ..write('isOffDay: $isOffDay, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SyncTombstonesTable extends SyncTombstones
    with TableInfo<$SyncTombstonesTable, SyncTombstone> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SyncTombstonesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _entityTypeMeta = const VerificationMeta(
    'entityType',
  );
  @override
  late final GeneratedColumn<String> entityType = GeneratedColumn<String>(
    'entity_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _entityIdMeta = const VerificationMeta(
    'entityId',
  );
  @override
  late final GeneratedColumn<String> entityId = GeneratedColumn<String>(
    'entity_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deletedAtMsMeta = const VerificationMeta(
    'deletedAtMs',
  );
  @override
  late final GeneratedColumn<int> deletedAtMs = GeneratedColumn<int>(
    'deleted_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [entityType, entityId, deletedAtMs];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sync_tombstones';
  @override
  VerificationContext validateIntegrity(
    Insertable<SyncTombstone> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('entity_type')) {
      context.handle(
        _entityTypeMeta,
        entityType.isAcceptableOrUnknown(data['entity_type']!, _entityTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_entityTypeMeta);
    }
    if (data.containsKey('entity_id')) {
      context.handle(
        _entityIdMeta,
        entityId.isAcceptableOrUnknown(data['entity_id']!, _entityIdMeta),
      );
    } else if (isInserting) {
      context.missing(_entityIdMeta);
    }
    if (data.containsKey('deleted_at_ms')) {
      context.handle(
        _deletedAtMsMeta,
        deletedAtMs.isAcceptableOrUnknown(
          data['deleted_at_ms']!,
          _deletedAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_deletedAtMsMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {entityType, entityId};
  @override
  SyncTombstone map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SyncTombstone(
      entityType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entity_type'],
      )!,
      entityId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entity_id'],
      )!,
      deletedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}deleted_at_ms'],
      )!,
    );
  }

  @override
  $SyncTombstonesTable createAlias(String alias) {
    return $SyncTombstonesTable(attachedDatabase, alias);
  }
}

class SyncTombstone extends DataClass implements Insertable<SyncTombstone> {
  final String entityType;
  final String entityId;

  /// 删除动作发生时的 UTC 毫秒时间戳，用于与另一端修改时间做 LWW 比对。
  final int deletedAtMs;
  const SyncTombstone({
    required this.entityType,
    required this.entityId,
    required this.deletedAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['entity_type'] = Variable<String>(entityType);
    map['entity_id'] = Variable<String>(entityId);
    map['deleted_at_ms'] = Variable<int>(deletedAtMs);
    return map;
  }

  SyncTombstonesCompanion toCompanion(bool nullToAbsent) {
    return SyncTombstonesCompanion(
      entityType: Value(entityType),
      entityId: Value(entityId),
      deletedAtMs: Value(deletedAtMs),
    );
  }

  factory SyncTombstone.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SyncTombstone(
      entityType: serializer.fromJson<String>(json['entityType']),
      entityId: serializer.fromJson<String>(json['entityId']),
      deletedAtMs: serializer.fromJson<int>(json['deletedAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'entityType': serializer.toJson<String>(entityType),
      'entityId': serializer.toJson<String>(entityId),
      'deletedAtMs': serializer.toJson<int>(deletedAtMs),
    };
  }

  SyncTombstone copyWith({
    String? entityType,
    String? entityId,
    int? deletedAtMs,
  }) => SyncTombstone(
    entityType: entityType ?? this.entityType,
    entityId: entityId ?? this.entityId,
    deletedAtMs: deletedAtMs ?? this.deletedAtMs,
  );
  SyncTombstone copyWithCompanion(SyncTombstonesCompanion data) {
    return SyncTombstone(
      entityType: data.entityType.present
          ? data.entityType.value
          : this.entityType,
      entityId: data.entityId.present ? data.entityId.value : this.entityId,
      deletedAtMs: data.deletedAtMs.present
          ? data.deletedAtMs.value
          : this.deletedAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SyncTombstone(')
          ..write('entityType: $entityType, ')
          ..write('entityId: $entityId, ')
          ..write('deletedAtMs: $deletedAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(entityType, entityId, deletedAtMs);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SyncTombstone &&
          other.entityType == this.entityType &&
          other.entityId == this.entityId &&
          other.deletedAtMs == this.deletedAtMs);
}

class SyncTombstonesCompanion extends UpdateCompanion<SyncTombstone> {
  final Value<String> entityType;
  final Value<String> entityId;
  final Value<int> deletedAtMs;
  final Value<int> rowid;
  const SyncTombstonesCompanion({
    this.entityType = const Value.absent(),
    this.entityId = const Value.absent(),
    this.deletedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SyncTombstonesCompanion.insert({
    required String entityType,
    required String entityId,
    required int deletedAtMs,
    this.rowid = const Value.absent(),
  }) : entityType = Value(entityType),
       entityId = Value(entityId),
       deletedAtMs = Value(deletedAtMs);
  static Insertable<SyncTombstone> custom({
    Expression<String>? entityType,
    Expression<String>? entityId,
    Expression<int>? deletedAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (entityType != null) 'entity_type': entityType,
      if (entityId != null) 'entity_id': entityId,
      if (deletedAtMs != null) 'deleted_at_ms': deletedAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SyncTombstonesCompanion copyWith({
    Value<String>? entityType,
    Value<String>? entityId,
    Value<int>? deletedAtMs,
    Value<int>? rowid,
  }) {
    return SyncTombstonesCompanion(
      entityType: entityType ?? this.entityType,
      entityId: entityId ?? this.entityId,
      deletedAtMs: deletedAtMs ?? this.deletedAtMs,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (entityType.present) {
      map['entity_type'] = Variable<String>(entityType.value);
    }
    if (entityId.present) {
      map['entity_id'] = Variable<String>(entityId.value);
    }
    if (deletedAtMs.present) {
      map['deleted_at_ms'] = Variable<int>(deletedAtMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SyncTombstonesCompanion(')
          ..write('entityType: $entityType, ')
          ..write('entityId: $entityId, ')
          ..write('deletedAtMs: $deletedAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SyncOutboxTable extends SyncOutbox
    with TableInfo<$SyncOutboxTable, SyncOutboxItem> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SyncOutboxTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _entityTypeMeta = const VerificationMeta(
    'entityType',
  );
  @override
  late final GeneratedColumn<String> entityType = GeneratedColumn<String>(
    'entity_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _entityIdMeta = const VerificationMeta(
    'entityId',
  );
  @override
  late final GeneratedColumn<String> entityId = GeneratedColumn<String>(
    'entity_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMsMeta = const VerificationMeta(
    'updatedAtMs',
  );
  @override
  late final GeneratedColumn<int> updatedAtMs = GeneratedColumn<int>(
    'updated_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [entityType, entityId, updatedAtMs];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sync_outbox';
  @override
  VerificationContext validateIntegrity(
    Insertable<SyncOutboxItem> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('entity_type')) {
      context.handle(
        _entityTypeMeta,
        entityType.isAcceptableOrUnknown(data['entity_type']!, _entityTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_entityTypeMeta);
    }
    if (data.containsKey('entity_id')) {
      context.handle(
        _entityIdMeta,
        entityId.isAcceptableOrUnknown(data['entity_id']!, _entityIdMeta),
      );
    } else if (isInserting) {
      context.missing(_entityIdMeta);
    }
    if (data.containsKey('updated_at_ms')) {
      context.handle(
        _updatedAtMsMeta,
        updatedAtMs.isAcceptableOrUnknown(
          data['updated_at_ms']!,
          _updatedAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMsMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {entityType, entityId};
  @override
  SyncOutboxItem map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SyncOutboxItem(
      entityType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entity_type'],
      )!,
      entityId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entity_id'],
      )!,
      updatedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at_ms'],
      )!,
    );
  }

  @override
  $SyncOutboxTable createAlias(String alias) {
    return $SyncOutboxTable(attachedDatabase, alias);
  }
}

class SyncOutboxItem extends DataClass implements Insertable<SyncOutboxItem> {
  final String entityType;
  final String entityId;
  final int updatedAtMs;
  const SyncOutboxItem({
    required this.entityType,
    required this.entityId,
    required this.updatedAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['entity_type'] = Variable<String>(entityType);
    map['entity_id'] = Variable<String>(entityId);
    map['updated_at_ms'] = Variable<int>(updatedAtMs);
    return map;
  }

  SyncOutboxCompanion toCompanion(bool nullToAbsent) {
    return SyncOutboxCompanion(
      entityType: Value(entityType),
      entityId: Value(entityId),
      updatedAtMs: Value(updatedAtMs),
    );
  }

  factory SyncOutboxItem.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SyncOutboxItem(
      entityType: serializer.fromJson<String>(json['entityType']),
      entityId: serializer.fromJson<String>(json['entityId']),
      updatedAtMs: serializer.fromJson<int>(json['updatedAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'entityType': serializer.toJson<String>(entityType),
      'entityId': serializer.toJson<String>(entityId),
      'updatedAtMs': serializer.toJson<int>(updatedAtMs),
    };
  }

  SyncOutboxItem copyWith({
    String? entityType,
    String? entityId,
    int? updatedAtMs,
  }) => SyncOutboxItem(
    entityType: entityType ?? this.entityType,
    entityId: entityId ?? this.entityId,
    updatedAtMs: updatedAtMs ?? this.updatedAtMs,
  );
  SyncOutboxItem copyWithCompanion(SyncOutboxCompanion data) {
    return SyncOutboxItem(
      entityType: data.entityType.present
          ? data.entityType.value
          : this.entityType,
      entityId: data.entityId.present ? data.entityId.value : this.entityId,
      updatedAtMs: data.updatedAtMs.present
          ? data.updatedAtMs.value
          : this.updatedAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SyncOutboxItem(')
          ..write('entityType: $entityType, ')
          ..write('entityId: $entityId, ')
          ..write('updatedAtMs: $updatedAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(entityType, entityId, updatedAtMs);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SyncOutboxItem &&
          other.entityType == this.entityType &&
          other.entityId == this.entityId &&
          other.updatedAtMs == this.updatedAtMs);
}

class SyncOutboxCompanion extends UpdateCompanion<SyncOutboxItem> {
  final Value<String> entityType;
  final Value<String> entityId;
  final Value<int> updatedAtMs;
  final Value<int> rowid;
  const SyncOutboxCompanion({
    this.entityType = const Value.absent(),
    this.entityId = const Value.absent(),
    this.updatedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SyncOutboxCompanion.insert({
    required String entityType,
    required String entityId,
    required int updatedAtMs,
    this.rowid = const Value.absent(),
  }) : entityType = Value(entityType),
       entityId = Value(entityId),
       updatedAtMs = Value(updatedAtMs);
  static Insertable<SyncOutboxItem> custom({
    Expression<String>? entityType,
    Expression<String>? entityId,
    Expression<int>? updatedAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (entityType != null) 'entity_type': entityType,
      if (entityId != null) 'entity_id': entityId,
      if (updatedAtMs != null) 'updated_at_ms': updatedAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SyncOutboxCompanion copyWith({
    Value<String>? entityType,
    Value<String>? entityId,
    Value<int>? updatedAtMs,
    Value<int>? rowid,
  }) {
    return SyncOutboxCompanion(
      entityType: entityType ?? this.entityType,
      entityId: entityId ?? this.entityId,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (entityType.present) {
      map['entity_type'] = Variable<String>(entityType.value);
    }
    if (entityId.present) {
      map['entity_id'] = Variable<String>(entityId.value);
    }
    if (updatedAtMs.present) {
      map['updated_at_ms'] = Variable<int>(updatedAtMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SyncOutboxCompanion(')
          ..write('entityType: $entityType, ')
          ..write('entityId: $entityId, ')
          ..write('updatedAtMs: $updatedAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $TimeEntriesTable extends TimeEntries
    with TableInfo<$TimeEntriesTable, TimeEntry> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $TimeEntriesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    clientDefault: newId,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    additionalChecks: GeneratedColumn.checkTextLength(
      minTextLength: 1,
      maxTextLength: 60,
    ),
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('event'),
  );
  static const VerificationMeta _calendarTypeMeta = const VerificationMeta(
    'calendarType',
  );
  @override
  late final GeneratedColumn<String> calendarType = GeneratedColumn<String>(
    'calendar_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('solar'),
  );
  static const VerificationMeta _anchorDateMeta = const VerificationMeta(
    'anchorDate',
  );
  @override
  late final GeneratedColumn<String> anchorDate = GeneratedColumn<String>(
    'anchor_date',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _anchorTimeMeta = const VerificationMeta(
    'anchorTime',
  );
  @override
  late final GeneratedColumn<String> anchorTime = GeneratedColumn<String>(
    'anchor_time',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lunarYearMeta = const VerificationMeta(
    'lunarYear',
  );
  @override
  late final GeneratedColumn<int> lunarYear = GeneratedColumn<int>(
    'lunar_year',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lunarMonthMeta = const VerificationMeta(
    'lunarMonth',
  );
  @override
  late final GeneratedColumn<int> lunarMonth = GeneratedColumn<int>(
    'lunar_month',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lunarDayMeta = const VerificationMeta(
    'lunarDay',
  );
  @override
  late final GeneratedColumn<int> lunarDay = GeneratedColumn<int>(
    'lunar_day',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lunarIsLeapMeta = const VerificationMeta(
    'lunarIsLeap',
  );
  @override
  late final GeneratedColumn<bool> lunarIsLeap = GeneratedColumn<bool>(
    'lunar_is_leap',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("lunar_is_leap" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _repeatRuleMeta = const VerificationMeta(
    'repeatRule',
  );
  @override
  late final GeneratedColumn<String> repeatRule = GeneratedColumn<String>(
    'repeat_rule',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('none'),
  );
  static const VerificationMeta _includeStartDayMeta = const VerificationMeta(
    'includeStartDay',
  );
  @override
  late final GeneratedColumn<bool> includeStartDay = GeneratedColumn<bool>(
    'include_start_day',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("include_start_day" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  static const VerificationMeta _targetDaysMeta = const VerificationMeta(
    'targetDays',
  );
  @override
  late final GeneratedColumn<int> targetDays = GeneratedColumn<int>(
    'target_days',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _autoMilestonesJsonMeta =
      const VerificationMeta('autoMilestonesJson');
  @override
  late final GeneratedColumn<String> autoMilestonesJson =
      GeneratedColumn<String>(
        'auto_milestones_json',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _lastMetDateMeta = const VerificationMeta(
    'lastMetDate',
  );
  @override
  late final GeneratedColumn<String> lastMetDate = GeneratedColumn<String>(
    'last_met_date',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _nextMeetDateMeta = const VerificationMeta(
    'nextMeetDate',
  );
  @override
  late final GeneratedColumn<String> nextMeetDate = GeneratedColumn<String>(
    'next_meet_date',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _locationNoteMeta = const VerificationMeta(
    'locationNote',
  );
  @override
  late final GeneratedColumn<String> locationNote = GeneratedColumn<String>(
    'location_note',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _memberIdsJsonMeta = const VerificationMeta(
    'memberIdsJson',
  );
  @override
  late final GeneratedColumn<String> memberIdsJson = GeneratedColumn<String>(
    'member_ids_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _displayFormatMeta = const VerificationMeta(
    'displayFormat',
  );
  @override
  late final GeneratedColumn<String> displayFormat = GeneratedColumn<String>(
    'display_format',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('days'),
  );
  static const VerificationMeta _isPinnedMeta = const VerificationMeta(
    'isPinned',
  );
  @override
  late final GeneratedColumn<bool> isPinned = GeneratedColumn<bool>(
    'is_pinned',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_pinned" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _widgetStyleJsonMeta = const VerificationMeta(
    'widgetStyleJson',
  );
  @override
  late final GeneratedColumn<String> widgetStyleJson = GeneratedColumn<String>(
    'widget_style_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sortOrderMeta = const VerificationMeta(
    'sortOrder',
  );
  @override
  late final GeneratedColumn<int> sortOrder = GeneratedColumn<int>(
    'sort_order',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    clientDefault: DateTime.now,
  );
  static const VerificationMeta _updatedAtMsMeta = const VerificationMeta(
    'updatedAtMs',
  );
  @override
  late final GeneratedColumn<int> updatedAtMs = GeneratedColumn<int>(
    'updated_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    clientDefault: nowEpochMs,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    title,
    kind,
    calendarType,
    anchorDate,
    anchorTime,
    lunarYear,
    lunarMonth,
    lunarDay,
    lunarIsLeap,
    repeatRule,
    includeStartDay,
    targetDays,
    autoMilestonesJson,
    lastMetDate,
    nextMeetDate,
    locationNote,
    memberIdsJson,
    displayFormat,
    isPinned,
    widgetStyleJson,
    sortOrder,
    createdAt,
    updatedAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'time_entries';
  @override
  VerificationContext validateIntegrity(
    Insertable<TimeEntry> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    }
    if (data.containsKey('calendar_type')) {
      context.handle(
        _calendarTypeMeta,
        calendarType.isAcceptableOrUnknown(
          data['calendar_type']!,
          _calendarTypeMeta,
        ),
      );
    }
    if (data.containsKey('anchor_date')) {
      context.handle(
        _anchorDateMeta,
        anchorDate.isAcceptableOrUnknown(data['anchor_date']!, _anchorDateMeta),
      );
    } else if (isInserting) {
      context.missing(_anchorDateMeta);
    }
    if (data.containsKey('anchor_time')) {
      context.handle(
        _anchorTimeMeta,
        anchorTime.isAcceptableOrUnknown(data['anchor_time']!, _anchorTimeMeta),
      );
    }
    if (data.containsKey('lunar_year')) {
      context.handle(
        _lunarYearMeta,
        lunarYear.isAcceptableOrUnknown(data['lunar_year']!, _lunarYearMeta),
      );
    }
    if (data.containsKey('lunar_month')) {
      context.handle(
        _lunarMonthMeta,
        lunarMonth.isAcceptableOrUnknown(data['lunar_month']!, _lunarMonthMeta),
      );
    }
    if (data.containsKey('lunar_day')) {
      context.handle(
        _lunarDayMeta,
        lunarDay.isAcceptableOrUnknown(data['lunar_day']!, _lunarDayMeta),
      );
    }
    if (data.containsKey('lunar_is_leap')) {
      context.handle(
        _lunarIsLeapMeta,
        lunarIsLeap.isAcceptableOrUnknown(
          data['lunar_is_leap']!,
          _lunarIsLeapMeta,
        ),
      );
    }
    if (data.containsKey('repeat_rule')) {
      context.handle(
        _repeatRuleMeta,
        repeatRule.isAcceptableOrUnknown(data['repeat_rule']!, _repeatRuleMeta),
      );
    }
    if (data.containsKey('include_start_day')) {
      context.handle(
        _includeStartDayMeta,
        includeStartDay.isAcceptableOrUnknown(
          data['include_start_day']!,
          _includeStartDayMeta,
        ),
      );
    }
    if (data.containsKey('target_days')) {
      context.handle(
        _targetDaysMeta,
        targetDays.isAcceptableOrUnknown(data['target_days']!, _targetDaysMeta),
      );
    }
    if (data.containsKey('auto_milestones_json')) {
      context.handle(
        _autoMilestonesJsonMeta,
        autoMilestonesJson.isAcceptableOrUnknown(
          data['auto_milestones_json']!,
          _autoMilestonesJsonMeta,
        ),
      );
    }
    if (data.containsKey('last_met_date')) {
      context.handle(
        _lastMetDateMeta,
        lastMetDate.isAcceptableOrUnknown(
          data['last_met_date']!,
          _lastMetDateMeta,
        ),
      );
    }
    if (data.containsKey('next_meet_date')) {
      context.handle(
        _nextMeetDateMeta,
        nextMeetDate.isAcceptableOrUnknown(
          data['next_meet_date']!,
          _nextMeetDateMeta,
        ),
      );
    }
    if (data.containsKey('location_note')) {
      context.handle(
        _locationNoteMeta,
        locationNote.isAcceptableOrUnknown(
          data['location_note']!,
          _locationNoteMeta,
        ),
      );
    }
    if (data.containsKey('member_ids_json')) {
      context.handle(
        _memberIdsJsonMeta,
        memberIdsJson.isAcceptableOrUnknown(
          data['member_ids_json']!,
          _memberIdsJsonMeta,
        ),
      );
    }
    if (data.containsKey('display_format')) {
      context.handle(
        _displayFormatMeta,
        displayFormat.isAcceptableOrUnknown(
          data['display_format']!,
          _displayFormatMeta,
        ),
      );
    }
    if (data.containsKey('is_pinned')) {
      context.handle(
        _isPinnedMeta,
        isPinned.isAcceptableOrUnknown(data['is_pinned']!, _isPinnedMeta),
      );
    }
    if (data.containsKey('widget_style_json')) {
      context.handle(
        _widgetStyleJsonMeta,
        widgetStyleJson.isAcceptableOrUnknown(
          data['widget_style_json']!,
          _widgetStyleJsonMeta,
        ),
      );
    }
    if (data.containsKey('sort_order')) {
      context.handle(
        _sortOrderMeta,
        sortOrder.isAcceptableOrUnknown(data['sort_order']!, _sortOrderMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    }
    if (data.containsKey('updated_at_ms')) {
      context.handle(
        _updatedAtMsMeta,
        updatedAtMs.isAcceptableOrUnknown(
          data['updated_at_ms']!,
          _updatedAtMsMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  TimeEntry map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return TimeEntry(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      calendarType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}calendar_type'],
      )!,
      anchorDate: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}anchor_date'],
      )!,
      anchorTime: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}anchor_time'],
      ),
      lunarYear: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}lunar_year'],
      ),
      lunarMonth: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}lunar_month'],
      ),
      lunarDay: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}lunar_day'],
      ),
      lunarIsLeap: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}lunar_is_leap'],
      )!,
      repeatRule: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}repeat_rule'],
      )!,
      includeStartDay: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}include_start_day'],
      )!,
      targetDays: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}target_days'],
      ),
      autoMilestonesJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}auto_milestones_json'],
      ),
      lastMetDate: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_met_date'],
      ),
      nextMeetDate: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}next_meet_date'],
      ),
      locationNote: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}location_note'],
      ),
      memberIdsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}member_ids_json'],
      ),
      displayFormat: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}display_format'],
      )!,
      isPinned: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_pinned'],
      )!,
      widgetStyleJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}widget_style_json'],
      ),
      sortOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sort_order'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at_ms'],
      )!,
    );
  }

  @override
  $TimeEntriesTable createAlias(String alias) {
    return $TimeEntriesTable(attachedDatabase, alias);
  }
}

class TimeEntry extends DataClass implements Insertable<TimeEntry> {
  final String id;

  /// 事件标题（如「我们在一起」「距出生满 10,000 天」）。
  final String title;

  /// 类型：`'event'`（重要日子） | `'milestone'`（第 N 天目标） | `'meeting'`（见面记录）。
  final String kind;

  /// 历法：`'solar'`（公历） | `'lunar'`（农历）。
  final String calendarType;

  /// 无时区基准/目标日期（`yyyy-MM-dd`）。
  final String anchorDate;

  /// 可选精确时间（`HH:mm`），仅开启「天+小时」等需要精确时分时使用。
  final String? anchorTime;

  /// 农历锚点字段（`calendarType == 'lunar'` 时生效）。
  final int? lunarYear;
  final int? lunarMonth;
  final int? lunarDay;
  final bool lunarIsLeap;

  /// 重复规则：`'none'` | `'yearly'` | `'monthly'`。
  final String repeatRule;

  /// 天数口径：true = 含起始日（当天算第 1 天），false = 纯日期差。
  final bool includeStartDay;

  /// `milestone` 模式的目标天数（如 `10000`）。
  final int? targetDays;

  /// `event` 模式可选的自动派生里程碑 JSON 数组（如 `[100,520,1000,10000]`）。
  final String? autoMilestonesJson;

  /// `meeting` 模式：上次见面日期（`yyyy-MM-dd`）。
  final String? lastMetDate;

  /// `meeting` 模式：下次约定见面日期（`yyyy-MM-dd`）。
  final String? nextMeetDate;

  /// 地点或行程备注（如「上海 ⇄ 杭州西湖」）。
  final String? locationNote;

  /// 关联成员 ID 的 JSON 数组（最多 2 位，用于双人头像展示）。
  final String? memberIdsJson;

  /// 展示格式：`'days'`（纯天数） | `'ymd'`（年·月·天） | `'dh'`（天+小时）。
  final String displayFormat;

  /// 是否置顶为「时光手帐」主页英雄卡。
  final bool isPinned;

  /// 桌面小组件默认装扮 JSON（`template` / `skinId` / `bgMediaHash` / `bgCropRect` / `scrimOpacity`）。
  final String? widgetStyleJson;
  final int sortOrder;
  final DateTime createdAt;

  /// 最后一次业务修改时间戳（UTC 毫秒），用于多端 LWW 冲突裁决。
  final int updatedAtMs;
  const TimeEntry({
    required this.id,
    required this.title,
    required this.kind,
    required this.calendarType,
    required this.anchorDate,
    this.anchorTime,
    this.lunarYear,
    this.lunarMonth,
    this.lunarDay,
    required this.lunarIsLeap,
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
    required this.createdAt,
    required this.updatedAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['title'] = Variable<String>(title);
    map['kind'] = Variable<String>(kind);
    map['calendar_type'] = Variable<String>(calendarType);
    map['anchor_date'] = Variable<String>(anchorDate);
    if (!nullToAbsent || anchorTime != null) {
      map['anchor_time'] = Variable<String>(anchorTime);
    }
    if (!nullToAbsent || lunarYear != null) {
      map['lunar_year'] = Variable<int>(lunarYear);
    }
    if (!nullToAbsent || lunarMonth != null) {
      map['lunar_month'] = Variable<int>(lunarMonth);
    }
    if (!nullToAbsent || lunarDay != null) {
      map['lunar_day'] = Variable<int>(lunarDay);
    }
    map['lunar_is_leap'] = Variable<bool>(lunarIsLeap);
    map['repeat_rule'] = Variable<String>(repeatRule);
    map['include_start_day'] = Variable<bool>(includeStartDay);
    if (!nullToAbsent || targetDays != null) {
      map['target_days'] = Variable<int>(targetDays);
    }
    if (!nullToAbsent || autoMilestonesJson != null) {
      map['auto_milestones_json'] = Variable<String>(autoMilestonesJson);
    }
    if (!nullToAbsent || lastMetDate != null) {
      map['last_met_date'] = Variable<String>(lastMetDate);
    }
    if (!nullToAbsent || nextMeetDate != null) {
      map['next_meet_date'] = Variable<String>(nextMeetDate);
    }
    if (!nullToAbsent || locationNote != null) {
      map['location_note'] = Variable<String>(locationNote);
    }
    if (!nullToAbsent || memberIdsJson != null) {
      map['member_ids_json'] = Variable<String>(memberIdsJson);
    }
    map['display_format'] = Variable<String>(displayFormat);
    map['is_pinned'] = Variable<bool>(isPinned);
    if (!nullToAbsent || widgetStyleJson != null) {
      map['widget_style_json'] = Variable<String>(widgetStyleJson);
    }
    map['sort_order'] = Variable<int>(sortOrder);
    map['created_at'] = Variable<DateTime>(createdAt);
    map['updated_at_ms'] = Variable<int>(updatedAtMs);
    return map;
  }

  TimeEntriesCompanion toCompanion(bool nullToAbsent) {
    return TimeEntriesCompanion(
      id: Value(id),
      title: Value(title),
      kind: Value(kind),
      calendarType: Value(calendarType),
      anchorDate: Value(anchorDate),
      anchorTime: anchorTime == null && nullToAbsent
          ? const Value.absent()
          : Value(anchorTime),
      lunarYear: lunarYear == null && nullToAbsent
          ? const Value.absent()
          : Value(lunarYear),
      lunarMonth: lunarMonth == null && nullToAbsent
          ? const Value.absent()
          : Value(lunarMonth),
      lunarDay: lunarDay == null && nullToAbsent
          ? const Value.absent()
          : Value(lunarDay),
      lunarIsLeap: Value(lunarIsLeap),
      repeatRule: Value(repeatRule),
      includeStartDay: Value(includeStartDay),
      targetDays: targetDays == null && nullToAbsent
          ? const Value.absent()
          : Value(targetDays),
      autoMilestonesJson: autoMilestonesJson == null && nullToAbsent
          ? const Value.absent()
          : Value(autoMilestonesJson),
      lastMetDate: lastMetDate == null && nullToAbsent
          ? const Value.absent()
          : Value(lastMetDate),
      nextMeetDate: nextMeetDate == null && nullToAbsent
          ? const Value.absent()
          : Value(nextMeetDate),
      locationNote: locationNote == null && nullToAbsent
          ? const Value.absent()
          : Value(locationNote),
      memberIdsJson: memberIdsJson == null && nullToAbsent
          ? const Value.absent()
          : Value(memberIdsJson),
      displayFormat: Value(displayFormat),
      isPinned: Value(isPinned),
      widgetStyleJson: widgetStyleJson == null && nullToAbsent
          ? const Value.absent()
          : Value(widgetStyleJson),
      sortOrder: Value(sortOrder),
      createdAt: Value(createdAt),
      updatedAtMs: Value(updatedAtMs),
    );
  }

  factory TimeEntry.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return TimeEntry(
      id: serializer.fromJson<String>(json['id']),
      title: serializer.fromJson<String>(json['title']),
      kind: serializer.fromJson<String>(json['kind']),
      calendarType: serializer.fromJson<String>(json['calendarType']),
      anchorDate: serializer.fromJson<String>(json['anchorDate']),
      anchorTime: serializer.fromJson<String?>(json['anchorTime']),
      lunarYear: serializer.fromJson<int?>(json['lunarYear']),
      lunarMonth: serializer.fromJson<int?>(json['lunarMonth']),
      lunarDay: serializer.fromJson<int?>(json['lunarDay']),
      lunarIsLeap: serializer.fromJson<bool>(json['lunarIsLeap']),
      repeatRule: serializer.fromJson<String>(json['repeatRule']),
      includeStartDay: serializer.fromJson<bool>(json['includeStartDay']),
      targetDays: serializer.fromJson<int?>(json['targetDays']),
      autoMilestonesJson: serializer.fromJson<String?>(
        json['autoMilestonesJson'],
      ),
      lastMetDate: serializer.fromJson<String?>(json['lastMetDate']),
      nextMeetDate: serializer.fromJson<String?>(json['nextMeetDate']),
      locationNote: serializer.fromJson<String?>(json['locationNote']),
      memberIdsJson: serializer.fromJson<String?>(json['memberIdsJson']),
      displayFormat: serializer.fromJson<String>(json['displayFormat']),
      isPinned: serializer.fromJson<bool>(json['isPinned']),
      widgetStyleJson: serializer.fromJson<String?>(json['widgetStyleJson']),
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      updatedAtMs: serializer.fromJson<int>(json['updatedAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'title': serializer.toJson<String>(title),
      'kind': serializer.toJson<String>(kind),
      'calendarType': serializer.toJson<String>(calendarType),
      'anchorDate': serializer.toJson<String>(anchorDate),
      'anchorTime': serializer.toJson<String?>(anchorTime),
      'lunarYear': serializer.toJson<int?>(lunarYear),
      'lunarMonth': serializer.toJson<int?>(lunarMonth),
      'lunarDay': serializer.toJson<int?>(lunarDay),
      'lunarIsLeap': serializer.toJson<bool>(lunarIsLeap),
      'repeatRule': serializer.toJson<String>(repeatRule),
      'includeStartDay': serializer.toJson<bool>(includeStartDay),
      'targetDays': serializer.toJson<int?>(targetDays),
      'autoMilestonesJson': serializer.toJson<String?>(autoMilestonesJson),
      'lastMetDate': serializer.toJson<String?>(lastMetDate),
      'nextMeetDate': serializer.toJson<String?>(nextMeetDate),
      'locationNote': serializer.toJson<String?>(locationNote),
      'memberIdsJson': serializer.toJson<String?>(memberIdsJson),
      'displayFormat': serializer.toJson<String>(displayFormat),
      'isPinned': serializer.toJson<bool>(isPinned),
      'widgetStyleJson': serializer.toJson<String?>(widgetStyleJson),
      'sortOrder': serializer.toJson<int>(sortOrder),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'updatedAtMs': serializer.toJson<int>(updatedAtMs),
    };
  }

  TimeEntry copyWith({
    String? id,
    String? title,
    String? kind,
    String? calendarType,
    String? anchorDate,
    Value<String?> anchorTime = const Value.absent(),
    Value<int?> lunarYear = const Value.absent(),
    Value<int?> lunarMonth = const Value.absent(),
    Value<int?> lunarDay = const Value.absent(),
    bool? lunarIsLeap,
    String? repeatRule,
    bool? includeStartDay,
    Value<int?> targetDays = const Value.absent(),
    Value<String?> autoMilestonesJson = const Value.absent(),
    Value<String?> lastMetDate = const Value.absent(),
    Value<String?> nextMeetDate = const Value.absent(),
    Value<String?> locationNote = const Value.absent(),
    Value<String?> memberIdsJson = const Value.absent(),
    String? displayFormat,
    bool? isPinned,
    Value<String?> widgetStyleJson = const Value.absent(),
    int? sortOrder,
    DateTime? createdAt,
    int? updatedAtMs,
  }) => TimeEntry(
    id: id ?? this.id,
    title: title ?? this.title,
    kind: kind ?? this.kind,
    calendarType: calendarType ?? this.calendarType,
    anchorDate: anchorDate ?? this.anchorDate,
    anchorTime: anchorTime.present ? anchorTime.value : this.anchorTime,
    lunarYear: lunarYear.present ? lunarYear.value : this.lunarYear,
    lunarMonth: lunarMonth.present ? lunarMonth.value : this.lunarMonth,
    lunarDay: lunarDay.present ? lunarDay.value : this.lunarDay,
    lunarIsLeap: lunarIsLeap ?? this.lunarIsLeap,
    repeatRule: repeatRule ?? this.repeatRule,
    includeStartDay: includeStartDay ?? this.includeStartDay,
    targetDays: targetDays.present ? targetDays.value : this.targetDays,
    autoMilestonesJson: autoMilestonesJson.present
        ? autoMilestonesJson.value
        : this.autoMilestonesJson,
    lastMetDate: lastMetDate.present ? lastMetDate.value : this.lastMetDate,
    nextMeetDate: nextMeetDate.present ? nextMeetDate.value : this.nextMeetDate,
    locationNote: locationNote.present ? locationNote.value : this.locationNote,
    memberIdsJson: memberIdsJson.present
        ? memberIdsJson.value
        : this.memberIdsJson,
    displayFormat: displayFormat ?? this.displayFormat,
    isPinned: isPinned ?? this.isPinned,
    widgetStyleJson: widgetStyleJson.present
        ? widgetStyleJson.value
        : this.widgetStyleJson,
    sortOrder: sortOrder ?? this.sortOrder,
    createdAt: createdAt ?? this.createdAt,
    updatedAtMs: updatedAtMs ?? this.updatedAtMs,
  );
  TimeEntry copyWithCompanion(TimeEntriesCompanion data) {
    return TimeEntry(
      id: data.id.present ? data.id.value : this.id,
      title: data.title.present ? data.title.value : this.title,
      kind: data.kind.present ? data.kind.value : this.kind,
      calendarType: data.calendarType.present
          ? data.calendarType.value
          : this.calendarType,
      anchorDate: data.anchorDate.present
          ? data.anchorDate.value
          : this.anchorDate,
      anchorTime: data.anchorTime.present
          ? data.anchorTime.value
          : this.anchorTime,
      lunarYear: data.lunarYear.present ? data.lunarYear.value : this.lunarYear,
      lunarMonth: data.lunarMonth.present
          ? data.lunarMonth.value
          : this.lunarMonth,
      lunarDay: data.lunarDay.present ? data.lunarDay.value : this.lunarDay,
      lunarIsLeap: data.lunarIsLeap.present
          ? data.lunarIsLeap.value
          : this.lunarIsLeap,
      repeatRule: data.repeatRule.present
          ? data.repeatRule.value
          : this.repeatRule,
      includeStartDay: data.includeStartDay.present
          ? data.includeStartDay.value
          : this.includeStartDay,
      targetDays: data.targetDays.present
          ? data.targetDays.value
          : this.targetDays,
      autoMilestonesJson: data.autoMilestonesJson.present
          ? data.autoMilestonesJson.value
          : this.autoMilestonesJson,
      lastMetDate: data.lastMetDate.present
          ? data.lastMetDate.value
          : this.lastMetDate,
      nextMeetDate: data.nextMeetDate.present
          ? data.nextMeetDate.value
          : this.nextMeetDate,
      locationNote: data.locationNote.present
          ? data.locationNote.value
          : this.locationNote,
      memberIdsJson: data.memberIdsJson.present
          ? data.memberIdsJson.value
          : this.memberIdsJson,
      displayFormat: data.displayFormat.present
          ? data.displayFormat.value
          : this.displayFormat,
      isPinned: data.isPinned.present ? data.isPinned.value : this.isPinned,
      widgetStyleJson: data.widgetStyleJson.present
          ? data.widgetStyleJson.value
          : this.widgetStyleJson,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAtMs: data.updatedAtMs.present
          ? data.updatedAtMs.value
          : this.updatedAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TimeEntry(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('kind: $kind, ')
          ..write('calendarType: $calendarType, ')
          ..write('anchorDate: $anchorDate, ')
          ..write('anchorTime: $anchorTime, ')
          ..write('lunarYear: $lunarYear, ')
          ..write('lunarMonth: $lunarMonth, ')
          ..write('lunarDay: $lunarDay, ')
          ..write('lunarIsLeap: $lunarIsLeap, ')
          ..write('repeatRule: $repeatRule, ')
          ..write('includeStartDay: $includeStartDay, ')
          ..write('targetDays: $targetDays, ')
          ..write('autoMilestonesJson: $autoMilestonesJson, ')
          ..write('lastMetDate: $lastMetDate, ')
          ..write('nextMeetDate: $nextMeetDate, ')
          ..write('locationNote: $locationNote, ')
          ..write('memberIdsJson: $memberIdsJson, ')
          ..write('displayFormat: $displayFormat, ')
          ..write('isPinned: $isPinned, ')
          ..write('widgetStyleJson: $widgetStyleJson, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAtMs: $updatedAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
    id,
    title,
    kind,
    calendarType,
    anchorDate,
    anchorTime,
    lunarYear,
    lunarMonth,
    lunarDay,
    lunarIsLeap,
    repeatRule,
    includeStartDay,
    targetDays,
    autoMilestonesJson,
    lastMetDate,
    nextMeetDate,
    locationNote,
    memberIdsJson,
    displayFormat,
    isPinned,
    widgetStyleJson,
    sortOrder,
    createdAt,
    updatedAtMs,
  ]);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TimeEntry &&
          other.id == this.id &&
          other.title == this.title &&
          other.kind == this.kind &&
          other.calendarType == this.calendarType &&
          other.anchorDate == this.anchorDate &&
          other.anchorTime == this.anchorTime &&
          other.lunarYear == this.lunarYear &&
          other.lunarMonth == this.lunarMonth &&
          other.lunarDay == this.lunarDay &&
          other.lunarIsLeap == this.lunarIsLeap &&
          other.repeatRule == this.repeatRule &&
          other.includeStartDay == this.includeStartDay &&
          other.targetDays == this.targetDays &&
          other.autoMilestonesJson == this.autoMilestonesJson &&
          other.lastMetDate == this.lastMetDate &&
          other.nextMeetDate == this.nextMeetDate &&
          other.locationNote == this.locationNote &&
          other.memberIdsJson == this.memberIdsJson &&
          other.displayFormat == this.displayFormat &&
          other.isPinned == this.isPinned &&
          other.widgetStyleJson == this.widgetStyleJson &&
          other.sortOrder == this.sortOrder &&
          other.createdAt == this.createdAt &&
          other.updatedAtMs == this.updatedAtMs);
}

class TimeEntriesCompanion extends UpdateCompanion<TimeEntry> {
  final Value<String> id;
  final Value<String> title;
  final Value<String> kind;
  final Value<String> calendarType;
  final Value<String> anchorDate;
  final Value<String?> anchorTime;
  final Value<int?> lunarYear;
  final Value<int?> lunarMonth;
  final Value<int?> lunarDay;
  final Value<bool> lunarIsLeap;
  final Value<String> repeatRule;
  final Value<bool> includeStartDay;
  final Value<int?> targetDays;
  final Value<String?> autoMilestonesJson;
  final Value<String?> lastMetDate;
  final Value<String?> nextMeetDate;
  final Value<String?> locationNote;
  final Value<String?> memberIdsJson;
  final Value<String> displayFormat;
  final Value<bool> isPinned;
  final Value<String?> widgetStyleJson;
  final Value<int> sortOrder;
  final Value<DateTime> createdAt;
  final Value<int> updatedAtMs;
  final Value<int> rowid;
  const TimeEntriesCompanion({
    this.id = const Value.absent(),
    this.title = const Value.absent(),
    this.kind = const Value.absent(),
    this.calendarType = const Value.absent(),
    this.anchorDate = const Value.absent(),
    this.anchorTime = const Value.absent(),
    this.lunarYear = const Value.absent(),
    this.lunarMonth = const Value.absent(),
    this.lunarDay = const Value.absent(),
    this.lunarIsLeap = const Value.absent(),
    this.repeatRule = const Value.absent(),
    this.includeStartDay = const Value.absent(),
    this.targetDays = const Value.absent(),
    this.autoMilestonesJson = const Value.absent(),
    this.lastMetDate = const Value.absent(),
    this.nextMeetDate = const Value.absent(),
    this.locationNote = const Value.absent(),
    this.memberIdsJson = const Value.absent(),
    this.displayFormat = const Value.absent(),
    this.isPinned = const Value.absent(),
    this.widgetStyleJson = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  TimeEntriesCompanion.insert({
    this.id = const Value.absent(),
    required String title,
    this.kind = const Value.absent(),
    this.calendarType = const Value.absent(),
    required String anchorDate,
    this.anchorTime = const Value.absent(),
    this.lunarYear = const Value.absent(),
    this.lunarMonth = const Value.absent(),
    this.lunarDay = const Value.absent(),
    this.lunarIsLeap = const Value.absent(),
    this.repeatRule = const Value.absent(),
    this.includeStartDay = const Value.absent(),
    this.targetDays = const Value.absent(),
    this.autoMilestonesJson = const Value.absent(),
    this.lastMetDate = const Value.absent(),
    this.nextMeetDate = const Value.absent(),
    this.locationNote = const Value.absent(),
    this.memberIdsJson = const Value.absent(),
    this.displayFormat = const Value.absent(),
    this.isPinned = const Value.absent(),
    this.widgetStyleJson = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : title = Value(title),
       anchorDate = Value(anchorDate);
  static Insertable<TimeEntry> custom({
    Expression<String>? id,
    Expression<String>? title,
    Expression<String>? kind,
    Expression<String>? calendarType,
    Expression<String>? anchorDate,
    Expression<String>? anchorTime,
    Expression<int>? lunarYear,
    Expression<int>? lunarMonth,
    Expression<int>? lunarDay,
    Expression<bool>? lunarIsLeap,
    Expression<String>? repeatRule,
    Expression<bool>? includeStartDay,
    Expression<int>? targetDays,
    Expression<String>? autoMilestonesJson,
    Expression<String>? lastMetDate,
    Expression<String>? nextMeetDate,
    Expression<String>? locationNote,
    Expression<String>? memberIdsJson,
    Expression<String>? displayFormat,
    Expression<bool>? isPinned,
    Expression<String>? widgetStyleJson,
    Expression<int>? sortOrder,
    Expression<DateTime>? createdAt,
    Expression<int>? updatedAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (title != null) 'title': title,
      if (kind != null) 'kind': kind,
      if (calendarType != null) 'calendar_type': calendarType,
      if (anchorDate != null) 'anchor_date': anchorDate,
      if (anchorTime != null) 'anchor_time': anchorTime,
      if (lunarYear != null) 'lunar_year': lunarYear,
      if (lunarMonth != null) 'lunar_month': lunarMonth,
      if (lunarDay != null) 'lunar_day': lunarDay,
      if (lunarIsLeap != null) 'lunar_is_leap': lunarIsLeap,
      if (repeatRule != null) 'repeat_rule': repeatRule,
      if (includeStartDay != null) 'include_start_day': includeStartDay,
      if (targetDays != null) 'target_days': targetDays,
      if (autoMilestonesJson != null)
        'auto_milestones_json': autoMilestonesJson,
      if (lastMetDate != null) 'last_met_date': lastMetDate,
      if (nextMeetDate != null) 'next_meet_date': nextMeetDate,
      if (locationNote != null) 'location_note': locationNote,
      if (memberIdsJson != null) 'member_ids_json': memberIdsJson,
      if (displayFormat != null) 'display_format': displayFormat,
      if (isPinned != null) 'is_pinned': isPinned,
      if (widgetStyleJson != null) 'widget_style_json': widgetStyleJson,
      if (sortOrder != null) 'sort_order': sortOrder,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAtMs != null) 'updated_at_ms': updatedAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  TimeEntriesCompanion copyWith({
    Value<String>? id,
    Value<String>? title,
    Value<String>? kind,
    Value<String>? calendarType,
    Value<String>? anchorDate,
    Value<String?>? anchorTime,
    Value<int?>? lunarYear,
    Value<int?>? lunarMonth,
    Value<int?>? lunarDay,
    Value<bool>? lunarIsLeap,
    Value<String>? repeatRule,
    Value<bool>? includeStartDay,
    Value<int?>? targetDays,
    Value<String?>? autoMilestonesJson,
    Value<String?>? lastMetDate,
    Value<String?>? nextMeetDate,
    Value<String?>? locationNote,
    Value<String?>? memberIdsJson,
    Value<String>? displayFormat,
    Value<bool>? isPinned,
    Value<String?>? widgetStyleJson,
    Value<int>? sortOrder,
    Value<DateTime>? createdAt,
    Value<int>? updatedAtMs,
    Value<int>? rowid,
  }) {
    return TimeEntriesCompanion(
      id: id ?? this.id,
      title: title ?? this.title,
      kind: kind ?? this.kind,
      calendarType: calendarType ?? this.calendarType,
      anchorDate: anchorDate ?? this.anchorDate,
      anchorTime: anchorTime ?? this.anchorTime,
      lunarYear: lunarYear ?? this.lunarYear,
      lunarMonth: lunarMonth ?? this.lunarMonth,
      lunarDay: lunarDay ?? this.lunarDay,
      lunarIsLeap: lunarIsLeap ?? this.lunarIsLeap,
      repeatRule: repeatRule ?? this.repeatRule,
      includeStartDay: includeStartDay ?? this.includeStartDay,
      targetDays: targetDays ?? this.targetDays,
      autoMilestonesJson: autoMilestonesJson ?? this.autoMilestonesJson,
      lastMetDate: lastMetDate ?? this.lastMetDate,
      nextMeetDate: nextMeetDate ?? this.nextMeetDate,
      locationNote: locationNote ?? this.locationNote,
      memberIdsJson: memberIdsJson ?? this.memberIdsJson,
      displayFormat: displayFormat ?? this.displayFormat,
      isPinned: isPinned ?? this.isPinned,
      widgetStyleJson: widgetStyleJson ?? this.widgetStyleJson,
      sortOrder: sortOrder ?? this.sortOrder,
      createdAt: createdAt ?? this.createdAt,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (calendarType.present) {
      map['calendar_type'] = Variable<String>(calendarType.value);
    }
    if (anchorDate.present) {
      map['anchor_date'] = Variable<String>(anchorDate.value);
    }
    if (anchorTime.present) {
      map['anchor_time'] = Variable<String>(anchorTime.value);
    }
    if (lunarYear.present) {
      map['lunar_year'] = Variable<int>(lunarYear.value);
    }
    if (lunarMonth.present) {
      map['lunar_month'] = Variable<int>(lunarMonth.value);
    }
    if (lunarDay.present) {
      map['lunar_day'] = Variable<int>(lunarDay.value);
    }
    if (lunarIsLeap.present) {
      map['lunar_is_leap'] = Variable<bool>(lunarIsLeap.value);
    }
    if (repeatRule.present) {
      map['repeat_rule'] = Variable<String>(repeatRule.value);
    }
    if (includeStartDay.present) {
      map['include_start_day'] = Variable<bool>(includeStartDay.value);
    }
    if (targetDays.present) {
      map['target_days'] = Variable<int>(targetDays.value);
    }
    if (autoMilestonesJson.present) {
      map['auto_milestones_json'] = Variable<String>(autoMilestonesJson.value);
    }
    if (lastMetDate.present) {
      map['last_met_date'] = Variable<String>(lastMetDate.value);
    }
    if (nextMeetDate.present) {
      map['next_meet_date'] = Variable<String>(nextMeetDate.value);
    }
    if (locationNote.present) {
      map['location_note'] = Variable<String>(locationNote.value);
    }
    if (memberIdsJson.present) {
      map['member_ids_json'] = Variable<String>(memberIdsJson.value);
    }
    if (displayFormat.present) {
      map['display_format'] = Variable<String>(displayFormat.value);
    }
    if (isPinned.present) {
      map['is_pinned'] = Variable<bool>(isPinned.value);
    }
    if (widgetStyleJson.present) {
      map['widget_style_json'] = Variable<String>(widgetStyleJson.value);
    }
    if (sortOrder.present) {
      map['sort_order'] = Variable<int>(sortOrder.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (updatedAtMs.present) {
      map['updated_at_ms'] = Variable<int>(updatedAtMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TimeEntriesCompanion(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('kind: $kind, ')
          ..write('calendarType: $calendarType, ')
          ..write('anchorDate: $anchorDate, ')
          ..write('anchorTime: $anchorTime, ')
          ..write('lunarYear: $lunarYear, ')
          ..write('lunarMonth: $lunarMonth, ')
          ..write('lunarDay: $lunarDay, ')
          ..write('lunarIsLeap: $lunarIsLeap, ')
          ..write('repeatRule: $repeatRule, ')
          ..write('includeStartDay: $includeStartDay, ')
          ..write('targetDays: $targetDays, ')
          ..write('autoMilestonesJson: $autoMilestonesJson, ')
          ..write('lastMetDate: $lastMetDate, ')
          ..write('nextMeetDate: $nextMeetDate, ')
          ..write('locationNote: $locationNote, ')
          ..write('memberIdsJson: $memberIdsJson, ')
          ..write('displayFormat: $displayFormat, ')
          ..write('isPinned: $isPinned, ')
          ..write('widgetStyleJson: $widgetStyleJson, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAtMs: $updatedAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $PoopersTable poopers = $PoopersTable(this);
  late final $PoopRecordsTable poopRecords = $PoopRecordsTable(this);
  late final $PoopNotesTable poopNotes = $PoopNotesTable(this);
  late final $NoteTemplatesTable noteTemplates = $NoteTemplatesTable(this);
  late final $HolidaysTable holidays = $HolidaysTable(this);
  late final $SyncTombstonesTable syncTombstones = $SyncTombstonesTable(this);
  late final $SyncOutboxTable syncOutbox = $SyncOutboxTable(this);
  late final $TimeEntriesTable timeEntries = $TimeEntriesTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    poopers,
    poopRecords,
    poopNotes,
    noteTemplates,
    holidays,
    syncTombstones,
    syncOutbox,
    timeEntries,
  ];
  @override
  StreamQueryUpdateRules get streamUpdateRules => const StreamQueryUpdateRules([
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'poop_records',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('poop_notes', kind: UpdateKind.delete)],
    ),
  ]);
}

typedef $$PoopersTableCreateCompanionBuilder =
    PoopersCompanion Function({
      Value<String> id,
      required String name,
      Value<String?> iconKey,
      Value<Uint8List?> avatarBlob,
      Value<String?> remark,
      Value<bool> isDefault,
      Value<DateTime?> archivedAt,
      Value<int> sortOrder,
      Value<DateTime> createdAt,
      Value<int> updatedAtMs,
      Value<int> archiveUpdatedAtMs,
      Value<int> rowid,
    });
typedef $$PoopersTableUpdateCompanionBuilder =
    PoopersCompanion Function({
      Value<String> id,
      Value<String> name,
      Value<String?> iconKey,
      Value<Uint8List?> avatarBlob,
      Value<String?> remark,
      Value<bool> isDefault,
      Value<DateTime?> archivedAt,
      Value<int> sortOrder,
      Value<DateTime> createdAt,
      Value<int> updatedAtMs,
      Value<int> archiveUpdatedAtMs,
      Value<int> rowid,
    });

final class $$PoopersTableReferences
    extends BaseReferences<_$AppDatabase, $PoopersTable, Pooper> {
  $$PoopersTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$PoopRecordsTable, List<PoopRecord>>
  _poopRecordsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.poopRecords,
    aliasName: 'poopers__id__poop_records__pooper_id',
  );

  $$PoopRecordsTableProcessedTableManager get poopRecordsRefs {
    final manager = $$PoopRecordsTableTableManager(
      $_db,
      $_db.poopRecords,
    ).filter((f) => f.pooperId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_poopRecordsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$PoopersTableFilterComposer
    extends Composer<_$AppDatabase, $PoopersTable> {
  $$PoopersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get iconKey => $composableBuilder(
    column: $table.iconKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<Uint8List> get avatarBlob => $composableBuilder(
    column: $table.avatarBlob,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get remark => $composableBuilder(
    column: $table.remark,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isDefault => $composableBuilder(
    column: $table.isDefault,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get archivedAt => $composableBuilder(
    column: $table.archivedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get archiveUpdatedAtMs => $composableBuilder(
    column: $table.archiveUpdatedAtMs,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> poopRecordsRefs(
    Expression<bool> Function($$PoopRecordsTableFilterComposer f) f,
  ) {
    final $$PoopRecordsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.poopRecords,
      getReferencedColumn: (t) => t.pooperId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PoopRecordsTableFilterComposer(
            $db: $db,
            $table: $db.poopRecords,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$PoopersTableOrderingComposer
    extends Composer<_$AppDatabase, $PoopersTable> {
  $$PoopersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get iconKey => $composableBuilder(
    column: $table.iconKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get avatarBlob => $composableBuilder(
    column: $table.avatarBlob,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get remark => $composableBuilder(
    column: $table.remark,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isDefault => $composableBuilder(
    column: $table.isDefault,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get archivedAt => $composableBuilder(
    column: $table.archivedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get archiveUpdatedAtMs => $composableBuilder(
    column: $table.archiveUpdatedAtMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PoopersTableAnnotationComposer
    extends Composer<_$AppDatabase, $PoopersTable> {
  $$PoopersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get iconKey =>
      $composableBuilder(column: $table.iconKey, builder: (column) => column);

  GeneratedColumn<Uint8List> get avatarBlob => $composableBuilder(
    column: $table.avatarBlob,
    builder: (column) => column,
  );

  GeneratedColumn<String> get remark =>
      $composableBuilder(column: $table.remark, builder: (column) => column);

  GeneratedColumn<bool> get isDefault =>
      $composableBuilder(column: $table.isDefault, builder: (column) => column);

  GeneratedColumn<DateTime> get archivedAt => $composableBuilder(
    column: $table.archivedAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get sortOrder =>
      $composableBuilder(column: $table.sortOrder, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get archiveUpdatedAtMs => $composableBuilder(
    column: $table.archiveUpdatedAtMs,
    builder: (column) => column,
  );

  Expression<T> poopRecordsRefs<T extends Object>(
    Expression<T> Function($$PoopRecordsTableAnnotationComposer a) f,
  ) {
    final $$PoopRecordsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.poopRecords,
      getReferencedColumn: (t) => t.pooperId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PoopRecordsTableAnnotationComposer(
            $db: $db,
            $table: $db.poopRecords,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$PoopersTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PoopersTable,
          Pooper,
          $$PoopersTableFilterComposer,
          $$PoopersTableOrderingComposer,
          $$PoopersTableAnnotationComposer,
          $$PoopersTableCreateCompanionBuilder,
          $$PoopersTableUpdateCompanionBuilder,
          (Pooper, $$PoopersTableReferences),
          Pooper,
          PrefetchHooks Function({bool poopRecordsRefs})
        > {
  $$PoopersTableTableManager(_$AppDatabase db, $PoopersTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PoopersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PoopersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PoopersTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String?> iconKey = const Value.absent(),
                Value<Uint8List?> avatarBlob = const Value.absent(),
                Value<String?> remark = const Value.absent(),
                Value<bool> isDefault = const Value.absent(),
                Value<DateTime?> archivedAt = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> updatedAtMs = const Value.absent(),
                Value<int> archiveUpdatedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PoopersCompanion(
                id: id,
                name: name,
                iconKey: iconKey,
                avatarBlob: avatarBlob,
                remark: remark,
                isDefault: isDefault,
                archivedAt: archivedAt,
                sortOrder: sortOrder,
                createdAt: createdAt,
                updatedAtMs: updatedAtMs,
                archiveUpdatedAtMs: archiveUpdatedAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                required String name,
                Value<String?> iconKey = const Value.absent(),
                Value<Uint8List?> avatarBlob = const Value.absent(),
                Value<String?> remark = const Value.absent(),
                Value<bool> isDefault = const Value.absent(),
                Value<DateTime?> archivedAt = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> updatedAtMs = const Value.absent(),
                Value<int> archiveUpdatedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PoopersCompanion.insert(
                id: id,
                name: name,
                iconKey: iconKey,
                avatarBlob: avatarBlob,
                remark: remark,
                isDefault: isDefault,
                archivedAt: archivedAt,
                sortOrder: sortOrder,
                createdAt: createdAt,
                updatedAtMs: updatedAtMs,
                archiveUpdatedAtMs: archiveUpdatedAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PoopersTable, Pooper>(table),
                  $$PoopersTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({poopRecordsRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [if (poopRecordsRefs) db.poopRecords],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (poopRecordsRefs)
                    await $_getPrefetchedData<
                      Pooper,
                      $PoopersTable,
                      PoopRecord
                    >(
                      currentTable: table,
                      referencedTable: $$PoopersTableReferences
                          ._poopRecordsRefsTable(db),
                      managerFromTypedResult: (p0) => $$PoopersTableReferences(
                        db,
                        table,
                        p0,
                      ).poopRecordsRefs,
                      referencedItemsForCurrentItem: (item, referencedItems) =>
                          referencedItems.where((e) => e.pooperId == item.id),
                      typedResults: items,
                    ),
                ];
              },
            );
          },
        ),
      );
}

typedef $$PoopersTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PoopersTable,
      Pooper,
      $$PoopersTableFilterComposer,
      $$PoopersTableOrderingComposer,
      $$PoopersTableAnnotationComposer,
      $$PoopersTableCreateCompanionBuilder,
      $$PoopersTableUpdateCompanionBuilder,
      (Pooper, $$PoopersTableReferences),
      Pooper,
      PrefetchHooks Function({bool poopRecordsRefs})
    >;
typedef $$PoopRecordsTableCreateCompanionBuilder =
    PoopRecordsCompanion Function({
      Value<String> id,
      required String pooperId,
      required DateTime startedAt,
      Value<DateTime?> endedAt,
      Value<bool> endUnknown,
      Value<int?> bristolType,
      Value<DateTime> createdAt,
      Value<int> updatedAtMs,
      Value<int> rowid,
    });
typedef $$PoopRecordsTableUpdateCompanionBuilder =
    PoopRecordsCompanion Function({
      Value<String> id,
      Value<String> pooperId,
      Value<DateTime> startedAt,
      Value<DateTime?> endedAt,
      Value<bool> endUnknown,
      Value<int?> bristolType,
      Value<DateTime> createdAt,
      Value<int> updatedAtMs,
      Value<int> rowid,
    });

final class $$PoopRecordsTableReferences
    extends BaseReferences<_$AppDatabase, $PoopRecordsTable, PoopRecord> {
  $$PoopRecordsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $PoopersTable _pooperIdTable(_$AppDatabase db) =>
      db.poopers.createAlias('poop_records__pooper_id__poopers__id');

  $$PoopersTableProcessedTableManager get pooperId {
    final $_column = $_itemColumn<String>('pooper_id')!;

    final manager = $$PoopersTableTableManager(
      $_db,
      $_db.poopers,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_pooperIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static MultiTypedResultKey<$PoopNotesTable, List<PoopNote>>
  _poopNotesRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.poopNotes,
    aliasName: 'poop_records__id__poop_notes__record_id',
  );

  $$PoopNotesTableProcessedTableManager get poopNotesRefs {
    final manager = $$PoopNotesTableTableManager(
      $_db,
      $_db.poopNotes,
    ).filter((f) => f.recordId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_poopNotesRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$PoopRecordsTableFilterComposer
    extends Composer<_$AppDatabase, $PoopRecordsTable> {
  $$PoopRecordsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get startedAt => $composableBuilder(
    column: $table.startedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get endedAt => $composableBuilder(
    column: $table.endedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get endUnknown => $composableBuilder(
    column: $table.endUnknown,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get bristolType => $composableBuilder(
    column: $table.bristolType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnFilters(column),
  );

  $$PoopersTableFilterComposer get pooperId {
    final $$PoopersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.pooperId,
      referencedTable: $db.poopers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PoopersTableFilterComposer(
            $db: $db,
            $table: $db.poopers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<bool> poopNotesRefs(
    Expression<bool> Function($$PoopNotesTableFilterComposer f) f,
  ) {
    final $$PoopNotesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.poopNotes,
      getReferencedColumn: (t) => t.recordId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PoopNotesTableFilterComposer(
            $db: $db,
            $table: $db.poopNotes,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$PoopRecordsTableOrderingComposer
    extends Composer<_$AppDatabase, $PoopRecordsTable> {
  $$PoopRecordsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get startedAt => $composableBuilder(
    column: $table.startedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get endedAt => $composableBuilder(
    column: $table.endedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get endUnknown => $composableBuilder(
    column: $table.endUnknown,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get bristolType => $composableBuilder(
    column: $table.bristolType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  $$PoopersTableOrderingComposer get pooperId {
    final $$PoopersTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.pooperId,
      referencedTable: $db.poopers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PoopersTableOrderingComposer(
            $db: $db,
            $table: $db.poopers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PoopRecordsTableAnnotationComposer
    extends Composer<_$AppDatabase, $PoopRecordsTable> {
  $$PoopRecordsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<DateTime> get startedAt =>
      $composableBuilder(column: $table.startedAt, builder: (column) => column);

  GeneratedColumn<DateTime> get endedAt =>
      $composableBuilder(column: $table.endedAt, builder: (column) => column);

  GeneratedColumn<bool> get endUnknown => $composableBuilder(
    column: $table.endUnknown,
    builder: (column) => column,
  );

  GeneratedColumn<int> get bristolType => $composableBuilder(
    column: $table.bristolType,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => column,
  );

  $$PoopersTableAnnotationComposer get pooperId {
    final $$PoopersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.pooperId,
      referencedTable: $db.poopers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PoopersTableAnnotationComposer(
            $db: $db,
            $table: $db.poopers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<T> poopNotesRefs<T extends Object>(
    Expression<T> Function($$PoopNotesTableAnnotationComposer a) f,
  ) {
    final $$PoopNotesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.poopNotes,
      getReferencedColumn: (t) => t.recordId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PoopNotesTableAnnotationComposer(
            $db: $db,
            $table: $db.poopNotes,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$PoopRecordsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PoopRecordsTable,
          PoopRecord,
          $$PoopRecordsTableFilterComposer,
          $$PoopRecordsTableOrderingComposer,
          $$PoopRecordsTableAnnotationComposer,
          $$PoopRecordsTableCreateCompanionBuilder,
          $$PoopRecordsTableUpdateCompanionBuilder,
          (PoopRecord, $$PoopRecordsTableReferences),
          PoopRecord,
          PrefetchHooks Function({bool pooperId, bool poopNotesRefs})
        > {
  $$PoopRecordsTableTableManager(_$AppDatabase db, $PoopRecordsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PoopRecordsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PoopRecordsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PoopRecordsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> pooperId = const Value.absent(),
                Value<DateTime> startedAt = const Value.absent(),
                Value<DateTime?> endedAt = const Value.absent(),
                Value<bool> endUnknown = const Value.absent(),
                Value<int?> bristolType = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> updatedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PoopRecordsCompanion(
                id: id,
                pooperId: pooperId,
                startedAt: startedAt,
                endedAt: endedAt,
                endUnknown: endUnknown,
                bristolType: bristolType,
                createdAt: createdAt,
                updatedAtMs: updatedAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                required String pooperId,
                required DateTime startedAt,
                Value<DateTime?> endedAt = const Value.absent(),
                Value<bool> endUnknown = const Value.absent(),
                Value<int?> bristolType = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> updatedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PoopRecordsCompanion.insert(
                id: id,
                pooperId: pooperId,
                startedAt: startedAt,
                endedAt: endedAt,
                endUnknown: endUnknown,
                bristolType: bristolType,
                createdAt: createdAt,
                updatedAtMs: updatedAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PoopRecordsTable, PoopRecord>(table),
                  $$PoopRecordsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({pooperId = false, poopNotesRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [if (poopNotesRefs) db.poopNotes],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (pooperId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.pooperId,
                                referencedTable: $$PoopRecordsTableReferences
                                    ._pooperIdTable(db),
                                referencedColumn: $$PoopRecordsTableReferences
                                    ._pooperIdTable(db)
                                    .id,
                              )
                              as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [
                  if (poopNotesRefs)
                    await $_getPrefetchedData<
                      PoopRecord,
                      $PoopRecordsTable,
                      PoopNote
                    >(
                      currentTable: table,
                      referencedTable: $$PoopRecordsTableReferences
                          ._poopNotesRefsTable(db),
                      managerFromTypedResult: (p0) =>
                          $$PoopRecordsTableReferences(
                            db,
                            table,
                            p0,
                          ).poopNotesRefs,
                      referencedItemsForCurrentItem: (item, referencedItems) =>
                          referencedItems.where((e) => e.recordId == item.id),
                      typedResults: items,
                    ),
                ];
              },
            );
          },
        ),
      );
}

typedef $$PoopRecordsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PoopRecordsTable,
      PoopRecord,
      $$PoopRecordsTableFilterComposer,
      $$PoopRecordsTableOrderingComposer,
      $$PoopRecordsTableAnnotationComposer,
      $$PoopRecordsTableCreateCompanionBuilder,
      $$PoopRecordsTableUpdateCompanionBuilder,
      (PoopRecord, $$PoopRecordsTableReferences),
      PoopRecord,
      PrefetchHooks Function({bool pooperId, bool poopNotesRefs})
    >;
typedef $$PoopNotesTableCreateCompanionBuilder =
    PoopNotesCompanion Function({
      Value<String> id,
      required String recordId,
      required String content,
      required DateTime notedAt,
      Value<DateTime> createdAt,
      Value<int> updatedAtMs,
      Value<int> rowid,
    });
typedef $$PoopNotesTableUpdateCompanionBuilder =
    PoopNotesCompanion Function({
      Value<String> id,
      Value<String> recordId,
      Value<String> content,
      Value<DateTime> notedAt,
      Value<DateTime> createdAt,
      Value<int> updatedAtMs,
      Value<int> rowid,
    });

final class $$PoopNotesTableReferences
    extends BaseReferences<_$AppDatabase, $PoopNotesTable, PoopNote> {
  $$PoopNotesTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $PoopRecordsTable _recordIdTable(_$AppDatabase db) =>
      db.poopRecords.createAlias('poop_notes__record_id__poop_records__id');

  $$PoopRecordsTableProcessedTableManager get recordId {
    final $_column = $_itemColumn<String>('record_id')!;

    final manager = $$PoopRecordsTableTableManager(
      $_db,
      $_db.poopRecords,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_recordIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$PoopNotesTableFilterComposer
    extends Composer<_$AppDatabase, $PoopNotesTable> {
  $$PoopNotesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get content => $composableBuilder(
    column: $table.content,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get notedAt => $composableBuilder(
    column: $table.notedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnFilters(column),
  );

  $$PoopRecordsTableFilterComposer get recordId {
    final $$PoopRecordsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.recordId,
      referencedTable: $db.poopRecords,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PoopRecordsTableFilterComposer(
            $db: $db,
            $table: $db.poopRecords,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PoopNotesTableOrderingComposer
    extends Composer<_$AppDatabase, $PoopNotesTable> {
  $$PoopNotesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get content => $composableBuilder(
    column: $table.content,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get notedAt => $composableBuilder(
    column: $table.notedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  $$PoopRecordsTableOrderingComposer get recordId {
    final $$PoopRecordsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.recordId,
      referencedTable: $db.poopRecords,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PoopRecordsTableOrderingComposer(
            $db: $db,
            $table: $db.poopRecords,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PoopNotesTableAnnotationComposer
    extends Composer<_$AppDatabase, $PoopNotesTable> {
  $$PoopNotesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get content =>
      $composableBuilder(column: $table.content, builder: (column) => column);

  GeneratedColumn<DateTime> get notedAt =>
      $composableBuilder(column: $table.notedAt, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => column,
  );

  $$PoopRecordsTableAnnotationComposer get recordId {
    final $$PoopRecordsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.recordId,
      referencedTable: $db.poopRecords,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PoopRecordsTableAnnotationComposer(
            $db: $db,
            $table: $db.poopRecords,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PoopNotesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PoopNotesTable,
          PoopNote,
          $$PoopNotesTableFilterComposer,
          $$PoopNotesTableOrderingComposer,
          $$PoopNotesTableAnnotationComposer,
          $$PoopNotesTableCreateCompanionBuilder,
          $$PoopNotesTableUpdateCompanionBuilder,
          (PoopNote, $$PoopNotesTableReferences),
          PoopNote,
          PrefetchHooks Function({bool recordId})
        > {
  $$PoopNotesTableTableManager(_$AppDatabase db, $PoopNotesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PoopNotesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PoopNotesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PoopNotesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> recordId = const Value.absent(),
                Value<String> content = const Value.absent(),
                Value<DateTime> notedAt = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> updatedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PoopNotesCompanion(
                id: id,
                recordId: recordId,
                content: content,
                notedAt: notedAt,
                createdAt: createdAt,
                updatedAtMs: updatedAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                required String recordId,
                required String content,
                required DateTime notedAt,
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> updatedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PoopNotesCompanion.insert(
                id: id,
                recordId: recordId,
                content: content,
                notedAt: notedAt,
                createdAt: createdAt,
                updatedAtMs: updatedAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PoopNotesTable, PoopNote>(table),
                  $$PoopNotesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({recordId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (recordId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.recordId,
                                referencedTable: $$PoopNotesTableReferences
                                    ._recordIdTable(db),
                                referencedColumn: $$PoopNotesTableReferences
                                    ._recordIdTable(db)
                                    .id,
                              )
                              as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$PoopNotesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PoopNotesTable,
      PoopNote,
      $$PoopNotesTableFilterComposer,
      $$PoopNotesTableOrderingComposer,
      $$PoopNotesTableAnnotationComposer,
      $$PoopNotesTableCreateCompanionBuilder,
      $$PoopNotesTableUpdateCompanionBuilder,
      (PoopNote, $$PoopNotesTableReferences),
      PoopNote,
      PrefetchHooks Function({bool recordId})
    >;
typedef $$NoteTemplatesTableCreateCompanionBuilder =
    NoteTemplatesCompanion Function({
      Value<String> id,
      required String content,
      Value<int> useCount,
      Value<int> sortOrder,
      Value<DateTime> createdAt,
      Value<int> updatedAtMs,
      Value<int> rowid,
    });
typedef $$NoteTemplatesTableUpdateCompanionBuilder =
    NoteTemplatesCompanion Function({
      Value<String> id,
      Value<String> content,
      Value<int> useCount,
      Value<int> sortOrder,
      Value<DateTime> createdAt,
      Value<int> updatedAtMs,
      Value<int> rowid,
    });

class $$NoteTemplatesTableFilterComposer
    extends Composer<_$AppDatabase, $NoteTemplatesTable> {
  $$NoteTemplatesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get content => $composableBuilder(
    column: $table.content,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get useCount => $composableBuilder(
    column: $table.useCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnFilters(column),
  );
}

class $$NoteTemplatesTableOrderingComposer
    extends Composer<_$AppDatabase, $NoteTemplatesTable> {
  $$NoteTemplatesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get content => $composableBuilder(
    column: $table.content,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get useCount => $composableBuilder(
    column: $table.useCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$NoteTemplatesTableAnnotationComposer
    extends Composer<_$AppDatabase, $NoteTemplatesTable> {
  $$NoteTemplatesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get content =>
      $composableBuilder(column: $table.content, builder: (column) => column);

  GeneratedColumn<int> get useCount =>
      $composableBuilder(column: $table.useCount, builder: (column) => column);

  GeneratedColumn<int> get sortOrder =>
      $composableBuilder(column: $table.sortOrder, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => column,
  );
}

class $$NoteTemplatesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $NoteTemplatesTable,
          NoteTemplate,
          $$NoteTemplatesTableFilterComposer,
          $$NoteTemplatesTableOrderingComposer,
          $$NoteTemplatesTableAnnotationComposer,
          $$NoteTemplatesTableCreateCompanionBuilder,
          $$NoteTemplatesTableUpdateCompanionBuilder,
          (
            NoteTemplate,
            BaseReferences<_$AppDatabase, $NoteTemplatesTable, NoteTemplate>,
          ),
          NoteTemplate,
          PrefetchHooks Function()
        > {
  $$NoteTemplatesTableTableManager(_$AppDatabase db, $NoteTemplatesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$NoteTemplatesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$NoteTemplatesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$NoteTemplatesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> content = const Value.absent(),
                Value<int> useCount = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> updatedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => NoteTemplatesCompanion(
                id: id,
                content: content,
                useCount: useCount,
                sortOrder: sortOrder,
                createdAt: createdAt,
                updatedAtMs: updatedAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                required String content,
                Value<int> useCount = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> updatedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => NoteTemplatesCompanion.insert(
                id: id,
                content: content,
                useCount: useCount,
                sortOrder: sortOrder,
                createdAt: createdAt,
                updatedAtMs: updatedAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$NoteTemplatesTable, NoteTemplate>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $NoteTemplatesTable,
                    NoteTemplate
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$NoteTemplatesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $NoteTemplatesTable,
      NoteTemplate,
      $$NoteTemplatesTableFilterComposer,
      $$NoteTemplatesTableOrderingComposer,
      $$NoteTemplatesTableAnnotationComposer,
      $$NoteTemplatesTableCreateCompanionBuilder,
      $$NoteTemplatesTableUpdateCompanionBuilder,
      (
        NoteTemplate,
        BaseReferences<_$AppDatabase, $NoteTemplatesTable, NoteTemplate>,
      ),
      NoteTemplate,
      PrefetchHooks Function()
    >;
typedef $$HolidaysTableCreateCompanionBuilder =
    HolidaysCompanion Function({
      required String date,
      Value<String?> name,
      required bool isOffDay,
      Value<int> rowid,
    });
typedef $$HolidaysTableUpdateCompanionBuilder =
    HolidaysCompanion Function({
      Value<String> date,
      Value<String?> name,
      Value<bool> isOffDay,
      Value<int> rowid,
    });

class $$HolidaysTableFilterComposer
    extends Composer<_$AppDatabase, $HolidaysTable> {
  $$HolidaysTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get date => $composableBuilder(
    column: $table.date,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isOffDay => $composableBuilder(
    column: $table.isOffDay,
    builder: (column) => ColumnFilters(column),
  );
}

class $$HolidaysTableOrderingComposer
    extends Composer<_$AppDatabase, $HolidaysTable> {
  $$HolidaysTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get date => $composableBuilder(
    column: $table.date,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isOffDay => $composableBuilder(
    column: $table.isOffDay,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$HolidaysTableAnnotationComposer
    extends Composer<_$AppDatabase, $HolidaysTable> {
  $$HolidaysTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get date =>
      $composableBuilder(column: $table.date, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<bool> get isOffDay =>
      $composableBuilder(column: $table.isOffDay, builder: (column) => column);
}

class $$HolidaysTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $HolidaysTable,
          Holiday,
          $$HolidaysTableFilterComposer,
          $$HolidaysTableOrderingComposer,
          $$HolidaysTableAnnotationComposer,
          $$HolidaysTableCreateCompanionBuilder,
          $$HolidaysTableUpdateCompanionBuilder,
          (Holiday, BaseReferences<_$AppDatabase, $HolidaysTable, Holiday>),
          Holiday,
          PrefetchHooks Function()
        > {
  $$HolidaysTableTableManager(_$AppDatabase db, $HolidaysTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$HolidaysTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$HolidaysTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$HolidaysTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> date = const Value.absent(),
                Value<String?> name = const Value.absent(),
                Value<bool> isOffDay = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => HolidaysCompanion(
                date: date,
                name: name,
                isOffDay: isOffDay,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String date,
                Value<String?> name = const Value.absent(),
                required bool isOffDay,
                Value<int> rowid = const Value.absent(),
              }) => HolidaysCompanion.insert(
                date: date,
                name: name,
                isOffDay: isOffDay,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$HolidaysTable, Holiday>(table),
                  BaseReferences<_$AppDatabase, $HolidaysTable, Holiday>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$HolidaysTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $HolidaysTable,
      Holiday,
      $$HolidaysTableFilterComposer,
      $$HolidaysTableOrderingComposer,
      $$HolidaysTableAnnotationComposer,
      $$HolidaysTableCreateCompanionBuilder,
      $$HolidaysTableUpdateCompanionBuilder,
      (Holiday, BaseReferences<_$AppDatabase, $HolidaysTable, Holiday>),
      Holiday,
      PrefetchHooks Function()
    >;
typedef $$SyncTombstonesTableCreateCompanionBuilder =
    SyncTombstonesCompanion Function({
      required String entityType,
      required String entityId,
      required int deletedAtMs,
      Value<int> rowid,
    });
typedef $$SyncTombstonesTableUpdateCompanionBuilder =
    SyncTombstonesCompanion Function({
      Value<String> entityType,
      Value<String> entityId,
      Value<int> deletedAtMs,
      Value<int> rowid,
    });

class $$SyncTombstonesTableFilterComposer
    extends Composer<_$AppDatabase, $SyncTombstonesTable> {
  $$SyncTombstonesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get entityType => $composableBuilder(
    column: $table.entityType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entityId => $composableBuilder(
    column: $table.entityId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deletedAtMs => $composableBuilder(
    column: $table.deletedAtMs,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SyncTombstonesTableOrderingComposer
    extends Composer<_$AppDatabase, $SyncTombstonesTable> {
  $$SyncTombstonesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get entityType => $composableBuilder(
    column: $table.entityType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entityId => $composableBuilder(
    column: $table.entityId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deletedAtMs => $composableBuilder(
    column: $table.deletedAtMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SyncTombstonesTableAnnotationComposer
    extends Composer<_$AppDatabase, $SyncTombstonesTable> {
  $$SyncTombstonesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get entityType => $composableBuilder(
    column: $table.entityType,
    builder: (column) => column,
  );

  GeneratedColumn<String> get entityId =>
      $composableBuilder(column: $table.entityId, builder: (column) => column);

  GeneratedColumn<int> get deletedAtMs => $composableBuilder(
    column: $table.deletedAtMs,
    builder: (column) => column,
  );
}

class $$SyncTombstonesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SyncTombstonesTable,
          SyncTombstone,
          $$SyncTombstonesTableFilterComposer,
          $$SyncTombstonesTableOrderingComposer,
          $$SyncTombstonesTableAnnotationComposer,
          $$SyncTombstonesTableCreateCompanionBuilder,
          $$SyncTombstonesTableUpdateCompanionBuilder,
          (
            SyncTombstone,
            BaseReferences<_$AppDatabase, $SyncTombstonesTable, SyncTombstone>,
          ),
          SyncTombstone,
          PrefetchHooks Function()
        > {
  $$SyncTombstonesTableTableManager(
    _$AppDatabase db,
    $SyncTombstonesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SyncTombstonesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SyncTombstonesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SyncTombstonesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> entityType = const Value.absent(),
                Value<String> entityId = const Value.absent(),
                Value<int> deletedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SyncTombstonesCompanion(
                entityType: entityType,
                entityId: entityId,
                deletedAtMs: deletedAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String entityType,
                required String entityId,
                required int deletedAtMs,
                Value<int> rowid = const Value.absent(),
              }) => SyncTombstonesCompanion.insert(
                entityType: entityType,
                entityId: entityId,
                deletedAtMs: deletedAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SyncTombstonesTable, SyncTombstone>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $SyncTombstonesTable,
                    SyncTombstone
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SyncTombstonesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SyncTombstonesTable,
      SyncTombstone,
      $$SyncTombstonesTableFilterComposer,
      $$SyncTombstonesTableOrderingComposer,
      $$SyncTombstonesTableAnnotationComposer,
      $$SyncTombstonesTableCreateCompanionBuilder,
      $$SyncTombstonesTableUpdateCompanionBuilder,
      (
        SyncTombstone,
        BaseReferences<_$AppDatabase, $SyncTombstonesTable, SyncTombstone>,
      ),
      SyncTombstone,
      PrefetchHooks Function()
    >;
typedef $$SyncOutboxTableCreateCompanionBuilder =
    SyncOutboxCompanion Function({
      required String entityType,
      required String entityId,
      required int updatedAtMs,
      Value<int> rowid,
    });
typedef $$SyncOutboxTableUpdateCompanionBuilder =
    SyncOutboxCompanion Function({
      Value<String> entityType,
      Value<String> entityId,
      Value<int> updatedAtMs,
      Value<int> rowid,
    });

class $$SyncOutboxTableFilterComposer
    extends Composer<_$AppDatabase, $SyncOutboxTable> {
  $$SyncOutboxTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get entityType => $composableBuilder(
    column: $table.entityType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entityId => $composableBuilder(
    column: $table.entityId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SyncOutboxTableOrderingComposer
    extends Composer<_$AppDatabase, $SyncOutboxTable> {
  $$SyncOutboxTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get entityType => $composableBuilder(
    column: $table.entityType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entityId => $composableBuilder(
    column: $table.entityId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SyncOutboxTableAnnotationComposer
    extends Composer<_$AppDatabase, $SyncOutboxTable> {
  $$SyncOutboxTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get entityType => $composableBuilder(
    column: $table.entityType,
    builder: (column) => column,
  );

  GeneratedColumn<String> get entityId =>
      $composableBuilder(column: $table.entityId, builder: (column) => column);

  GeneratedColumn<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => column,
  );
}

class $$SyncOutboxTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SyncOutboxTable,
          SyncOutboxItem,
          $$SyncOutboxTableFilterComposer,
          $$SyncOutboxTableOrderingComposer,
          $$SyncOutboxTableAnnotationComposer,
          $$SyncOutboxTableCreateCompanionBuilder,
          $$SyncOutboxTableUpdateCompanionBuilder,
          (
            SyncOutboxItem,
            BaseReferences<_$AppDatabase, $SyncOutboxTable, SyncOutboxItem>,
          ),
          SyncOutboxItem,
          PrefetchHooks Function()
        > {
  $$SyncOutboxTableTableManager(_$AppDatabase db, $SyncOutboxTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SyncOutboxTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SyncOutboxTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SyncOutboxTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> entityType = const Value.absent(),
                Value<String> entityId = const Value.absent(),
                Value<int> updatedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SyncOutboxCompanion(
                entityType: entityType,
                entityId: entityId,
                updatedAtMs: updatedAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String entityType,
                required String entityId,
                required int updatedAtMs,
                Value<int> rowid = const Value.absent(),
              }) => SyncOutboxCompanion.insert(
                entityType: entityType,
                entityId: entityId,
                updatedAtMs: updatedAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SyncOutboxTable, SyncOutboxItem>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $SyncOutboxTable,
                    SyncOutboxItem
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SyncOutboxTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SyncOutboxTable,
      SyncOutboxItem,
      $$SyncOutboxTableFilterComposer,
      $$SyncOutboxTableOrderingComposer,
      $$SyncOutboxTableAnnotationComposer,
      $$SyncOutboxTableCreateCompanionBuilder,
      $$SyncOutboxTableUpdateCompanionBuilder,
      (
        SyncOutboxItem,
        BaseReferences<_$AppDatabase, $SyncOutboxTable, SyncOutboxItem>,
      ),
      SyncOutboxItem,
      PrefetchHooks Function()
    >;
typedef $$TimeEntriesTableCreateCompanionBuilder =
    TimeEntriesCompanion Function({
      Value<String> id,
      required String title,
      Value<String> kind,
      Value<String> calendarType,
      required String anchorDate,
      Value<String?> anchorTime,
      Value<int?> lunarYear,
      Value<int?> lunarMonth,
      Value<int?> lunarDay,
      Value<bool> lunarIsLeap,
      Value<String> repeatRule,
      Value<bool> includeStartDay,
      Value<int?> targetDays,
      Value<String?> autoMilestonesJson,
      Value<String?> lastMetDate,
      Value<String?> nextMeetDate,
      Value<String?> locationNote,
      Value<String?> memberIdsJson,
      Value<String> displayFormat,
      Value<bool> isPinned,
      Value<String?> widgetStyleJson,
      Value<int> sortOrder,
      Value<DateTime> createdAt,
      Value<int> updatedAtMs,
      Value<int> rowid,
    });
typedef $$TimeEntriesTableUpdateCompanionBuilder =
    TimeEntriesCompanion Function({
      Value<String> id,
      Value<String> title,
      Value<String> kind,
      Value<String> calendarType,
      Value<String> anchorDate,
      Value<String?> anchorTime,
      Value<int?> lunarYear,
      Value<int?> lunarMonth,
      Value<int?> lunarDay,
      Value<bool> lunarIsLeap,
      Value<String> repeatRule,
      Value<bool> includeStartDay,
      Value<int?> targetDays,
      Value<String?> autoMilestonesJson,
      Value<String?> lastMetDate,
      Value<String?> nextMeetDate,
      Value<String?> locationNote,
      Value<String?> memberIdsJson,
      Value<String> displayFormat,
      Value<bool> isPinned,
      Value<String?> widgetStyleJson,
      Value<int> sortOrder,
      Value<DateTime> createdAt,
      Value<int> updatedAtMs,
      Value<int> rowid,
    });

class $$TimeEntriesTableFilterComposer
    extends Composer<_$AppDatabase, $TimeEntriesTable> {
  $$TimeEntriesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get calendarType => $composableBuilder(
    column: $table.calendarType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get anchorDate => $composableBuilder(
    column: $table.anchorDate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get anchorTime => $composableBuilder(
    column: $table.anchorTime,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lunarYear => $composableBuilder(
    column: $table.lunarYear,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lunarMonth => $composableBuilder(
    column: $table.lunarMonth,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lunarDay => $composableBuilder(
    column: $table.lunarDay,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get lunarIsLeap => $composableBuilder(
    column: $table.lunarIsLeap,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get repeatRule => $composableBuilder(
    column: $table.repeatRule,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get includeStartDay => $composableBuilder(
    column: $table.includeStartDay,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get targetDays => $composableBuilder(
    column: $table.targetDays,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get autoMilestonesJson => $composableBuilder(
    column: $table.autoMilestonesJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastMetDate => $composableBuilder(
    column: $table.lastMetDate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get nextMeetDate => $composableBuilder(
    column: $table.nextMeetDate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get locationNote => $composableBuilder(
    column: $table.locationNote,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get memberIdsJson => $composableBuilder(
    column: $table.memberIdsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get displayFormat => $composableBuilder(
    column: $table.displayFormat,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isPinned => $composableBuilder(
    column: $table.isPinned,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get widgetStyleJson => $composableBuilder(
    column: $table.widgetStyleJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnFilters(column),
  );
}

class $$TimeEntriesTableOrderingComposer
    extends Composer<_$AppDatabase, $TimeEntriesTable> {
  $$TimeEntriesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get calendarType => $composableBuilder(
    column: $table.calendarType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get anchorDate => $composableBuilder(
    column: $table.anchorDate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get anchorTime => $composableBuilder(
    column: $table.anchorTime,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lunarYear => $composableBuilder(
    column: $table.lunarYear,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lunarMonth => $composableBuilder(
    column: $table.lunarMonth,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lunarDay => $composableBuilder(
    column: $table.lunarDay,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get lunarIsLeap => $composableBuilder(
    column: $table.lunarIsLeap,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get repeatRule => $composableBuilder(
    column: $table.repeatRule,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get includeStartDay => $composableBuilder(
    column: $table.includeStartDay,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get targetDays => $composableBuilder(
    column: $table.targetDays,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get autoMilestonesJson => $composableBuilder(
    column: $table.autoMilestonesJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastMetDate => $composableBuilder(
    column: $table.lastMetDate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get nextMeetDate => $composableBuilder(
    column: $table.nextMeetDate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get locationNote => $composableBuilder(
    column: $table.locationNote,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get memberIdsJson => $composableBuilder(
    column: $table.memberIdsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get displayFormat => $composableBuilder(
    column: $table.displayFormat,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isPinned => $composableBuilder(
    column: $table.isPinned,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get widgetStyleJson => $composableBuilder(
    column: $table.widgetStyleJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$TimeEntriesTableAnnotationComposer
    extends Composer<_$AppDatabase, $TimeEntriesTable> {
  $$TimeEntriesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get calendarType => $composableBuilder(
    column: $table.calendarType,
    builder: (column) => column,
  );

  GeneratedColumn<String> get anchorDate => $composableBuilder(
    column: $table.anchorDate,
    builder: (column) => column,
  );

  GeneratedColumn<String> get anchorTime => $composableBuilder(
    column: $table.anchorTime,
    builder: (column) => column,
  );

  GeneratedColumn<int> get lunarYear =>
      $composableBuilder(column: $table.lunarYear, builder: (column) => column);

  GeneratedColumn<int> get lunarMonth => $composableBuilder(
    column: $table.lunarMonth,
    builder: (column) => column,
  );

  GeneratedColumn<int> get lunarDay =>
      $composableBuilder(column: $table.lunarDay, builder: (column) => column);

  GeneratedColumn<bool> get lunarIsLeap => $composableBuilder(
    column: $table.lunarIsLeap,
    builder: (column) => column,
  );

  GeneratedColumn<String> get repeatRule => $composableBuilder(
    column: $table.repeatRule,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get includeStartDay => $composableBuilder(
    column: $table.includeStartDay,
    builder: (column) => column,
  );

  GeneratedColumn<int> get targetDays => $composableBuilder(
    column: $table.targetDays,
    builder: (column) => column,
  );

  GeneratedColumn<String> get autoMilestonesJson => $composableBuilder(
    column: $table.autoMilestonesJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get lastMetDate => $composableBuilder(
    column: $table.lastMetDate,
    builder: (column) => column,
  );

  GeneratedColumn<String> get nextMeetDate => $composableBuilder(
    column: $table.nextMeetDate,
    builder: (column) => column,
  );

  GeneratedColumn<String> get locationNote => $composableBuilder(
    column: $table.locationNote,
    builder: (column) => column,
  );

  GeneratedColumn<String> get memberIdsJson => $composableBuilder(
    column: $table.memberIdsJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get displayFormat => $composableBuilder(
    column: $table.displayFormat,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isPinned =>
      $composableBuilder(column: $table.isPinned, builder: (column) => column);

  GeneratedColumn<String> get widgetStyleJson => $composableBuilder(
    column: $table.widgetStyleJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get sortOrder =>
      $composableBuilder(column: $table.sortOrder, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => column,
  );
}

class $$TimeEntriesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $TimeEntriesTable,
          TimeEntry,
          $$TimeEntriesTableFilterComposer,
          $$TimeEntriesTableOrderingComposer,
          $$TimeEntriesTableAnnotationComposer,
          $$TimeEntriesTableCreateCompanionBuilder,
          $$TimeEntriesTableUpdateCompanionBuilder,
          (
            TimeEntry,
            BaseReferences<_$AppDatabase, $TimeEntriesTable, TimeEntry>,
          ),
          TimeEntry,
          PrefetchHooks Function()
        > {
  $$TimeEntriesTableTableManager(_$AppDatabase db, $TimeEntriesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$TimeEntriesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$TimeEntriesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$TimeEntriesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<String> calendarType = const Value.absent(),
                Value<String> anchorDate = const Value.absent(),
                Value<String?> anchorTime = const Value.absent(),
                Value<int?> lunarYear = const Value.absent(),
                Value<int?> lunarMonth = const Value.absent(),
                Value<int?> lunarDay = const Value.absent(),
                Value<bool> lunarIsLeap = const Value.absent(),
                Value<String> repeatRule = const Value.absent(),
                Value<bool> includeStartDay = const Value.absent(),
                Value<int?> targetDays = const Value.absent(),
                Value<String?> autoMilestonesJson = const Value.absent(),
                Value<String?> lastMetDate = const Value.absent(),
                Value<String?> nextMeetDate = const Value.absent(),
                Value<String?> locationNote = const Value.absent(),
                Value<String?> memberIdsJson = const Value.absent(),
                Value<String> displayFormat = const Value.absent(),
                Value<bool> isPinned = const Value.absent(),
                Value<String?> widgetStyleJson = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> updatedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => TimeEntriesCompanion(
                id: id,
                title: title,
                kind: kind,
                calendarType: calendarType,
                anchorDate: anchorDate,
                anchorTime: anchorTime,
                lunarYear: lunarYear,
                lunarMonth: lunarMonth,
                lunarDay: lunarDay,
                lunarIsLeap: lunarIsLeap,
                repeatRule: repeatRule,
                includeStartDay: includeStartDay,
                targetDays: targetDays,
                autoMilestonesJson: autoMilestonesJson,
                lastMetDate: lastMetDate,
                nextMeetDate: nextMeetDate,
                locationNote: locationNote,
                memberIdsJson: memberIdsJson,
                displayFormat: displayFormat,
                isPinned: isPinned,
                widgetStyleJson: widgetStyleJson,
                sortOrder: sortOrder,
                createdAt: createdAt,
                updatedAtMs: updatedAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                required String title,
                Value<String> kind = const Value.absent(),
                Value<String> calendarType = const Value.absent(),
                required String anchorDate,
                Value<String?> anchorTime = const Value.absent(),
                Value<int?> lunarYear = const Value.absent(),
                Value<int?> lunarMonth = const Value.absent(),
                Value<int?> lunarDay = const Value.absent(),
                Value<bool> lunarIsLeap = const Value.absent(),
                Value<String> repeatRule = const Value.absent(),
                Value<bool> includeStartDay = const Value.absent(),
                Value<int?> targetDays = const Value.absent(),
                Value<String?> autoMilestonesJson = const Value.absent(),
                Value<String?> lastMetDate = const Value.absent(),
                Value<String?> nextMeetDate = const Value.absent(),
                Value<String?> locationNote = const Value.absent(),
                Value<String?> memberIdsJson = const Value.absent(),
                Value<String> displayFormat = const Value.absent(),
                Value<bool> isPinned = const Value.absent(),
                Value<String?> widgetStyleJson = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> updatedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => TimeEntriesCompanion.insert(
                id: id,
                title: title,
                kind: kind,
                calendarType: calendarType,
                anchorDate: anchorDate,
                anchorTime: anchorTime,
                lunarYear: lunarYear,
                lunarMonth: lunarMonth,
                lunarDay: lunarDay,
                lunarIsLeap: lunarIsLeap,
                repeatRule: repeatRule,
                includeStartDay: includeStartDay,
                targetDays: targetDays,
                autoMilestonesJson: autoMilestonesJson,
                lastMetDate: lastMetDate,
                nextMeetDate: nextMeetDate,
                locationNote: locationNote,
                memberIdsJson: memberIdsJson,
                displayFormat: displayFormat,
                isPinned: isPinned,
                widgetStyleJson: widgetStyleJson,
                sortOrder: sortOrder,
                createdAt: createdAt,
                updatedAtMs: updatedAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$TimeEntriesTable, TimeEntry>(table),
                  BaseReferences<_$AppDatabase, $TimeEntriesTable, TimeEntry>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$TimeEntriesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $TimeEntriesTable,
      TimeEntry,
      $$TimeEntriesTableFilterComposer,
      $$TimeEntriesTableOrderingComposer,
      $$TimeEntriesTableAnnotationComposer,
      $$TimeEntriesTableCreateCompanionBuilder,
      $$TimeEntriesTableUpdateCompanionBuilder,
      (TimeEntry, BaseReferences<_$AppDatabase, $TimeEntriesTable, TimeEntry>),
      TimeEntry,
      PrefetchHooks Function()
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$PoopersTableTableManager get poopers =>
      $$PoopersTableTableManager(_db, _db.poopers);
  $$PoopRecordsTableTableManager get poopRecords =>
      $$PoopRecordsTableTableManager(_db, _db.poopRecords);
  $$PoopNotesTableTableManager get poopNotes =>
      $$PoopNotesTableTableManager(_db, _db.poopNotes);
  $$NoteTemplatesTableTableManager get noteTemplates =>
      $$NoteTemplatesTableTableManager(_db, _db.noteTemplates);
  $$HolidaysTableTableManager get holidays =>
      $$HolidaysTableTableManager(_db, _db.holidays);
  $$SyncTombstonesTableTableManager get syncTombstones =>
      $$SyncTombstonesTableTableManager(_db, _db.syncTombstones);
  $$SyncOutboxTableTableManager get syncOutbox =>
      $$SyncOutboxTableTableManager(_db, _db.syncOutbox);
  $$TimeEntriesTableTableManager get timeEntries =>
      $$TimeEntriesTableTableManager(_db, _db.timeEntries);
}
