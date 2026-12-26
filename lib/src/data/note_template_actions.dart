import 'package:drift/drift.dart';

import 'database.dart';
import 'tables.dart';

/// 默认备注模板的增删改。
///
/// 需求原文：「可以设置一些默认备注（比如拉肚子之类），也要支持手动增添」——
/// 这个文件就是那句话的后半段。
extension NoteTemplateActions on AppDatabase {
  /// 新建一条模板。内容会去空白；重复内容直接返回已有那条（不报错）。
  Future<NoteTemplate> createNoteTemplate(String content) async {
    final trimmed = content.trim();
    if (trimmed.isEmpty) throw ArgumentError('备注内容不能为空');

    return transaction(() async {
      final existing = await (select(noteTemplates)
            ..where((t) => t.content.equals(trimmed)))
          .getSingleOrNull();
      if (existing != null) return existing;

      // 使用 SQL MAX 聚合替代整表拉取计算最大 sortOrder
      final maxRow = await customSelect(
        'SELECT MAX(sort_order) AS m FROM note_templates',
      ).getSingle();
      final nextSort = (maxRow.read<int?>('m') ?? -1) + 1;
      final ts = nowEpochMs();
      final created = await into(noteTemplates).insertReturning(
        NoteTemplatesCompanion.insert(
          content: trimmed,
          sortOrder: Value(nextSort),
          updatedAtMs: Value(ts),
        ),
      );
      await markSyncOutbox(SyncEntityTypes.template, created.id, atMs: ts);
      return created;
    });
  }

  /// 改内容。返回 false 表示空内容被拒绝或者这条已经没了。
  ///
  /// 改名之后**不能**和已有的另一条撞成一样，否则界面上会出现两条一模一样的 chip。
  Future<bool> updateNoteTemplate(String id, String content) async {
    final trimmed = content.trim();
    if (trimmed.isEmpty) return false;

    return transaction(() async {
      final dup = await (select(noteTemplates)
            ..where((t) => t.content.equals(trimmed) & t.id.equals(id).not()))
          .getSingleOrNull();
      if (dup != null) return false;

      final existing = await (select(noteTemplates)
            ..where((t) => t.id.equals(id)))
          .getSingleOrNull();
      if (existing == null) return false;

      final ts = nextUpdatedAtMs(existing.updatedAtMs);
      final n = await (update(noteTemplates)..where((t) => t.id.equals(id)))
          .write(
        NoteTemplatesCompanion(
          content: Value(trimmed),
          updatedAtMs: Value(ts),
        ),
      );
      if (n > 0) {
        await markSyncOutbox(SyncEntityTypes.template, id, atMs: ts);
      }
      return n > 0;
    });
  }

  /// 删一条模板（同步写入墓碑）。
  ///
  /// **不影响已经写下的备注** —— 那些是独立成表的实体，
  /// 删模板只是不再提供快捷入口，历史记录一条都不会少。
  Future<void> deleteNoteTemplate(String id) async {
    await transaction(() async {
      final existing = await (select(noteTemplates)
            ..where((t) => t.id.equals(id)))
          .getSingleOrNull();
      final ts = nextUpdatedAtMs(existing?.updatedAtMs);
      await recordSyncTombstone(SyncEntityTypes.template, id, atMs: ts);
      await (delete(noteTemplates)..where((t) => t.id.equals(id))).go();
    });
  }

  /// 恢复/还原一条模板（用于撤销删除，并自动撤回删除墓碑；若已存在同名标签则跳过避免重复 chip）。
  Future<void> restoreNoteTemplate(NoteTemplate tpl) async {
    await transaction(() async {
      final duplicate = await (select(noteTemplates)
            ..where(
              (t) =>
                  t.content.equals(tpl.content) & t.id.equals(tpl.id).not(),
            ))
          .getSingleOrNull();
      if (duplicate != null) return;

      // 查询本机墓碑时间戳，确保恢复时间戳严格压制自生墓碑，避免同步后再度被云端删除
      final tombMs = await maxTombstoneMs(SyncEntityTypes.template, tpl.id);
      final base = tombMs > tpl.updatedAtMs ? tombMs : tpl.updatedAtMs;
      final ts = nextUpdatedAtMs(base);
      await into(noteTemplates).insertOnConflictUpdate(
        NoteTemplatesCompanion(
          id: Value(tpl.id),
          content: Value(tpl.content),
          useCount: Value(tpl.useCount),
          sortOrder: Value(tpl.sortOrder),
          createdAt: Value(tpl.createdAt),
          updatedAtMs: Value(ts),
        ),
      );
      await markSyncOutbox(SyncEntityTypes.template, tpl.id, atMs: ts);
    });
  }

  /// 按给定顺序重排（纯本地排序偏好，不同步覆盖其他设备）。
  Future<void> reorderNoteTemplates(List<String> idsInOrder) async {
    await transaction(() async {
      final all = await select(noteTemplates).get();
      final byId = {for (final t in all) t.id: t};
      for (var i = 0; i < idsInOrder.length; i++) {
        final id = idsInOrder[i];
        final cur = byId[id];
        if (cur == null || cur.sortOrder == i) continue;
        await (update(noteTemplates)..where((t) => t.id.equals(id))).write(
          NoteTemplatesCompanion(sortOrder: Value(i)),
        );
      }
    });
  }

  /// 把模板顺序恢复成"常用在前"（纯本地排序偏好）。
  ///
  /// 用户手动排过顺序之后，`useCount` 就不该自动生效了 ——
  /// 那是两套互相打架的排序依据。所以做成一个**显式动作**，而不是后台自动重排。
  Future<void> sortNoteTemplatesByUse() async {
    await transaction(() async {
      final all = await select(noteTemplates).get();
      final sorted = [...all]
        ..sort((a, b) {
          final byUse = b.useCount.compareTo(a.useCount);
          return byUse != 0 ? byUse : a.sortOrder.compareTo(b.sortOrder);
        });
      for (var i = 0; i < sorted.length; i++) {
        final cur = sorted[i];
        if (cur.sortOrder == i) continue;
        await (update(noteTemplates)..where((t) => t.id.equals(cur.id))).write(
          NoteTemplatesCompanion(sortOrder: Value(i)),
        );
      }
    });
  }
}
