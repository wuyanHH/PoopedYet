import 'dart:async';
import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../domain/bristol_scale.dart';
import '../widget/widget_binding.dart';
import '../widget/widget_snapshot_service.dart';
import 'database.dart';
import 'tables.dart';

/// 彻底删除成员前采集的完整内存快照，供「撤销删除」无损恢复。
class PooperBackupSnapshot {
  const PooperBackupSnapshot({
    required this.pooper,
    required this.records,
    required this.notes,
  });

  final Pooper pooper;
  final List<PoopRecord> records;
  final List<PoopNote> notes;
}

/// 屙屎人的增删改。
///
/// 和 `database.dart` 里的生命周期方法（ensureDefaultPooper / archivePooper /
/// purgePooper / setDefaultPooper）是互补的：那些管"保证始终有可用的人"，
/// 这里管"用户在管理页上做的具体操作"。
extension PooperActions on AppDatabase {
  /// 新建一个屙屎人。
  ///
  /// 两种情况会自动成为默认，用户不用额外点一下：
  ///   - [makeDefault] 为 true
  ///   - **这是第一个活人**（否则新建完没有任何人是默认，FAB 不知道该记给谁）
  Future<Pooper> createPooper({
    required String name,
    String? iconKey,
    Uint8List? avatarBlob,
    String? remark,
    bool makeDefault = false,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('屙屎人名字不能为空');
    }
    if (trimmed.length > 40) {
      throw ArgumentError('屙屎人名字不能超过 40 个字符');
    }

    final res = await transaction(() async {
      final alive = await activePoopers();
      final shouldBeDefault = makeDefault || alive.isEmpty;

      if (shouldBeDefault && alive.isNotEmpty) {
        // 先清空再设，否则会撞 ux_default_pooper 部分唯一索引。
        await update(poopers).write(const PoopersCompanion(isDefault: Value(false)));
      }

      final nextSort = alive.isEmpty
          ? 0
          : alive.map((p) => p.sortOrder).reduce(math.max) + 1;

      final ts = nowEpochMs();
      final created = await into(poopers).insertReturning(
        PoopersCompanion.insert(
          name: trimmed,
          iconKey: Value(iconKey),
          avatarBlob: Value(avatarBlob),
          remark: Value(remark),
          isDefault: Value(shouldBeDefault),
          sortOrder: Value(nextSort),
          updatedAtMs: Value(ts),
        ),
      );
      await markSyncOutbox(SyncEntityTypes.pooper, created.id, atMs: ts);
      return created;
    });
    unawaited(WidgetSyncManager.sync(this));
    return res;
  }

  /// 改资料。只改传进来的字段，没传的保持原样。
  ///
  /// [clearIcon] / [clearAvatar] / [clearRemark] 是显式的"清空"开关 ——
  /// 只靠传 null 区分不了"不改"和"改成空"，这是 nullable 字段更新的老问题。
  Future<void> updatePooper(
    String id, {
    String? name,
    String? iconKey,
    Uint8List? avatarBlob,
    String? remark,
    bool clearIcon = false,
    bool clearAvatar = false,
    bool clearRemark = false,
  }) async {
    await transaction(() async {
      final existing = await (select(poopers)..where((t) => t.id.equals(id)))
          .getSingleOrNull();
      if (existing == null) return;

      if (name != null) {
        final trimmedName = name.trim();
        if (trimmedName.isEmpty) {
          throw ArgumentError('成员名字不能为空');
        }
        if (trimmedName.length > 40) {
          throw ArgumentError('成员名字不能超过 40 个字符');
        }
      }

      final ts = nextUpdatedAtMs(existing.updatedAtMs);
      final companion = PoopersCompanion(
        name: name == null ? const Value.absent() : Value(name.trim()),
        iconKey: clearIcon
            ? const Value(null)
            : (iconKey == null ? const Value.absent() : Value(iconKey)),
        avatarBlob: clearAvatar
            ? const Value(null)
            : (avatarBlob == null ? const Value.absent() : Value(avatarBlob)),
        remark: clearRemark
            ? const Value(null)
            : (remark == null ? const Value.absent() : Value(remark.trim())),
        updatedAtMs: Value(ts),
      );
      await (update(poopers)..where((t) => t.id.equals(id))).write(companion);
      await markSyncOutbox(SyncEntityTypes.pooper, id, atMs: ts);
    });
    unawaited(WidgetSyncManager.sync(this));
  }

  /// 按给定顺序重排（拖拽排序落库）。
  ///
  /// 成员排序属于纯本地偏好，不推进 updatedAtMs 也不写入 Outbox，避免多端互相覆盖排序。
  Future<void> reorderPoopers(List<String> idsInOrder) async {
    await transaction(() async {
      final all = await select(poopers).get();
      final byId = {for (final p in all) p.id: p};
      for (var i = 0; i < idsInOrder.length; i++) {
        final id = idsInOrder[i];
        final cur = byId[id];
        if (cur == null || cur.sortOrder == i) continue;
        await (update(poopers)..where((t) => t.id.equals(id))).write(
          PoopersCompanion(sortOrder: Value(i)),
        );
      }
    });
    unawaited(WidgetSyncManager.sync(this));
  }

  /// 名字是否已经被别人用了（管理页用来提示，不强制阻止）。
  ///
  /// **不阻止**重名：一家人里叫"宝宝"的可能真有两个，
  /// 而且强行阻止会让用户卡在保存按钮上不知道为什么。提示一下就够。
  Future<bool> isNameTaken(String name, {String? exceptId}) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return false;
    final q = select(poopers)..where((t) => t.name.equals(trimmed));
    final rows = await q.get();
    return rows.any((p) => p.id != exceptId);
  }

  // ─────────────────── 需要连带处理小组件绑定的生命周期操作 ───────────────────
  //
  // 归档 / 删除本身在 database.dart 里，是纯粹的数据操作。但凡是要经过
  // 「成员从可用列表里消失」这条路的管理动作，都得顺带把指向 TA 的小组件
  // 绑定收掉 —— 否则组件会静默显示成默认成员，用户只会看到「头像不对」。
  // 所以这里包一层，UI 一律调这两个，不要直接调 database.dart 的裸方法。

  /// 归档一个人，并解除所有指向 TA 的小组件绑定。
  Future<void> archivePooperAndDetachWidgets(String id) async {
    await archivePooper(id);
    await const WidgetBindingService().clearBindingsFor(id);
    // 绑定收干净之后再同步一次快照，让桌面拿到的是
    // 「人已归档 + 绑定已收回」的最终状态，而不是中间态。
    await WidgetSyncManager.sync(this);
  }

  /// **危险操作**：彻底删除一个人（连同其全部记录），并解除小组件绑定。
  ///
  /// 返回被删掉的记录条数，供 UI 告知用户实际损失。
  Future<int> purgePooperAndDetachWidgets(String id) async {
    // 先解绑再删：删完之后快照里就没有这个人了，
    // 再想找出「哪些组件绑着 TA」只能靠残留的绑定键，容易漏。
    await const WidgetBindingService().clearBindingsFor(id);
    final deleted = await purgePooper(id);
    await WidgetSyncManager.sync(this);
    return deleted;
  }

  /// 在删除成员前完整采集成员、名下记录与备注快照，供短时间内「撤销删除」使用。
  Future<PooperBackupSnapshot?> snapshotPooper(String id) async {
    final pooper = await (select(poopers)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (pooper == null) return null;

    final records = await (select(poopRecords)
          ..where((t) => t.pooperId.equals(id)))
        .get();
    final recordIds = [for (final r in records) r.id];
    final notes = <PoopNote>[];
    if (recordIds.isNotEmpty) {
      await forEachChunk(recordIds, (chunk) async {
        final rows = await (select(poopNotes)
              ..where((t) => t.recordId.isIn(chunk)))
            .get();
        notes.addAll(rows);
      });
    }

    return PooperBackupSnapshot(
      pooper: pooper,
      records: records,
      notes: notes,
    );
  }

  /// 无损恢复被彻底删除的成员及其全部记录和备注，并自动撤回对应同步墓碑。
  Future<void> restorePooper(PooperBackupSnapshot snapshot) async {
    final p = snapshot.pooper;
    await transaction(() async {
      // 查询本机当前墓碑时间戳，确保恢复后的 updatedAtMs / archiveUpdatedAtMs 严格大于墓碑 deletedAtMs，
      // 防止推送云端时被旧墓碑拦截并在下次同步时再度消失。
      final restoreDefault = p.isDefault && p.archivedAt == null;
      // 若恢复为活跃默认成员，先清理现有默认标记（避免撞 ux_default_pooper 唯一索引）
      if (restoreDefault) {
        await update(poopers).write(const PoopersCompanion(isDefault: Value(false)));
      }

      final pTombMs = await maxTombstoneMs(SyncEntityTypes.pooper, p.id);
      final pooperTs = nextUpdatedAtMs(
        p.updatedAtMs > pTombMs ? p.updatedAtMs : pTombMs,
      );
      final archiveBase = p.archiveUpdatedAtMs > 0
          ? (p.archiveUpdatedAtMs > pTombMs ? p.archiveUpdatedAtMs : pTombMs)
          : (p.archivedAt != null ? pTombMs : 0);
      final archiveTs =
          (archiveBase > 0 || p.archivedAt != null) ? nextUpdatedAtMs(archiveBase) : 0;
      await into(poopers).insertOnConflictUpdate(
        PoopersCompanion(
          id: Value(p.id),
          name: Value(p.name),
          iconKey: Value(p.iconKey),
          avatarBlob: Value(p.avatarBlob),
          remark: Value(p.remark),
          isDefault: Value(restoreDefault),
          archivedAt: Value(p.archivedAt),
          sortOrder: Value(p.sortOrder),
          createdAt: Value(p.createdAt),
          updatedAtMs: Value(pooperTs),
          archiveUpdatedAtMs: Value(archiveTs),
        ),
      );
      await markSyncOutbox(
        SyncEntityTypes.pooper,
        p.id,
        atMs: pooperTs > archiveTs ? pooperTs : archiveTs,
      );

      // 恢复关联记录，防御 ux_active_record 唯一索引冲突
      var liveAssigned = false;
      for (final r in snapshot.records) {
        var effectiveEndedAt = r.endedAt;
        var effectiveEndUnknown = r.endUnknown;
        if (effectiveEndedAt == null && !effectiveEndUnknown) {
          if (liveAssigned) {
            effectiveEndUnknown = true;
          } else {
            final hasOtherActive = await (selectOnly(poopRecords)
                  ..addColumns([poopRecords.id])
                  ..where(
                    poopRecords.pooperId.equals(r.pooperId) &
                        poopRecords.endedAt.isNull() &
                        poopRecords.endUnknown.equals(false) &
                        poopRecords.id.equals(r.id).not(),
                  ))
                .getSingleOrNull() !=
                null;
            if (hasOtherActive) {
              effectiveEndUnknown = true;
            } else {
              liveAssigned = true;
            }
          }
        }

        final rTombMs = await maxTombstoneMs(SyncEntityTypes.record, r.id);
        final recTs = nextUpdatedAtMs(
          r.updatedAtMs > rTombMs ? r.updatedAtMs : rTombMs,
        );
        await into(poopRecords).insertOnConflictUpdate(
          PoopRecordsCompanion(
            id: Value(r.id),
            pooperId: Value(r.pooperId),
            startedAt: Value(r.startedAt),
            endedAt: Value(effectiveEndedAt),
            endUnknown: Value(effectiveEndUnknown),
            bristolType: Value(sanitizeBristolType(r.bristolType)),
            createdAt: Value(r.createdAt),
            updatedAtMs: Value(recTs),
          ),
        );
        await markSyncOutbox(SyncEntityTypes.record, r.id, atMs: recTs);
      }

      // 恢复关联备注
      for (final n in snapshot.notes) {
        final nTombMs = await maxTombstoneMs(SyncEntityTypes.note, n.id);
        final noteTs = nextUpdatedAtMs(
          n.updatedAtMs > nTombMs ? n.updatedAtMs : nTombMs,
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

      await ensureDefaultPooper();
    });
    unawaited(WidgetSyncManager.sync(this));
  }
}
