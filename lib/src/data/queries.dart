import 'package:drift/drift.dart';

import '../calendar/calendar_math.dart';
import '../domain/history_filter.dart';
import '../domain/poop_stats.dart';
import '../domain/record_state.dart';
import '../state/settings.dart';
import 'database.dart';
import 'tables.dart';

/// 某一天、某个屙屎人的次数。
class PooperCount {
  const PooperCount({required this.pooper, required this.count});

  final Pooper pooper;
  final int count;
}

/// 记录 + 它的人 + 它的备注。日历下方列表要用的完整形状。
class RecordDetail {
  const RecordDetail({
    required this.record,
    required this.pooper,
    required this.notes,
  });

  final PoopRecord record;
  final Pooper pooper;
  final List<PoopNote> notes;

  RecordState stateAt(DateTime now) => recordStateOf(record, now: now);
}

/// 日历与记录列表的查询。
///
/// 这些做成 `extension` 挂在 [AppDatabase] 上，而不是塞进 database.dart ——
/// 那个文件已经很长了，而且这些查询是"读"的职责，和建库/生命周期分开更清楚。
extension CalendarQueries on AppDatabase {
  /// 把 `[from, toExclusive)` 区间内的记录按**本地天 × 屙屎人**计数。
  ///
  /// 为什么要取整个区间一次查完、再在 Dart 里分组，而不是按天循环查：
  /// 一个月的记录撑死几百条，一次查完是**一次**查询 + 纯内存分组；
  /// 按天循环就是 30 次查询，而且每次都要重开游标。
  ///
  /// 也不在 SQL 里用 `date(started_at,'unixepoch','localtime')` 分组 ——
  /// Drift 存的是 Unix 秒，交给 SQLite 转本地时区依赖设备的时区设置，
  /// 而 Dart 侧的 [dayKey] 用的是同一套本地日期。两边各算一次迟早会分叉。
  Future<Map<String, Map<String, int>>> countsInRange(
    DateTime from,
    DateTime toExclusive,
  ) async {
    final q = selectOnly(poopRecords)
      ..addColumns([poopRecords.pooperId, poopRecords.startedAt])
      ..where(
        poopRecords.startedAt.isBiggerOrEqualValue(from) &
            poopRecords.startedAt.isSmallerThanValue(toExclusive),
      );

    final rows = await q.get();
    final out = <String, Map<String, int>>{};
    for (final row in rows) {
      final at = row.read(poopRecords.startedAt);
      final pid = row.read(poopRecords.pooperId);
      if (at == null || pid == null) continue;
      final key = dayKey(at);
      (out[key] ??= <String, int>{}).update(pid, (v) => v + 1, ifAbsent: () => 1);
    }
    return out;
  }

  /// 整个月（含网格里补位的上/下月日期）的计数。
  ///
  /// 范围按**网格**取，不是按自然月 —— 网格首尾会露出上个月末和下个月初，
  /// 那些格子上的徽标也得画出来，否则用户会觉得"那天明明有记录却没显示"。
  Future<Map<String, Map<String, int>>> monthGridCounts(
    DateTime month,
    WeekStart weekStart,
  ) {
    final days = monthGridDays(month.year, month.month, weekStart);
    final from = startOfDay(days.first);
    final to = addDays(startOfDay(days.last), 1);
    return countsInRange(from, to);
  }

  /// 一周的计数。
  Future<Map<String, Map<String, int>>> weekCounts(
    DateTime anyDayInWeek,
    WeekStart weekStart,
  ) {
    final days = weekDaysOf(anyDayInWeek, weekStart);
    return countsInRange(
      startOfDay(days.first),
      addDays(startOfDay(days.last), 1),
    );
  }

  /// 某一年里**哪些月份有记录**。年月选择器上的小点靠它。
  ///
  /// 按 12 个月区间做 `LIMIT 1` 索引探测（走 `ix_records_started` 索引），
  /// 避免在全年有数千条记录时全量读取与反序列化每条 `DateTime`。
  Future<Set<int>> monthsWithRecords(int year) async {
    final out = <int>{};
    for (var m = 1; m <= 12; m++) {
      final from = DateTime(year, m, 1);
      final to = m == 12 ? DateTime(year + 1, 1, 1) : DateTime(year, m + 1, 1);
      final row = await (selectOnly(poopRecords)
            ..addColumns([poopRecords.id])
            ..where(
              poopRecords.startedAt.isBiggerOrEqualValue(from) &
                  poopRecords.startedAt.isSmallerThanValue(to),
            )
            ..limit(1))
          .getSingleOrNull();
      if (row != null) out.add(m);
    }
    return out;
  }

  /// 某一天的记录，已按显示顺序排好。
  ///
  /// 排序规则：**「正在屙」的始终置顶**，其余记录根据 [sortOrder] 排列（默认时间倒序，最新在最前）。
  Future<List<RecordDetail>> recordsOn(
    DateTime day, {
    DateTime? now,
    RecordSortOrder sortOrder = RecordSortOrder.desc,
  }) async {
    final at = now ?? DateTime.now();
    final from = startOfDay(day);
    final to = addDays(from, 1);

    final recs = await (select(poopRecords)
          ..where(
            (t) =>
                t.startedAt.isBiggerOrEqualValue(from) &
                t.startedAt.isSmallerThanValue(to),
          )
          ..orderBy([(t) => OrderingTerm(expression: t.startedAt)]))
        .get();
    if (recs.isEmpty) return const [];

    final details = await hydrate(recs);

    details.sort((a, b) {
      final aActive = recordStateOf(a.record, now: at) == RecordState.active;
      final bActive = recordStateOf(b.record, now: at) == RecordState.active;
      if (aActive != bActive) return aActive ? -1 : 1;
      return sortOrder == RecordSortOrder.desc
          ? b.record.startedAt.compareTo(a.record.startedAt)
          : a.record.startedAt.compareTo(b.record.startedAt);
    });

    return details;
  }

  /// 把一批记录装配成 [RecordDetail]（补上人、备注），**保持传入的顺序**。
  ///
  /// 抽出来是因为三处都要同一套装配：当日列表、记录详情、历史检索。
  /// 各写一份的话，迟早有一处忘了处理"人已被归档"或者忘了避免 N+1。
  ///
  /// 备注按 `notedAt` 升序 —— 需求里备注是带实时时间的实体，
  /// 展示时必须按写下的先后，不能按插入顺序（补记会打乱）。
  Future<List<RecordDetail>> hydrate(List<PoopRecord> recs) async {
    if (recs.isEmpty) return const [];

    // 一次把这些记录的备注全取出来（按 500 分块避免超过 SQLite 999 变量上限），避免 N+1
    final recIds = recs.map((r) => r.id).toList();
    final notes = <PoopNote>[];
    await forEachChunk(recIds, (chunk) async {
      final rows = await (select(poopNotes)
            ..where((t) => t.recordId.isIn(chunk))
            ..orderBy([(t) => OrderingTerm(expression: t.notedAt)]))
          .get();
      notes.addAll(rows);
    });
    notes.sort((a, b) => a.notedAt.compareTo(b.notedAt));
    final notesByRec = <String, List<PoopNote>>{};
    for (final n in notes) {
      (notesByRec[n.recordId] ??= <PoopNote>[]).add(n);
    }

    // 记录里涉及的人。**包含已归档的** —— 归档的人历史记录仍在，
    // 只是不出现在"谁在屙"选择器里。
    final pooperIds = recs.map((r) => r.pooperId).toSet().toList();
    final people = <Pooper>[];
    await forEachChunk(pooperIds, (chunk) async {
      people.addAll(
        await (select(poopers)..where((t) => t.id.isIn(chunk))).get(),
      );
    });
    final byId = {for (final p in people) p.id: p};

    final out = <RecordDetail>[];
    for (final r in recs) {
      final p = byId[r.pooperId];
      if (p == null) continue; // 理论上不会发生（外键约束在）
      out.add(
        RecordDetail(record: r, pooper: p, notes: notesByRec[r.id] ?? const []),
      );
    }
    return out;
  }

  /// 历史检索（视觉稿 ⑥⑦）。
  ///
  /// 筛选在 SQL 里做，装配交给 [hydrate] —— 前者要快（走索引），
  /// 后者要和别处一致。
  ///
  /// [limit] 是**必须的**：历史可能累积到上万条，
  /// 一次全读进内存会卡住 UI。默认 500 条，够翻很久了。
  Future<List<RecordDetail>> searchRecords(
    HistoryFilter filter, {
    int limit = 500,
  }) async {
    final ids = await _matchingRecordIds(filter, limit: limit);
    if (ids.isEmpty) return const [];

    // 按 startedAt 倒序（历史页最新的在最上面），
    // 同一天内也倒序 —— 和"记录列表按时间正序"是刻意不同的：
    // 时间线看的是"最近发生了什么"。
    final recs = <PoopRecord>[];
    await forEachChunk(ids, (chunk) async {
      recs.addAll(
        await (select(poopRecords)..where((t) => t.id.isIn(chunk))).get(),
      );
    });
    recs.sort((a, b) => b.startedAt.compareTo(a.startedAt));

    return hydrate(recs);
  }

  /// 统计专用轻量查询：直接拉取标量行 + SQL `GROUP BY` 聚合高频备注 Top 5，
  /// 彻底避免 5 万条记录时实例化完整 [RecordDetail] 与备注对象导致的主线程卡顿。
  Future<PoopStatsQueryResult> queryStatsData(HistoryFilter filter) async {
    final (:whereSql, :vars) = _buildFilterClause(filter);

    final rowResults = await customSelect(
      'SELECT r.pooper_id, r.started_at, r.ended_at, r.end_unknown, r.bristol_type '
      'FROM poop_records r '
      'JOIN poopers p ON p.id = r.pooper_id '
      '$whereSql '
      'ORDER BY r.started_at ASC',
      variables: vars,
    ).get();

    final rowsAsc = <PoopStatsRow>[
      for (final row in rowResults)
        () {
          final endedSec = row.readNullable<int>('ended_at');
          return PoopStatsRow(
            pooperId: row.read<String>('pooper_id'),
            startedAtMs: row.read<int>('started_at') * 1000,
            endedAtMs: endedSec == null ? null : endedSec * 1000,
            endUnknown: row.read<int>('end_unknown') != 0,
            bristolType: row.readNullable<int>('bristol_type'),
          );
        }(),
    ];

    // 使用 char(9,10,13,32,12288) 同步裁剪 \t/\n/\r/ASCII空格/全角空格，
    // 并在 Dart 侧对粗聚结果再执行一次 String.trim() 归并，彻底对齐旧口径（兼容 \u00A0 等空白）。
    const trimExpr = 'TRIM(n.content, char(9,10,13,32,12288))';
    final noteWhere = whereSql.isEmpty
        ? "WHERE $trimExpr <> ''"
        : "$whereSql AND $trimExpr <> ''";
    final noteResults = await customSelect(
      'SELECT content, COUNT(*) AS cnt FROM ('
      '  SELECT DISTINCT n.record_id, $trimExpr AS content '
      '  FROM poop_notes n '
      '  JOIN poop_records r ON r.id = n.record_id '
      '  JOIN poopers p ON p.id = r.pooper_id '
      '  $noteWhere'
      ') GROUP BY content '
      'ORDER BY cnt DESC, content ASC '
      // 提高粗聚候选上限至 200（B5）：防止含 \u00A0 等非常规空白的同词变体在 SQL 端分桶后被过早截断，
      // 再统一在 Dart 侧执行 String.trim() 归并取 Top 5，保证与旧全量水合口径一致。
      'LIMIT 200',
      variables: vars,
    ).get();
    final mergedNotes = <String, int>{};
    for (final row in noteResults) {
      final cleaned = row.read<String>('content').trim();
      if (cleaned.isEmpty) continue;
      mergedNotes[cleaned] = (mergedNotes[cleaned] ?? 0) + row.read<int>('cnt');
    }
    final sortedNotes = mergedNotes.entries.toList()
      ..sort((a, b) {
        final byCnt = b.value.compareTo(a.value);
        return byCnt != 0 ? byCnt : a.key.compareTo(b.key);
      });
    final topNotes = <StatsNoteCount>[
      for (final e in sortedNotes.take(5))
        StatsNoteCount(label: e.key, count: e.value),
    ];

    final allPooperRows = await select(poopers).get();
    final poopersById = {for (final p in allPooperRows) p.id: p};

    return PoopStatsQueryResult(
      rowsAsc: rowsAsc,
      poopersById: poopersById,
      topNotes: topNotes,
    );
  }

  /// 不带分页上限的全量筛选查询，专供「CSV 导出」等需要完整明细的场景使用。
  Future<List<RecordDetail>> searchRecordsAll(HistoryFilter filter) async {
    final ids = await _matchingRecordIds(filter, limit: null);
    if (ids.isEmpty) return const [];

    final recs = <PoopRecord>[];
    await forEachChunk(ids, (chunk) async {
      recs.addAll(
        await (select(poopRecords)..where((t) => t.id.isIn(chunk))).get(),
      );
    });
    recs.sort((a, b) => b.startedAt.compareTo(a.startedAt));

    return hydrate(recs);
  }

  /// 当前筛选条件下的**总条数**（用来显示「共 N 条」）。
  ///
  /// 和 [searchRecords] 分开，是因为后者有 limit ——
  /// 拿 limit 后的条数当总数会显示成"共 500 条"，是错的。
  Future<int> countRecords(HistoryFilter filter) async {
    final (:whereSql, :vars) = _buildFilterClause(filter);
    final row = await customSelect(
      'SELECT COUNT(r.id) AS cnt FROM poop_records r '
      'JOIN poopers p ON p.id = r.pooper_id '
      '$whereSql',
      variables: vars,
    ).getSingle();
    return row.read<int>('cnt');
  }

  /// 构造历史筛选条件子句，供 [countRecords] 与 [_matchingRecordIds] 复用。
  ({String whereSql, List<Variable<Object>> vars}) _buildFilterClause(
    HistoryFilter filter,
  ) {
    final where = <String>[];
    final vars = <Variable<Object>>[];

    // ---- 时间范围 ----
    // 统一复用 HistoryFilter.fromInstant / toExclusiveInstant（左闭右开且 from 归一到零点），
    // 避免传入含非零时分秒的 from 时漏查当天前半天记录。
    final fromInst = filter.fromInstant;
    if (fromInst != null) {
      where.add('r.started_at >= ?');
      vars.add(Variable.withInt(fromInst.millisecondsSinceEpoch ~/ 1000));
    }
    final toExcl = filter.toExclusiveInstant;
    if (toExcl != null) {
      where.add('r.started_at < ?');
      vars.add(Variable.withInt(toExcl.millisecondsSinceEpoch ~/ 1000));
    }

    // ---- 屙屎人 ----
    if (filter.pooperIds.isNotEmpty) {
      final ph = List.filled(filter.pooperIds.length, '?').join(',');
      where.add('r.pooper_id IN ($ph)');
      vars.addAll(filter.pooperIds.map(Variable.withString));
    }

    // ---- 记录状态 ----
    switch (filter.status) {
      case HistoryRecordStatus.all:
        break;
      case HistoryRecordStatus.done:
        where.add('r.ended_at IS NOT NULL AND r.end_unknown = 0');
      case HistoryRecordStatus.ongoing:
        where.add('r.ended_at IS NULL AND r.end_unknown = 0');
      case HistoryRecordStatus.endUnknown:
        where.add('r.end_unknown = 1');
    }

    // ---- 关键词 ----
    // 搜备注内容**和**屙屎人名字：用户想找"上周三那次吃火锅的记录"，
    // 也可能想找"阿狗的所有记录"，两种都该命中。
    final kw = filter.keyword.trim();
    if (kw.isNotEmpty) {
      final pattern = _likePattern(kw);
      where.add(
        '(EXISTS (SELECT 1 FROM poop_notes n '
        '        WHERE n.record_id = r.id AND n.content LIKE ? ESCAPE ?) '
        ' OR p.name LIKE ? ESCAPE ?)',
      );
      // ESCAPE 的那个反斜杠不是常量构造，所以单独建一个变量。
      const escapeChar = r'\';
      vars.addAll([
        Variable.withString(pattern),
        Variable.withString(escapeChar),
        Variable.withString(pattern),
        Variable.withString(escapeChar),
      ]);
    }

    final whereSql = where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}';
    return (whereSql: whereSql, vars: vars);
  }

  /// 命中的记录 id。筛选条件全在这里。
  Future<List<String>> _matchingRecordIds(
    HistoryFilter filter, {
    required int? limit,
  }) async {
    final (:whereSql, :vars) = _buildFilterClause(filter);
    final limitSql = limit == null ? '' : 'LIMIT $limit';

    final rows = await customSelect(
      'SELECT r.id FROM poop_records r '
      'JOIN poopers p ON p.id = r.pooper_id '
      '$whereSql '
      'ORDER BY r.started_at DESC '
      '$limitSql',
      variables: vars,
    ).get();

    return [for (final r in rows) r.read<String>('id')];
  }

  /// 把用户输入转成 LIKE 模式，**转义通配符**。
  ///
  /// 不转义的话，搜「50%」会变成"以 50 开头"、搜「_」会匹配任意单字符 ——
  /// 用户看到的结果会莫名其妙。
  static String _likePattern(String raw) {
    final escaped = raw
        .replaceAll(r'\', r'\\')
        .replaceAll('%', r'\%')
        .replaceAll('_', r'\_');
    return '%$escaped%';
  }

  /// 按 id 取一条完整记录（含人与备注）。记录详情弹层用。
  ///
  /// 记录可能已经被删了，所以返回可空 —— 弹层开着的时候别的地方删掉它
  /// 是完全可能的（比如撤销）。
  Future<RecordDetail?> recordById(String id) async {
    final r = await (select(poopRecords)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (r == null) return null;

    final p = await (select(poopers)..where((t) => t.id.equals(r.pooperId)))
        .getSingleOrNull();
    if (p == null) return null;

    final notes = await (select(poopNotes)
          ..where((t) => t.recordId.equals(id))
          ..orderBy([(t) => OrderingTerm(expression: t.notedAt)]))
        .get();

    return RecordDetail(record: r, pooper: p, notes: notes);
  }
  /// 当前所有"挂着的"记录（进行中或待确认），用于启动时扫一遍。
  ///
  /// 跨端保护原则（彻底杜绝跨端 LWW 反杀对方真实结束时间）：
  /// 1. 仅对**本机默认成员**执行 24 小时超时自动收敛并写入 `sync_outbox`；
  ///    绝不擅自改写他人（非默认成员）的记录并推上云；
  /// 2. 自动收敛属于系统超时兜底，时间戳仅在原 `updatedAtMs` 上 `+1ms`（不推进到 24h 后的墙钟）：
  ///    既能严格大于云端开屙时的旧时间戳，又必然小于对方几分钟后的真实结束时间，
  ///    一旦真实结束时间到达，按 LWW 规则 100% 真实结束胜出。
  Future<List<RecordDetail>> settleStaleRecords({DateTime? now}) async {
    final at = now ?? DateTime.now();

    final stale = await (select(poopRecords)
          ..where(
            (t) => t.endedAt.isNull() & t.endUnknown.equals(false),
          ))
        .get();

    final defaultPooper = await (select(poopers)
          ..where((t) => t.isDefault.equals(true)))
        .getSingleOrNull();
    final defaultPooperId = defaultPooper?.id;

    final toConverge = defaultPooperId == null
        ? const <PoopRecord>[]
        : stale
            .where(
              (r) =>
                  r.pooperId == defaultPooperId &&
                  shouldAutoConverge(r, now: at),
            )
            .toList();
    if (toConverge.isNotEmpty) {
      await transaction(() async {
        for (final rec in toConverge) {
          // 低优先级兜底时间戳：紧贴原 updatedAtMs + 1ms，避免跨端反杀真实结束时间
          final ts = rec.updatedAtMs + 1;
          await (update(poopRecords)..where((t) => t.id.equals(rec.id))).write(
            PoopRecordsCompanion(
              endUnknown: const Value(true),
              updatedAtMs: Value(ts),
            ),
          );
          await markSyncOutbox(SyncEntityTypes.record, rec.id, atMs: ts);
        }
      });
    }

    final ids = stale.map((r) => r.id).toSet().toList();
    if (ids.isEmpty) return const [];

    final recs = <PoopRecord>[];
    await forEachChunk(ids, (chunk) async {
      recs.addAll(
        await (select(poopRecords)..where((t) => t.id.isIn(chunk))).get(),
      );
    });
    final pooperIds = recs.map((r) => r.pooperId).toSet().toList();
    final people = <Pooper>[];
    await forEachChunk(pooperIds, (chunk) async {
      people.addAll(
        await (select(poopers)..where((t) => t.id.isIn(chunk))).get(),
      );
    });
    final byId = {for (final p in people) p.id: p};

    return [
      for (final r in recs)
        if (byId[r.pooperId] != null)
          RecordDetail(record: r, pooper: byId[r.pooperId]!, notes: const []),
    ];
  }

  /// 是否存在仍在「进行中 / 待确认」状态的记录（24 小时内未结束且未标明「未记结束」）。
  ///
  /// 供前台自动轮询协调器判断是否有必要按周期拉取远端更新，
  /// 仅查 1 行主键，避免全表读取与无谓开销。
  Future<bool> hasOngoingRecord({DateTime? now}) async {
    final cutoff = (now ?? DateTime.now()).subtract(kAutoConvergeAfter);
    final row = await (selectOnly(poopRecords)
          ..addColumns([poopRecords.id])
          ..where(
            poopRecords.endedAt.isNull() &
                poopRecords.endUnknown.equals(false) &
                poopRecords.startedAt.isBiggerThanValue(cutoff),
          )
          ..limit(1))
        .getSingleOrNull();
    return row != null;
  }
}
