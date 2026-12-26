import 'dart:async';

import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/database.dart';
import '../data/holiday_loader.dart';
import '../data/queries.dart';
import '../providers.dart';
import '../widget/widget_snapshot_service.dart';
import 'settings.dart';

/// 在册的屙屎人（未归档），已按 sortOrder 排好。
final activePoopersProvider = FutureProvider<List<Pooper>>((ref) {
  return ref.watch(databaseProvider).activePoopers();
});

/// **全部**屙屎人（含已归档）。
///
/// 日历徽标要按这个顺序排：已归档的人历史仍在，如果把他们从排序里去掉，
/// 剩下的人在他出现/消失的日子里位置会跳。
final allPoopersProvider = FutureProvider<List<Pooper>>((ref) {
  final db = ref.watch(databaseProvider);
  return (db.select(db.poopers)
        ..orderBy([
          (t) => OrderingTerm(expression: t.sortOrder),
          (t) => OrderingTerm(expression: t.createdAt),
        ]))
      .get();
});

/// 日历格上的徽标数据：`日期键 -> [该天每人次数，已按人排序]`。
///
/// 用 `family` 按月份缓存 —— 翻回上个月时不用重新查库。
/// 这里刻意**不用 autoDispose**：日历会来回翻，缓存住更顺手，
/// 而且一个月的聚合结果很小（几 KB）。
final monthBadgesProvider =
    FutureProvider.family<Map<String, List<PooperCount>>, DateTime>(
  (ref, month) async {
    final db = ref.watch(databaseProvider);
    final (:weekStart, :hideArchived) = ref.watch(
      settingsProvider.select(
        (s) => (
          weekStart: s.weekStart,
          hideArchived: s.hideArchivedPoopers,
        ),
      ),
    );
    final poopers = await ref.watch(allPoopersProvider.future);

    final raw = await db.monthGridCounts(month, weekStart);
    return _orderBadges(raw, poopers, hideArchived);
  },
);

/// 周视图的徽标数据。
final weekBadgesProvider =
    FutureProvider.family<Map<String, List<PooperCount>>, DateTime>(
  (ref, anyDayInWeek) async {
    final db = ref.watch(databaseProvider);
    final (:weekStart, :hideArchived) = ref.watch(
      settingsProvider.select(
        (s) => (
          weekStart: s.weekStart,
          hideArchived: s.hideArchivedPoopers,
        ),
      ),
    );
    final poopers = await ref.watch(allPoopersProvider.future);

    final raw = await db.weekCounts(anyDayInWeek, weekStart);
    return _orderBadges(raw, poopers, hideArchived);
  },
);

/// 把"每人次数"按**屙屎人顺序**排好。
///
/// 为什么不按次数排序：那样徽标的位置会随数据跳。
/// 昨天阿狗多、今天咪咪多，徽标就换位置，看日历的人会以为点错了。
/// 按人排则相对顺序恒定，最多是"今天没有谁"。
Map<String, List<PooperCount>> _orderBadges(
  Map<String, Map<String, int>> raw,
  List<Pooper> poopersInOrder,
  bool hideArchived,
) {
  final order = <String, int>{
    for (var i = 0; i < poopersInOrder.length; i++) poopersInOrder[i].id: i,
  };

  final out = <String, List<PooperCount>>{};
  for (final entry in raw.entries) {
    final list = <PooperCount>[];
    for (final p in poopersInOrder) {
      if (hideArchived && p.archivedAt != null) continue;
      final n = entry.value[p.id];
      if (n == null || n == 0) continue;
      list.add(PooperCount(pooper: p, count: n));
    }
    list.sort((a, b) =>
        (order[a.pooper.id] ?? 0).compareTo(order[b.pooper.id] ?? 0));
    out[entry.key] = list;
  }
  return out;
}

/// 某一天的记录（含人、含备注），根据用户设置排好序（默认时间倒序）。
///
/// `autoDispose`：日期会不停切换，旧日期的列表没必要留着。
final dayRecordsProvider =
    FutureProvider.autoDispose.family<List<RecordDetail>, DateTime>(
  (ref, day) {
    final sortOrder = ref.watch(
      settingsProvider.select((s) => s.recordSortOrder),
    );
    return ref.watch(databaseProvider).recordsOn(
          day,
          sortOrder: sortOrder,
        );
  },
);

/// 启动时扫一遍挂起的记录，把超 24 小时的收敛成「未记结束」。
///
/// 作为 [AppDatabase.settleStaleRecords] 的唯一状态入口，绑定在 ProviderContainer
/// 生命周期内；每次 `invalidate(staleRecordsProvider)` 都会真实重查 SQLite，
/// 不再使用跨容器共享的全局缓存变量。
final staleRecordsProvider = FutureProvider<List<RecordDetail>>((ref) async {
  await ref.watch(bootstrapProvider.future);
  return ref.watch(databaseProvider).settleStaleRecords();
});

/// 某一年里哪些月份有记录。年月选择器上的小点靠它。
final monthsWithRecordsProvider = FutureProvider.family<Set<int>, int>(
  (ref, year) => ref.watch(databaseProvider).monthsWithRecords(year),
);

/// 确保打包的节假日数据已灌进 `holidays` 表。
///
/// 单独抽一层是为了**只跑一次**：下面 [holidaysProvider] 会 await 它，
/// 但它自己是个 FutureProvider，所以整个 App 生命周期只执行一遍。
final _holidaySeedProvider = FutureProvider<void>((ref) async {
  await loadHolidaysFromAssets(ref.watch(databaseProvider));
});

/// 节假日查找表：`yyyy-MM-dd -> Holiday`。
///
/// **一次性把整表读进来**（9 年约 330 行）而不是按月查 ——
/// 数据量太小了，按月查反而要处理"跨月的那一周"这种边界。
final holidaysProvider = FutureProvider<Map<String, Holiday>>((ref) async {
  await ref.watch(_holidaySeedProvider.future);
  final rows = await ref.watch(databaseProvider).select(ref.watch(databaseProvider).holidays).get();
  return {for (final h in rows) h.date: h};
});

/// 节假日数据统计（年份范围与记录条数，设置页展示用）。
final holidayStatsProvider =
    FutureProvider<({List<int> years, int totalCount})>((ref) async {
  await ref.watch(_holidaySeedProvider.future);
  final db = ref.watch(databaseProvider);
  return getHolidayDatabaseStats(db);
});

/// 启动时要做的事。
///
/// **`ensureDefaultPooper()` 的调用点在这里** —— 不能在 UI 里"用到的时候再说"。
/// 不先建档的话，全新安装打开 App 会看到一个没有任何屙屎人的日历，
/// 而且 FAB 是点了才顺手把人建出来（顺序是错的）。
///
/// 首启和「归档掉最后一个人」共用这一段守卫，见 docs/design-system.md §9a / §9d。
final bootstrapProvider = FutureProvider<void>((ref) async {
  final db = ref.watch(databaseProvider);
  await db.ensureDefaultPooper();
  // 延迟 1200ms 再同步桌面小组件快照，避免冷启动第 1 秒抢占启动页动画主线程；
  // 仅对真实生产库开启，并挂在 ref.onDispose 上取消，防止测试环境残留挂起 Timer。
  if (db.enableWidgetSync) {
    final timer = Timer(
      const Duration(milliseconds: 1200),
      () => unawaited(WidgetSyncManager.sync(db)),
    );
    ref.onDispose(timer.cancel);
  }
});

/// 单条记录的完整详情。记录详情弹层用。
///
/// `autoDispose`：弹层关掉就该释放。
/// 每次编辑之后调用方要 `ref.invalidate(recordDetailProvider(id))` 让它重读 ——
/// 比在内存里维护一份可变副本安全得多（那份副本迟早和库里不一致）。
final recordDetailProvider =
    FutureProvider.autoDispose.family<RecordDetail?, String>(
  (ref, id) => ref.watch(databaseProvider).recordById(id),
);

/// 各便便感受标签的真实使用次数（`TRIM(content) -> 去重打卡记录条数`）。
///
/// 以 `poop_notes` 真实业务表为唯一真相源：无论是本地备份导入、云同步拉取，
/// 还是本地增删记录/标签，次数始终与真实记录 100% 一致。
/// 使用 `COUNT(DISTINCT record_id)` 防止单条记录因历史脏数据含重复备注时计数虚高。
final noteTemplateUsageCountsProvider =
    FutureProvider<Map<String, int>>((ref) async {
  final db = ref.watch(databaseProvider);
  final rows = await db.customSelect('''
    SELECT TRIM(content) AS tag, COUNT(DISTINCT record_id) AS cnt
    FROM poop_notes
    WHERE TRIM(content) != ''
    GROUP BY TRIM(content)
  ''').get();
  return {
    for (final row in rows)
      row.read<String>('tag'): row.read<int>('cnt'),
  };
});

/// 默认备注模板（「拉肚子」「很顺畅」…），全局统一排序出口。
///
/// 根据 [Settings.noteTemplateSortMode] 自动返回：
/// - `manual`：按用户拖拽保存的 `sortOrder` 排序；
/// - `usageDesc`：按真实记录使用次数倒序排列（同次数按 `sortOrder`、再按 `createdAt` 稳定兜底），
///   绝不覆写数据库里的手动 `sortOrder`。
final noteTemplatesProvider = FutureProvider<List<NoteTemplate>>((ref) async {
  final db = ref.watch(databaseProvider);
  final sortMode = ref.watch(
    settingsProvider.select((s) => s.noteTemplateSortMode),
  );
  final templates = await (db.select(db.noteTemplates)
        ..orderBy([
          (t) => OrderingTerm(expression: t.sortOrder),
          (t) => OrderingTerm(expression: t.createdAt),
        ]))
      .get();

  if (sortMode != NoteTemplateSortMode.usageDesc) {
    return templates;
  }

  final counts = await ref.watch(noteTemplateUsageCountsProvider.future);
  final sorted = [...templates]..sort((a, b) {
      final useA = counts[a.content.trim()] ?? 0;
      final useB = counts[b.content.trim()] ?? 0;
      final byUse = useB.compareTo(useA);
      if (byUse != 0) return byUse;
      final byOrder = a.sortOrder.compareTo(b.sortOrder);
      if (byOrder != 0) return byOrder;
      return a.createdAt.compareTo(b.createdAt);
    });
  return sorted;
});
