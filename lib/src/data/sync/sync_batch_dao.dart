// 同步批量数据访问层（快照读取、全量落库、级联删除、墓碑与实体批量 upsert，统一复用 db.forEachChunk）。
part of 'sync_service.dart';

extension _SyncBatchDao on SyncService {
  Future<SyncSnapshot> _readLocalSnapshot(
    AppDatabase db,
    BackupService backupService,
  ) async {
    final localBackup = await backupService.createBackupData(
      db: db,
      settings: const Settings(),
      includeSettings: false,
    );
    final localTombstones = (await db.select(db.syncTombstones).get())
        .map(
          (t) => BackupTombstone(
            entityType: t.entityType,
            entityId: t.entityId,
            deletedAtMs: t.deletedAtMs,
          ),
        )
        .toList();
    return SyncSnapshot.fromBackupData(
      localBackup,
      tombstones: localTombstones,
    );
  }

  Future<void> _applyToDatabase(
    AppDatabase db,
    SyncMergeResult result, {
    Set<String>? deletedPooperIdsOut,
  }) async {
    // ---- 0. 处理被墓碑裁决需要从本地删除的人员 ----
    if (result.pooperIdsToDelete.isNotEmpty) {
      await _cascadeDeletePoopers(
        db,
        result.pooperIdsToDelete,
        deletedPooperIdsOut: deletedPooperIdsOut,
      );
    }

    // ---- 1 & 2 & 3 & 5 & 6：使用共享批处理原语消除 N+1 往返 ----
    if (result.recordIdsToDelete.isNotEmpty) {
      await db.forEachChunk(result.recordIdsToDelete, (chunk) async {
        await (db.update(db.poopRecords)
              ..where(
                (t) =>
                    t.id.isIn(chunk) &
                    t.endedAt.isNull() &
                    t.endUnknown.equals(false),
              ))
            .write(const PoopRecordsCompanion(endUnknown: drift.Value(true)));
      });
    }

    final liveHolder = <String, String>{};
    for (final row in await (db.select(db.poopRecords)
          ..where((t) => t.endedAt.isNull() & t.endUnknown.equals(false)))
        .get()) {
      liveHolder[row.pooperId] = row.id;
    }

    final existingPooperIds = <String>{};
    if (result.poopersToWrite.isNotEmpty) {
      await db.forEachChunk([for (final p in result.poopersToWrite) p.id], (chunk) async {
        final rows = await (db.selectOnly(db.poopers)
              ..addColumns([db.poopers.id])
              ..where(db.poopers.id.isIn(chunk)))
            .map((r) => r.read(db.poopers.id)!)
            .get();
        existingPooperIds.addAll(rows);
      });
    }

    final orderedRecords = [...result.recordsToWrite]..sort((a, b) {
        final aLive = a.endedAt == null && !a.endUnknown;
        final bLive = b.endedAt == null && !b.endUnknown;
        if (aLive == bLive) return 0;
        return aLive ? 1 : -1;
      });

    final resolvedRecords = <PoopRecordsCompanion>[];
    for (final r in orderedRecords) {
      var endedAt = r.endedAt;
      var endUnknown = r.endUnknown;
      final isLive = endedAt == null && !endUnknown;
      if (isLive) {
        final holder = liveHolder[r.pooperId];
        if (holder != null && holder != r.id) {
          endUnknown = true;
          endedAt = null;
        } else {
          liveHolder[r.pooperId] = r.id;
        }
      } else if (liveHolder[r.pooperId] == r.id) {
        liveHolder.remove(r.pooperId);
      }
      resolvedRecords.add(
        PoopRecordsCompanion.insert(
          id: drift.Value(r.id),
          pooperId: r.pooperId,
          startedAt: r.startedAt,
          endedAt: drift.Value(endedAt),
          endUnknown: drift.Value(endUnknown),
          bristolType: drift.Value(sanitizeBristolType(r.bristolType)),
          createdAt: drift.Value(r.createdAt),
          updatedAtMs: drift.Value(r.updatedAtMs),
        ),
      );
    }

    await db.batch((b) {
      for (final p in result.poopersToWrite) {
        final fields = PoopersCompanion(
          id: drift.Value(p.id),
          name: drift.Value(p.name),
          iconKey: drift.Value(p.iconKey),
          avatarBlob: drift.Value(p.avatarBlob),
          remark: drift.Value(p.remark),
          // 若远端将成员归档，同步清掉 isDefault，避免后续 ensureDefaultPooper 撞唯一索引
          isDefault: p.archivedAt != null
              ? const drift.Value(false)
              : const drift.Value.absent(),
          archivedAt: drift.Value(p.archivedAt),
          sortOrder: drift.Value(p.sortOrder),
          createdAt: drift.Value(p.createdAt),
          updatedAtMs: drift.Value(p.updatedAtMs),
          archiveUpdatedAtMs: drift.Value(p.archiveUpdatedAtMs),
        );
        if (existingPooperIds.contains(p.id)) {
          b.update(db.poopers, fields, where: (t) => t.id.equals(p.id));
        } else {
          b.insert(db.poopers, fields);
        }
      }
      for (final t in result.templatesToWrite) {
        b.insert(
          db.noteTemplates,
          NoteTemplatesCompanion.insert(
            id: drift.Value(t.id),
            content: t.content,
            useCount: drift.Value(t.useCount),
            sortOrder: drift.Value(t.sortOrder),
            createdAt: drift.Value(t.createdAt),
            updatedAtMs: drift.Value(t.updatedAtMs),
          ),
          mode: drift.InsertMode.insertOrReplace,
        );
      }
      for (final key in result.tombstoneKeysToDelete) {
        b.deleteWhere(
          db.syncTombstones,
          (t) => t.entityType.equals(key.$1) & t.entityId.equals(key.$2),
        );
      }
    });

    await _bulkUpsertRecords(db, resolvedRecords);
    await _bulkUpsertNotes(db, [
      for (final n in result.notesToWrite)
        PoopNotesCompanion.insert(
          id: drift.Value(n.id),
          recordId: n.recordId,
          content: n.content,
          notedAt: n.notedAt,
          createdAt: drift.Value(n.createdAt),
          updatedAtMs: drift.Value(n.updatedAtMs),
        ),
    ]);
    await _bulkUpsertTombstones(db, [
      for (final tomb in result.tombstonesToWrite)
        SyncTombstonesCompanion.insert(
          entityType: tomb.entityType,
          entityId: tomb.entityId,
          deletedAtMs: tomb.deletedAtMs,
        ),
    ]);

    // ---- 4. 删除无效或去重淘汰项（必须在写完改嫁备注后分块执行） ----
    await _deleteIds(db, db.poopNotes, db.poopNotes.id, result.noteIdsToDelete);
    await _deleteIds(db, db.poopRecords, db.poopRecords.id, result.recordIdsToDelete);
    await _deleteIds(db, db.noteTemplates, db.noteTemplates.id, result.templateIdsToDelete);

    // ---- 7. 收敛全局默认成员 ----
    final targetDefaultId = result.snapshot.poopers
        .where((p) => p.isDefault)
        .map((p) => p.id)
        .firstOrNull;
    if (targetDefaultId != null) {
      final currentDefault = await (db.select(db.poopers)
            ..where((t) => t.isDefault.equals(true)))
          .getSingleOrNull();

      if (currentDefault?.id != targetDefaultId) {
        await db.update(db.poopers).write(
              const PoopersCompanion(isDefault: drift.Value(false)),
            );
        await (db.update(db.poopers)..where((t) => t.id.equals(targetDefaultId)))
            .write(const PoopersCompanion(isDefault: drift.Value(true)));
      }
    }

    await db.ensureDefaultPooper();
  }

  Future<void> _pruneOutboxSnapshot(
    AppDatabase db,
    List<SyncOutboxItem> outboxRows,
  ) async {
    if (outboxRows.isEmpty) return;
    await db.transaction(() async {
      await db.batch((b) {
        for (final item in outboxRows) {
          b.deleteWhere(
            db.syncOutbox,
            (t) =>
                t.entityType.equals(item.entityType) &
                t.entityId.equals(item.entityId) &
                t.updatedAtMs.isSmallerOrEqualValue(item.updatedAtMs),
          );
        }
      });
    });
  }

  /// 按 ID 列表分块级联删除成员（备注 → 记录 → 成员）；小组件绑定由事务提交后外层清理。
  Future<void> _cascadeDeletePoopers(
    AppDatabase db,
    List<String> pooperIds, {
    Set<String>? deletedPooperIdsOut,
  }) async {
    if (deletedPooperIdsOut != null) {
      deletedPooperIdsOut.addAll(pooperIds);
    }
    final recIds = <String>[];
    await db.forEachChunk(pooperIds, (chunk) async {
      final rows = await (db.selectOnly(db.poopRecords)
            ..addColumns([db.poopRecords.id])
            ..where(db.poopRecords.pooperId.isIn(chunk)))
          .map((r) => r.read(db.poopRecords.id)!)
          .get();
      recIds.addAll(rows);
    });
    if (recIds.isNotEmpty) {
      await db.forEachChunk(recIds, (chunk) async {
        await (db.delete(db.poopNotes)..where((t) => t.recordId.isIn(chunk))).go();
        await (db.delete(db.poopRecords)..where((t) => t.id.isIn(chunk))).go();
      });
    }
    await _deleteIds(db, db.poopers, db.poopers.id, pooperIds);
  }

  Future<void> _deleteIds<T extends drift.Table, D>(
    AppDatabase db,
    drift.TableInfo<T, D> table,
    drift.GeneratedColumn<String> idCol,
    List<String> ids,
  ) async {
    if (ids.isEmpty) return;
    await db.forEachChunk(ids, (chunk) async {
      await (db.delete(table)..where((_) => idCol.isIn(chunk))).go();
    });
  }

  Future<void> _bulkUpsertTombstones(
    AppDatabase db,
    List<SyncTombstonesCompanion> items,
  ) async {
    if (items.isEmpty) return;
    await db.forEachChunk(items, (chunk) async {
      final ph = List.filled(chunk.length, '(?, ?, ?)').join(',');
      await db.customInsert(
        'INSERT OR REPLACE INTO sync_tombstones (entity_type, entity_id, deleted_at_ms) VALUES $ph',
        variables: [
          for (final t in chunk) ...[
            drift.Variable.withString(t.entityType.value),
            drift.Variable.withString(t.entityId.value),
            drift.Variable.withInt(t.deletedAtMs.value),
          ],
        ],
        updates: {db.syncTombstones},
      );
    }, chunkSize: 300);
  }

  Future<void> _bulkUpsertRecords(
    AppDatabase db,
    List<PoopRecordsCompanion> items,
  ) async {
    if (items.isEmpty) return;
    await db.forEachChunk(items, (chunk) async {
      final ph = List.filled(chunk.length, '(?, ?, ?, ?, ?, ?, ?, ?)').join(',');
      // 严禁使用 INSERT OR REPLACE：SQLite 主键冲突时 INSERT OR REPLACE 等价于 DELETE + INSERT，
      // 在 PRAGMA foreign_keys = ON 且 poop_notes.record_id 为 ON DELETE CASCADE 下会物理删光全部历史备注！
      await db.customInsert(
        'INSERT INTO poop_records '
        '(id, pooper_id, started_at, ended_at, end_unknown, bristol_type, created_at, updated_at_ms) '
        'VALUES $ph '
        'ON CONFLICT(id) DO UPDATE SET '
        'pooper_id = excluded.pooper_id, '
        'started_at = excluded.started_at, '
        'ended_at = excluded.ended_at, '
        'end_unknown = excluded.end_unknown, '
        'bristol_type = excluded.bristol_type, '
        'created_at = excluded.created_at, '
        'updated_at_ms = excluded.updated_at_ms',
        variables: [
          for (final r in chunk) ...[
            drift.Variable.withString(r.id.value),
            drift.Variable.withString(r.pooperId.value),
            drift.Variable.withInt(r.startedAt.value.millisecondsSinceEpoch ~/ 1000),
            r.endedAt.value == null
                ? const drift.Variable<Object>(null)
                : drift.Variable.withInt(r.endedAt.value!.millisecondsSinceEpoch ~/ 1000),
            drift.Variable.withBool(r.endUnknown.value),
            r.bristolType.value == null
                ? const drift.Variable<Object>(null)
                : drift.Variable.withInt(r.bristolType.value!),
            drift.Variable.withInt(r.createdAt.value.millisecondsSinceEpoch ~/ 1000),
            drift.Variable.withInt(r.updatedAtMs.value),
          ],
        ],
        updates: {db.poopRecords},
      );
    }, chunkSize: 110);
  }

  Future<void> _bulkUpsertNotes(
    AppDatabase db,
    List<PoopNotesCompanion> items,
  ) async {
    if (items.isEmpty) return;
    await db.forEachChunk(items, (chunk) async {
      final ph = List.filled(chunk.length, '(?, ?, ?, ?, ?, ?)').join(',');
      // 同步使用标准 ON CONFLICT DO UPDATE，避免 DELETE+INSERT 语义触发潜在级联或触发器副作用
      await db.customInsert(
        'INSERT INTO poop_notes '
        '(id, record_id, content, noted_at, created_at, updated_at_ms) '
        'VALUES $ph '
        'ON CONFLICT(id) DO UPDATE SET '
        'record_id = excluded.record_id, '
        'content = excluded.content, '
        'noted_at = excluded.noted_at, '
        'created_at = excluded.created_at, '
        'updated_at_ms = excluded.updated_at_ms',
        variables: [
          for (final n in chunk) ...[
            drift.Variable.withString(n.id.value),
            drift.Variable.withString(n.recordId.value),
            drift.Variable.withString(n.content.value),
            drift.Variable.withInt(n.notedAt.value.millisecondsSinceEpoch ~/ 1000),
            drift.Variable.withInt(n.createdAt.value.millisecondsSinceEpoch ~/ 1000),
            drift.Variable.withInt(n.updatedAtMs.value),
          ],
        ],
        updates: {db.poopNotes},
      );
    }, chunkSize: 150);
  }

}
