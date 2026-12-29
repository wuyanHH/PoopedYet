import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' as drift;
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/bristol_scale.dart';
import '../../state/settings.dart';
import '../../widget/widget_snapshot_service.dart';
import '../database.dart';
import '../sync/time_sync_model.dart';
import '../tables.dart';
import '../update/update_model.dart';
import 'backup_model.dart';
import 'webdav_config.dart';

/// 本地备份文件信息。
class LocalBackupFileInfo {
  const LocalBackupFileInfo({
    required this.file,
    required this.name,
    required this.sizeBytes,
    required this.modifiedAt,
    this.metadata,
  });

  final File file;
  final String name;
  final int sizeBytes;
  final DateTime modifiedAt;
  final BackupMetadata? metadata;

  String get formattedSize => formatBytes(sizeBytes, zeroLabel: '0 B');

  String get formattedDate =>
      DateFormat('yyyy-MM-dd HH:mm').format(modifiedAt);
}

/// 备份与恢复服务。
class BackupService {
  const BackupService();

  // ==========================================================================
  //  创建备份数据
  // ==========================================================================

  /// 从当前数据库和设置生成完整备份对象。支持按分类按需导出。
  Future<BackupData> createBackupData({
    required AppDatabase db,
    required Settings settings,
    WebDavConfig? webDavConfig,
    bool? incognitoMode,
    bool includePoopers = true,
    bool includeRecords = true,
    bool includeTemplates = true,
    bool includeSettings = true,
    bool includeTimeEntries = true,
  }) async {
    // 1. 查询人员（含归档）
    final poopers = includePoopers
        ? [for (final p in await db.select(db.poopers).get()) BackupPooper.fromDb(p)]
        : <BackupPooper>[];

    // 2. 查询全部记录
    final records = includeRecords
        ? [for (final r in await db.select(db.poopRecords).get()) BackupRecord.fromDb(r)]
        : <BackupRecord>[];

    // 3. 查询全部备注
    final notes = includeRecords
        ? [for (final n in await db.select(db.poopNotes).get()) BackupNote.fromDb(n)]
        : <BackupNote>[];

    // 4. 查询全部模板
    final templates = includeTemplates
        ? [
            for (final t in await db.select(db.noteTemplates).get())
              BackupNoteTemplate.fromDb(t),
          ]
        : <BackupNoteTemplate>[];

    // 4.5 查询全部时光手帐（随本地备份按勾选完整导出，换机离线恢复零丢失）
    final timeEntries = includeTimeEntries
        ? (await db.getAllTimeEntries()).map(SyncTimeEntry.fromDb).toList()
        : const <SyncTimeEntry>[];

    // 5. 序列化应用设置（安全策略：默认不导出明文同步密码与 Token，防止分享备份文件时泄露凭据）
    final settingsMap = includeSettings
        ? <String, dynamic>{
            'weekStart': settings.weekStart.name,
            'showBadges': settings.showBadges,
            'showHolidayTags': settings.showHolidayTags,
            'weekendBrandColor': settings.weekendBrandColor,
            'hideArchivedPoopers': settings.hideArchivedPoopers,
            'calendarTextSize': settings.calendarTextSize.name,
            'themeMode': settings.themeMode.name,
            'themeColor': settings.themeColor.name,
            'defaultCalendarMode': settings.defaultCalendarMode.name,
            'recordSortOrder': settings.recordSortOrder.name,
            'liveIslandEnabled': settings.liveIslandEnabled,
            'liveNotificationStyle': settings.liveNotificationStyle.name,
            'noteTemplateSortMode': settings.noteTemplateSortMode.name,
            'showTimeJournalInHomeBar': settings.showTimeJournalInHomeBar,
            'showTimeJournalOnCalendar': settings.showTimeJournalOnCalendar,
            'incognitoMode': ?incognitoMode,
            if (webDavConfig != null && webDavConfig.isConfigured)
              'webDav': {
                'serverUrl': webDavConfig.serverUrl,
                'username': webDavConfig.username,
                'remotePath': webDavConfig.remotePath,
                'allowSelfSignedCert': webDavConfig.allowSelfSignedCert,
              },
          }
        : null;

    final now = DateTime.now();
    final metadata = BackupMetadata(
      version: kBackupFormatVersion,
      app: kBackupAppId,
      createdAt: now,
      pooperCount: poopers.length,
      recordCount: records.length,
      noteCount: notes.length,
      templateCount: templates.length,
      timeEntryCount: timeEntries.length,
    );

    return BackupData(
      metadata: metadata,
      settings: settingsMap,
      poopers: poopers,
      records: records,
      notes: notes,
      templates: templates,
      timeEntries: timeEntries,
    );
  }

  // ==========================================================================
  //  还原备份数据
  // ==========================================================================

  /// 批量写入待推送 SyncOutbox（每 300 条一条多值 SQL，消除逐条 insert 的 N+1 开销），
  /// 并同步清理同主键可能残留的旧 `sync_tombstones` 与 `tombstone:*` Outbox 项，
  /// 避免局部覆盖或增量恢复后出现“活实体与旧墓碑并存”导致被云端误删。
  Future<void> _bulkMarkSyncOutbox(
    AppDatabase db,
    List<({String type, String id, int atMs})> items,
  ) async {
    if (items.isEmpty) return;
    await db.forEachChunk(
      items,
      (chunk) async {
        final ph = List.filled(chunk.length, '(?, ?, ?)').join(',');
        await db.customInsert(
          'INSERT OR REPLACE INTO sync_outbox (entity_type, entity_id, updated_at_ms) VALUES $ph',
          variables: [
            for (final it in chunk) ...[
              drift.Variable.withString(it.type),
              drift.Variable.withString(it.id),
              drift.Variable.withInt(it.atMs),
            ],
          ],
          updates: {db.syncOutbox},
        );
        // 清理对应的旧墓碑与 tombstone:* 占位
        final pairPh = List.filled(chunk.length, '(?, ?)').join(',');
        await db.customStatement(
          'DELETE FROM sync_tombstones WHERE (entity_type, entity_id) IN ($pairPh)',
          [
            for (final it in chunk) ...[it.type, it.id],
          ],
        );
        await db.customStatement(
          'DELETE FROM sync_outbox WHERE (entity_type, entity_id) IN ($pairPh)',
          [
            for (final it in chunk) ...[
              SyncEntityTypes.tombstoneOutboxType(it.type),
              it.id,
            ],
          ],
        );
      },
      chunkSize: 250,
    );
  }

  /// 批量写入墓碑及对应的 `tombstone:*` Outbox 项（用于覆盖还原抹除旧实体时防止云端复活）。
  Future<void> _bulkRecordTombstones(
    AppDatabase db,
    List<({String type, String id, int deletedAtMs})> items,
  ) async {
    if (items.isEmpty) return;
    await db.forEachChunk(
      items,
      (chunk) async {
        final ph = List.filled(chunk.length, '(?, ?, ?)').join(',');
        await db.customInsert(
          'INSERT OR REPLACE INTO sync_tombstones (entity_type, entity_id, deleted_at_ms) VALUES $ph',
          variables: [
            for (final it in chunk) ...[
              drift.Variable.withString(it.type),
              drift.Variable.withString(it.id),
              drift.Variable.withInt(it.deletedAtMs),
            ],
          ],
          updates: {db.syncTombstones},
        );
        await db.customInsert(
          'INSERT OR REPLACE INTO sync_outbox (entity_type, entity_id, updated_at_ms) VALUES $ph',
          variables: [
            for (final it in chunk) ...[
              drift.Variable.withString(SyncEntityTypes.tombstoneOutboxType(it.type)),
              drift.Variable.withString(it.id),
              drift.Variable.withInt(it.deletedAtMs),
            ],
          ],
          updates: {db.syncOutbox},
        );
      },
      chunkSize: 300,
    );
  }

  /// 将备份包还原入库。
  /// [overrideAll] 为 true 时清空并完全覆盖现有数据；为 false 时安全增量合并。
  /// 支持通过布尔开关精确选择恢复哪些分类。
  Future<void> restoreBackupData({
    required AppDatabase db,
    required BackupData data,
    required SharedPreferences prefs,
    required bool overrideAll,
    bool restorePoopers = true,
    bool restoreRecords = true,
    bool restoreTemplates = true,
    bool restoreSettings = true,
    bool restoreTimeEntries = true,
  }) async {
    await db.transaction(() async {
      if (overrideAll) {
        // ---- 覆盖模式：先收集旧数据主键与最大时间戳，确保被抹除实体生成墓碑、保留实体推高时间戳，
        // 避免开启云同步后历史备份被云端较新数据反弹覆盖或引发幽灵复活。 ----
        final oldPoopers = restorePoopers
            ? await db.select(db.poopers).get()
            : const <Pooper>[];
        final oldRecords = restoreRecords
            ? await db.select(db.poopRecords).get()
            : const <PoopRecord>[];
        final oldNotes = restoreRecords
            ? await db.select(db.poopNotes).get()
            : const <PoopNote>[];
        final oldTemplates = restoreTemplates
            ? await db.select(db.noteTemplates).get()
            : const <NoteTemplate>[];
        final oldTimeEntries = restoreTimeEntries
            ? await db.getAllTimeEntries()
            : const <TimeEntry>[];

        var maxExistingMs = 0;
        for (final p in oldPoopers) {
          if (p.updatedAtMs > maxExistingMs) maxExistingMs = p.updatedAtMs;
          if (p.archiveUpdatedAtMs > maxExistingMs) {
            maxExistingMs = p.archiveUpdatedAtMs;
          }
        }
        for (final r in oldRecords) {
          if (r.updatedAtMs > maxExistingMs) maxExistingMs = r.updatedAtMs;
        }
        for (final n in oldNotes) {
          if (n.updatedAtMs > maxExistingMs) maxExistingMs = n.updatedAtMs;
        }
        for (final t in oldTemplates) {
          if (t.updatedAtMs > maxExistingMs) maxExistingMs = t.updatedAtMs;
        }
        for (final te in oldTimeEntries) {
          if (te.updatedAtMs > maxExistingMs) maxExistingMs = te.updatedAtMs;
        }
        // 必须同时纳入历史墓碑最大时间戳，防止时钟回拨后覆盖还原的成员/记录被旧云端墓碑抹杀
        final existingTombs = await db.select(db.syncTombstones).get();
        for (final tb in existingTombs) {
          if (tb.deletedAtMs > maxExistingMs) maxExistingMs = tb.deletedAtMs;
        }
        final overrideBaseTs = db.nextUpdatedAtMs(maxExistingMs);

        // 先按 ID 去重备份包自身，防止损坏 JSON 含重复主键触发批量插入崩溃
        final dedupPoopers = <String, BackupPooper>{
          for (final p in data.poopers) p.id: p,
        }.values.toList();
        final dedupRecords = <String, BackupRecord>{
          for (final r in data.records) r.id: r,
        }.values.toList();
        final dedupNotes = <String, BackupNote>{
          for (final n in data.notes) n.id: n,
        }.values.toList();
        final dedupTemplates = <String, BackupNoteTemplate>{
          for (final t in data.templates) t.id: t,
        }.values.toList();

        final incomingPooperIds = {for (final p in dedupPoopers) p.id};
        final incomingRecordIds = {for (final r in dedupRecords) r.id};
        final incomingNoteIds = {for (final n in dedupNotes) n.id};
        final incomingTemplateIds = {for (final t in dedupTemplates) t.id};

        final referencedIds = <String>{};
        if (restoreRecords) {
          await db.delete(db.poopNotes).go();
          await db.delete(db.poopRecords).go();
        }
        if (restorePoopers) {
          if (restoreRecords) {
            await db.delete(db.poopers).go();
          } else {
            // 未清空记录时，仅删除没有历史记录外键依赖的人员（内存差集 + 分块删除防 999 变量溢出）
            referencedIds.addAll(
              await (db.selectOnly(db.poopRecords)
                    ..addColumns([db.poopRecords.pooperId]))
                  .map((r) => r.read(db.poopRecords.pooperId)!)
                  .get(),
            );
            final deletableIds = [
              for (final p in oldPoopers)
                if (!referencedIds.contains(p.id)) p.id,
            ];
            await db.forEachChunk(deletableIds, (chunk) async {
              await (db.delete(db.poopers)..where((t) => t.id.isIn(chunk))).go();
            });
          }
        }
        if (restoreTemplates) {
          await db.delete(db.noteTemplates).go();
        }

        // 仅当全部数据分类同时覆盖时才全表清墓碑与 Outbox；
        // 局部覆盖仅定向清理所选分类的墓碑与 Outbox，绝不误删未勾选分类的状态。
        if (restorePoopers &&
            restoreRecords &&
            restoreTemplates &&
            restoreTimeEntries) {
          await db.delete(db.syncTombstones).go();
          await db.delete(db.syncOutbox).go();
        } else {
          final affectedTypes = <String>[
            if (restorePoopers) SyncEntityTypes.pooper,
            if (restoreRecords) ...[
              SyncEntityTypes.record,
              SyncEntityTypes.note,
            ],
            if (restoreTemplates) SyncEntityTypes.template,
            if (restoreTimeEntries) SyncEntityTypes.timeEntry,
          ];
          if (affectedTypes.isNotEmpty) {
            final affectedOutboxTypes = <String>[
              ...affectedTypes,
              for (final t in affectedTypes)
                SyncEntityTypes.tombstoneOutboxType(t),
            ];
            await (db.delete(db.syncTombstones)
                  ..where((t) => t.entityType.isIn(affectedTypes)))
                .go();
            await (db.delete(db.syncOutbox)
                  ..where((t) => t.entityType.isIn(affectedOutboxTypes)))
                .go();
          }
        }

        final tombsToWrite = <({String type, String id, int deletedAtMs})>[
          if (restorePoopers)
            for (final p in oldPoopers)
              if (!incomingPooperIds.contains(p.id) &&
                  (restoreRecords || !referencedIds.contains(p.id)))
                (
                  type: SyncEntityTypes.pooper,
                  id: p.id,
                  deletedAtMs: overrideBaseTs,
                ),
          if (restoreRecords) ...[
            for (final r in oldRecords)
              if (!incomingRecordIds.contains(r.id))
                (
                  type: SyncEntityTypes.record,
                  id: r.id,
                  deletedAtMs: overrideBaseTs,
                ),
            for (final n in oldNotes)
              if (!incomingNoteIds.contains(n.id))
                (
                  type: SyncEntityTypes.note,
                  id: n.id,
                  deletedAtMs: overrideBaseTs,
                ),
          ],
          if (restoreTemplates)
            for (final t in oldTemplates)
              if (!incomingTemplateIds.contains(t.id))
                (
                  type: SyncEntityTypes.template,
                  id: t.id,
                  deletedAtMs: overrideBaseTs,
                ),
        ];
        final outboxBatch = <({String type, String id, int atMs})>[];

        // 插入所有人员
        if (restorePoopers) {
          if (!restoreRecords) {
            // 先清空残留人员的 isDefault，避免导入新默认人时撞 ux_default_pooper
            await db.update(db.poopers).write(
                  const PoopersCompanion(isDefault: drift.Value(false)),
                );
          }
          var assignedDefault = false;
          final sanitizedPoopers = dedupPoopers.map((p) {
            final shouldBeDefault =
                !assignedDefault && p.isDefault && p.archivedAt == null;
            if (shouldBeDefault) assignedDefault = true;
            return (pooper: p, isDefault: shouldBeDefault);
          }).toList();

          for (final item in sanitizedPoopers) {
            final p = item.pooper;
            final newUpdatedMs = p.updatedAtMs > overrideBaseTs
                ? p.updatedAtMs
                : overrideBaseTs;
            // 归档双时钟同样必须推进到 >= overrideBaseTs：绝不能保持 0，否则下次同步会被云端旧归档态重新归档
            final newArchiveMs = p.archiveUpdatedAtMs > overrideBaseTs
                ? p.archiveUpdatedAtMs
                : overrideBaseTs;
            // 使用 insertOnConflictUpdate 而非 insertOrReplace，
            // 避免底层 DELETE 触发 ON DELETE RESTRICT 外键约束失败
            await db.into(db.poopers).insertOnConflictUpdate(
                  PoopersCompanion.insert(
                    id: drift.Value(p.id),
                    name: p.name,
                    iconKey: drift.Value(p.iconKey),
                    avatarBlob: drift.Value(p.avatarBlob),
                    remark: drift.Value(p.remark),
                    isDefault: drift.Value(item.isDefault),
                    archivedAt: drift.Value(p.archivedAt),
                    sortOrder: drift.Value(p.sortOrder),
                    createdAt: drift.Value(p.createdAt),
                    updatedAtMs: drift.Value(newUpdatedMs),
                    archiveUpdatedAtMs: drift.Value(newArchiveMs),
                  ),
                );
            outboxBatch.add((
              type: SyncEntityTypes.pooper,
              id: p.id,
              atMs: newUpdatedMs > newArchiveMs ? newUpdatedMs : newArchiveMs,
            ));
          }
        }

        // 插入所有记录
        if (restoreRecords) {
          final validPooperIds = (await (db.selectOnly(db.poopers)
                    ..addColumns([db.poopers.id]))
                  .map((r) => r.read(db.poopers.id)!)
                  .get())
              .toSet();

          final activePooperRecorded = <String>{};
          final sortedRecords = dedupRecords
              .where((r) => validPooperIds.contains(r.pooperId))
              .toList()
            ..sort((a, b) => b.startedAt.compareTo(a.startedAt));

          final sanitizedRecords = sortedRecords.map((r) {
            final isLive = r.endedAt == null && !r.endUnknown;
            if (isLive) {
              if (activePooperRecorded.contains(r.pooperId)) {
                return (record: r, endUnknown: true);
              }
              activePooperRecorded.add(r.pooperId);
            }
            return (record: r, endUnknown: r.endUnknown);
          }).toList();

          await db.batch((b) {
            for (final item in sanitizedRecords) {
              final r = item.record;
              final newTs = r.updatedAtMs > overrideBaseTs
                  ? r.updatedAtMs
                  : overrideBaseTs;
              b.insert(
                db.poopRecords,
                PoopRecordsCompanion.insert(
                  id: drift.Value(r.id),
                  pooperId: r.pooperId,
                  startedAt: r.startedAt,
                  endedAt: drift.Value(item.endUnknown ? null : r.endedAt),
                  endUnknown: drift.Value(item.endUnknown),
                  bristolType: drift.Value(sanitizeBristolType(r.bristolType)),
                  createdAt: drift.Value(r.createdAt),
                  updatedAtMs: drift.Value(newTs),
                ),
              );
              outboxBatch.add(
                (type: SyncEntityTypes.record, id: r.id, atMs: newTs),
              );
            }
          });

          final validRecordIds = sanitizedRecords
              .map((e) => e.record.id)
              .toSet();
          final validNotes = dedupNotes
              .where((n) => validRecordIds.contains(n.recordId))
              .toList();

          // 插入所有备注
          await db.batch((b) {
            for (final n in validNotes) {
              final newTs = n.updatedAtMs > overrideBaseTs
                  ? n.updatedAtMs
                  : overrideBaseTs;
              b.insert(
                db.poopNotes,
                PoopNotesCompanion.insert(
                  id: drift.Value(n.id),
                  recordId: n.recordId,
                  content: n.content,
                  notedAt: n.notedAt,
                  createdAt: drift.Value(n.createdAt),
                  updatedAtMs: drift.Value(newTs),
                ),
              );
              outboxBatch.add(
                (type: SyncEntityTypes.note, id: n.id, atMs: newTs),
              );
            }
          });
        }

        // 插入所有模板（同时按 id 与 content 去重，防止重复感受标签）
        if (restoreTemplates) {
          final seenContents = <String>{};
          await db.batch((b) {
            for (final t in dedupTemplates) {
              if (!seenContents.add(t.content)) continue;
              final newTs = t.updatedAtMs > overrideBaseTs
                  ? t.updatedAtMs
                  : overrideBaseTs;
              b.insert(
                db.noteTemplates,
                NoteTemplatesCompanion.insert(
                  id: drift.Value(t.id),
                  content: t.content,
                  useCount: drift.Value(t.useCount),
                  sortOrder: drift.Value(t.sortOrder),
                  createdAt: drift.Value(t.createdAt),
                  updatedAtMs: drift.Value(newTs),
                ),
              );
              outboxBatch.add(
                (type: SyncEntityTypes.template, id: t.id, atMs: newTs),
              );
            }
          });
        }

        // 覆盖模式下：按勾选的 restoreTimeEntries 严格替换（含备份为空时清空旧条目并写墓碑）
        if (restoreTimeEntries) {
          final dedupTimeEntries = <String, SyncTimeEntry>{
            for (final te in data.timeEntries) te.id: te,
          }.values.toList();
          final incomingTimeIds = {for (final te in dedupTimeEntries) te.id};
          for (final oldTe in oldTimeEntries) {
            if (!incomingTimeIds.contains(oldTe.id)) {
              tombsToWrite.add((
                type: SyncEntityTypes.timeEntry,
                id: oldTe.id,
                deletedAtMs: overrideBaseTs,
              ));
            }
          }
          await db.delete(db.timeEntries).go();
          for (final te in dedupTimeEntries) {
            final newTs = te.updatedAtMs > overrideBaseTs
                ? te.updatedAtMs
                : overrideBaseTs;
            await db.into(db.timeEntries).insert(
                  te.toCompanion().copyWith(updatedAtMs: drift.Value(newTs)),
                  mode: drift.InsertMode.insertOrReplace,
                );
            outboxBatch.add((
              type: SyncEntityTypes.timeEntry,
              id: te.id,
              atMs: newTs,
            ));
          }
        }

        await _bulkMarkSyncOutbox(db, outboxBatch);
        await _bulkRecordTombstones(db, tombsToWrite);
      } else {
        // ---- 增量合并模式 ----
        final outboxBatch = <({String type, String id, int atMs})>[];
        if (restorePoopers) {
          final existingPooperById = {
            for (final p in await db.select(db.poopers).get()) p.id: p,
          };

          var currentDefaultId = existingPooperById.values
              .where((p) => p.isDefault)
              .firstOrNull
              ?.id;

          for (final p in data.poopers) {
            final existing = existingPooperById[p.id];
            if (existing == null) {
              // 严格避免已有其他默认人时撞 ux_default_pooper 唯一索引
              final canBeDefault =
                  p.isDefault &&
                  p.archivedAt == null &&
                  (currentDefaultId == null || currentDefaultId == p.id);
              if (canBeDefault) currentDefaultId = p.id;
              await db.into(db.poopers).insert(
                    PoopersCompanion.insert(
                      id: drift.Value(p.id),
                      name: p.name,
                      iconKey: drift.Value(p.iconKey),
                      avatarBlob: drift.Value(p.avatarBlob),
                      remark: drift.Value(p.remark),
                      isDefault: drift.Value(canBeDefault),
                      archivedAt: drift.Value(p.archivedAt),
                      sortOrder: drift.Value(p.sortOrder),
                      createdAt: drift.Value(p.createdAt),
                      updatedAtMs: drift.Value(p.updatedAtMs),
                      archiveUpdatedAtMs: drift.Value(p.archiveUpdatedAtMs),
                    ),
                  );
              outboxBatch.add((
                type: SyncEntityTypes.pooper,
                id: p.id,
                atMs: p.updatedAtMs > p.archiveUpdatedAtMs
                    ? p.updatedAtMs
                    : p.archiveUpdatedAtMs,
              ));
              // 立即更新已存在映射，防止损坏备份含重复 pooper.id 时第二次 insert 撞主键崩溃
              existingPooperById[p.id] = Pooper(
                id: p.id,
                name: p.name,
                iconKey: p.iconKey,
                avatarBlob: p.avatarBlob,
                remark: p.remark,
                isDefault: canBeDefault,
                archivedAt: p.archivedAt,
                sortOrder: p.sortOrder,
                createdAt: p.createdAt,
                updatedAtMs: p.updatedAtMs,
                archiveUpdatedAtMs: p.archiveUpdatedAtMs,
              );
            } else {
              // 增量模式严格按双时钟 LWW 更新，绝不用旧备份盲目覆写本机较新姓名/头像/归档态
              final profileNewer = p.updatedAtMs > existing.updatedAtMs;
              final archiveNewer =
                  p.archiveUpdatedAtMs > existing.archiveUpdatedAtMs;
              if (profileNewer || archiveNewer) {
                final newArchived =
                    archiveNewer ? p.archivedAt : existing.archivedAt;
                final keepDefault = existing.isDefault && newArchived == null;
                if (existing.isDefault && newArchived != null) {
                  currentDefaultId = null;
                }
                final nextName = profileNewer ? p.name : existing.name;
                final nextIcon = profileNewer ? p.iconKey : existing.iconKey;
                final nextAvatar =
                    profileNewer ? p.avatarBlob : existing.avatarBlob;
                final nextRemark = profileNewer ? p.remark : existing.remark;
                final nextUpdatedMs =
                    profileNewer ? p.updatedAtMs : existing.updatedAtMs;
                final nextArchiveMs = archiveNewer
                    ? p.archiveUpdatedAtMs
                    : existing.archiveUpdatedAtMs;
                await (db.update(db.poopers)..where((t) => t.id.equals(p.id)))
                    .write(
                  PoopersCompanion(
                    name: profileNewer
                        ? drift.Value(p.name)
                        : const drift.Value.absent(),
                    iconKey: profileNewer
                        ? drift.Value(p.iconKey)
                        : const drift.Value.absent(),
                    avatarBlob: profileNewer
                        ? drift.Value(p.avatarBlob)
                        : const drift.Value.absent(),
                    remark: profileNewer
                        ? drift.Value(p.remark)
                        : const drift.Value.absent(),
                    archivedAt: archiveNewer
                        ? drift.Value(p.archivedAt)
                        : const drift.Value.absent(),
                    isDefault: drift.Value(keepDefault),
                    updatedAtMs: profileNewer
                        ? drift.Value(p.updatedAtMs)
                        : const drift.Value.absent(),
                    archiveUpdatedAtMs: archiveNewer
                        ? drift.Value(p.archiveUpdatedAtMs)
                        : const drift.Value.absent(),
                  ),
                );
                existingPooperById[p.id] = Pooper(
                  id: p.id,
                  name: nextName,
                  iconKey: nextIcon,
                  avatarBlob: nextAvatar,
                  remark: nextRemark,
                  isDefault: keepDefault,
                  archivedAt: newArchived,
                  sortOrder: existing.sortOrder,
                  createdAt: existing.createdAt,
                  updatedAtMs: nextUpdatedMs,
                  archiveUpdatedAtMs: nextArchiveMs,
                );
                final effectiveAt =
                    nextUpdatedMs > nextArchiveMs ? nextUpdatedMs : nextArchiveMs;
                outboxBatch.add(
                  (type: SyncEntityTypes.pooper, id: p.id, atMs: effectiveAt),
                );
              }
            }
          }
        }

        if (restoreRecords) {
          final existingRecordIds = (await (db.selectOnly(db.poopRecords)
                    ..addColumns([db.poopRecords.id]))
                  .map((r) => r.read(db.poopRecords.id)!)
                  .get())
              .toSet();

          final livePooperSet = (await (db.selectOnly(db.poopRecords)
                    ..addColumns([db.poopRecords.pooperId])
                    ..where(db.poopRecords.endedAt.isNull() &
                        db.poopRecords.endUnknown.equals(false)))
                  .map((r) => r.read(db.poopRecords.pooperId)!)
                  .get())
              .toSet();

          final validPooperIds = (await (db.selectOnly(db.poopers)
                    ..addColumns([db.poopers.id]))
                  .map((r) => r.read(db.poopers.id)!)
                  .get())
              .toSet();

          for (final r in data.records) {
            if (!existingRecordIds.contains(r.id) &&
                validPooperIds.contains(r.pooperId)) {
              var endUnknown = r.endUnknown;
              final isLive = r.endedAt == null && !r.endUnknown;
              if (isLive) {
                if (livePooperSet.contains(r.pooperId)) {
                  endUnknown = true;
                } else {
                  livePooperSet.add(r.pooperId);
                }
              }

              await db.into(db.poopRecords).insert(
                    PoopRecordsCompanion.insert(
                      id: drift.Value(r.id),
                      pooperId: r.pooperId,
                      startedAt: r.startedAt,
                      endedAt: drift.Value(endUnknown ? null : r.endedAt),
                      endUnknown: drift.Value(endUnknown),
                      bristolType:
                          drift.Value(sanitizeBristolType(r.bristolType)),
                      createdAt: drift.Value(r.createdAt),
                      updatedAtMs: drift.Value(r.updatedAtMs),
                    ),
                  );
              outboxBatch.add((
                type: SyncEntityTypes.record,
                id: r.id,
                atMs: r.updatedAtMs,
              ));
              existingRecordIds.add(r.id);
            }
          }

          final existingNoteIds = (await (db.selectOnly(db.poopNotes)
                    ..addColumns([db.poopNotes.id]))
                  .map((r) => r.read(db.poopNotes.id)!)
                  .get())
              .toSet();

          for (final n in data.notes) {
            if (!existingNoteIds.contains(n.id) &&
                existingRecordIds.contains(n.recordId)) {
              await db.into(db.poopNotes).insert(
                    PoopNotesCompanion.insert(
                      id: drift.Value(n.id),
                      recordId: n.recordId,
                      content: n.content,
                      notedAt: n.notedAt,
                      createdAt: drift.Value(n.createdAt),
                      updatedAtMs: drift.Value(n.updatedAtMs),
                    ),
                  );
              outboxBatch.add((
                type: SyncEntityTypes.note,
                id: n.id,
                atMs: n.updatedAtMs,
              ));
              existingNoteIds.add(n.id);
            }
          }
        }

        if (restoreTemplates) {
          final existingTpls = await db.select(db.noteTemplates).get();
          final existingTplIds = {for (final t in existingTpls) t.id};
          final existingTplContents = {for (final t in existingTpls) t.content};

          for (final t in data.templates) {
            // 同时校验 ID 与 content：防止同 ID 改名后的旧备份触发 UNIQUE constraint 崩溃
            if (!existingTplIds.contains(t.id) &&
                !existingTplContents.contains(t.content)) {
              await db.into(db.noteTemplates).insert(
                    NoteTemplatesCompanion.insert(
                      id: drift.Value(t.id),
                      content: t.content,
                      useCount: drift.Value(t.useCount),
                      sortOrder: drift.Value(t.sortOrder),
                      createdAt: drift.Value(t.createdAt),
                      updatedAtMs: drift.Value(t.updatedAtMs),
                    ),
                  );
              outboxBatch.add((
                type: SyncEntityTypes.template,
                id: t.id,
                atMs: t.updatedAtMs,
              ));
              existingTplIds.add(t.id);
              existingTplContents.add(t.content);
            }
          }
        }
        // 增量合并时光手帐（按勾选与 updatedAtMs LWW 合流）
        if (restoreTimeEntries && data.timeEntries.isNotEmpty) {
          final existingTimeById = {
            for (final te in await db.getAllTimeEntries()) te.id: te,
          };
          for (final te in data.timeEntries) {
            final cur = existingTimeById[te.id];
            if (cur == null || te.updatedAtMs > cur.updatedAtMs) {
              await db.into(db.timeEntries).insert(
                    te.toCompanion(),
                    mode: drift.InsertMode.insertOrReplace,
                  );
              outboxBatch.add((
                type: SyncEntityTypes.timeEntry,
                id: te.id,
                atMs: te.updatedAtMs,
              ));
            }
          }
        }
        await _bulkMarkSyncOutbox(db, outboxBatch);
      }

      // 确保至少有一个可用的默认屙屎人
      await db.ensureDefaultPooper();
    });

    // 还原应用设置（支持覆盖与增量模式按勾选恢复，并严格 await 落盘）
    if (restoreSettings && data.settings != null) {
      final s = data.settings!;
      if (s['weekStart'] is String) {
        await prefs.setString('settings.weekStart', s['weekStart'] as String);
      }
      if (s['showBadges'] is bool) {
        await prefs.setBool('settings.showBadges', s['showBadges'] as bool);
      }
      if (s['showHolidayTags'] is bool) {
        await prefs.setBool(
          'settings.showHolidayTags',
          s['showHolidayTags'] as bool,
        );
      }
      if (s['weekendBrandColor'] is bool) {
        await prefs.setBool(
          'settings.weekendBrandColor',
          s['weekendBrandColor'] as bool,
        );
      }
      if (s['hideArchivedPoopers'] is bool) {
        await prefs.setBool(
          'settings.hideArchivedPoopers',
          s['hideArchivedPoopers'] as bool,
        );
      }
      if (s['calendarTextSize'] is String) {
        await prefs.setString(
          'settings.calendarTextSize',
          s['calendarTextSize'] as String,
        );
      }
      if (s['themeMode'] is String) {
        await prefs.setString('settings.themeMode', s['themeMode'] as String);
      }
      if (s['themeColor'] is String) {
        await prefs.setString('settings.themeColor', s['themeColor'] as String);
      }
      if (s['defaultCalendarMode'] is String) {
        await prefs.setString(
          'settings.defaultCalendarMode',
          s['defaultCalendarMode'] as String,
        );
      }
      if (s['recordSortOrder'] is String) {
        await prefs.setString(
          'settings.recordSortOrder',
          s['recordSortOrder'] as String,
        );
      }
      if (s['liveIslandEnabled'] is bool) {
        await prefs.setBool(
          'settings.liveIslandEnabled',
          s['liveIslandEnabled'] as bool,
        );
      }
      if (s['showTimeJournalInHomeBar'] is bool) {
        await prefs.setBool(
          'settings.showTimeJournalInHomeBar',
          s['showTimeJournalInHomeBar'] as bool,
        );
      }
      if (s['showTimeJournalOnCalendar'] is bool) {
        await prefs.setBool(
          'settings.showTimeJournalOnCalendar',
          s['showTimeJournalOnCalendar'] as bool,
        );
      }
      if (s['liveNotificationStyle'] is String) {
        await prefs.setString(
          'settings.liveNotificationStyle',
          s['liveNotificationStyle'] as String,
        );
      }
      if (s['noteTemplateSortMode'] is String) {
        await prefs.setString(
          'settings.noteTemplateSortMode',
          s['noteTemplateSortMode'] as String,
        );
      }
      if (s['incognitoMode'] is bool) {
        await prefs.setBool('pref_incognito_mode', s['incognitoMode'] as bool);
      }
      if (s['webDav'] is Map<String, dynamic>) {
        final davMap = s['webDav'] as Map<String, dynamic>;
        final existing = WebDavConfig.load(prefs);
        final importedPass = davMap['password'] as String?;
        final cfg = WebDavConfig(
          serverUrl: davMap['serverUrl'] as String? ?? '',
          username: davMap['username'] as String? ?? '',
          // 备份文件不含明文密码时，不擦除本机已存密码
          password: (importedPass != null && importedPass.isNotEmpty)
              ? importedPass
              : existing.password,
          remotePath: davMap['remotePath'] as String? ?? kDefaultRemoteFolder,
          allowSelfSignedCert:
              davMap['allowSelfSignedCert'] as bool? ?? false,
          autoSync: existing.autoSync,
        );
        await cfg.save(prefs);
      }
    }

    // 还原完成后主动触发小组件最新快照同步
    unawaited(WidgetSyncManager.sync(db));
  }

  // ==========================================================================
  //  本地文件管理与目录
  // ==========================================================================

  /// 获取本地备份文件夹。
  Future<Directory> getBackupDirectory() async {
    final docs = await getApplicationDocumentsDirectory();
    final backupDir = Directory('${docs.path}/backups');
    if (!await backupDir.exists()) {
      await backupDir.create(recursive: true);
    }
    return backupDir;
  }

  /// 导出备份到本地 JSON 文件。
  Future<File> exportToFile(BackupData data, {String? customFileName}) async {
    final dir = await getBackupDirectory();
    final timestamp =
        DateFormat('yyyyMMdd_HHmmss').format(data.metadata.createdAt);
    final fileName = customFileName ?? 'pooped_yet_backup_$timestamp.json';
    final file = File('${dir.path}/$fileName');
    await file.writeAsString(data.toPrettyJson(), flush: true);
    return file;
  }

  /// 获取本地历史备份文件列表。
  Future<List<LocalBackupFileInfo>> listLocalBackups() async {
    final dir = await getBackupDirectory();
    if (!await dir.exists()) return [];

    final list = <LocalBackupFileInfo>[];
    final entities = await dir.list().toList();

    for (final entity in entities) {
      if (entity is File && entity.path.endsWith('.json')) {
        final stat = await entity.stat();
        final name = entity.path.split(Platform.pathSeparator).last;
        BackupMetadata? meta;

        try {
          meta = await _readBackupMetadataHeader(entity);
        } catch (_) {
          // 容错处理损坏的文件
        }

        list.add(
          LocalBackupFileInfo(
            file: entity,
            name: name,
            sizeBytes: stat.size,
            modifiedAt: stat.modified,
            metadata: meta,
          ),
        );
      }
    }

    list.sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
    return list;
  }

  /// 快速提取本地备份文件头部的 `metadata` 字段，避免为列表展示全量解码 Base64 头像导致卡顿/OOM；
  /// 若文件字段顺序非标准（头部 4KB 内未找到完整 metadata 对象），自动降级为全文解析。
  Future<BackupMetadata?> _readBackupMetadataHeader(File file) async {
    final builder = BytesBuilder(copy: false);
    const maxHeaderBytes = 4096;
    await for (final chunk in file.openRead(0, maxHeaderBytes)) {
      builder.add(chunk);
    }
    final head = utf8.decode(builder.takeBytes(), allowMalformed: true);
    // 仅在顶层 JSON 对象（depth == 1）匹配 "metadata": {，避免内层同名字段误匹配
    var depth = 0;
    var inStr = false;
    var escaped = false;
    int? metaStartObj;
    for (var i = 0; i < head.length; i++) {
      final ch = head[i];
      if (inStr) {
        if (escaped) {
          escaped = false;
        } else if (ch == r'\') {
          escaped = true;
        } else if (ch == '"') {
          inStr = false;
        }
        continue;
      }
      if (ch == '"') {
        if (depth == 1 &&
            metaStartObj == null &&
            head.startsWith('"metadata"', i)) {
          var j = i + '"metadata"'.length;
          while (j < head.length &&
              (head[j] == ' ' ||
                  head[j] == '\t' ||
                  head[j] == '\n' ||
                  head[j] == '\r')) {
            j++;
          }
          if (j < head.length && head[j] == ':') {
            j++;
            while (j < head.length &&
                (head[j] == ' ' ||
                    head[j] == '\t' ||
                    head[j] == '\n' ||
                    head[j] == '\r')) {
              j++;
            }
            if (j < head.length && head[j] == '{') {
              metaStartObj = j;
            }
          }
        }
        inStr = true;
      } else if (ch == '{') {
        depth++;
      } else if (ch == '}') {
        if (metaStartObj != null && depth == 2) {
          final metaRaw =
              jsonDecode(head.substring(metaStartObj, i + 1))
                  as Map<String, dynamic>;
          return BackupMetadata.fromJson(metaRaw);
        }
        depth--;
      }
    }
    // 降级：全文解析
    final content = await file.readAsString();
    final parsed = jsonDecode(content) as Map<String, dynamic>;
    if (parsed['metadata'] is Map<String, dynamic>) {
      return BackupMetadata.fromJson(
        parsed['metadata'] as Map<String, dynamic>,
      );
    }
    return null;
  }

  /// 从指定文件读取备份数据。
  Future<BackupData> readBackupFromFile(File file) async {
    final str = await file.readAsString();
    return readBackupFromJsonString(str);
  }

  /// 从 JSON 字符串解析备份数据并校验。
  BackupData readBackupFromJsonString(String jsonStr) {
    final dynamic raw = jsonDecode(jsonStr);
    if (raw is! Map<String, dynamic>) {
      throw const FormatException('备份数据格式不正确（必须为有效 JSON 对象）');
    }
    return BackupData.fromJson(raw);
  }

  /// 删除单个本地备份文件。
  Future<void> deleteLocalBackup(File file) async {
    if (await file.exists()) {
      await file.delete();
    }
  }

  // ==========================================================================
  //  剪贴板与系统原生文件分享/导入互操作
  // ==========================================================================

  static const _backupChannel = MethodChannel('com.poopedyet.app/backup');

  /// 将备份 JSON 复制到系统剪贴板。
  Future<void> copyToClipboard(BackupData data) async {
    final jsonStr = data.toPrettyJson();
    await Clipboard.setData(ClipboardData(text: jsonStr));
  }

  /// 从系统剪贴板读取并解析备份数据。
  Future<BackupData?> readFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text == null || text.isEmpty) return null;
    return readBackupFromJsonString(text);
  }

  /// 调起系统分享菜单，安全共享备份文件至微信/QQ/网盘/文件管理等。
  Future<void> shareBackupFile(String filePath, {String? title}) async {
    try {
      await _backupChannel.invokeMethod('shareFile', {
        'filePath': filePath,
        'title': title ?? '分享屙了么备份文件',
      });
    } on MissingPluginException {
      // 桌面端或非安卓环境兼容回退
    }
  }

  /// 调起系统标准文件选择器，选取并直接读取备份 JSON 内容。
  Future<String?> pickBackupFileContent() async {
    try {
      final dynamic content =
          await _backupChannel.invokeMethod('pickFile');
      if (content is String && content.trim().isNotEmpty) {
        return content.trim();
      }
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}
