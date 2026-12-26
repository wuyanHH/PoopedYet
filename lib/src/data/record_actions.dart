import 'dart:async';
import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../domain/bristol_scale.dart';
import '../widget/widget_snapshot_service.dart';
import 'database.dart';
import 'queries.dart';
import 'tables.dart';

/// 「一键开屙」的结果。
///
/// 做成 sealed 而不是抛异常，是**逼调用方处理"这个人还在屙"的情况** ——
/// 数据库那边有 `ux_active_record` 唯一索引拦着，但那个异常不该冒到 UI 上，
/// 用户要看到的是一句人话，不是一个 SqliteException。
sealed class StartPoopResult {
  const StartPoopResult();
}

/// 开裆成功。
class StartPoopOk extends StartPoopResult {
  const StartPoopOk(this.record);
  final PoopRecord record;
}

/// 这个人（或所有人）已经有一条进行中的记录。
class StartPoopAlreadyActive extends StartPoopResult {
  const StartPoopAlreadyActive(this.existing);
  final PoopRecord existing;
}

/// 记录的增删改。
extension RecordActions on AppDatabase {
  /// 一键开屙。
  ///
  /// [pooperId] 为 null 时用默认屙屎人。
  /// [autoSettlePrevious] 为 true 时，若存在未结束记录，自动将其收敛结束，解除卡死限制并允许立即新建。
  Future<StartPoopResult> startPoop({
    String? pooperId,
    DateTime? at,
    int? bristolType,
    bool autoSettlePrevious = true,
    bool syncWidget = true,
  }) async {
    final now = at ?? DateTime.now();

    final result = await transaction<StartPoopResult>(() async {
      final String targetId;
      if (pooperId != null) {
        targetId = pooperId;
      } else {
        final me = await ensureDefaultPooper();
        targetId = me.id;
      }

      // 先把超过 24 小时还挂着的收敛成「未记结束」。
      await settleStaleRecords(now: now);

      final existingList = await (select(poopRecords)
            ..where(
              (t) =>
                  t.pooperId.equals(targetId) &
                  t.endedAt.isNull() &
                  t.endUnknown.equals(false),
            ))
          .get();
      if (existingList.isNotEmpty) {
        if (autoSettlePrevious) {
          for (final existing in existingList) {
            final diff = now.difference(existing.startedAt);
            // 若新记录时间早于旧记录或挂起已超 1 小时，收敛为未记结束，避免产生负时长
            if (diff.isNegative || diff.inHours >= 1) {
              await markEndUnknown(existing.id, syncWidget: false);
            } else {
              await endPoop(existing.id, at: now, syncWidget: false);
            }
          }
        } else {
          return StartPoopAlreadyActive(existingList.first);
        }
      }

      final ts = nowEpochMs();
      final created = await into(poopRecords).insertReturning(
        PoopRecordsCompanion.insert(
          pooperId: targetId,
          startedAt: now,
          bristolType: Value(sanitizeBristolType(bristolType)),
          updatedAtMs: Value(ts),
        ),
      );
      await markSyncOutbox(SyncEntityTypes.record, created.id, atMs: ts);
      return StartPoopOk(created);
    });

    if (result is StartPoopOk && syncWidget) {
      unawaited(WidgetSyncManager.sync(this));
    }
    return result;
  }

  /// 结束一次记录。
  Future<void> endPoop(
    String recordId, {
    DateTime? at,
    bool syncWidget = true,
  }) async {
    await transaction(() async {
      final existing = await (select(poopRecords)
            ..where((t) => t.id.equals(recordId)))
          .getSingleOrNull();
      if (existing == null) return;

      final rawEnd = at ?? DateTime.now();
      // 不变式保护：结束时间绝不能早于开始时间，避免产生负时长
      final safeEnd =
          rawEnd.isBefore(existing.startedAt) ? existing.startedAt : rawEnd;
      final ts = nextUpdatedAtMs(existing.updatedAtMs);
      await (update(poopRecords)..where((t) => t.id.equals(recordId))).write(
        PoopRecordsCompanion(
          endedAt: Value(safeEnd),
          // 不变式：有结束时间就必然不是"未记结束"
          endUnknown: const Value(false),
          updatedAtMs: Value(ts),
        ),
      );
      await markSyncOutbox(SyncEntityTypes.record, recordId, atMs: ts);
    });
    if (syncWidget) {
      unawaited(WidgetSyncManager.sync(this));
    }
  }

  /// 标记成「未记结束」。
  ///
  /// 注意会把 `endedAt` 清掉 —— 这个状态的定义就是"没有结束时间"。
  Future<void> markEndUnknown(
    String recordId, {
    bool syncWidget = true,
  }) async {
    await transaction(() async {
      final existing = await (select(poopRecords)
            ..where((t) => t.id.equals(recordId)))
          .getSingleOrNull();
      if (existing == null) return;

      final ts = nextUpdatedAtMs(existing.updatedAtMs);
      await (update(poopRecords)..where((t) => t.id.equals(recordId))).write(
        PoopRecordsCompanion(
          endedAt: const Value(null),
          endUnknown: const Value(true),
          updatedAtMs: Value(ts),
        ),
      );
      await markSyncOutbox(SyncEntityTypes.record, recordId, atMs: ts);
    });
    if (syncWidget) {
      unawaited(WidgetSyncManager.sync(this));
    }
  }

  /// 补录一条历史记录。
  ///
  /// 补录**不碰**默认屙屎人，也不碰进行中的记录 —— 它只是往过去插一条。
  /// 所以这里不走 [startPoop] 的那套唯一性检查。
  Future<PoopRecord> addHistoricalRecord({
    required String pooperId,
    required DateTime startedAt,
    DateTime? endedAt,
    bool endUnknown = false,
    int? bristolType,
  }) async {
    if (endedAt != null && endedAt.isBefore(startedAt)) {
      throw ArgumentError.value(
        endedAt,
        'endedAt',
        '不变式：结束时间不能早于开始时间',
      );
    }
    // 不变式：有结束时间就必然不是「未记结束」
    final effectiveEndUnknown = endedAt != null ? false : endUnknown;
    final ts = nowEpochMs();
    final rec = await transaction(() async {
      final created = await into(poopRecords).insertReturning(
        PoopRecordsCompanion.insert(
          pooperId: pooperId,
          startedAt: startedAt,
          endedAt: Value(endedAt),
          endUnknown: Value(effectiveEndUnknown),
          bristolType: Value(sanitizeBristolType(bristolType)),
          updatedAtMs: Value(ts),
        ),
      );
      await markSyncOutbox(SyncEntityTypes.record, created.id, atMs: ts);
      return created;
    });
    unawaited(WidgetSyncManager.sync(this));
    return rec;
  }

  /// 加一条备注。
  Future<void> addNote(
    String recordId,
    String content, {
    DateTime? at,
    bool syncWidget = true,
  }) async {
    final text = content.trim();
    if (text.isEmpty) return;
    final ts = nowEpochMs();
    await transaction(() async {
      final inserted = await into(poopNotes).insertReturning(
        PoopNotesCompanion.insert(
          recordId: recordId,
          content: text,
          notedAt: at ?? DateTime.now(),
          updatedAtMs: Value(ts),
        ),
      );
      await markSyncOutbox(SyncEntityTypes.note, inserted.id, atMs: ts);
    });
    if (syncWidget) {
      unawaited(WidgetSyncManager.sync(this));
    }
  }

  /// 删一条备注（同步写入墓碑）。
  Future<void> deleteNote(String noteId) async {
    await transaction(() async {
      final existing = await (select(poopNotes)
            ..where((t) => t.id.equals(noteId)))
          .getSingleOrNull();
      final ts = nextUpdatedAtMs(existing?.updatedAtMs);
      await recordSyncTombstone(SyncEntityTypes.note, noteId, atMs: ts);
      await (delete(poopNotes)..where((t) => t.id.equals(noteId))).go();
    });
    unawaited(WidgetSyncManager.sync(this));
  }

  /// 还原一条已删除的备注（用于「撤销删除」），并撤回对应同步墓碑。
  Future<void> restoreNote(PoopNote note) async {
    await transaction(() async {
      final recExists = await (selectOnly(poopRecords)
                ..addColumns([poopRecords.id])
                ..where(poopRecords.id.equals(note.recordId)))
              .getSingleOrNull() !=
          null;
      if (!recExists) return;

      final tombMs = await maxTombstoneMs(SyncEntityTypes.note, note.id);
      final ts = nextUpdatedAtMs(math.max(note.updatedAtMs, tombMs));
      await into(poopNotes).insert(
        PoopNotesCompanion(
          id: Value(note.id),
          recordId: Value(note.recordId),
          content: Value(note.content),
          notedAt: Value(note.notedAt),
          createdAt: Value(note.createdAt),
          updatedAtMs: Value(ts),
        ),
        mode: InsertMode.insertOrReplace,
      );
      await markSyncOutbox(SyncEntityTypes.note, note.id, atMs: ts);
    });
    unawaited(WidgetSyncManager.sync(this));
  }

  /// 删一条记录（备注会被外键级联删掉，记录与下属备注一并写入同步墓碑）。
  Future<void> deleteRecord(String recordId) async {
    await transaction(() async {
      final existingRecord = await (select(poopRecords)
            ..where((t) => t.id.equals(recordId)))
          .getSingleOrNull();
      final notes = await (select(poopNotes)
            ..where((t) => t.recordId.equals(recordId)))
          .get();

      // 取记录与子备注中的最大 updatedAtMs 再推进 1ms，防止他端时钟更快或服务端
      // 曾收敛推高过时间戳导致 deletedAtMs < updatedAtMs，引起云端拒绝删除或复活。
      var maxUpdatedMs = existingRecord?.updatedAtMs ?? 0;
      for (final n in notes) {
        if (n.updatedAtMs > maxUpdatedMs) maxUpdatedMs = n.updatedAtMs;
      }
      final ts = nextUpdatedAtMs(maxUpdatedMs);

      for (final n in notes) {
        await recordSyncTombstone(SyncEntityTypes.note, n.id, atMs: ts);
      }
      await recordSyncTombstone(SyncEntityTypes.record, recordId, atMs: ts);
      await (delete(poopRecords)..where((t) => t.id.equals(recordId))).go();
    });
    unawaited(WidgetSyncManager.sync(this));
  }

  /// 还原/恢复一条记录（用于撤销删除）。
  ///
  /// 会完整无损地恢复记录本身以及原本包含的所有历史备注，并自动撤销对应墓碑。
  Future<void> restoreRecord(RecordDetail detail) async {
    final r = detail.record;
    await transaction(() async {
      // 防御外键约束：若所属成员已被物理清除，放弃恢复而非抛出外键异常
      final pooperExists = await (selectOnly(poopers)
            ..addColumns([poopers.id])
            ..where(poopers.id.equals(r.pooperId)))
          .getSingleOrNull() != null;
      if (!pooperExists) return;

      // 防御 ux_active_record 唯一索引：若待恢复记录原为“正在进行中”，
      // 但该成员目前已有新的进行中记录，则降级为“未记结束”
      var effectiveEndedAt = r.endedAt;
      var effectiveEndUnknown = r.endUnknown;
      if (effectiveEndedAt == null && !effectiveEndUnknown) {
        final hasActive = await (selectOnly(poopRecords)
              ..addColumns([poopRecords.id])
              ..where(
                poopRecords.pooperId.equals(r.pooperId) &
                    poopRecords.endedAt.isNull() &
                    poopRecords.endUnknown.equals(false) &
                    poopRecords.id.equals(r.id).not(),
              ))
            .getSingleOrNull() != null;
        if (hasActive) {
          effectiveEndUnknown = true;
        }
      }

      final recTomb = await (select(syncTombstones)
            ..where(
              (t) =>
                  t.entityType.equals(SyncEntityTypes.record) &
                  t.entityId.equals(r.id),
            ))
          .getSingleOrNull();
      final ts = nextUpdatedAtMs(
        math.max(r.updatedAtMs, recTomb?.deletedAtMs ?? 0),
      );
      await into(poopRecords).insert(
        PoopRecordsCompanion(
          id: Value(r.id),
          pooperId: Value(r.pooperId),
          startedAt: Value(r.startedAt),
          endedAt: Value(effectiveEndedAt),
          endUnknown: Value(effectiveEndUnknown),
          bristolType: Value(sanitizeBristolType(r.bristolType)),
          createdAt: Value(r.createdAt),
          updatedAtMs: Value(ts),
        ),
        mode: InsertMode.insertOrReplace,
      );
      await markSyncOutbox(SyncEntityTypes.record, r.id, atMs: ts);

      for (final n in detail.notes) {
        final noteTomb = await (select(syncTombstones)
              ..where(
                (t) =>
                    t.entityType.equals(SyncEntityTypes.note) &
                    t.entityId.equals(n.id),
              ))
            .getSingleOrNull();
        final noteTs = nextUpdatedAtMs(
          math.max(n.updatedAtMs, noteTomb?.deletedAtMs ?? 0),
        );
        await into(poopNotes).insert(
          PoopNotesCompanion(
            id: Value(n.id),
            recordId: Value(n.recordId),
            content: Value(n.content),
            notedAt: Value(n.notedAt),
            createdAt: Value(n.createdAt),
            updatedAtMs: Value(noteTs),
          ),
          mode: InsertMode.insertOrReplace,
        );
        await markSyncOutbox(SyncEntityTypes.note, n.id, atMs: noteTs);
      }
    });
    unawaited(WidgetSyncManager.sync(this));
  }

  /// 把默认备注模板的使用次数 +1。
  ///
  /// 用来让常用的往前提。先按内容找，找不到就现插一条 ——
  /// 用户手打的备注也应该沉淀成模板，下次一句话都不用打。
  Future<void> bumpNoteTemplate(String content) async {
    final text = content.trim();
    if (text.isEmpty) return;

    await transaction(() async {
      final existing = await (select(noteTemplates)
            ..where((t) => t.content.equals(text)))
          .getSingleOrNull();

      if (existing == null) {
        // 使用 SQL MAX 聚合替代整表拉取计算最大 sortOrder
        final maxRow = await customSelect(
          'SELECT MAX(sort_order) AS m FROM note_templates',
        ).getSingle();
        final maxSort = maxRow.read<int?>('m') ?? -1;
        final ts = nowEpochMs();
        final inserted = await into(noteTemplates).insertReturning(
          NoteTemplatesCompanion.insert(
            content: text,
            sortOrder: Value(maxSort + 1),
            updatedAtMs: Value(ts),
          ),
        );
        await markSyncOutbox(SyncEntityTypes.template, inserted.id, atMs: ts);
        return;
      }

      // 模板使用次数属于纯本地常用统计，不推进 updatedAtMs 也不写入 Outbox，避免多端互相串扰
      await (update(noteTemplates)..where((t) => t.id.equals(existing.id)))
          .write(
        NoteTemplatesCompanion(
          useCount: Value(existing.useCount + 1),
        ),
      );
    });
  }
}
