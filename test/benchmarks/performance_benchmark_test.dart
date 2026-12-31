@Tags(['benchmark'])
library;

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/calendar/calendar_math.dart';
import 'package:pooped_yet/src/calendar/lunar_calendar.dart';
import 'package:pooped_yet/src/data/backup/backup_model.dart';
import 'package:pooped_yet/src/data/database.dart';
import 'package:pooped_yet/src/data/pooper_actions.dart';
import 'package:pooped_yet/src/data/queries.dart';
import 'package:pooped_yet/src/data/sync/sync_merger.dart';
import 'package:pooped_yet/src/data/sync/sync_model.dart';
import 'package:pooped_yet/src/data/sync/sync_service.dart';
import 'package:pooped_yet/src/data/tables.dart';
import 'package:pooped_yet/src/domain/history_filter.dart';
import 'package:pooped_yet/src/domain/poop_stats.dart';

void main() {
  test('性能基准套件（记录各热点耗时与吞吐）', () async {
    // 1. solarToLunar 100,000 次跨 1900~2100 历法计算（预生成 DateTime，仅测历法算法本身耗时）
    final sampleDates = List<DateTime>.generate(
      1000,
      (i) => DateTime.utc(1900 + (i % 200), 1 + (i % 12), 1 + (i % 28)),
      growable: false,
    );
    // 预热静态表构造
    solarToLunar(sampleDates[0]);
    final swLunar = Stopwatch()..start();
    var lunarChecksum = 0;
    for (var i = 0; i < 100000; i++) {
      final res = solarToLunar(sampleDates[i % 1000]);
      lunarChecksum += res.day;
    }
    swLunar.stop();
    expect(lunarChecksum, greaterThan(0));

    // 2. _applyCloudflareDelta 批量增量合流（2,000 记录 + 2,000 备注 + 200 墓碑）
    final dbDelta = AppDatabase.forTesting(NativeDatabase.memory());
    final baseTime = DateTime.utc(2026, 6, 1, 8, 0);
    final baseMs = baseTime.millisecondsSinceEpoch;
    final delta = SyncSnapshot(
      poopers: [
        BackupPooper(
          id: 'p_bench',
          name: '基准成员',
          isDefault: true,
          sortOrder: 0,
          createdAt: baseTime,
          updatedAtMs: baseMs,
        ),
      ],
      records: [
        for (var i = 0; i < 2000; i++)
          BackupRecord(
            id: 'r_bench_$i',
            pooperId: 'p_bench',
            startedAt: baseTime.add(Duration(minutes: i * 10)),
            endedAt: baseTime.add(Duration(minutes: i * 10 + 5)),
            endUnknown: false,
            createdAt: baseTime,
            updatedAtMs: baseMs + i,
          ),
      ],
      notes: [
        for (var i = 0; i < 2000; i++)
          BackupNote(
            id: 'n_bench_$i',
            recordId: 'r_bench_$i',
            content: '备注内容 $i',
            notedAt: baseTime.add(Duration(minutes: i * 10 + 2)),
            createdAt: baseTime,
            updatedAtMs: baseMs + i,
          ),
      ],
      templates: const [],
      tombstones: [
        for (var i = 0; i < 200; i++)
          BackupTombstone(
            entityType: SyncEntityTypes.record,
            entityId: 'r_missing_$i',
            deletedAtMs: baseMs + 999999,
          ),
      ],
    );

    final swDelta = Stopwatch()..start();
    final deltaStats = await SyncService().applyCloudflareDeltaForTest(dbDelta, delta);
    swDelta.stop();
    expect(deltaStats.recordsAdded, 2000);
    expect(deltaStats.notesAdded, 2000);

    // 3. SyncMerger.merge + contentFingerprint（2,500 条记录 + 2,500 条备注）
    final snapA = SyncSnapshot(
      poopers: delta.poopers,
      records: delta.records,
      notes: delta.notes,
      templates: const [],
    );
    final snapB = SyncSnapshot(
      poopers: delta.poopers,
      records: [
        for (var i = 500; i < 2500; i++)
          BackupRecord(
            id: 'r_bench_$i',
            pooperId: 'p_bench',
            startedAt: baseTime.add(Duration(minutes: i * 10)),
            endedAt: baseTime.add(Duration(minutes: i * 10 + 6)),
            endUnknown: false,
            createdAt: baseTime,
            updatedAtMs: baseMs + i + 5000,
          ),
      ],
      notes: [
        for (var i = 500; i < 2500; i++)
          BackupNote(
            id: 'n_bench_$i',
            recordId: 'r_bench_$i',
            content: '备注更新 $i',
            notedAt: baseTime.add(Duration(minutes: i * 10 + 2)),
            createdAt: baseTime,
            updatedAtMs: baseMs + i + 5000,
          ),
      ],
      templates: const [],
    );
    final swMerge = Stopwatch()..start();
    final mergeRes = SyncMerger.merge(local: snapA, remote: snapB);
    final fp = SyncMerger.contentFingerprint(mergeRes.snapshot);
    swMerge.stop();
    expect(fp.isNotEmpty, isTrue);

    // 4. purgePooper（彻底删除拥有 1,500 条记录 + 1,500 条备注的成员）
    final dbPurge = AppDatabase.forTesting(NativeDatabase.memory());
    await dbPurge.createPooper(name: '保留人', makeDefault: true);
    final pTarget = await dbPurge.createPooper(name: '待删除人');
    await SyncService().applyCloudflareDeltaForTest(
      dbPurge,
      SyncSnapshot(
        poopers: [
          BackupPooper(
            id: pTarget.id,
            name: pTarget.name,
            isDefault: false,
            sortOrder: 1,
            createdAt: pTarget.createdAt,
            updatedAtMs: pTarget.updatedAtMs,
          ),
        ],
        records: [
          for (var i = 0; i < 1500; i++)
            BackupRecord(
              id: 'rp_$i',
              pooperId: pTarget.id,
              startedAt: baseTime.add(Duration(minutes: i * 10)),
              endedAt: baseTime.add(Duration(minutes: i * 10 + 4)),
              endUnknown: false,
              createdAt: baseTime,
              updatedAtMs: baseMs + i,
            ),
        ],
        notes: [
          for (var i = 0; i < 1500; i++)
            BackupNote(
              id: 'np_$i',
              recordId: 'rp_$i',
              content: '待删备注 $i',
              notedAt: baseTime.add(Duration(minutes: i * 10 + 1)),
              createdAt: baseTime,
              updatedAtMs: baseMs + i,
            ),
        ],
        templates: const [],
      ),
    );
    final swPurge = Stopwatch()..start();
    final purged = await dbPurge.purgePooper(pTarget.id);
    swPurge.stop();
    expect(purged, 1500);

    // 5. monthsWithRecords + countsInRange（在 2,000 条记录库上执行 20 次年度扫描 + 20 次月聚合）
    final swQueries = Stopwatch()..start();
    for (var i = 0; i < 20; i++) {
      final months = await dbDelta.monthsWithRecords(2026);
      final counts = await dbDelta.monthGridCounts(
        DateTime(2026, 6, 1),
        WeekStart.monday,
      );
      expect(months.isNotEmpty, isTrue);
      expect(counts.isNotEmpty, isTrue);
    }
    swQueries.stop();

    await dbDelta.close();
    await dbPurge.close();

    // ignore: avoid_print
    print('=== BENCHMARK_RESULTS ===\n'
        'solarToLunar(100k): ${swLunar.elapsedMicroseconds} us (${swLunar.elapsedMilliseconds} ms)\n'
        'applyCloudflareDelta(2k rec + 2k note + 200 tomb): ${swDelta.elapsedMilliseconds} ms\n'
        'SyncMerger.merge+fp(2.5k): ${swMerge.elapsedMilliseconds} ms\n'
        'purgePooper(1.5k rec + 1.5k note): ${swPurge.elapsedMilliseconds} ms\n'
        'queries(20x monthsWithRecords + monthGridCounts): ${swQueries.elapsedMilliseconds} ms');
  });

  test('统计性能基准（1 万 / 5 万条记录 旧全量水合 vs 新 SQL 标量聚合）', () async {
    Future<({int oldQ, int oldC, int newQ, int newC})> runStatsBench(int count) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final pooper = await db.createPooper(name: '统计基准', makeDefault: true);
      final start = DateTime(2020, 1, 1, 8, 0);
      final now = start.add(Duration(minutes: count * 45));
      await db.batch((b) {
        b.insertAll(db.poopRecords, [
          for (var i = 0; i < count; i++)
            PoopRecordsCompanion.insert(
              pooperId: pooper.id,
              startedAt: start.add(Duration(minutes: i * 45)),
              endedAt: Value(start.add(Duration(minutes: i * 45 + 7))),
              endUnknown: const Value(false),
              bristolType: Value((i % 7) + 1),
            ),
        ]);
      });

      final swOldQ = Stopwatch()..start();
      final records = await db.searchRecordsAll(const HistoryFilter());
      swOldQ.stop();
      final swOldC = Stopwatch()..start();
      final oldSummary = computePoopStats(
        records,
        range: StatsRange.all,
        now: now,
        weekStart: WeekStart.monday,
      );
      swOldC.stop();

      final swNewQ = Stopwatch()..start();
      final fastData = await db.queryStatsData(const HistoryFilter());
      swNewQ.stop();
      final swNewC = Stopwatch()..start();
      final newSummary = computePoopStatsFromRows(
        fastData,
        range: StatsRange.all,
        now: now,
        weekStart: WeekStart.monday,
      );
      swNewC.stop();

      // 断言新旧两条统计路径结果 100% 数值等价
      expect(newSummary.totalCount, oldSummary.totalCount);
      expect(newSummary.activeDays, oldSummary.activeDays);
      expect(newSummary.longestStreakDays, oldSummary.longestStreakDays);
      expect(newSummary.currentStreakDays, oldSummary.currentStreakDays);
      expect(newSummary.hourlyCounts, oldSummary.hourlyCounts);
      expect(newSummary.periodCounts, oldSummary.periodCounts);
      expect(newSummary.peakWindowLabel, oldSummary.peakWindowLabel);
      expect(newSummary.bristolCounts, oldSummary.bristolCounts);
      expect(newSummary.avgDurationMinutes, closeTo(oldSummary.avgDurationMinutes!, 0.001));
      expect(newSummary.avgIntervalDays, closeTo(oldSummary.avgIntervalDays!, 0.001));

      await db.close();
      return (
        oldQ: swOldQ.elapsedMilliseconds,
        oldC: swOldC.elapsedMilliseconds,
        newQ: swNewQ.elapsedMilliseconds,
        newC: swNewC.elapsedMilliseconds,
      );
    }

    final r10k = await runStatsBench(10000);
    final r50k = await runStatsBench(50000);
    // ignore: avoid_print
    print('=== STATS_BENCHMARK ===\n'
        '10k OLD: query=${r10k.oldQ}ms compute=${r10k.oldC}ms total=${r10k.oldQ + r10k.oldC}ms\n'
        '10k NEW: query=${r10k.newQ}ms compute=${r10k.newC}ms total=${r10k.newQ + r10k.newC}ms\n'
        '50k OLD: query=${r50k.oldQ}ms compute=${r50k.oldC}ms total=${r50k.oldQ + r50k.oldC}ms\n'
        '50k NEW: query=${r50k.newQ}ms compute=${r50k.newC}ms total=${r50k.newQ + r50k.newC}ms');
  });
}
