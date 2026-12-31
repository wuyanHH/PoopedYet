import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../domain/time_entry_calculator.dart';
import '../widget/widget_snapshot_service.dart';
import 'tables.dart';

part 'database.g.dart';

/// 应用数据库。
///
/// 纯本地 SQLite，核心业务支持离线优先与多端同步。
@DriftDatabase(
  tables: [
    Poopers,
    PoopRecords,
    PoopNotes,
    NoteTemplates,
    Holidays,
    SyncTombstones,
    SyncOutbox,
    TimeEntries,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase({this.enableWidgetSync = true})
      : super(driftDatabase(name: 'pooped_yet'));

  /// 给测试用的构造：传内存数据库，不落盘，默认关闭跨进程桌面小组件推流以避免测试隔离告警。
  AppDatabase.forTesting(super.executor, {this.enableWidgetSync = false});

  /// 是否启用桌面小组件跨进程快照同步（仅生产数据库开启）。
  final bool enableWidgetSync;

  @override
  int get schemaVersion => 5;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();

      // ---- 下面这些索引 Drift 的注解表达不了，手写 SQL ----

      // 1) 全局最多一个默认屙屎人。
      //
      // 只有普通布尔字段的话，可能同时存在两个默认，或者一个都没有
      // （默认那个被归档了）。部分唯一索引让非法状态根本写不进去。
      await customStatement(
        'CREATE UNIQUE INDEX IF NOT EXISTS ux_default_pooper '
        'ON poopers(is_default) WHERE is_default = 1',
      );

      // 2) 一个人同时只能有一条"正在进行中"的记录。
      //
      // ⚠ 条件里必须带 `end_unknown = 0`。
      //   漏掉它的话，「未记结束」的记录（ended_at 为 NULL 但用户已明确表示没记）
      //   会被当成进行中，于是这个人再也开不了新记录 —— 忘点一次结束就永久卡死。
      await customStatement(
        'CREATE UNIQUE INDEX IF NOT EXISTS ux_active_record '
        'ON poop_records(pooper_id) WHERE ended_at IS NULL AND end_unknown = 0',
      );

      // 3) 日历按月聚合、历史按时间倒序，都靠这个。
      //    注意排序用 started_at 而不是 created_at ——
      //    补录一条上个月的记录时，created_at 是今天，但它应该出现在上个月。
      await customStatement(
        'CREATE INDEX IF NOT EXISTS ix_records_started ON poop_records(started_at)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS ix_records_pooper_started '
        'ON poop_records(pooper_id, started_at)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS ix_notes_record ON poop_notes(record_id, noted_at)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS ix_tombstones_deleted ON sync_tombstones(deleted_at_ms)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS ix_time_entries_sort '
        'ON time_entries(is_pinned DESC, sort_order ASC, created_at DESC)',
      );

      await _seedDefaults();
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        // clientDefault 仅在 Dart 插入时生效，无 SQL DEFAULT；
        // SQLite 对非空旧表执行 ADD COLUMN NOT NULL 必须显式指定 DEFAULT 0，随后再由下方 UPDATE 回填真实历史时间戳。
        await customStatement(
          'ALTER TABLE poopers ADD COLUMN updated_at_ms INTEGER NOT NULL DEFAULT 0',
        );
        await customStatement(
          'ALTER TABLE poop_records ADD COLUMN updated_at_ms INTEGER NOT NULL DEFAULT 0',
        );
        await customStatement(
          'ALTER TABLE poop_notes ADD COLUMN updated_at_ms INTEGER NOT NULL DEFAULT 0',
        );
        await customStatement(
          'ALTER TABLE note_templates ADD COLUMN updated_at_ms INTEGER NOT NULL DEFAULT 0',
        );

        // 回填 v1 存量记录的 updated_at_ms：Drift 默认以 Unix 秒存储 DateTime，
        // 统一乘 1000 对齐毫秒精度（若已是毫秒大数则保留原值）。
        await customStatement('''
          UPDATE poopers SET updated_at_ms = CASE
            WHEN COALESCE(archived_at, created_at) > 100000000000
              THEN COALESCE(archived_at, created_at)
            ELSE COALESCE(archived_at, created_at) * 1000
          END
        ''');
        await customStatement('''
          UPDATE poop_records SET updated_at_ms = CASE
            WHEN MAX(created_at, started_at, COALESCE(ended_at, 0)) > 100000000000
              THEN MAX(created_at, started_at, COALESCE(ended_at, 0))
            ELSE MAX(created_at, started_at, COALESCE(ended_at, 0)) * 1000
          END
        ''');
        await customStatement('''
          UPDATE poop_notes SET updated_at_ms = CASE
            WHEN MAX(created_at, noted_at) > 100000000000
              THEN MAX(created_at, noted_at)
            ELSE MAX(created_at, noted_at) * 1000
          END
        ''');
        await customStatement('''
          UPDATE note_templates SET updated_at_ms = CASE
            WHEN created_at > 100000000000 THEN created_at
            ELSE created_at * 1000
          END
        ''');

        await m.createTable(syncTombstones);
        await m.createTable(syncOutbox);
        await customStatement(
          'CREATE INDEX IF NOT EXISTS ix_tombstones_deleted ON sync_tombstones(deleted_at_ms)',
        );
      }
      if (from < 3) {
        // v3：为 poopers 增加独立的 archive_updated_at_ms，避免改名/改头像/改排序覆盖归档状态。
        await customStatement(
          'ALTER TABLE poopers ADD COLUMN archive_updated_at_ms INTEGER NOT NULL DEFAULT 0',
        );
        await customStatement(
          'UPDATE poopers SET archive_updated_at_ms = updated_at_ms WHERE archived_at IS NOT NULL',
        );
      }
      if (from < 4) {
        // v4：为 poop_records 增加可空的布里斯托分型列（1..7 或 NULL），存量数据自动无损保留。
        await customStatement(
          'ALTER TABLE poop_records ADD COLUMN bristol_type INTEGER',
        );
      }
      if (from < 5) {
        // v5：新增时光手帐表（纪念日 / 第 N 天里程碑 / 见面记录），存量数据完全无损。
        await m.createTable(timeEntries);
        await customStatement(
          'CREATE INDEX IF NOT EXISTS ix_time_entries_sort '
          'ON time_entries(is_pinned DESC, sort_order ASC, created_at DESC)',
        );
      }
    },
    beforeOpen: (details) async {
      // 外键约束在 SQLite 里默认是关的，必须每次连接都打开。
      // 不打开的话上面那个 KeyAction.restrict 形同虚设 —— 删人会静默成功。
      await customStatement('PRAGMA foreign_keys = ON');
      // 主 App 与桌面小组件后台引擎会各自持有独立的数据库连接到同一份文件，
      // 设定忙等超时与 WAL 模式（仅磁盘生产库）以允许一写多读、防止瞬时并发报 database is locked。
      await customStatement('PRAGMA busy_timeout = 5000');
      if (enableWidgetSync) {
        await customStatement('PRAGMA journal_mode = WAL');
      }
    },
  );

  /// 首次建库时灌入默认备注。
  ///
  /// 需求：「可以设置一些默认备注（比如拉肚子之类），也要支持手动增添」。
  Future<void> _seedDefaults() async {
    const seeds = <String>[
      '拉肚子',
      '很顺畅',
      '有点干',
      '带薪摸鱼',
      '玩手机',
      '吃了火龙果',
      '昨晚吃辣了',
    ];
    await batch((b) {
      for (var i = 0; i < seeds.length; i++) {
        b.insert(
          noteTemplates,
          NoteTemplatesCompanion.insert(
            content: seeds[i],
            sortOrder: Value(i),
          ),
        );
      }
    });
  }

  // ==========================================================================
  //  同步记账基础设施（LWW 时间戳 + 墓碑 + 增量 Outbox）
  // ==========================================================================

  /// 生成严格单调递增的更新时间戳（UTC 毫秒），确保同毫秒内的连续编辑仍能在 LWW 中胜出。
  int nextUpdatedAtMs([int? previousUpdatedAtMs]) =>
      math.max(nowEpochMs(), (previousUpdatedAtMs ?? 0) + 1);

  /// 按 SQLite 安全上限（默认 500 < 999 变量上限）分块执行异步操作，避免触发 SqliteException。
  Future<void> forEachChunk<T>(
    List<T> items,
    Future<void> Function(List<T> chunk) action, {
    int chunkSize = 500,
  }) async {
    for (var i = 0; i < items.length; i += chunkSize) {
      final end = (i + chunkSize < items.length) ? i + chunkSize : items.length;
      await action(items.sublist(i, end));
    }
  }

  /// 查询指定实体当前在本地登记的删除墓碑时间戳（无墓碑返回 0）。
  ///
  /// 供 `restorePooper` / `restoreNoteTemplate` / `restoreNote` 等撤销恢复逻辑统一复用。
  Future<int> maxTombstoneMs(String entityType, String entityId) async {
    final tomb = await (select(syncTombstones)
          ..where(
            (t) => t.entityType.equals(entityType) & t.entityId.equals(entityId),
          ))
        .getSingleOrNull();
    return tomb?.deletedAtMs ?? 0;
  }

  /// 标记本地业务实体需要上云同步，同时撤回可能存在的旧删除墓碑及墓碑 Outbox 项（如撤销删除恢复场景）。
  Future<void> markSyncOutbox(
    String entityType,
    String entityId, {
    int? atMs,
  }) async {
    final ts = atMs ?? nowEpochMs();
    await (delete(syncTombstones)
          ..where(
            (t) => t.entityType.equals(entityType) & t.entityId.equals(entityId),
          ))
        .go();
    await (delete(syncOutbox)
          ..where(
            (t) =>
                t.entityType
                    .equals(SyncEntityTypes.tombstoneOutboxType(entityType)) &
                t.entityId.equals(entityId),
          ))
        .go();
    await into(syncOutbox).insert(
      SyncOutboxCompanion.insert(
        entityType: entityType,
        entityId: entityId,
        updatedAtMs: ts,
      ),
      mode: InsertMode.insertOrReplace,
    );
  }

  /// 写入本地物理删除墓碑，移除活实体 Outbox 并将墓碑加入可靠 Outbox 队列（免疫时钟回拨）。
  Future<void> recordSyncTombstone(
    String entityType,
    String entityId, {
    int? atMs,
  }) async {
    final ts = atMs ?? nowEpochMs();
    await (delete(syncOutbox)
          ..where(
            (t) => t.entityType.equals(entityType) & t.entityId.equals(entityId),
          ))
        .go();
    await into(syncTombstones).insert(
      SyncTombstonesCompanion.insert(
        entityType: entityType,
        entityId: entityId,
        deletedAtMs: ts,
      ),
      mode: InsertMode.insertOrReplace,
    );
    await into(syncOutbox).insert(
      SyncOutboxCompanion.insert(
        entityType: SyncEntityTypes.tombstoneOutboxType(entityType),
        entityId: entityId,
        updatedAtMs: ts,
      ),
      mode: InsertMode.insertOrReplace,
    );
  }

  // ==========================================================================
  //  屙屎人的生命周期
  // ==========================================================================

  /// 判断异常是否为 SQLite 唯一索引约束冲突（用于并发首启自愈）。
  bool _isUniqueConstraintError(Object error) {
    final msg = error.toString();
    return msg.contains('UNIQUE constraint failed') ||
        msg.contains('SqliteException(2067)') ||
        msg.contains('SqliteException(1555)');
  }

  /// 保证始终至少有一个可用的默认屙屎人。
  ///
  /// **必须在这两个时机都调用**：
  ///   1. 首次启动（数据库是空的）
  ///   2. 归档 / 删除之后（**归档掉最后一个人也会回到"一个都没有"**）
  ///
  /// 对并发调用（例如首启多处同时触发建档）采用唯一索引冲突自愈，
  /// 不使用跨调用共享锁，避免在已开启的 SQLite 事务内调用时产生重入死锁。
  Future<Pooper> ensureDefaultPooper() async {
    final alive = await activePoopers();

    if (alive.isEmpty) {
      // 静默建档。不弹引导页 —— 这个 App 的核心动作是"一次点击开屙"，
      // 在它前面竖一道"先填名字选头像"的墙，是用最贵的位置解决最便宜的问题。
      // 提示"还能加人"交给主页那条可关闭的提示条。
      final ts = nowEpochMs();
      try {
        final created = await into(poopers).insertReturning(
          PoopersCompanion.insert(
            name: '我',
            isDefault: const Value(true),
            updatedAtMs: Value(ts),
          ),
        );
        await markSyncOutbox(SyncEntityTypes.pooper, created.id, atMs: ts);
        return created;
      } catch (e) {
        if (!_isUniqueConstraintError(e)) rethrow;
        // 并发写入已抢先插入默认成员：重查并直接复用，避免首启崩溃卡死启动页
        final retryAlive = await activePoopers();
        if (retryAlive.isNotEmpty) {
          final existingDefault =
              retryAlive.where((p) => p.isDefault).firstOrNull;
          if (existingDefault != null) return existingDefault;
          return _promoteFirstAsDefault(retryAlive);
        }
        rethrow;
      }
    }

    final existingDefault = alive.where((p) => p.isDefault).firstOrNull;
    if (existingDefault != null) {
      return existingDefault;
    }

    return _promoteFirstAsDefault(alive);
  }

  /// 将活跃列表首位成员提升为默认成员，并处理并发提拔时的唯一索引冲突。
  Future<Pooper> _promoteFirstAsDefault(List<Pooper> alive) async {
    // 默认那个人被归档了。把剩下最早创建（sortOrder 最小）的提上来。
    // 默认成员属于纯本地偏好，仅更新本地 isDefault，不推进 updatedAtMs 也不入 Outbox。
    final next = alive.first;
    try {
      await (update(poopers)..where((t) => t.id.equals(next.id))).write(
        const PoopersCompanion(isDefault: Value(true)),
      );
      return next.copyWith(isDefault: true);
    } catch (e) {
      if (!_isUniqueConstraintError(e)) rethrow;
      final retryAlive = await activePoopers();
      return retryAlive.where((p) => p.isDefault).firstOrNull ??
          (retryAlive.isNotEmpty ? retryAlive.first : next);
    }
  }

  /// 未归档的屙屎人，按 sortOrder 再按 createdAt 排序。
  Future<List<Pooper>> activePoopers() {
    return (select(poopers)
          ..where((t) => t.archivedAt.isNull())
          ..orderBy([
            (t) => OrderingTerm(expression: t.sortOrder),
            (t) => OrderingTerm(expression: t.createdAt),
          ]))
        .get();
  }

  /// 归档一个人（**不是删除**）。历史记录原样保留，日历与统计仍然计入。
  ///
  /// 如果归档的是默认人，会自动把默认转移给别人；一个都不剩时
  /// `isDefault` 全为 null，下次 [ensureDefaultPooper] 会补一个。
  Future<void> archivePooper(String id) async {
    await transaction(() async {
      final existing = await (select(poopers)..where((t) => t.id.equals(id)))
          .getSingleOrNull();
      if (existing == null) return;

      final now = DateTime.now();
      // 双时钟解耦：归档/取消归档仅推进 archiveUpdatedAtMs，绝不推高资料时间戳 updatedAtMs，
      // 防止离线归档覆写另一端更早修改的新姓名或新头像。
      final archTs = nextUpdatedAtMs(existing.archiveUpdatedAtMs);
      await (update(poopers)..where((t) => t.id.equals(id))).write(
        PoopersCompanion(
          archivedAt: Value(now),
          archiveUpdatedAtMs: Value(archTs),
        ),
      );
      await markSyncOutbox(SyncEntityTypes.pooper, id, atMs: archTs);

      if (!existing.isDefault) return;

      // 先把默认清掉再选下一个 —— 否则会短暂违反唯一索引
      // 默认成员属于纯本地偏好，顺延时不推进其他成员的 updatedAtMs 也不写入 Outbox
      await (update(poopers)..where((t) => t.id.equals(id)))
          .write(const PoopersCompanion(isDefault: Value(false)));

      final alive = await activePoopers();
      if (alive.isNotEmpty) {
        final next = alive.first;
        await (update(poopers)..where((t) => t.id.equals(next.id))).write(
          const PoopersCompanion(isDefault: Value(true)),
        );
      }
    });

    // 桌面小组件读的是跨进程快照，不主动同步的话它会一直拿着旧成员表 ——
    // 表现就是「人都归档了，小组件里还选得到他」。
    unawaited(WidgetSyncManager.sync(this));
  }

  /// 取消归档。
  Future<void> unarchivePooper(String id) async {
    await transaction(() async {
      final existing = await (select(poopers)..where((t) => t.id.equals(id)))
          .getSingleOrNull();
      if (existing == null) return;
      final archTs = nextUpdatedAtMs(existing.archiveUpdatedAtMs);
      await (update(poopers)..where((t) => t.id.equals(id))).write(
        PoopersCompanion(
          archivedAt: const Value(null),
          archiveUpdatedAtMs: Value(archTs),
        ),
      );
      await markSyncOutbox(SyncEntityTypes.pooper, id, atMs: archTs);
    });
    unawaited(WidgetSyncManager.sync(this));
  }

  /// 某个屙屎人名下一共有多少条记录。
  ///
  /// 彻底删除前用来明确告知「将删除 N 条记录」——
  /// 不报数字的确认框等于没确认。
  Future<int> countRecordsOf(String pooperId) async {
    final row = await (selectOnly(poopRecords)
          ..addColumns([poopRecords.id.count()])
          ..where(poopRecords.pooperId.equals(pooperId)))
        .getSingle();
    return row.read(poopRecords.id.count()) ?? 0;
  }

  /// **危险操作**：彻底删除一个人，连同他的全部记录。
  ///
  /// 返回被删掉的记录条数，让 UI 能明确告知"将删除 N 条记录"。
  /// 因为外键是 `restrict`，必须按顺序删：备注 → 记录 → 人，并全部写入墓碑。
  Future<int> purgePooper(String id) async {
    final deleted = await transaction(() async {
      final targetPooper = await (select(poopers)
            ..where((t) => t.id.equals(id)))
          .getSingleOrNull();
      final recordRows = await (select(poopRecords)
            ..where((t) => t.pooperId.equals(id)))
          .get();
      final recordIds = [for (final r in recordRows) r.id];

      // 收集成员及其全部记录、备注的最大时间戳，确保墓碑严格晚于所有被删实体，免疫跨端时钟偏差。
      var maxUpdatedMs = math.max(
        targetPooper?.updatedAtMs ?? 0,
        targetPooper?.archiveUpdatedAtMs ?? 0,
      );
      for (final r in recordRows) {
        if (r.updatedAtMs > maxUpdatedMs) maxUpdatedMs = r.updatedAtMs;
      }

      final allNoteIds = <String>[];
      if (recordIds.isNotEmpty) {
        // 统一复用 forEachChunk（500 < SQLite 999 变量上限），避免触发 SqliteException
        await forEachChunk(recordIds, (chunk) async {
          final noteRows = await (select(poopNotes)
                ..where((t) => t.recordId.isIn(chunk)))
              .get();
          for (final n in noteRows) {
            allNoteIds.add(n.id);
            if (n.updatedAtMs > maxUpdatedMs) maxUpdatedMs = n.updatedAtMs;
          }
          await (delete(poopNotes)..where((t) => t.recordId.isIn(chunk))).go();
        });
      }

      final ts = nextUpdatedAtMs(maxUpdatedMs);

      // 批量删除 outbox 占位并一次性用多值 SQL 写入全部墓碑，消除数千次 SQLite prepare 开销
      Future<void> clearOutboxInChunks(String entityType, List<String> ids) async {
        await forEachChunk(ids, (chunk) async {
          await (delete(syncOutbox)
                ..where(
                  (t) => t.entityType.equals(entityType) & t.entityId.isIn(chunk),
                ))
              .go();
        });
      }

      if (allNoteIds.isNotEmpty) {
        await clearOutboxInChunks(SyncEntityTypes.note, allNoteIds);
      }
      if (recordIds.isNotEmpty) {
        await clearOutboxInChunks(SyncEntityTypes.record, recordIds);
      }
      await (delete(syncOutbox)
            ..where(
              (t) =>
                  t.entityType.equals(SyncEntityTypes.pooper) &
                  t.entityId.equals(id),
            ))
          .go();

      final tombEntries = <(String, String)>[
        for (final nid in allNoteIds) (SyncEntityTypes.note, nid),
        for (final rid in recordIds) (SyncEntityTypes.record, rid),
        (SyncEntityTypes.pooper, id),
      ];
      // 每行 3 个占位符，300 行 = 900 变量 < SQLite 999 限制
      const tombChunkSize = 300;
      for (var i = 0; i < tombEntries.length; i += tombChunkSize) {
        final end = (i + tombChunkSize < tombEntries.length)
            ? i + tombChunkSize
            : tombEntries.length;
        final chunk = tombEntries.sublist(i, end);
        final placeholders = List.filled(chunk.length, '(?, ?, ?)').join(',');
        final vars = <Variable<Object>>[
          for (final (eType, eId) in chunk) ...[
            Variable.withString(eType),
            Variable.withString(eId),
            Variable.withInt(ts),
          ],
        ];
        await customInsert(
          'INSERT OR REPLACE INTO sync_tombstones (entity_type, entity_id, deleted_at_ms) VALUES $placeholders',
          variables: vars,
          updates: {syncTombstones},
        );
        // 同步将墓碑写入 Outbox 队列（以 tombstone:* 前缀隔离），避免设备时钟回拨时漏推删除
        final outboxVars = <Variable<Object>>[
          for (final (eType, eId) in chunk) ...[
            Variable.withString(SyncEntityTypes.tombstoneOutboxType(eType)),
            Variable.withString(eId),
            Variable.withInt(ts),
          ],
        ];
        await customInsert(
          'INSERT OR REPLACE INTO sync_outbox (entity_type, entity_id, updated_at_ms) VALUES $placeholders',
          variables: outboxVars,
          updates: {syncOutbox},
        );
      }

      final removed = await (delete(poopRecords)
            ..where((t) => t.pooperId.equals(id)))
          .go();

      await (delete(poopers)..where((t) => t.id.equals(id))).go();

      // 剥离时光手帐中对已彻底删除成员的引用，绝不连带删除纪念日。
      final allTimeEntries = await select(timeEntries).get();
      for (final entry in allTimeEntries) {
        final rawIds = entry.memberIdsJson;
        if (rawIds == null || rawIds.isEmpty) continue;
        final decoded = _decodeStringList(rawIds);
        if (!decoded.contains(id)) continue;
        final filtered = decoded.where((e) => e != id).toList();
        final nextTs = nextUpdatedAtMs(entry.updatedAtMs);
        await (update(timeEntries)..where((t) => t.id.equals(entry.id))).write(
          TimeEntriesCompanion(
            memberIdsJson: Value(filtered.isEmpty ? null : jsonEncode(filtered)),
            updatedAtMs: Value(nextTs),
          ),
        );
        await markSyncOutbox(SyncEntityTypes.timeEntry, entry.id, atMs: nextTs);
      }

      // 保证始终至少有一个可用的默认屙屎人（若删除了唯一的默认人或最后一个人，自动提拔或补齐兜底人「我」）
      await ensureDefaultPooper();

      return removed;
    });

    unawaited(WidgetSyncManager.sync(this));
    return deleted;
  }

  /// 设置默认屙屎人（纯本地偏好，不推进 updatedAtMs 也不写入 Outbox，避免多端互相覆盖）。
  ///
  /// 不变量保护：仅允许将**存在且未归档**的成员设为默认；若目标不存在或已归档则直接忽略，
  /// 绝不破坏「全局存在活跃成员时必有且仅有一个活跃默认成员」的不变量。
  Future<void> setDefaultPooper(String id) async {
    final changed = await transaction(() async {
      final target = await (select(poopers)..where((t) => t.id.equals(id)))
          .getSingleOrNull();
      if (target == null || target.archivedAt != null) {
        return false;
      }
      if (target.isDefault) {
        return false;
      }

      final prevDefaults =
          await (select(poopers)..where((t) => t.isDefault.equals(true))).get();
      for (final p in prevDefaults) {
        if (p.id == id) continue;
        await (update(poopers)..where((t) => t.id.equals(p.id))).write(
          const PoopersCompanion(isDefault: Value(false)),
        );
      }

      await (update(poopers)..where((t) => t.id.equals(id))).write(
        const PoopersCompanion(isDefault: Value(true)),
      );
      return true;
    });

    if (!changed) return;

    // 「跟随默认成员」的小组件全靠这份默认值，不同步的话换了默认人
    // 桌面上那些组件还显示着旧的人（头像自然也不对）。
    unawaited(WidgetSyncManager.sync(this));
  }

  // ==========================================================================
  //  时光手帐 CRUD（支持纪念日 / 第 N 天里程碑 / 见面记录）
  // ==========================================================================

  /// 监听全部时光手帐条目（置顶优先，其次按 sortOrder 与创建时间倒序）。
  Stream<List<TimeEntry>> watchAllTimeEntries() {
    return (select(timeEntries)
          ..orderBy([
            (t) => OrderingTerm.desc(t.isPinned),
            (t) => OrderingTerm.asc(t.sortOrder),
            (t) => OrderingTerm.desc(t.createdAt),
          ]))
        .watch();
  }

  /// 一次性查询全部时光手帐条目。
  Future<List<TimeEntry>> getAllTimeEntries() {
    return (select(timeEntries)
          ..orderBy([
            (t) => OrderingTerm.desc(t.isPinned),
            (t) => OrderingTerm.asc(t.sortOrder),
            (t) => OrderingTerm.desc(t.createdAt),
          ]))
        .get();
  }

  /// 按 ID 查询单条时光手帐。
  Future<TimeEntry?> getTimeEntryById(String id) {
    return (select(timeEntries)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
  }

  /// 新建或更新一条时光手帐并记入 Outbox，同时触发桌面小组件快照同步。
  Future<String> upsertTimeEntry(TimeEntriesCompanion entry) async {
    final savedId = await transaction(() async {
      final entryId = entry.id.present ? entry.id.value : newId();
      final existing = await (select(timeEntries)
            ..where((t) => t.id.equals(entryId)))
          .getSingleOrNull();
      final ts = nextUpdatedAtMs(existing?.updatedAtMs);
      final normalized = entry.copyWith(
        id: Value(entryId),
        updatedAtMs: Value(ts),
      );
      if (existing == null) {
        await into(timeEntries).insert(normalized);
      } else {
        await (update(timeEntries)..where((t) => t.id.equals(entryId)))
            .write(normalized);
      }
      await markSyncOutbox(SyncEntityTypes.timeEntry, entryId, atMs: ts);
      return entryId;
    });
    unawaited(WidgetSyncManager.sync(this));
    return savedId;
  }

  /// 切换某条时光手帐的置顶状态；开启置顶时自动取消其余旧置顶，保证全局唯一主卡。
  Future<void> setTimeEntryPinned(String id, bool pinned) async {
    var changed = false;
    await transaction(() async {
      final existing = await (select(timeEntries)
            ..where((t) => t.id.equals(id)))
          .getSingleOrNull();
      if (existing == null) return;

      if (pinned) {
        // 清理其他仍处于置顶状态的旧记录，确保点击图钉后顶部主卡必然切换为当前目标记录
        final otherPinned = await (select(timeEntries)
              ..where((t) => t.isPinned.equals(true) & t.id.equals(id).not()))
            .get();
        for (final old in otherPinned) {
          final oldTs = nextUpdatedAtMs(old.updatedAtMs);
          await (update(timeEntries)..where((t) => t.id.equals(old.id))).write(
            TimeEntriesCompanion(
              isPinned: const Value(false),
              updatedAtMs: Value(oldTs),
            ),
          );
          await markSyncOutbox(SyncEntityTypes.timeEntry, old.id, atMs: oldTs);
          changed = true;
        }
      }

      if (existing.isPinned == pinned) return;
      final ts = nextUpdatedAtMs(existing.updatedAtMs);
      await (update(timeEntries)..where((t) => t.id.equals(id))).write(
        TimeEntriesCompanion(
          isPinned: Value(pinned),
          updatedAtMs: Value(ts),
        ),
      );
      await markSyncOutbox(SyncEntityTypes.timeEntry, id, atMs: ts);
      changed = true;
    });
    if (changed) {
      unawaited(WidgetSyncManager.sync(this));
    }
  }

  /// 见面打卡：更新 `lastMetDate` / 可选下次见面日期，并将本次重逢归档为一张历史票根。
  Future<void> recordTimeMeeting({
    required String id,
    required String metDateIso,
    String? nextMeetDateIso,
    bool updateNextMeetDate = false,
    String? fromCity,
    String? toCity,
    String? trainNo,
    String? memo,
    bool appendHistory = true,
  }) async {
    await transaction(() async {
      final existing = await (select(timeEntries)
            ..where((t) => t.id.equals(id)))
          .getSingleOrNull();
      if (existing == null) return;
      final ts = nextUpdatedAtMs(existing.updatedAtMs);

      String? nextLocation = existing.locationNote;
      final fc = (fromCity ?? '').trim();
      final tc = (toCity ?? '').trim();
      if (fc.isNotEmpty || tc.isNotEmpty) {
        nextLocation = (fc.isNotEmpty && tc.isNotEmpty)
            ? '$fc ⇄ $tc'
            : (fc.isNotEmpty ? fc : tc);
      }

      String? nextStyleJson = existing.widgetStyleJson;
      if (appendHistory) {
        final style = TimeWidgetStyle.parse(
          existing.widgetStyleJson,
          defaultTemplate: 'ticket',
        );
        final (fallbackFrom, fallbackTo) = splitRouteCities(existing.locationNote);
        final rec = MeetingTicketRecord(
          id: 'tk_${ts}_${style.extras.meetingHistory.length}',
          dateIso: metDateIso,
          fromCity: fc.isNotEmpty ? fc : fallbackFrom,
          toCity: tc.isNotEmpty ? tc : fallbackTo,
          trainNo: (trainNo ?? '').trim().isNotEmpty
              ? trainNo!.trim()
              : style.extras.trainNo,
          memo: (memo ?? '').trim(),
        );
        final updatedHistory = [rec, ...style.extras.meetingHistory];
        updatedHistory.sort((a, b) => b.dateIso.compareTo(a.dateIso));
        final nextExtras = style.extras.copyWith(
          trainNo: (trainNo ?? '').trim().isNotEmpty
              ? trainNo!.trim()
              : style.extras.trainNo,
          meetingHistory: updatedHistory,
        );
        nextStyleJson = style.copyWith(extras: nextExtras).toJsonString();
      }

      // 若未填新的下次见面日期，但原有约定日期已履约（<= 本次打卡日期），自动清空旧约定避免小组件卡在「就是今天 · 0 天」
      final shouldClearOldNext = !updateNextMeetDate &&
          existing.nextMeetDate != null &&
          existing.nextMeetDate!.isNotEmpty &&
          existing.nextMeetDate!.compareTo(metDateIso) <= 0;

      await (update(timeEntries)..where((t) => t.id.equals(id))).write(
        TimeEntriesCompanion(
          lastMetDate: Value(metDateIso),
          nextMeetDate: updateNextMeetDate
              ? Value(nextMeetDateIso)
              : (shouldClearOldNext
                  ? const Value(null)
                  : Value(existing.nextMeetDate)),
          locationNote: Value(nextLocation),
          widgetStyleJson: Value(nextStyleJson),
          updatedAtMs: Value(ts),
        ),
      );
      await markSyncOutbox(SyncEntityTypes.timeEntry, id, atMs: ts);
    });
    unawaited(WidgetSyncManager.sync(this));
  }

  /// 仅更新某条时光手帐的 `extras`（如补录/删除历史见面票根、修改提醒开关）。
  Future<void> updateTimeEntryExtras(
    String id,
    TimeEntryExtras extras,
  ) async {
    await transaction(() async {
      final existing = await (select(timeEntries)
            ..where((t) => t.id.equals(id)))
          .getSingleOrNull();
      if (existing == null) return;
      final ts = nextUpdatedAtMs(existing.updatedAtMs);
      final style = TimeWidgetStyle.parse(existing.widgetStyleJson);
      final nextStyleJson = style.copyWith(extras: extras).toJsonString();
      await (update(timeEntries)..where((t) => t.id.equals(id))).write(
        TimeEntriesCompanion(
          widgetStyleJson: Value(nextStyleJson),
          updatedAtMs: Value(ts),
        ),
      );
      await markSyncOutbox(SyncEntityTypes.timeEntry, id, atMs: ts);
    });
    unawaited(WidgetSyncManager.sync(this));
  }

  /// 仅更新某条时光手帐的外观装扮字段（template / skinId / 背景图 / 裁剪 / 暗角），
  /// 在事务内无条件保留数据库最新行的 `extras`（票根历史、备注与提醒），防止并发覆盖伴侣新数据。
  Future<void> updateTimeEntryAppearance(
    String id,
    TimeWidgetStyle appearance,
  ) async {
    await transaction(() async {
      final existing = await (select(timeEntries)
            ..where((t) => t.id.equals(id)))
          .getSingleOrNull();
      if (existing == null) return;
      final ts = nextUpdatedAtMs(existing.updatedAtMs);
      final latestExtras = TimeWidgetStyle.parse(existing.widgetStyleJson).extras;
      // 【P0 修复】装扮台里可编辑的「外观类」自动开关同样存放在 extras 内，
      // 若直接用库中旧 extras 整体覆盖，这三个开关会被静默还原。
      // 因此：票根历史 / 备注 / 提醒等并发业务字段仍以库中最新为准，
      // 而外观类开关以本次装扮台提交的值为准。
      // ⚠ 今后在 TimeEntryExtras 中新增「外观类」字段，必须同步加进下面这个合并。
      final mergedExtras = latestExtras.copyWith(
        skinAutoDark: appearance.extras.skinAutoDark,
        scrimAuto: appearance.extras.scrimAuto,
        seasonalAuto: appearance.extras.seasonalAuto,
      );
      final nextStyleJson =
          appearance.copyWith(extras: mergedExtras).toJsonString();
      await (update(timeEntries)..where((t) => t.id.equals(id))).write(
        TimeEntriesCompanion(
          widgetStyleJson: Value(nextStyleJson),
          updatedAtMs: Value(ts),
        ),
      );
      await markSyncOutbox(SyncEntityTypes.timeEntry, id, atMs: ts);
    });
    unawaited(WidgetSyncManager.sync(this));
  }

  /// 仅更新某条时光手帐的桌面小组件默认装扮 JSON。
  Future<void> updateTimeEntryWidgetStyle(
    String id,
    String? widgetStyleJson,
  ) async {
    await transaction(() async {
      final existing = await (select(timeEntries)
            ..where((t) => t.id.equals(id)))
          .getSingleOrNull();
      if (existing == null) return;
      final ts = nextUpdatedAtMs(existing.updatedAtMs);
      await (update(timeEntries)..where((t) => t.id.equals(id))).write(
        TimeEntriesCompanion(
          widgetStyleJson: Value(widgetStyleJson),
          updatedAtMs: Value(ts),
        ),
      );
      await markSyncOutbox(SyncEntityTypes.timeEntry, id, atMs: ts);
    });
    unawaited(WidgetSyncManager.sync(this));
  }

  /// 物理删除一条时光手帐并写入 `time_entry` 墓碑 + Outbox。
  Future<void> deleteTimeEntry(String id) async {
    await transaction(() async {
      final existing = await (select(timeEntries)
            ..where((t) => t.id.equals(id)))
          .getSingleOrNull();
      if (existing == null) return;
      final ts = nextUpdatedAtMs(existing.updatedAtMs);
      await (delete(timeEntries)..where((t) => t.id.equals(id))).go();
      await recordSyncTombstone(SyncEntityTypes.timeEntry, id, atMs: ts);
    });
    unawaited(WidgetSyncManager.sync(this));
  }

  /// 读取全部时光手帐中引用的无损原图 SHA-256 哈希集合（用于孤儿文件清理与同步）。
  Future<Set<String>> collectReferencedMediaHashes() async {
    final rows = await select(timeEntries).get();
    final hashes = <String>{};
    for (final row in rows) {
      final raw = row.widgetStyleJson;
      if (raw == null || raw.isEmpty) continue;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          final h = decoded['bgMediaHash'];
          if (h is String && h.isNotEmpty) hashes.add(h);
        }
      } catch (_) {}
    }
    return hashes;
  }

  /// 读取 SQLite `PRAGMA data_version`：当其他数据库连接（如桌面小组件后台引擎）
  /// 提交了写入时，该整数值会自动递增，用于回前台时判断是否需要失效 UI 缓存。
  Future<int> externalWriteVersion() async {
    final row = await customSelect('PRAGMA data_version').getSingle();
    return row.data.values.first as int;
  }

  static List<String> _decodeStringList(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.whereType<String>().toList();
      }
    } catch (_) {}
    return const [];
  }
}
