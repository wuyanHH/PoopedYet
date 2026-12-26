// Cloudflare D1 增量合流器（三段式：预加载 Map → 内存 LWW/墓碑/不变量决策 → 批量落盘）。
part of 'sync_service.dart';

extension _CloudflareDeltaApplier on SyncService {
  Future<SyncMergeStats> _applyCloudflareDelta(
    AppDatabase db,
    SyncSnapshot delta, {
    Set<String>? deletedPooperIdsOut,
  }) async {
    var poopersAdded = 0;
    var poopersUpdated = 0;
    var poopersDeleted = 0;
    var recordsAdded = 0;
    var recordsUpdated = 0;
    var recordsDeleted = 0;
    var notesAdded = 0;
    var notesUpdated = 0;
    var notesDeleted = 0;
    var templatesAdded = 0;
    var templatesUpdated = 0;
    var templatesDeleted = 0;

    // ======================================================================
    //  阶段 1：按需批量预加载本地关联状态到内存 Map（消除循环内 N+1 SQL 往返）
    // ======================================================================
    final tombByKey = <String, SyncTombstone>{};
    for (final t in await db.select(db.syncTombstones).get()) {
      tombByKey['${t.entityType}#${t.entityId}'] = t;
    }

    final pooperById = <String, Pooper>{};
    for (final p in await db.select(db.poopers).get()) {
      pooperById[p.id] = p;
    }

    final templateById = <String, NoteTemplate>{};
    final templateContentSet = <String>{};
    var maxTplSort = -1;
    for (final t in await db.select(db.noteTemplates).get()) {
      templateById[t.id] = t;
      templateContentSet.add(t.content);
      if (t.sortOrder > maxTplSort) maxTplSort = t.sortOrder;
    }

    final neededRecordIds = <String>{
      for (final t in delta.tombstones)
        if (t.entityType == SyncEntityTypes.record) t.entityId,
      for (final r in delta.records) r.id,
      for (final n in delta.notes) n.recordId,
    };
    final tombPooperIds = <String>[
      for (final t in delta.tombstones)
        if (t.entityType == SyncEntityTypes.pooper) t.entityId,
    ];

    final recordById = <String, PoopRecord>{};
    if (neededRecordIds.isNotEmpty) {
      await db.forEachChunk(neededRecordIds.toList(), (chunk) async {
        for (final r in await (db.select(db.poopRecords)
              ..where((t) => t.id.isIn(chunk)))
            .get()) {
          recordById[r.id] = r;
        }
      });
    }
    if (tombPooperIds.isNotEmpty) {
      await db.forEachChunk(tombPooperIds, (chunk) async {
        for (final r in await (db.select(db.poopRecords)
              ..where((t) => t.pooperId.isIn(chunk)))
            .get()) {
          recordById[r.id] = r;
        }
      });
    }

    // 预加载当前所有进行中记录，供活跃记录唯一性收敛使用
    final liveByPooper = <String, PoopRecord>{};
    for (final r in await (db.select(db.poopRecords)
          ..where((t) => t.endedAt.isNull() & t.endUnknown.equals(false)))
        .get()) {
      liveByPooper[r.pooperId] = r;
      recordById[r.id] = r;
    }

    final neededNoteIds = <String>{
      for (final t in delta.tombstones)
        if (t.entityType == SyncEntityTypes.note) t.entityId,
      for (final n in delta.notes) n.id,
    };
    final noteById = <String, PoopNote>{};
    if (neededNoteIds.isNotEmpty) {
      await db.forEachChunk(neededNoteIds.toList(), (chunk) async {
        for (final n in await (db.select(db.poopNotes)
              ..where((t) => t.id.isIn(chunk)))
            .get()) {
          noteById[n.id] = n;
        }
      });
    }

    // ======================================================================
    //  阶段 2：纯内存决策（墓碑处理 → 成员 → 记录 → 备注 → 模板）
    // ======================================================================
    final tombstonesToUpsert = <SyncTombstonesCompanion>[];
    final tombstoneKeysToDelete = <(String, String)>[];
    final outboxKeysToDelete = <(String, String)>[];

    final poopersToDelete = <String>[];
    final recordsToDelete = <String>[];
    final notesToDelete = <String>[];
    final templatesToDelete = <String>[];

    final poopersToInsert = <PoopersCompanion>[];
    final poopersToUpdate = <(String, PoopersCompanion)>[];
    final recordsToUpsert = <PoopRecordsCompanion>[];
    final recordsToReleaseLock = <(String, int)>[];
    final notesToUpsert = <PoopNotesCompanion>[];
    final templatesToInsert = <NoteTemplatesCompanion>[];
    final templatesToUpdate = <(String, NoteTemplatesCompanion)>[];

    // 2.1 应用远端墓碑
    for (final tomb in delta.tombstones) {
      final tKey = '${tomb.entityType}#${tomb.entityId}';
      final localTomb = tombByKey[tKey];
      if (localTomb == null || tomb.deletedAtMs > localTomb.deletedAtMs) {
        tombByKey[tKey] = SyncTombstone(
          entityType: tomb.entityType,
          entityId: tomb.entityId,
          deletedAtMs: tomb.deletedAtMs,
        );
        tombstonesToUpsert.add(
          SyncTombstonesCompanion.insert(
            entityType: tomb.entityType,
            entityId: tomb.entityId,
            deletedAtMs: tomb.deletedAtMs,
          ),
        );
      }

      switch (tomb.entityType) {
        case SyncEntityTypes.pooper:
          final existing = pooperById[tomb.entityId];
          if (existing != null &&
              existing.updatedAtMs <= tomb.deletedAtMs &&
              existing.archiveUpdatedAtMs <= tomb.deletedAtMs) {
            // 与云端对齐：仅级联删除 updatedAtMs <= deletedAtMs 的记录；若名下仍有更晚记录则保留成员防外键孤儿
            final childRecs = recordById.values
                .where((r) => r.pooperId == existing.id)
                .toList();
            var hasNewerRecord = false;
            for (final rec in childRecs) {
              if (rec.updatedAtMs <= tomb.deletedAtMs) {
                if (liveByPooper[existing.id]?.id == rec.id) {
                  liveByPooper.remove(existing.id);
                }
                // 同步清理子记录名下备注的 Outbox 占位并计入备注删除统计，杜绝孤儿项
                for (final note in noteById.values
                    .where((n) => n.recordId == rec.id)
                    .toList()) {
                  noteById.remove(note.id);
                  notesToDelete.add(note.id);
                  outboxKeysToDelete.add((SyncEntityTypes.note, note.id));
                  outboxKeysToDelete.add(
                    (SyncEntityTypes.tombstoneOutboxType(SyncEntityTypes.note), note.id),
                  );
                  notesDeleted++;
                }
                recordById.remove(rec.id);
                recordsToDelete.add(rec.id);
                outboxKeysToDelete.add((SyncEntityTypes.record, rec.id));
                outboxKeysToDelete.add(
                  (SyncEntityTypes.tombstoneOutboxType(SyncEntityTypes.record), rec.id),
                );
                recordsDeleted++;
              } else {
                hasNewerRecord = true;
              }
            }
            if (!hasNewerRecord) {
              deletedPooperIdsOut?.add(existing.id);
              liveByPooper.remove(existing.id);
              pooperById.remove(existing.id);
              poopersToDelete.add(existing.id);
              outboxKeysToDelete.add((SyncEntityTypes.pooper, existing.id));
              outboxKeysToDelete.add(
                (SyncEntityTypes.tombstoneOutboxType(SyncEntityTypes.pooper), existing.id),
              );
              poopersDeleted++;
            }
          }
        case SyncEntityTypes.record:
          final existing = recordById[tomb.entityId];
          if (existing != null && existing.updatedAtMs <= tomb.deletedAtMs) {
            if (liveByPooper[existing.pooperId]?.id == existing.id) {
              liveByPooper.remove(existing.pooperId);
            }
            // 同步清理该记录名下子备注的 Outbox 占位，防止墓碑删记录后遗留孤儿备注队列项
            for (final note in noteById.values
                .where((n) => n.recordId == existing.id)
                .toList()) {
              noteById.remove(note.id);
              notesToDelete.add(note.id);
              outboxKeysToDelete.add((SyncEntityTypes.note, note.id));
              outboxKeysToDelete.add(
                (SyncEntityTypes.tombstoneOutboxType(SyncEntityTypes.note), note.id),
              );
              notesDeleted++;
            }
            recordById.remove(existing.id);
            recordsToDelete.add(existing.id);
            outboxKeysToDelete.add((SyncEntityTypes.record, existing.id));
            outboxKeysToDelete.add(
              (SyncEntityTypes.tombstoneOutboxType(SyncEntityTypes.record), existing.id),
            );
            recordsDeleted++;
          }
        case SyncEntityTypes.note:
          final existing = noteById[tomb.entityId];
          if (existing != null && existing.updatedAtMs <= tomb.deletedAtMs) {
            noteById.remove(existing.id);
            notesToDelete.add(existing.id);
            outboxKeysToDelete.add((SyncEntityTypes.note, existing.id));
            outboxKeysToDelete.add(
              (SyncEntityTypes.tombstoneOutboxType(SyncEntityTypes.note), existing.id),
            );
            notesDeleted++;
          }
        case SyncEntityTypes.template:
          final existing = templateById[tomb.entityId];
          if (existing != null && existing.updatedAtMs <= tomb.deletedAtMs) {
            templateContentSet.remove(existing.content);
            templateById.remove(existing.id);
            templatesToDelete.add(existing.id);
            outboxKeysToDelete.add((SyncEntityTypes.template, existing.id));
            outboxKeysToDelete.add(
              (SyncEntityTypes.tombstoneOutboxType(SyncEntityTypes.template), existing.id),
            );
            templatesDeleted++;
          }
      }
    }

    // 2.2 应用远端成员变更
    var nextPooperSort = pooperById.isEmpty
        ? 0
        : pooperById.values
                .map((p) => p.sortOrder)
                .reduce((a, b) => a > b ? a : b) +
            1;
    for (final p in delta.poopers) {
      final tKey = '${SyncEntityTypes.pooper}#${p.id}';
      final tomb = tombByKey[tKey];
      final effectiveMs = p.updatedAtMs > p.archiveUpdatedAtMs
          ? p.updatedAtMs
          : p.archiveUpdatedAtMs;
      if (tomb != null && tomb.deletedAtMs >= effectiveMs) continue;
      if (tomb != null) {
        tombByKey.remove(tKey);
        tombstoneKeysToDelete.add((SyncEntityTypes.pooper, p.id));
      }

      final existing = pooperById[p.id];
      if (existing == null) {
        final avatar = p.avatarBlob;
        final sort = nextPooperSort++;
        poopersToInsert.add(
          PoopersCompanion.insert(
            id: drift.Value(p.id),
            name: p.name,
            iconKey: drift.Value(p.iconKey),
            avatarBlob: drift.Value(avatar),
            remark: drift.Value(p.remark),
            isDefault: const drift.Value(false),
            archivedAt: drift.Value(p.archivedAt),
            sortOrder: drift.Value(sort),
            createdAt: drift.Value(p.createdAt),
            updatedAtMs: drift.Value(p.updatedAtMs),
            archiveUpdatedAtMs: drift.Value(p.archiveUpdatedAtMs),
          ),
        );
        pooperById[p.id] = Pooper(
          id: p.id,
          name: p.name,
          iconKey: p.iconKey,
          avatarBlob: avatar,
          remark: p.remark,
          isDefault: false,
          archivedAt: p.archivedAt,
          sortOrder: sort,
          createdAt: p.createdAt,
          updatedAtMs: p.updatedAtMs,
          archiveUpdatedAtMs: p.archiveUpdatedAtMs,
        );
        poopersAdded++;
      } else {
        final updateProfile = p.updatedAtMs > existing.updatedAtMs;
        final updateArchive =
            p.archiveUpdatedAtMs > existing.archiveUpdatedAtMs;
        if (updateProfile || updateArchive) {
          final nextArchivedAt =
              updateArchive ? p.archivedAt : existing.archivedAt;
          final nextArchiveMs = updateArchive
              ? p.archiveUpdatedAtMs
              : existing.archiveUpdatedAtMs;
          // 远端归档成员时同步解绑桌面小组件，避免将来取消归档后意外跳回旧绑定
          if (updateArchive && nextArchivedAt != null && existing.archivedAt == null) {
            deletedPooperIdsOut?.add(p.id);
          }
          final keepDefault = existing.isDefault && nextArchivedAt == null;
          final nextName = updateProfile ? p.name : existing.name;
          final nextIcon = updateProfile ? p.iconKey : existing.iconKey;
          final nextAvatar =
              updateProfile ? p.avatarBlob : existing.avatarBlob;
          final nextRemark = updateProfile ? p.remark : existing.remark;
          final nextUpdatedMs =
              updateProfile ? p.updatedAtMs : existing.updatedAtMs;

          poopersToUpdate.add((
            p.id,
            PoopersCompanion(
              name: drift.Value(nextName),
              iconKey: drift.Value(nextIcon),
              avatarBlob: drift.Value(nextAvatar),
              remark: drift.Value(nextRemark),
              isDefault: drift.Value(keepDefault),
              archivedAt: drift.Value(nextArchivedAt),
              updatedAtMs: drift.Value(nextUpdatedMs),
              archiveUpdatedAtMs: drift.Value(nextArchiveMs),
            ),
          ));
          pooperById[p.id] = Pooper(
            id: p.id,
            name: nextName,
            iconKey: nextIcon,
            avatarBlob: nextAvatar,
            remark: nextRemark,
            isDefault: keepDefault,
            archivedAt: nextArchivedAt,
            sortOrder: existing.sortOrder,
            createdAt: existing.createdAt,
            updatedAtMs: nextUpdatedMs,
            archiveUpdatedAtMs: nextArchiveMs,
          );
          poopersUpdated++;
        }
      }
    }

    // 2.3 应用远端记录变更
    final sortedRecords = [...delta.records]
      ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    for (final r in sortedRecords) {
      final tKey = '${SyncEntityTypes.record}#${r.id}';
      final tomb = tombByKey[tKey];
      if (tomb != null && tomb.deletedAtMs >= r.updatedAtMs) continue;

      if (!pooperById.containsKey(r.pooperId)) continue;

      if (tomb != null) {
        tombByKey.remove(tKey);
        tombstoneKeysToDelete.add((SyncEntityTypes.record, r.id));
      }

      final existing = recordById[r.id];
      if (existing != null && r.updatedAtMs <= existing.updatedAtMs) {
        continue;
      }

      final endedAt = r.endedAt;
      var endUnknown = endedAt != null ? false : r.endUnknown;
      var safeEndedAt = endedAt;
      final safeBristol = sanitizeBristolType(r.bristolType);
      final isLive = safeEndedAt == null && !endUnknown;

      if (isLive) {
        final holder = liveByPooper[r.pooperId];
        if (holder != null && holder.id != r.id) {
          if (r.startedAt.isAfter(holder.startedAt)) {
            final bumpedMs = db.nextUpdatedAtMs(holder.updatedAtMs);
            recordsToReleaseLock.add((holder.id, bumpedMs));
            recordById[holder.id] = holder.copyWith(
              endedAt: const drift.Value(null),
              endUnknown: true,
              updatedAtMs: bumpedMs,
            );
            liveByPooper[r.pooperId] = PoopRecord(
              id: r.id,
              pooperId: r.pooperId,
              startedAt: r.startedAt,
              endedAt: null,
              endUnknown: false,
              bristolType: safeBristol,
              createdAt: r.createdAt,
              updatedAtMs: r.updatedAtMs,
            );
          } else {
            endUnknown = true;
            safeEndedAt = null;
          }
        } else {
          liveByPooper[r.pooperId] = PoopRecord(
            id: r.id,
            pooperId: r.pooperId,
            startedAt: r.startedAt,
            endedAt: null,
            endUnknown: false,
            bristolType: safeBristol,
            createdAt: r.createdAt,
            updatedAtMs: r.updatedAtMs,
          );
        }
      } else if (liveByPooper[r.pooperId]?.id == r.id) {
        liveByPooper.remove(r.pooperId);
      }

      recordsToUpsert.add(
        PoopRecordsCompanion.insert(
          id: drift.Value(r.id),
          pooperId: r.pooperId,
          startedAt: r.startedAt,
          endedAt: drift.Value(safeEndedAt),
          endUnknown: drift.Value(endUnknown),
          bristolType: drift.Value(safeBristol),
          createdAt: drift.Value(r.createdAt),
          updatedAtMs: drift.Value(r.updatedAtMs),
        ),
      );
      recordById[r.id] = PoopRecord(
        id: r.id,
        pooperId: r.pooperId,
        startedAt: r.startedAt,
        endedAt: safeEndedAt,
        endUnknown: endUnknown,
        bristolType: safeBristol,
        createdAt: r.createdAt,
        updatedAtMs: r.updatedAtMs,
      );
      if (existing == null) {
        recordsAdded++;
      } else {
        recordsUpdated++;
      }
    }

    // 2.4 应用远端备注变更
    for (final n in delta.notes) {
      final tKey = '${SyncEntityTypes.note}#${n.id}';
      final tomb = tombByKey[tKey];
      if (tomb != null && tomb.deletedAtMs >= n.updatedAtMs) continue;
      if (!recordById.containsKey(n.recordId)) continue;

      if (tomb != null) {
        tombByKey.remove(tKey);
        tombstoneKeysToDelete.add((SyncEntityTypes.note, n.id));
      }

      final existing = noteById[n.id];
      if (existing != null && n.updatedAtMs <= existing.updatedAtMs) {
        continue;
      }

      notesToUpsert.add(
        PoopNotesCompanion.insert(
          id: drift.Value(n.id),
          recordId: n.recordId,
          content: n.content,
          notedAt: n.notedAt,
          createdAt: drift.Value(n.createdAt),
          updatedAtMs: drift.Value(n.updatedAtMs),
        ),
      );
      noteById[n.id] = PoopNote(
        id: n.id,
        recordId: n.recordId,
        content: n.content,
        notedAt: n.notedAt,
        createdAt: n.createdAt,
        updatedAtMs: n.updatedAtMs,
      );
      if (existing == null) {
        notesAdded++;
      } else {
        notesUpdated++;
      }
    }

    // 2.5 应用远端快捷模板变更
    for (final tpl in delta.templates) {
      final tKey = '${SyncEntityTypes.template}#${tpl.id}';
      final tomb = tombByKey[tKey];
      if (tomb != null && tomb.deletedAtMs >= tpl.updatedAtMs) continue;
      if (tomb != null) {
        tombByKey.remove(tKey);
        tombstoneKeysToDelete.add((SyncEntityTypes.template, tpl.id));
      }

      final existing = templateById[tpl.id];
      if (existing != null && tpl.updatedAtMs <= existing.updatedAtMs) {
        continue;
      }

      if (existing == null) {
        if (templateContentSet.contains(tpl.content)) continue;
        final nextSort = ++maxTplSort;
        templatesToInsert.add(
          NoteTemplatesCompanion.insert(
            id: drift.Value(tpl.id),
            content: tpl.content,
            useCount: const drift.Value(0),
            sortOrder: drift.Value(nextSort),
            createdAt: drift.Value(tpl.createdAt),
            updatedAtMs: drift.Value(tpl.updatedAtMs),
          ),
        );
        templateContentSet.add(tpl.content);
        templateById[tpl.id] = NoteTemplate(
          id: tpl.id,
          content: tpl.content,
          useCount: 0,
          sortOrder: nextSort,
          createdAt: tpl.createdAt,
          updatedAtMs: tpl.updatedAtMs,
        );
        templatesAdded++;
      } else {
        // 若改名后内容与本地既有另一条模板重复，跳过更新防止产生两条同名感受标签
        if (tpl.content != existing.content &&
            templateContentSet.contains(tpl.content)) {
          continue;
        }
        templateContentSet.remove(existing.content);
        templateContentSet.add(tpl.content);
        templatesToUpdate.add((
          tpl.id,
          NoteTemplatesCompanion(
            content: drift.Value(tpl.content),
            updatedAtMs: drift.Value(tpl.updatedAtMs),
          ),
        ));
        templateById[tpl.id] = existing.copyWith(
          content: tpl.content,
          updatedAtMs: tpl.updatedAtMs,
        );
        templatesUpdated++;
      }
    }

    // ======================================================================
    //  阶段 3：批量落盘（先清理外键子表与活跃锁，再调用共享批处理原语写入实体）
    // ======================================================================
    await _deleteIds(db, db.poopNotes, db.poopNotes.id, notesToDelete);
    if (recordsToDelete.isNotEmpty) {
      await db.forEachChunk(recordsToDelete, (chunk) async {
        await (db.delete(db.poopNotes)..where((t) => t.recordId.isIn(chunk)))
            .go();
        await (db.delete(db.poopRecords)..where((t) => t.id.isIn(chunk))).go();
      });
    }
    await _deleteIds(db, db.poopers, db.poopers.id, poopersToDelete);
    await _deleteIds(db, db.noteTemplates, db.noteTemplates.id, templatesToDelete);

    await db.batch((b) {
      for (final key in tombstoneKeysToDelete) {
        b.deleteWhere(
          db.syncTombstones,
          (t) => t.entityType.equals(key.$1) & t.entityId.equals(key.$2),
        );
        // 同步清理对应的 tombstone:* Outbox 项，杜绝孤儿条目常驻导致反复全表扫墓碑
        b.deleteWhere(
          db.syncOutbox,
          (t) =>
              t.entityType.equals(SyncEntityTypes.tombstoneOutboxType(key.$1)) &
              t.entityId.equals(key.$2),
        );
      }
      for (final key in outboxKeysToDelete) {
        b.deleteWhere(
          db.syncOutbox,
          (t) => t.entityType.equals(key.$1) & t.entityId.equals(key.$2),
        );
      }
      for (final item in poopersToInsert) {
        b.insert(db.poopers, item);
      }
      for (final (id, comp) in poopersToUpdate) {
        b.update(db.poopers, comp, where: (t) => t.id.equals(id));
      }
      for (final (id, bumpedMs) in recordsToReleaseLock) {
        b.update(
          db.poopRecords,
          PoopRecordsCompanion(
            endedAt: const drift.Value(null),
            endUnknown: const drift.Value(true),
            updatedAtMs: drift.Value(bumpedMs),
          ),
          where: (t) => t.id.equals(id),
        );
      }
      for (final item in templatesToInsert) {
        b.insert(db.noteTemplates, item);
      }
      for (final (id, comp) in templatesToUpdate) {
        b.update(db.noteTemplates, comp, where: (t) => t.id.equals(id));
      }
    });

    await _bulkUpsertTombstones(db, tombstonesToUpsert);
    await _bulkUpsertRecords(db, recordsToUpsert);
    await _bulkUpsertNotes(db, notesToUpsert);

    await db.ensureDefaultPooper();

    return SyncMergeStats(
      poopersAdded: poopersAdded,
      poopersUpdated: poopersUpdated,
      poopersDeleted: poopersDeleted,
      recordsAdded: recordsAdded,
      recordsUpdated: recordsUpdated,
      recordsDeleted: recordsDeleted,
      notesAdded: notesAdded,
      notesUpdated: notesUpdated,
      notesDeleted: notesDeleted,
      templatesAdded: templatesAdded,
      templatesUpdated: templatesUpdated,
      templatesDeleted: templatesDeleted,
    );
  }

  SyncSnapshot _payloadToSnapshot(CloudflarePullPayload payload) {
    DateTime fromMs(int ms) =>
        DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal();
    DateTime? optFromMs(dynamic v) => v is num ? fromMs(v.toInt()) : null;
    String? nonEmptyStr(dynamic v) =>
        v is String && v.trim().isNotEmpty ? v : null;
    int? reqInt(dynamic v) => v is num && v.isFinite ? v.toInt() : null;

    final poopers = <BackupPooper>[];
    for (final m in payload.poopers) {
      final id = nonEmptyStr(m['id']);
      final name = nonEmptyStr(m['name']);
      final createdMs = reqInt(m['createdAtMs']);
      final updatedMs = reqInt(m['updatedAtMs']);
      if (id == null || name == null || createdMs == null || updatedMs == null) {
        continue;
      }
      final archivedAt = optFromMs(m['archivedAtMs']);
      final rawArchMs = reqInt(m['archiveUpdatedAtMs']);
      poopers.add(
        BackupPooper(
          id: id,
          name: name,
          iconKey: m['iconKey'] is String ? m['iconKey'] as String : null,
          avatarBlobBase64: m['avatarBlobBase64'] is String
              ? m['avatarBlobBase64'] as String
              : null,
          remark: m['remark'] is String ? m['remark'] as String : null,
          isDefault: m['isDefault'] == true,
          archivedAt: archivedAt,
          sortOrder: (m['sortOrder'] as num?)?.toInt() ?? 0,
          createdAt: fromMs(createdMs),
          updatedAtMs: updatedMs,
          archiveUpdatedAtMs: rawArchMs ?? (archivedAt != null ? updatedMs : 0),
        ),
      );
    }

    final records = <BackupRecord>[];
    for (final m in payload.records) {
      final id = nonEmptyStr(m['id']);
      final pooperId = nonEmptyStr(m['pooperId']);
      final startedMs = reqInt(m['startedAtMs']);
      final createdMs = reqInt(m['createdAtMs']);
      final updatedMs = reqInt(m['updatedAtMs']);
      if (id == null ||
          pooperId == null ||
          startedMs == null ||
          createdMs == null ||
          updatedMs == null) {
        continue;
      }
      records.add(
        BackupRecord(
          id: id,
          pooperId: pooperId,
          startedAt: fromMs(startedMs),
          endedAt: optFromMs(m['endedAtMs']),
          endUnknown: m['endUnknown'] == true,
          bristolType: sanitizeBristolType((m['bristolType'] as num?)?.toInt()),
          createdAt: fromMs(createdMs),
          updatedAtMs: updatedMs,
        ),
      );
    }

    final notes = <BackupNote>[];
    for (final m in payload.notes) {
      final id = nonEmptyStr(m['id']);
      final recordId = nonEmptyStr(m['recordId']);
      final content = m['content'] is String ? m['content'] as String : null;
      final notedMs = reqInt(m['notedAtMs']);
      final createdMs = reqInt(m['createdAtMs']);
      final updatedMs = reqInt(m['updatedAtMs']);
      if (id == null ||
          recordId == null ||
          content == null ||
          notedMs == null ||
          createdMs == null ||
          updatedMs == null) {
        continue;
      }
      notes.add(
        BackupNote(
          id: id,
          recordId: recordId,
          content: content,
          notedAt: fromMs(notedMs),
          createdAt: fromMs(createdMs),
          updatedAtMs: updatedMs,
        ),
      );
    }

    final templates = <BackupNoteTemplate>[];
    for (final m in payload.templates) {
      final id = nonEmptyStr(m['id']);
      final content = nonEmptyStr(m['content']);
      final createdMs = reqInt(m['createdAtMs']);
      final updatedMs = reqInt(m['updatedAtMs']);
      if (id == null ||
          content == null ||
          createdMs == null ||
          updatedMs == null) {
        continue;
      }
      templates.add(
        BackupNoteTemplate(
          id: id,
          content: content,
          useCount: (m['useCount'] as num?)?.toInt() ?? 0,
          sortOrder: (m['sortOrder'] as num?)?.toInt() ?? 0,
          createdAt: fromMs(createdMs),
          updatedAtMs: updatedMs,
        ),
      );
    }

    final tombstones = <BackupTombstone>[];
    for (final m in payload.tombstones) {
      final entityType = nonEmptyStr(m['entityType']);
      final entityId = nonEmptyStr(m['entityId']);
      final deletedMs = reqInt(m['deletedAtMs']);
      if (entityType == null || entityId == null || deletedMs == null) {
        continue;
      }
      tombstones.add(
        BackupTombstone(
          entityType: entityType,
          entityId: entityId,
          deletedAtMs: deletedMs,
        ),
      );
    }

    return SyncSnapshot(
      poopers: poopers,
      records: records,
      notes: notes,
      templates: templates,
      tombstones: tombstones,
    );
  }

}
