import '../backup/backup_model.dart';
import '../tables.dart' show SyncEntityTypes;
import 'sync_model.dart';

/// 一次合并动了多少数据。UI 直接念给用户听。
class SyncMergeStats {
  const SyncMergeStats({
    this.poopersAdded = 0,
    this.poopersUpdated = 0,
    this.poopersDeduped = 0,
    this.poopersDeleted = 0,
    this.recordsAdded = 0,
    this.recordsUpdated = 0,
    this.recordsDeduped = 0,
    this.recordsDeleted = 0,
    this.notesAdded = 0,
    this.notesUpdated = 0,
    this.notesDeduped = 0,
    this.notesDeleted = 0,
    this.templatesAdded = 0,
    this.templatesUpdated = 0,
    this.templatesDeduped = 0,
    this.templatesDeleted = 0,
  });

  final int poopersAdded;
  final int poopersUpdated;
  final int poopersDeduped;
  final int poopersDeleted;

  final int recordsAdded;
  final int recordsUpdated;
  final int recordsDeduped;
  final int recordsDeleted;

  final int notesAdded;
  final int notesUpdated;
  final int notesDeduped;
  final int notesDeleted;

  final int templatesAdded;
  final int templatesUpdated;
  final int templatesDeduped;
  final int templatesDeleted;

  int get added =>
      poopersAdded + recordsAdded + notesAdded + templatesAdded;

  int get updated =>
      poopersUpdated + recordsUpdated + notesUpdated + templatesUpdated;

  /// 拦下来的重复条目数。
  int get deduped =>
      poopersDeduped + recordsDeduped + notesDeduped + templatesDeduped;

  /// 由墓碑同步落地的删除条目数。
  int get deleted =>
      poopersDeleted + recordsDeleted + notesDeleted + templatesDeleted;

  bool get isNoop =>
      added == 0 && updated == 0 && deduped == 0 && deleted == 0;

  /// 一句人话，给 SnackBar / 状态行直接用。
  String get summary {
    final parts = <String>[];
    if (added > 0) parts.add('新增 $added 项');
    if (updated > 0) parts.add('对齐 $updated 项');
    if (deleted > 0) parts.add('同步删除 $deleted 项');
    if (deduped > 0) parts.add('识别重复 $deduped 项');
    if (parts.isEmpty) return '两端已完全一致，无需改动';
    return parts.join('，');
  }
}

/// 合并的完整产物。
class SyncMergeResult {
  const SyncMergeResult({
    required this.snapshot,
    required this.poopersToWrite,
    required this.recordsToWrite,
    required this.notesToWrite,
    required this.templatesToWrite,
    required this.pooperIdsToDelete,
    required this.recordIdsToDelete,
    required this.noteIdsToDelete,
    required this.templateIdsToDelete,
    required this.tombstonesToWrite,
    required this.tombstoneKeysToDelete,
    required this.stats,
  });

  /// 合并后的**全量真相**（含有效墓碑），用于回写云端。
  final SyncSnapshot snapshot;

  /// 本地需要写入或更新的增量。
  final List<BackupPooper> poopersToWrite;
  final List<BackupRecord> recordsToWrite;
  final List<BackupNote> notesToWrite;
  final List<BackupNoteTemplate> templatesToWrite;

  /// 本地需要物理删除的 ID（包括去重清理与受墓碑判决失效的数据）。
  final List<String> pooperIdsToDelete;
  final List<String> recordIdsToDelete;
  final List<String> noteIdsToDelete;
  final List<String> templateIdsToDelete;

  /// 需要写入本地墓碑表的墓碑（新收到的云端删除或更晚的删除）。
  final List<BackupTombstone> tombstonesToWrite;

  /// 因另一端存在更晚复活/编辑而被推翻、需要从本地清除的过时墓碑 `(entityType, entityId)`。
  final List<(String, String)> tombstoneKeysToDelete;

  final SyncMergeStats stats;

  bool get hasLocalWrites =>
      poopersToWrite.isNotEmpty ||
      recordsToWrite.isNotEmpty ||
      notesToWrite.isNotEmpty ||
      templatesToWrite.isNotEmpty ||
      tombstonesToWrite.isNotEmpty;

  bool get hasLocalDeletes =>
      pooperIdsToDelete.isNotEmpty ||
      recordIdsToDelete.isNotEmpty ||
      noteIdsToDelete.isNotEmpty ||
      templateIdsToDelete.isNotEmpty ||
      tombstoneKeysToDelete.isNotEmpty;

  bool get hasAnyLocalChange => hasLocalWrites || hasLocalDeletes;
}

/// 双向合并引擎（v2：LWW 时间戳裁决 + 墓碑删除传播 + 不变量保护）。
///
/// 给定本地快照与云端快照，算出唯一、对称、可收敛的结果：
/// 1. 每类实体先经过对应的 `(entityType, id)` 墓碑检验：
///    仅当 `tombstone.deletedAtMs >= entity.updatedAtMs` 时确认删除，
///    若另一端存在更晚的更新（如撤销删除或离线新编辑），则保留实体并撤销过时墓碑。
/// 2. 实体冲突按 `updatedAtMs` 做 Last-Write-Wins (LWW) 合并，彻底解决改名/换头像/
///    改开始结束时间/改备注/归档状态同步失效与乒乓覆盖问题。
/// 3. 修复了旧版阶段 D 误拿记录 UUID 查询指纹 Map 导致全量丢弃备注的致命缺陷。
/// 4. 外键与唯一约束保护：
///    - 成员归档后若另一端写入了更晚的打卡记录，自动唤醒该成员防孤儿；
///    - 不同成员允许并行「正在屙」；仅同一成员存在多条进行中记录时，
///      按开始时间最晚者保留进行中，其余收敛为「未记结束」。
abstract final class SyncMerger {
  static String _tombstoneKey(String type, String id) => '$type#$id';

  static SyncMergeResult merge({
    required SyncSnapshot local,
    required SyncSnapshot remote,
    DateTime? now,
  }) {
    final nowTs = now ?? DateTime.now();

    var dedupedPoopers = 0;
    var dedupedRecords = 0;
    var dedupedNotes = 0;
    var dedupedTemplates = 0;

    // ======================================================================
    //  阶段 0 —— 汇总墓碑并构建快速查找表
    // ======================================================================
    final localTombstoneByKey = <String, BackupTombstone>{
      for (final t in local.tombstones)
        _tombstoneKey(t.entityType, t.entityId): t,
    };
    final activeTombstones = <String, BackupTombstone>{};
    for (final t in [...local.tombstones, ...remote.tombstones]) {
      if (t.entityType.isEmpty || t.entityId.isEmpty) continue;
      final key = _tombstoneKey(t.entityType, t.entityId);
      final prev = activeTombstones[key];
      if (prev == null || t.deletedAtMs > prev.deletedAtMs) {
        activeTombstones[key] = t;
      }
    }

    /// 只读检查某实体当前是否被有效墓碑删除（无副作用，不会擦除墓碑）。
    bool isTombstoned(String type, String id, int effectiveUpdatedAtMs) {
      final tomb = activeTombstones[_tombstoneKey(type, id)];
      return tomb != null && tomb.deletedAtMs >= effectiveUpdatedAtMs;
    }

    /// 针对实体已确认复活的场景，显式清除过时的墓碑。
    void clearStaleTombstoneIfRevived(
      String type,
      String id,
      int effectiveUpdatedAtMs,
    ) {
      final key = _tombstoneKey(type, id);
      final tomb = activeTombstones[key];
      if (tomb != null && effectiveUpdatedAtMs > tomb.deletedAtMs) {
        activeTombstones.remove(key);
      }
    }

    int pooperMaxUpdatedMs(BackupPooper p) =>
        p.updatedAtMs > p.archiveUpdatedAtMs ? p.updatedAtMs : p.archiveUpdatedAtMs;

    /// 汇总双端同一实体 ID 的最大有效时间戳并按需清除已复活实体的过期墓碑。
    Map<String, int> collectAndReviveTombstones<T>(
      String entityType,
      Iterable<T> localItems,
      Iterable<T> remoteItems,
      String Function(T) idOf,
      int Function(T) tsOf,
    ) {
      final map = <String, int>{};
      for (final item in [...localItems, ...remoteItems]) {
        final id = idOf(item);
        final ts = tsOf(item);
        final prev = map[id];
        if (prev == null || ts > prev) map[id] = ts;
      }
      for (final entry in map.entries) {
        clearStaleTombstoneIfRevived(entityType, entry.key, entry.value);
      }
      return map;
    }

    // ======================================================================
    //  阶段 A —— 人员（Poopers）
    // ======================================================================
    // 首次接入空壳保护：若本机仅有一个自动生成的 0 记录占位成员，且远端非空并无此 UUID，
    // 直接采纳远端成员列表，避免把本地空壳“我”推给所有共享用户。
    final isLocalBootstrapShell = remote.poopers.isNotEmpty &&
        local.poopers.length == 1 &&
        local.poopers.first.archivedAt == null &&
        local.records.isEmpty &&
        local.notes.isEmpty &&
        local.tombstones.isEmpty &&
        remote.poopers.every((rp) => rp.id != local.poopers.first.id);

    final effectiveLocalPoopers =
        isLocalBootstrapShell ? const <BackupPooper>[] : local.poopers;

    // 预先按 ID 计算双端最大有效时间戳，保证墓碑裁决与 merge(A, B) 调用顺序无关
    final pooperEffectiveMsById = collectAndReviveTombstones<BackupPooper>(
      SyncEntityTypes.pooper,
      effectiveLocalPoopers,
      remote.poopers,
      (p) => p.id,
      pooperMaxUpdatedMs,
    );

    final liveLocalPoopers = <BackupPooper>[
      for (final p in effectiveLocalPoopers)
        if (!isTombstoned(
          SyncEntityTypes.pooper,
          p.id,
          pooperEffectiveMsById[p.id] ?? pooperMaxUpdatedMs(p),
        ))
          p,
    ];

    final localPooperById = <String, BackupPooper>{
      for (final p in effectiveLocalPoopers) p.id: p,
    };

    final liveLocalPooperById = <String, BackupPooper>{
      for (final p in liveLocalPoopers) p.id: p,
    };

    final canonicalPoopers = <String, BackupPooper>{
      for (final p in liveLocalPoopers) p.id: p,
    };

    final pooperRemap = <String, String>{};
    var nextNewPooperSort = liveLocalPoopers.isEmpty
        ? 0
        : liveLocalPoopers
                .map((p) => p.sortOrder)
                .reduce((a, b) => a > b ? a : b) +
            1;

    for (final rp in remote.poopers) {
      if (isTombstoned(
        SyncEntityTypes.pooper,
        rp.id,
        pooperEffectiveMsById[rp.id] ?? pooperMaxUpdatedMs(rp),
      )) {
        continue;
      }

      // 严格按 UUID 匹配成员，取消按姓名模糊自动合并，防止多人共用时误合并错人
      final match = liveLocalPooperById[rp.id];

      if (match == null) {
        pooperRemap[rp.id] = rp.id;
        canonicalPoopers.putIfAbsent(
          rp.id,
          () => _pooperWith(
            rp,
            isDefault: false,
            sortOrder: nextNewPooperSort++,
          ),
        );
        continue;
      }

      pooperRemap[rp.id] = match.id;
      canonicalPoopers[match.id] = _mergePooper(
        local: canonicalPoopers[match.id] ?? match,
        remote: rp,
      );
    }

    // ======================================================================
    //  阶段 B —— 打卡记录（Records）
    // ======================================================================
    // 预先计算双端记录最大 updatedAtMs，仅依据记录自身更新时间裁决 record 墓碑，
    // 查询 pooper 墓碑时保持只读，绝不因孤儿记录误删 pooper 墓碑。
    final recordEffectiveMsById = collectAndReviveTombstones<BackupRecord>(
      SyncEntityTypes.record,
      local.records,
      remote.records,
      (r) => r.id,
      (r) => r.updatedAtMs,
    );

    final liveLocalRecords = <BackupRecord>[
      for (final r in local.records)
        if (!isTombstoned(
              SyncEntityTypes.record,
              r.id,
              recordEffectiveMsById[r.id] ?? r.updatedAtMs,
            ) &&
            canonicalPoopers.containsKey(r.pooperId))
          r,
    ];

    final localRecordById = <String, BackupRecord>{
      for (final r in local.records) r.id: r,
    };

    final liveLocalRecordById = <String, BackupRecord>{
      for (final r in liveLocalRecords) r.id: r,
    };

    final localRecordsByFp = <String, List<BackupRecord>>{};
    for (final r in liveLocalRecords) {
      localRecordsByFp
          .putIfAbsent(_recordFingerprint(r.pooperId, r.startedAt), () => [])
          .add(r);
    }

    final canonicalRecords = <String, BackupRecord>{
      for (final r in liveLocalRecords) r.id: r,
    };

    final recordRemap = <String, String>{};

    for (final raw in remote.records) {
      if (isTombstoned(
        SyncEntityTypes.record,
        raw.id,
        recordEffectiveMsById[raw.id] ?? raw.updatedAtMs,
      )) {
        continue;
      }
      final pooperId = pooperRemap[raw.pooperId] ?? raw.pooperId;
      if (!canonicalPoopers.containsKey(pooperId)) continue;

      final rr = _recordWith(raw, pooperId: pooperId);
      final byId = liveLocalRecordById[rr.id];
      BackupRecord? match = byId;

      if (match == null && !localRecordById.containsKey(rr.id)) {
        final candidates =
            localRecordsByFp[_recordFingerprint(pooperId, rr.startedAt)];
        if (candidates != null && candidates.isNotEmpty) {
          match = candidates.first;
        }
      }

      if (match == null) {
        recordRemap[rr.id] = rr.id;
        canonicalRecords.putIfAbsent(rr.id, () => rr);
        continue;
      }

      if (byId == null) {
        dedupedRecords++;
        // 按确定性字典序较小 ID 保留，确保 merge(A, B) 与 merge(B, A) 对称收敛
        if (rr.id.compareTo(match.id) < 0) {
          final merged = _mergeRecord(
            local: canonicalRecords.remove(match.id) ?? match,
            remote: rr,
          );
          final kept = _recordWith(merged, id: rr.id);
          canonicalRecords[rr.id] = kept;
          recordRemap[match.id] = rr.id;
          recordRemap[rr.id] = rr.id;
          liveLocalRecordById.remove(match.id);
          liveLocalRecordById[rr.id] = kept;
          final fpList =
              localRecordsByFp[_recordFingerprint(pooperId, rr.startedAt)];
          if (fpList != null) {
            fpList.removeWhere((e) => e.id == match!.id);
            fpList.add(kept);
          }
          continue;
        }
      }
      recordRemap[rr.id] = match.id;
      canonicalRecords[match.id] = _mergeRecord(
        local: canonicalRecords[match.id] ?? match,
        remote: rr,
      );
    }

    // ======================================================================
    //  阶段 C —— 同指纹记录收口 + 构建 recordsById 权威映射
    // ======================================================================
    final recordsByFp = <String, BackupRecord>{};
    final recordDedupeRemap = <String, String>{};

    for (final r in canonicalRecords.values) {
      final fp = _recordFingerprint(r.pooperId, r.startedAt);
      final kept = recordsByFp[fp];
      if (kept == null) {
        recordsByFp[fp] = r;
        continue;
      }
      final keepFirst = kept.id.compareTo(r.id) <= 0;
      final keep = keepFirst ? kept : r;
      final drop = keepFirst ? r : kept;
      recordsByFp[fp] = _mergeRecord(local: keep, remote: drop);
      recordDedupeRemap[drop.id] = keep.id;
    }

    // 关键修复：构建按 record.id 索引的权威 Map，供阶段 D 外键存在性校验使用。
    final recordsById = <String, BackupRecord>{
      for (final r in recordsByFp.values) r.id: r,
    };

    String resolveRecordId(String id) {
      var cur = recordRemap[id] ?? id;
      var guard = 0;
      while (recordDedupeRemap.containsKey(cur) && guard++ < 16) {
        cur = recordDedupeRemap[cur]!;
      }
      return cur;
    }

    // 严格遵守最后一次归档/取消归档操作：不再因记录更新自动唤醒已归档成员。

    // ======================================================================
    //  阶段 D —— 备注（Notes）
    // ======================================================================
    final noteEffectiveMsById = collectAndReviveTombstones<BackupNote>(
      SyncEntityTypes.note,
      local.notes,
      remote.notes,
      (n) => n.id,
      (n) => n.updatedAtMs,
    );

    final normalizedLocalNotes = <BackupNote>[];
    for (final n in local.notes) {
      if (isTombstoned(
        SyncEntityTypes.note,
        n.id,
        noteEffectiveMsById[n.id] ?? n.updatedAtMs,
      )) {
        continue;
      }
      final rid = resolveRecordId(n.recordId);
      if (!recordsById.containsKey(rid)) continue;
      normalizedLocalNotes.add(rid == n.recordId ? n : _noteWith(n, recordId: rid));
    }

    final localNoteById = <String, BackupNote>{
      for (final n in local.notes) n.id: n,
    };

    final liveLocalNoteById = <String, BackupNote>{
      for (final n in normalizedLocalNotes) n.id: n,
    };

    final localNotesByFp = <String, List<BackupNote>>{};
    for (final n in normalizedLocalNotes) {
      localNotesByFp
          .putIfAbsent(_noteFingerprint(n.recordId, n.notedAt, n.content), () => [])
          .add(n);
    }

    final canonicalNotes = <String, BackupNote>{
      for (final n in normalizedLocalNotes) n.id: n,
    };

    for (final raw in remote.notes) {
      if (isTombstoned(
        SyncEntityTypes.note,
        raw.id,
        noteEffectiveMsById[raw.id] ?? raw.updatedAtMs,
      )) {
        continue;
      }
      final recordId = resolveRecordId(raw.recordId);
      if (!recordsById.containsKey(recordId)) continue;

      final rn = _noteWith(raw, recordId: recordId);
      final byId = liveLocalNoteById[rn.id];
      BackupNote? match = byId;

      if (match == null && !localNoteById.containsKey(rn.id)) {
        final candidates =
            localNotesByFp[_noteFingerprint(recordId, rn.notedAt, rn.content)];
        if (candidates != null && candidates.isNotEmpty) {
          match = candidates.first;
        }
      }

      if (match == null) {
        canonicalNotes.putIfAbsent(rn.id, () => rn);
        continue;
      }

      if (byId == null) {
        dedupedNotes++;
        if (rn.id.compareTo(match.id) < 0) {
          final merged = _mergeNote(
            local: canonicalNotes.remove(match.id) ?? match,
            remote: rn,
          );
          final kept = _noteWith(merged, id: rn.id);
          canonicalNotes[rn.id] = kept;
          liveLocalNoteById.remove(match.id);
          liveLocalNoteById[rn.id] = kept;
          final fpList = localNotesByFp[
              _noteFingerprint(recordId, rn.notedAt, rn.content)];
          if (fpList != null) {
            fpList.removeWhere((e) => e.id == match!.id);
            fpList.add(kept);
          }
          continue;
        }
      }
      canonicalNotes[match.id] = _mergeNote(
        local: canonicalNotes[match.id] ?? match,
        remote: rn,
      );
    }

    final notesByFp = <String, BackupNote>{};
    final noteDedupeRemap = <String, String>{};
    for (final n in canonicalNotes.values) {
      final fp = _noteFingerprint(n.recordId, n.notedAt, n.content);
      final kept = notesByFp[fp];
      if (kept == null) {
        notesByFp[fp] = n;
        continue;
      }
      final keepFirst = kept.id.compareTo(n.id) <= 0;
      final keep = keepFirst ? kept : n;
      final drop = keepFirst ? n : kept;
      notesByFp[fp] = _mergeNote(local: keep, remote: drop);
      noteDedupeRemap[drop.id] = keep.id;
    }

    // ======================================================================
    //  阶段 E —— 备注模板（Templates）
    // ======================================================================
    final tplEffectiveMsById = collectAndReviveTombstones<BackupNoteTemplate>(
      SyncEntityTypes.template,
      local.templates,
      remote.templates,
      (t) => t.id,
      (t) => t.updatedAtMs,
    );

    final liveLocalTemplates = <BackupNoteTemplate>[
      for (final t in local.templates)
        if (!isTombstoned(
          SyncEntityTypes.template,
          t.id,
          tplEffectiveMsById[t.id] ?? t.updatedAtMs,
        ))
          t,
    ];

    final localTemplateById = <String, BackupNoteTemplate>{
      for (final t in local.templates) t.id: t,
    };

    final liveLocalTemplateById = <String, BackupNoteTemplate>{
      for (final t in liveLocalTemplates) t.id: t,
    };

    final localTemplatesByContent = <String, List<BackupNoteTemplate>>{};
    for (final t in liveLocalTemplates) {
      localTemplatesByContent
          .putIfAbsent(_normalizeContent(t.content), () => [])
          .add(t);
    }

    final canonicalTemplates = <String, BackupNoteTemplate>{
      for (final t in liveLocalTemplates) t.id: t,
    };

    var nextNewTplSort = liveLocalTemplates.isEmpty
        ? 0
        : liveLocalTemplates
                .map((t) => t.sortOrder)
                .reduce((a, b) => a > b ? a : b) +
            1;

    for (final rt in remote.templates) {
      if (isTombstoned(
        SyncEntityTypes.template,
        rt.id,
        tplEffectiveMsById[rt.id] ?? rt.updatedAtMs,
      )) {
        continue;
      }
      final byId = liveLocalTemplateById[rt.id];
      BackupNoteTemplate? match = byId;

      if (match == null && !localTemplateById.containsKey(rt.id)) {
        final candidates =
            localTemplatesByContent[_normalizeContent(rt.content)];
        if (candidates != null && candidates.length == 1) {
          match = candidates.first;
        }
      }

      if (match == null) {
        canonicalTemplates.putIfAbsent(
          rt.id,
          () => BackupNoteTemplate(
            id: rt.id,
            content: rt.content,
            useCount: 0,
            sortOrder: nextNewTplSort++,
            createdAt: rt.createdAt,
            updatedAtMs: rt.updatedAtMs,
          ),
        );
        continue;
      }

      if (byId == null) dedupedTemplates++;
      canonicalTemplates[match.id] = _mergeTemplate(
        local: canonicalTemplates[match.id] ?? match,
        remote: rt,
      );
    }

    final templatesByContent = <String, BackupNoteTemplate>{};
    final templateDedupeRemap = <String, String>{};
    for (final t in canonicalTemplates.values) {
      final key = _normalizeContent(t.content);
      final kept = templatesByContent[key];
      if (kept == null) {
        templatesByContent[key] = t;
        continue;
      }
      final keepFirst = kept.id.compareTo(t.id) <= 0;
      final keep = keepFirst ? kept : t;
      final drop = keepFirst ? t : kept;
      templatesByContent[key] = _mergeTemplate(local: keep, remote: drop);
      templateDedupeRemap[drop.id] = keep.id;
    }

    // ======================================================================
    //  阶段 F —— 收敛两个数据库不变量
    // ======================================================================

    // F1：全局恰好一个默认成员（纯本地偏好：仅认本地原默认成员，被归档/删除或首次接入时顺延首个活跃成员）
    final pooperList = canonicalPoopers.values.toList()
      ..sort((a, b) {
        final bySort = a.sortOrder.compareTo(b.sortOrder);
        if (bySort != 0) return bySort;
        final byCreated = a.createdAt.compareTo(b.createdAt);
        if (byCreated != 0) return byCreated;
        return a.id.compareTo(b.id);
      });

    String? defaultPooperId;
    for (final p in pooperList) {
      if (p.isDefault &&
          p.archivedAt == null &&
          liveLocalPooperById.containsKey(p.id)) {
        defaultPooperId = p.id;
        break;
      }
    }
    defaultPooperId ??= pooperList
        .where((p) => p.archivedAt == null)
        .map((p) => p.id)
        .firstOrNull;

    final finalPoopers = <BackupPooper>[
      for (final p in pooperList)
        _pooperWith(p, isDefault: p.id == defaultPooperId),
    ];

    // F2：同一成员至多一条「正在进行中」（不同成员之间完全互不干扰）
    final finalRecordsById = Map<String, BackupRecord>.of(recordsById);
    final liveByPooper = <String, List<BackupRecord>>{};
    for (final r in finalRecordsById.values) {
      if (r.endedAt != null || r.endUnknown) continue;
      if (!canonicalPoopers.containsKey(r.pooperId)) continue;
      liveByPooper.putIfAbsent(r.pooperId, () => []).add(r);
    }

    for (final entry in liveByPooper.entries) {
      if (entry.value.length < 2) continue;
      final sorted = [...entry.value]
        ..sort((a, b) {
          final byStart = b.startedAt.compareTo(a.startedAt);
          if (byStart != 0) return byStart;
          final byUpd = b.updatedAtMs.compareTo(a.updatedAtMs);
          if (byUpd != 0) return byUpd;
          return a.id.compareTo(b.id);
        });
      final nowMs = nowTs.toUtc().millisecondsSinceEpoch;
      for (final loser in sorted.skip(1)) {
        final bumped =
            nowMs > loser.updatedAtMs ? nowMs : loser.updatedAtMs + 1;
        finalRecordsById[loser.id] = _recordWith(
          loser,
          endUnknown: true,
          clearEndedAt: true,
          updatedAtMs: bumped,
        );
      }
    }

    // ======================================================================
    //  阶段 G —— 算出本地增删差量与最终全量真相
    // ======================================================================
    final finalPooperIds = <String>{for (final p in finalPoopers) p.id};
    final finalRecordList = finalRecordsById.values
        .where((r) => finalPooperIds.contains(r.pooperId))
        .toList()
      ..sort((a, b) {
        final byStarted = b.startedAt.compareTo(a.startedAt);
        return byStarted != 0 ? byStarted : a.id.compareTo(b.id);
      });

    final writableRecordIds = <String>{for (final r in finalRecordList) r.id};

    final finalNoteList = notesByFp.values
        .where((n) => writableRecordIds.contains(n.recordId))
        .toList()
      ..sort((a, b) {
        final byNoted = a.notedAt.compareTo(b.notedAt);
        return byNoted != 0 ? byNoted : a.id.compareTo(b.id);
      });

    final writableNoteIds = <String>{for (final n in finalNoteList) n.id};

    final finalTemplateList = templatesByContent.values.toList()
      ..sort((a, b) {
        final bySort = a.sortOrder.compareTo(b.sortOrder);
        if (bySort != 0) return bySort;
        final byCreated = a.createdAt.compareTo(b.createdAt);
        return byCreated != 0 ? byCreated : a.id.compareTo(b.id);
      });

    final writableTemplateIds = <String>{
      for (final t in finalTemplateList) t.id,
    };

    final poopersToWrite = <BackupPooper>[
      for (final p in finalPoopers)
        if (localPooperById[p.id] == null ||
            !_samePooperPayload(localPooperById[p.id]!, p))
          p,
    ];

    final recordsToWrite = <BackupRecord>[
      for (final r in finalRecordList)
        if (localRecordById[r.id] == null ||
            !_sameRecordPayload(localRecordById[r.id]!, r))
          r,
    ];

    final notesToWrite = <BackupNote>[
      for (final n in finalNoteList)
        if (localNoteById[n.id] == null ||
            !_sameNotePayload(localNoteById[n.id]!, n))
          n,
    ];

    final templatesToWrite = <BackupNoteTemplate>[
      for (final t in finalTemplateList)
        if (localTemplateById[t.id] == null ||
            !_sameTemplatePayload(localTemplateById[t.id]!, t))
          t,
    ];

    // 计算需要从本地物理清除的条目（去重合并项 + 墓碑同步删除项）
    final pooperIdsToDelete = <String>[
      for (final p in local.poopers)
        if (!finalPooperIds.contains(p.id)) p.id,
    ];
    final recordIdsToDelete = <String>[
      for (final r in local.records)
        if (!writableRecordIds.contains(r.id)) r.id,
    ];
    final noteIdsToDelete = <String>[
      for (final n in local.notes)
        if (!writableNoteIds.contains(n.id)) n.id,
    ];
    final templateIdsToDelete = <String>[
      for (final t in local.templates)
        if (!writableTemplateIds.contains(t.id)) t.id,
    ];

    final finalTombstones = activeTombstones.values.toList()
      ..sort((a, b) {
        final byType = a.entityType.compareTo(b.entityType);
        return byType != 0 ? byType : a.entityId.compareTo(b.entityId);
      });

    final tombstonesToWrite = <BackupTombstone>[
      for (final t in finalTombstones)
        if (localTombstoneByKey[_tombstoneKey(t.entityType, t.entityId)] ==
                null ||
            localTombstoneByKey[_tombstoneKey(t.entityType, t.entityId)]!
                    .deletedAtMs <
                t.deletedAtMs)
          t,
    ];

    final tombstoneKeysToDelete = <(String, String)>[
      for (final entry in localTombstoneByKey.entries)
        if (!activeTombstones.containsKey(entry.key))
          (entry.value.entityType, entry.value.entityId),
    ];

    final poopersDeletedByTombstone = pooperIdsToDelete.length;
    final recordsDeletedByTombstone = recordIdsToDelete
        .where((id) => !recordDedupeRemap.containsKey(id))
        .length;
    final notesDeletedByTombstone = noteIdsToDelete
        .where((id) => !noteDedupeRemap.containsKey(id))
        .length;
    final templatesDeletedByTombstone = templateIdsToDelete
        .where((id) => !templateDedupeRemap.containsKey(id))
        .length;

    final stats = SyncMergeStats(
      poopersAdded:
          finalPoopers.where((p) => localPooperById[p.id] == null).length,
      poopersUpdated: poopersToWrite
          .where((p) => localPooperById.containsKey(p.id))
          .length,
      poopersDeduped: dedupedPoopers,
      poopersDeleted: poopersDeletedByTombstone,
      recordsAdded:
          finalRecordList.where((r) => localRecordById[r.id] == null).length,
      recordsUpdated: recordsToWrite
          .where((r) => localRecordById.containsKey(r.id))
          .length,
      recordsDeduped: dedupedRecords,
      recordsDeleted: recordsDeletedByTombstone,
      notesAdded:
          finalNoteList.where((n) => localNoteById[n.id] == null).length,
      notesUpdated:
          notesToWrite.where((n) => localNoteById.containsKey(n.id)).length,
      notesDeduped: dedupedNotes,
      notesDeleted: notesDeletedByTombstone,
      templatesAdded:
          finalTemplateList.where((t) => localTemplateById[t.id] == null).length,
      templatesUpdated: templatesToWrite
          .where((t) => localTemplateById.containsKey(t.id))
          .length,
      templatesDeduped: dedupedTemplates,
      templatesDeleted: templatesDeletedByTombstone,
    );

    return SyncMergeResult(
      snapshot: SyncSnapshot(
        poopers: finalPoopers,
        records: finalRecordList,
        notes: finalNoteList,
        templates: finalTemplateList,
        tombstones: finalTombstones,
      ),
      poopersToWrite: poopersToWrite,
      recordsToWrite: recordsToWrite,
      notesToWrite: notesToWrite,
      templatesToWrite: templatesToWrite,
      pooperIdsToDelete: pooperIdsToDelete,
      recordIdsToDelete: recordIdsToDelete,
      noteIdsToDelete: noteIdsToDelete,
      templateIdsToDelete: templateIdsToDelete,
      tombstonesToWrite: tombstonesToWrite,
      tombstoneKeysToDelete: tombstoneKeysToDelete,
      stats: stats,
    );
  }

  // ==========================================================================
  //  业务内容指纹（决定云端与合并结果是否已一致，防止同步风暴）
  // ==========================================================================

  static String contentFingerprint(SyncSnapshot snapshot) {
    final parts = <String>[
      for (final p in snapshot.poopers)
        'P|${p.id}|${_normalizeName(p.name)}|${p.iconKey ?? ''}|'
            '${p.archivedAt == null ? 0 : 1}|${p.archiveUpdatedAtMs}|'
            '${p.avatarBlobBase64 ?? ''}|${p.remark ?? ''}|${p.updatedAtMs}',
      for (final r in snapshot.records)
        'R|${r.id}|${r.pooperId}|${_epochMillis(r.startedAt)}|'
            '${r.endedAt == null ? -1 : _epochMillis(r.endedAt!)}|'
            '${r.endUnknown ? 1 : 0}|${r.bristolType ?? 0}|${r.updatedAtMs}',
      for (final n in snapshot.notes)
        'N|${n.id}|${n.recordId}|'
            '${_epochMillis(n.notedAt)}|${n.content}|${n.updatedAtMs}',
      for (final t in snapshot.templates)
        'T|${_normalizeContent(t.content)}|${t.updatedAtMs}',
      for (final ts in snapshot.tombstones)
        'D|${ts.entityType}|${ts.entityId}|${ts.deletedAtMs}',
    ];

    parts.sort();
    return parts.join('\n');
  }

  static bool isEquivalent(SyncSnapshot a, SyncSnapshot b) =>
      contentFingerprint(a) == contentFingerprint(b);
}

// ============================================================================
//  对称 LWW 逐字段合并规则（满足 merge(A, B) == merge(B, A)）
// ============================================================================

/// 判断同毫秒下是否选 remote，保证不依赖 local/remote 调用顺序。
bool _preferRemote(
  int localUpdatedMs,
  int remoteUpdatedMs, {
  String localTie = '',
  String remoteTie = '',
}) {
  if (remoteUpdatedMs != localUpdatedMs) {
    return remoteUpdatedMs > localUpdatedMs;
  }
  return remoteTie.compareTo(localTie) > 0;
}

BackupPooper _mergePooper({
  required BackupPooper local,
  required BackupPooper remote,
}) {
  final pickRemoteProfile = _preferRemote(
    local.updatedAtMs,
    remote.updatedAtMs,
    localTie: '${local.name}|${local.remark ?? ''}',
    remoteTie: '${remote.name}|${remote.remark ?? ''}',
  );
  final profileWinner = pickRemoteProfile ? remote : local;
  final profileLoser = pickRemoteProfile ? local : remote;

  // 归档状态独立按 archiveUpdatedAtMs 裁决，避免改名/换头像/改备注把归档状态覆盖复活
  final pickRemoteArchive = _preferRemote(
    local.archiveUpdatedAtMs,
    remote.archiveUpdatedAtMs,
    localTie: local.archivedAt?.toIso8601String() ?? '',
    remoteTie: remote.archivedAt?.toIso8601String() ?? '',
  );
  final archiveWinner = pickRemoteArchive ? remote : local;

  final winnerName = profileWinner.name.trim();
  return BackupPooper(
    id: local.id,
    name: winnerName.isEmpty ? profileLoser.name : profileWinner.name,
    iconKey: profileWinner.iconKey,
    avatarBlobBase64: profileWinner.avatarBlobBase64,
    remark: profileWinner.remark,
    // 默认成员与成员排序为纯本地偏好，合并时始终保留本机状态
    isDefault: local.isDefault,
    archivedAt: archiveWinner.archivedAt,
    sortOrder: local.sortOrder,
    createdAt: local.createdAt.isBefore(remote.createdAt)
        ? local.createdAt
        : remote.createdAt,
    updatedAtMs:
        local.updatedAtMs > remote.updatedAtMs ? local.updatedAtMs : remote.updatedAtMs,
    archiveUpdatedAtMs: local.archiveUpdatedAtMs > remote.archiveUpdatedAtMs
        ? local.archiveUpdatedAtMs
        : remote.archiveUpdatedAtMs,
  );
}

BackupRecord _mergeRecord({
  required BackupRecord local,
  required BackupRecord remote,
}) {
  final pickRemote = _preferRemote(
    local.updatedAtMs,
    remote.updatedAtMs,
    localTie:
        '${local.pooperId}|${_epochSeconds(local.startedAt)}|${local.endedAt == null ? -1 : _epochSeconds(local.endedAt!)}|${local.endUnknown}|${local.bristolType ?? 0}',
    remoteTie:
        '${remote.pooperId}|${_epochSeconds(remote.startedAt)}|${remote.endedAt == null ? -1 : _epochSeconds(remote.endedAt!)}|${remote.endUnknown}|${remote.bristolType ?? 0}',
  );
  final winner = pickRemote ? remote : local;

  return BackupRecord(
    id: local.id,
    pooperId: winner.pooperId,
    startedAt: winner.startedAt,
    endedAt: winner.endedAt,
    endUnknown: winner.endedAt != null ? false : winner.endUnknown,
    bristolType: winner.bristolType,
    createdAt: local.createdAt.isBefore(remote.createdAt)
        ? local.createdAt
        : remote.createdAt,
    updatedAtMs:
        local.updatedAtMs > remote.updatedAtMs ? local.updatedAtMs : remote.updatedAtMs,
  );
}

BackupNote _mergeNote({required BackupNote local, required BackupNote remote}) {
  final pickRemote = _preferRemote(
    local.updatedAtMs,
    remote.updatedAtMs,
    localTie: '${_epochSeconds(local.notedAt)}|${local.content}',
    remoteTie: '${_epochSeconds(remote.notedAt)}|${remote.content}',
  );
  final winner = pickRemote ? remote : local;

  return BackupNote(
    id: local.id,
    recordId: winner.recordId,
    content: winner.content,
    notedAt: winner.notedAt,
    createdAt: local.createdAt.isBefore(remote.createdAt)
        ? local.createdAt
        : remote.createdAt,
    updatedAtMs:
        local.updatedAtMs > remote.updatedAtMs ? local.updatedAtMs : remote.updatedAtMs,
  );
}

BackupNoteTemplate _mergeTemplate({
  required BackupNoteTemplate local,
  required BackupNoteTemplate remote,
}) {
  final pickRemote = _preferRemote(
    local.updatedAtMs,
    remote.updatedAtMs,
    localTie: local.content,
    remoteTie: remote.content,
  );
  final winner = pickRemote ? remote : local;

  return BackupNoteTemplate(
    id: local.id,
    content: winner.content,
    // 使用次数与排序均为纯本地偏好，避免多人共用时常用标签排序互相串扰
    useCount: local.useCount,
    sortOrder: local.sortOrder,
    createdAt: local.createdAt.isBefore(remote.createdAt)
        ? local.createdAt
        : remote.createdAt,
    updatedAtMs:
        local.updatedAtMs > remote.updatedAtMs ? local.updatedAtMs : remote.updatedAtMs,
  );
}

// ============================================================================
//  载荷比较（含 updatedAtMs 与 archiveUpdatedAtMs 对比，保证准确写入）
// ============================================================================

bool _samePooperPayload(BackupPooper a, BackupPooper b) =>
    a.name == b.name &&
    a.iconKey == b.iconKey &&
    a.avatarBlobBase64 == b.avatarBlobBase64 &&
    a.remark == b.remark &&
    a.isDefault == b.isDefault &&
    a.sortOrder == b.sortOrder &&
    _epochMillisOrNull(a.archivedAt) == _epochMillisOrNull(b.archivedAt) &&
    a.updatedAtMs == b.updatedAtMs &&
    a.archiveUpdatedAtMs == b.archiveUpdatedAtMs;

bool _sameRecordPayload(BackupRecord a, BackupRecord b) =>
    a.pooperId == b.pooperId &&
    _epochMillis(a.startedAt) == _epochMillis(b.startedAt) &&
    _epochMillisOrNull(a.endedAt) == _epochMillisOrNull(b.endedAt) &&
    a.endUnknown == b.endUnknown &&
    a.bristolType == b.bristolType &&
    a.updatedAtMs == b.updatedAtMs;

bool _sameNotePayload(BackupNote a, BackupNote b) =>
    a.recordId == b.recordId &&
    a.content == b.content &&
    _epochMillis(a.notedAt) == _epochMillis(b.notedAt) &&
    a.updatedAtMs == b.updatedAtMs;

bool _sameTemplatePayload(BackupNoteTemplate a, BackupNoteTemplate b) =>
    _normalizeContent(a.content) == _normalizeContent(b.content) &&
    a.useCount == b.useCount &&
    a.updatedAtMs == b.updatedAtMs;

// ============================================================================
//  指纹与工具
// ============================================================================

String _recordFingerprint(String pooperId, DateTime startedAt) =>
    '$pooperId#${_epochMillis(startedAt)}';

String _noteFingerprint(String recordId, DateTime notedAt, String content) =>
    '$recordId#${_epochMillis(notedAt)}#${_normalizeContent(content)}';

int _epochMillis(DateTime dt) => dt.toUtc().millisecondsSinceEpoch;

int? _epochMillisOrNull(DateTime? dt) => dt == null ? null : _epochMillis(dt);

int _epochSeconds(DateTime dt) => dt.toUtc().millisecondsSinceEpoch ~/ 1000;

String _normalizeName(String name) => name.trim().toLowerCase();

String _normalizeContent(String content) => content.trim();

BackupPooper _pooperWith(
  BackupPooper p, {
  bool? isDefault,
  int? sortOrder,
  int? updatedAtMs,
  int? archiveUpdatedAtMs,
}) =>
    BackupPooper(
      id: p.id,
      name: p.name,
      iconKey: p.iconKey,
      avatarBlobBase64: p.avatarBlobBase64,
      remark: p.remark,
      isDefault: isDefault ?? p.isDefault,
      archivedAt: p.archivedAt,
      sortOrder: sortOrder ?? p.sortOrder,
      createdAt: p.createdAt,
      updatedAtMs: updatedAtMs ?? p.updatedAtMs,
      archiveUpdatedAtMs: archiveUpdatedAtMs ?? p.archiveUpdatedAtMs,
    );

BackupRecord _recordWith(
  BackupRecord r, {
  String? id,
  String? pooperId,
  bool? endUnknown,
  bool clearEndedAt = false,
  int? updatedAtMs,
}) =>
    BackupRecord(
      id: id ?? r.id,
      pooperId: pooperId ?? r.pooperId,
      startedAt: r.startedAt,
      endedAt: clearEndedAt ? null : r.endedAt,
      endUnknown: endUnknown ?? r.endUnknown,
      bristolType: r.bristolType,
      createdAt: r.createdAt,
      updatedAtMs: updatedAtMs ?? r.updatedAtMs,
    );

BackupNote _noteWith(BackupNote n, {String? id, String? recordId}) => BackupNote(
      id: id ?? n.id,
      recordId: recordId ?? n.recordId,
      content: n.content,
      notedAt: n.notedAt,
      createdAt: n.createdAt,
      updatedAtMs: n.updatedAtMs,
    );
