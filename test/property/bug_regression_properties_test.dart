import 'dart:ui';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/calendar/calendar_math.dart';
import 'package:pooped_yet/src/calendar/layout.dart';
import 'package:pooped_yet/src/calendar/lunar_calendar.dart';
import 'package:pooped_yet/src/data/backup/backup_model.dart';
import 'package:pooped_yet/src/data/backup/backup_service.dart';
import 'package:pooped_yet/src/data/backup/webdav_config.dart';
import 'package:pooped_yet/src/data/database.dart';
import 'package:pooped_yet/src/data/pooper_actions.dart';
import 'package:pooped_yet/src/data/queries.dart';
import 'package:pooped_yet/src/data/record_actions.dart';
import 'package:pooped_yet/src/data/sync/sync_merger.dart';
import 'package:pooped_yet/src/data/sync/sync_model.dart';
import 'package:pooped_yet/src/data/tables.dart';
import 'package:pooped_yet/src/data/update/changelog_parser.dart';
import 'package:pooped_yet/src/data/update/update_model.dart';
import 'package:pooped_yet/src/domain/history_filter.dart';
import 'package:pooped_yet/src/domain/record_state.dart';
import 'package:pooped_yet/src/state/settings.dart';
import 'package:pooped_yet/src/theme/tokens.dart';

import '../support/property_harness.dart';

/// 独立 UTC 日期参考实现：计算任意公历日期的 ISO-8601 周数，用于交叉校验 [weekOfYear]。
int _referenceIsoWeek(DateTime d) {
  final utc = DateTime.utc(d.year, d.month, d.day);
  final thursday = utc.add(Duration(days: 4 - utc.weekday));
  final jan1 = DateTime.utc(thursday.year, 1, 1);
  return (thursday.difference(jan1).inDays ~/ 7) + 1;
}

/// 验证并断言本地 SQLite 数据库必须始终满足的全部 6 条核心隐式不变量。
Future<void> _assertDbInvariants(AppDatabase db) async {
  final allPoopers = await db.select(db.poopers).get();
  final alivePoopers = allPoopers.where((p) => p.archivedAt == null).toList();
  final defaults = allPoopers.where((p) => p.isDefault).toList();

  // INV-DB-1: 全局最多一个默认成员；存在活跃成员时，默认成员必为活跃成员且恰有 1 个
  expect(defaults.length, lessThanOrEqualTo(1));
  if (alivePoopers.isNotEmpty) {
    expect(defaults.length, 1);
    expect(defaults.single.archivedAt, isNull);
  }

  final allRecords = await db.select(db.poopRecords).get();
  final pooperIds = {for (final p in allPoopers) p.id};
  final activeCountByPooper = <String, int>{};

  for (final r in allRecords) {
    // INV-DB-2: 无孤儿记录
    expect(pooperIds.contains(r.pooperId), isTrue);
    // INV-DB-3: endedAt != null => endUnknown == false
    if (r.endedAt != null) {
      expect(r.endUnknown, isFalse);
      // INV-DB-4: 已结束记录不可出现负时长
      expect(r.endedAt!.isBefore(r.startedAt), isFalse);
    }
    if (r.endedAt == null && !r.endUnknown) {
      activeCountByPooper[r.pooperId] =
          (activeCountByPooper[r.pooperId] ?? 0) + 1;
    }
  }

  // INV-DB-5: 每个成员最多一条「正在进行中」记录
  for (final cnt in activeCountByPooper.values) {
    expect(cnt, lessThanOrEqualTo(1));
  }

  // INV-DB-6: 无孤儿备注
  final recordIds = {for (final r in allRecords) r.id};
  final allNotes = await db.select(db.poopNotes).get();
  for (final n in allNotes) {
    expect(recordIds.contains(n.recordId), isTrue);
  }
}

/// 提取快照的共享语义投影，忽略纯本地偏好（isDefault / sortOrder / useCount）。
String _sharedProjection(SyncSnapshot s) {
  final lines = <String>[
    for (final p in s.poopers)
      'P|${p.id}|${p.name.trim()}|${p.iconKey ?? ''}|${p.avatarBlobBase64 ?? ''}|'
          '${p.remark ?? ''}|${p.archivedAt?.toUtc().millisecondsSinceEpoch}|'
          '${p.createdAt.toUtc().millisecondsSinceEpoch}|${p.updatedAtMs}|${p.archiveUpdatedAtMs}',
    for (final r in s.records)
      'R|${r.id}|${r.pooperId}|${r.startedAt.toUtc().millisecondsSinceEpoch}|'
          '${r.endedAt?.toUtc().millisecondsSinceEpoch}|${r.endUnknown}|'
          '${r.createdAt.toUtc().millisecondsSinceEpoch}|${r.updatedAtMs}',
    for (final n in s.notes)
      'N|${n.id}|${n.recordId}|${n.content}|${n.notedAt.toUtc().millisecondsSinceEpoch}|'
          '${n.createdAt.toUtc().millisecondsSinceEpoch}|${n.updatedAtMs}',
    for (final t in s.templates)
      'T|${t.id}|${t.content.trim()}|${t.createdAt.toUtc().millisecondsSinceEpoch}|${t.updatedAtMs}',
    for (final d in s.tombstones)
      'D|${d.entityType}|${d.entityId}|${d.deletedAtMs}',
  ]..sort();
  return lines.join('\n');
}

Gen<SyncSnapshot> _snapshotGen({required bool nonEmptyPoopers}) {
  return Gen<SyncSnapshot>((rng) {
    final baseMs = DateTime.utc(2026, 6, 1, 8, 0).millisecondsSinceEpoch;
    final pooperPool = ['p1', 'p2', 'p3'];
    final pooperCount = nonEmptyPoopers ? rng.nextInt(1, 3) : rng.nextInt(0, 3);
    final poopers = <BackupPooper>[];
    final pickedIds = <String>{};
    for (var i = 0; i < pooperCount; i++) {
      final pid = pooperPool[i];
      pickedIds.add(pid);
      final createdMs = baseMs + rng.nextInt(0, 100) * 1000;
      final updatedMs = createdMs + rng.nextInt(1, 500) * 1000;
      final archived = rng.nextBool(0.35);
      final archMs = archived ? updatedMs + rng.nextInt(0, 50) * 1000 : 0;
      poopers.add(
        BackupPooper(
          id: pid,
          name: rng.pick(['我', '阿狗', '队友', '宝宝']),
          iconKey: rng.pick([null, 'dog', 'cat', 'crown']),
          remark: rng.nextBool(0.4) ? '备注${rng.nextInt(1, 9)}' : null,
          isDefault: i == 0 && !archived,
          archivedAt: archived
              ? DateTime.fromMillisecondsSinceEpoch(archMs, isUtc: true).toLocal()
              : null,
          sortOrder: i,
          createdAt:
              DateTime.fromMillisecondsSinceEpoch(createdMs, isUtc: true).toLocal(),
          updatedAtMs: updatedMs,
          archiveUpdatedAtMs: archMs,
        ),
      );
    }

    final records = <BackupRecord>[];
    final recordIds = <String>[];
    final recCount = poopers.isEmpty ? 0 : rng.nextInt(0, 5);
    for (var i = 0; i < recCount; i++) {
      final rid = 'r${rng.nextInt(1, 4)}_$i';
      final pid = rng.pick(pickedIds.toList());
      final startMs = baseMs + rng.nextInt(10, 1000) * 1000;
      final kind = rng.nextInt(0, 2); // 0=active, 1=done, 2=endUnknown
      final endMs = kind == 1 ? startMs + rng.nextInt(1, 120) * 60000 : null;
      final updMs = (endMs ?? startMs) + rng.nextInt(1, 200) * 1000;
      recordIds.add(rid);
      records.add(
        BackupRecord(
          id: rid,
          pooperId: pid,
          startedAt:
              DateTime.fromMillisecondsSinceEpoch(startMs, isUtc: true).toLocal(),
          endedAt: endMs == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(endMs, isUtc: true).toLocal(),
          endUnknown: kind == 2,
          createdAt:
              DateTime.fromMillisecondsSinceEpoch(startMs, isUtc: true).toLocal(),
          updatedAtMs: updMs,
        ),
      );
    }

    final notes = <BackupNote>[];
    if (recordIds.isNotEmpty) {
      final noteCount = rng.nextInt(0, 4);
      for (var i = 0; i < noteCount; i++) {
        final nid = 'n${rng.nextInt(1, 4)}_$i';
        final rid = rng.pick(recordIds);
        final notedMs = baseMs + rng.nextInt(20, 1200) * 1000;
        notes.add(
          BackupNote(
            id: nid,
            recordId: rid,
            content: rng.pick(['顺畅', '拉肚子', '吃辣', '50%_测试']),
            notedAt:
                DateTime.fromMillisecondsSinceEpoch(notedMs, isUtc: true).toLocal(),
            createdAt:
                DateTime.fromMillisecondsSinceEpoch(notedMs, isUtc: true).toLocal(),
            updatedAtMs: notedMs + rng.nextInt(1, 100) * 1000,
          ),
        );
      }
    }

    final tombstones = <BackupTombstone>[];
    final tombCount = rng.nextInt(0, 3);
    for (var i = 0; i < tombCount; i++) {
      final type = rng.pick([
        SyncEntityTypes.pooper,
        SyncEntityTypes.record,
        SyncEntityTypes.note,
        SyncEntityTypes.template,
      ]);
      final id = switch (type) {
        SyncEntityTypes.pooper => rng.pick(pooperPool),
        SyncEntityTypes.record => 'r${rng.nextInt(1, 4)}_0',
        SyncEntityTypes.note => 'n${rng.nextInt(1, 4)}_0',
        _ => 't${rng.nextInt(1, 3)}',
      };
      tombstones.add(
        BackupTombstone(
          entityType: type,
          entityId: id,
          deletedAtMs: baseMs + rng.nextInt(0, 2000) * 1000,
        ),
      );
    }

    return Sample<SyncSnapshot>(
      SyncSnapshot(
        poopers: poopers,
        records: records,
        notes: notes,
        templates: [
          BackupNoteTemplate(
            id: 't1',
            content: '很顺畅',
            useCount: rng.nextInt(0, 20),
            sortOrder: 0,
            createdAt:
                DateTime.fromMillisecondsSinceEpoch(baseMs, isUtc: true).toLocal(),
            updatedAtMs: baseMs + rng.nextInt(0, 1000) * 1000,
          ),
        ],
        tombstones: tombstones,
      ),
    );
  });
}

void main() {
  group('属性测试 1：日历网格与日期数学（含跨年/闰年/35-42格）', () {
    forAll3<int, int, WeekStart>(
      '任意年月与起始周下，网格行数恒∈{5,6}、日期连续且完整覆盖当月全部天数',
      Gens.intRange(1900, 2100),
      Gens.intRange(1, 12),
      Gens.oneOf(WeekStart.values),
      (year, month, weekStart) {
        final rows = monthGridRows(year, month, weekStart);
        expect(rows == 5 || rows == 6, isTrue);

        final days = monthGridDays(year, month, weekStart);
        expect(days.length, rows * 7);
        expect(days.first.weekday, weekStart.dartWeekday);
        expect(days.last.weekday, addDays(days.first, 6).weekday);

        // 相邻格子严格递增 1 天，无跳过无重复
        for (var i = 1; i < days.length; i++) {
          expect(days[i], addDays(days[i - 1], 1));
        }

        // 当月 1 号到最后一天 100% 落在网格中
        final totalDays = daysInMonth(year, month);
        for (var d = 1; d <= totalDays; d++) {
          final target = DateTime(year, month, d);
          expect(days.any((cell) => isSameDay(cell, target)), isTrue);
        }

        // weeksOfMonth 与网格行严格一一对应
        final weeks = weeksOfMonth(year, month, weekStart);
        expect(weeks.length, rows);
        for (var r = 0; r < rows; r++) {
          expect(weeks[r].first, days[r * 7]);
          expect(weeks[r].last, days[r * 7 + 6]);
          final rowDays = days.sublist(r * 7, r * 7 + 7);
          final iso = weekNumberOfRow(rowDays);
          expect(iso, inInclusiveRange(1, 53));
          for (final d in rowDays) {
            if (d.month == month) {
              expect(weekOfMonth(d, weekStart), r + 1);
            }
            expect(weekNumberOfDate(d, weekStart), iso);
          }
        }
      },
      iterations: 300,
    );

    forAll2<DateTime, int>(
      'addDays/addMonths/weekOfYear 与 UTC 参考实现一致且不跨日漂移',
      Gens.dateTimeRange(minYear: 1900, maxYear: 2100, withTime: false),
      Gens.intRange(-400, 400),
      (date, delta) {
        final back = addDays(addDays(date, delta), -delta);
        expect(isSameDay(back, date), isTrue);

        final shifted = addMonths(date, delta);
        expect(shifted.day, lessThanOrEqualTo(daysInMonth(shifted.year, shifted.month)));

        expect(weekOfYear(date), _referenceIsoWeek(date));
        expect(parseDayKey(dayKey(date)), startOfDay(date));
      },
      iterations: 300,
    );
  });

  group('属性测试 2：日历格尺寸与字号缩放防溢出不变量', () {
    forAll3<double, double, int>(
      'effectiveCalendarScale 与 cellHeightFor 单调有界且恒大于等于所需内容高',
      Gens.doubleRange(-1.0, 4.0),
      Gens.doubleRange(-1.0, 3.0),
      Gens.intRange(0, 4),
      (sysScale, userScale, badgeRows) {
        final eff = effectiveCalendarScale(sysScale, userScale);
        expect(eff.isFinite, isTrue);
        expect(eff, lessThanOrEqualTo(kMaxTotalScale));
        if (sysScale > 0 && userScale > 0) {
          expect(eff, greaterThan(0));
        }
        final h = cellHeightFor(eff, badgeRows: badgeRows);
        expect(h, greaterThanOrEqualTo(kBaseCellHeight));
        expect(h, greaterThanOrEqualTo(minCellHeightFor(eff, badgeRows: badgeRows)));
      },
      iterations: 300,
    );
  });

  group('属性测试 3：农历历法 1900–2100 全量 73,384 天穷举证明', () {
    test('覆盖 1900-01-31 至 2100-12-31 全部日期：无死循环、连续递增、闰月合法、每年恰有1个春节与1个除夕', () {
      final start = DateTime.utc(1900, 1, 31);
      final end = DateTime.utc(2100, 12, 31);
      final totalDays = end.difference(start).inDays;

      LunarDate? prev;
      final springFestivalsByYear = <int, int>{};
      final evesByYear = <int, int>{};

      for (var i = 0; i <= totalDays; i++) {
        final d = start.add(Duration(days: i));
        final lunar = solarToLunar(d);

        expect(lunar.year, inInclusiveRange(1900, 2100));
        expect(lunar.month, inInclusiveRange(1, 12));
        expect(lunar.day, inInclusiveRange(1, 30));
        expect(lunar.monthName.isNotEmpty, isTrue);
        expect(lunar.dayName.isNotEmpty, isTrue);

        if (lunar.lunarFestival == '春节') {
          springFestivalsByYear[lunar.year] =
              (springFestivalsByYear[lunar.year] ?? 0) + 1;
        }
        if (lunar.lunarFestival == '除夕') {
          evesByYear[lunar.year] = (evesByYear[lunar.year] ?? 0) + 1;
          // 除夕次日必为次年正月初一（春节）
          if (i < totalDays) {
            final nextDay = solarToLunar(d.add(const Duration(days: 1)));
            expect(nextDay.year, lunar.year + 1);
            expect(nextDay.month, 1);
            expect(nextDay.day, 1);
            expect(nextDay.isLeap, isFalse);
            expect(nextDay.lunarFestival, '春节');
          }
        }

        if (prev != null) {
          // 连续两日：要么同一农历月 day+1，要么跨入下一月 day==1
          final sameMonthStep = lunar.year == prev.year &&
              lunar.month == prev.month &&
              lunar.isLeap == prev.isLeap &&
              lunar.day == prev.day + 1;
          final nextMonthStep = lunar.day == 1;
          expect(
            sameMonthStep || nextMonthStep,
            isTrue,
            reason: '公历 $d 农历跳变异常: prev=${prev.year}-${prev.month}(${prev.isLeap})-${prev.day} '
                'cur=${lunar.year}-${lunar.month}(${lunar.isLeap})-${lunar.day}',
          );
        }
        prev = lunar;
      }

      // 1900..2100 每年恰有 1 个春节；1900..2099 每年恰有 1 个除夕
      for (var y = 1900; y <= 2100; y++) {
        expect(springFestivalsByYear[y], 1, reason: '$y 年春节数量异常');
      }
      for (var y = 1900; y <= 2099; y++) {
        expect(evesByYear[y], 1, reason: '$y 年除夕数量异常');
      }
    });
  });

  group('属性测试 4：记录四态状态机与时长计算不变量', () {
    forAll3<int, int, int>(
      'recordStateOf / durationOf / durationLabel / shouldAutoConverge 在任意时间偏移下一致',
      Gens.intRange(-60, 2000), // elapsed minutes
      Gens.intRange(0, 3), // 0=active/pending, 1=done, 2=endUnknown, 3=contradictory(endedAt+endUnknown)
      Gens.intRange(0, 59), // extra seconds
      (elapsedMin, mode, extraSec) {
        final base = DateTime(2026, 8, 1, 10, 0);
        final now = base.add(Duration(minutes: elapsedMin, seconds: extraSec));
        final endedAt = (mode == 1 || mode == 3)
            ? base.add(Duration(minutes: elapsedMin < 0 ? 0 : elapsedMin))
            : null;
        final rec = PoopRecord(
          id: 'r1',
          pooperId: 'p1',
          startedAt: base,
          endedAt: endedAt,
          endUnknown: mode == 2 || mode == 3,
          bristolType: null,
          createdAt: base,
          updatedAtMs: base.millisecondsSinceEpoch,
        );

        final state = recordStateOf(rec, now: now);
        final dur = durationOf(rec);
        final label = durationLabel(rec, now: now);

        if (rec.endUnknown) {
          expect(state, RecordState.endUnknown);
          expect(dur, isNull);
          expect(label, '时长不详');
          expect(shouldAutoConverge(rec, now: now), isFalse);
        } else if (rec.endedAt != null) {
          expect(state, RecordState.done);
          expect(dur, isNotNull);
          expect(dur!.isNegative, isFalse);
          expect(shouldAutoConverge(rec, now: now), isFalse);
        } else {
          expect(dur, isNull);
          final elapsed = now.difference(base);
          if (elapsed >= kPendingAfter) {
            expect(state, RecordState.pending);
            expect(label, '已超过 2 小时');
          } else {
            expect(state, RecordState.active);
            expect(label.startsWith('已 '), isTrue);
            expect(label, isNot('已 2 小时'));
          }
          expect(shouldAutoConverge(rec, now: now), elapsed >= kAutoConvergeAfter);
        }
      },
      iterations: 400,
    );
  });

  group('属性测试 5：SQL LIKE 通配符精确转义与 HistoryFilter 归一化', () {
    forAllAsync<String>(
      '包含 % / _ / \\ / 中文特殊字符的关键词仅做字面匹配，绝不发生通配符越界命中',
      Gens.cjkAndSpecialString(minLength: 1, maxLength: 12),
      (kw) async {
        final trimmed = kw.trim();
        if (trimmed.isEmpty) return;

        final db = AppDatabase.forTesting(NativeDatabase.memory());
        try {
          final p = await db.createPooper(name: '测试员', makeDefault: true);
          final base = DateTime(2026, 9, 1, 10, 0);
          final rMatch = await db.addHistoricalRecord(
            pooperId: p.id,
            startedAt: base,
            endedAt: base.add(const Duration(minutes: 5)),
          );
          await db.addNote(rMatch.id, 'prefix_${trimmed}_suffix', syncWidget: false);

          final rNoise = await db.addHistoricalRecord(
            pooperId: p.id,
            startedAt: base.add(const Duration(hours: 1)),
            endedAt: base.add(const Duration(hours: 1, minutes: 5)),
          );
          await db.addNote(rNoise.id, '完全无关的一条记录ABCDEF', syncWidget: false);

          final filter = HistoryFilter(keyword: kw);
          final hits = await db.searchRecords(filter);
          final cnt = await db.countRecords(filter);
          expect(cnt, hits.length);
          expect(hits.any((d) => d.record.id == rMatch.id), isTrue);
          if (!'完全无关的一条记录ABCDEF'.toLowerCase().contains(trimmed.toLowerCase()) &&
              !'测试员'.toLowerCase().contains(trimmed.toLowerCase())) {
            expect(hits.any((d) => d.record.id == rNoise.id), isFalse);
          }
        } finally {
          await db.close();
        }
      },
      iterations: 40,
    );
  });

  group('属性测试 6：数据库随机操作序列状态机（每步验证 6 大核心不变量）', () {
    test('执行 15 组 × 80 步确定性随机状态机', () async {
      final rng = SeededRng(kDefaultPropertySeed);
      for (var run = 0; run < 15; run++) {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        try {
          await db.ensureDefaultPooper();
          final deletedRecords = <RecordDetail>[];
          var clock = DateTime(2026, 5, 1, 8, 0);

          for (var step = 0; step < 80; step++) {
            clock = clock.add(Duration(minutes: rng.nextInt(1, 90)));
            final poopers = await db.select(db.poopers).get();
            final records = await db.select(db.poopRecords).get();
            final op = rng.nextInt(0, 10);

            switch (op) {
              case 0: // 新建成员
                await db.createPooper(
                  name: '成员${rng.nextInt(1, 50)}',
                  makeDefault: rng.nextBool(0.3),
                );
              case 1: // 归档成员
                final alive = poopers.where((p) => p.archivedAt == null).toList();
                if (alive.isNotEmpty) {
                  await db.archivePooper(rng.pick(alive).id);
                  await db.ensureDefaultPooper();
                }
              case 2: // 取消归档
                final archived = poopers.where((p) => p.archivedAt != null).toList();
                if (archived.isNotEmpty) {
                  await db.unarchivePooper(rng.pick(archived).id);
                }
              case 3: // 切换默认（含故意传已归档 ID 或不存在 ID）
                if (rng.nextBool(0.25)) {
                  await db.setDefaultPooper('non_existent_id');
                } else if (poopers.isNotEmpty) {
                  await db.setDefaultPooper(rng.pick(poopers).id);
                }
              case 4: // 一键开屙
                final alive = poopers.where((p) => p.archivedAt == null).toList();
                if (alive.isNotEmpty) {
                  await db.startPoop(
                    pooperId: rng.pick(alive).id,
                    at: clock,
                    autoSettlePrevious: rng.nextBool(0.6),
                    syncWidget: false,
                  );
                }
              case 5: // 结束记录（含故意传更早时间测试下界钳位）
                final open = records.where((r) => r.endedAt == null && !r.endUnknown).toList();
                if (open.isNotEmpty) {
                  final target = rng.pick(open);
                  final endAt = rng.nextBool(0.2)
                      ? target.startedAt.subtract(const Duration(minutes: 10))
                      : clock;
                  await db.endPoop(target.id, at: endAt, syncWidget: false);
                }
              case 6: // 标为未记结束
                final open = records.where((r) => r.endedAt == null && !r.endUnknown).toList();
                if (open.isNotEmpty) {
                  await db.markEndUnknown(rng.pick(open).id, syncWidget: false);
                }
              case 7: // 补录历史记录 + 备注（对齐真实 UI 契约：无结束时间必然为 endUnknown = true）
                final alive = poopers.where((p) => p.archivedAt == null).toList();
                if (alive.isNotEmpty) {
                  final s = clock.subtract(Duration(hours: rng.nextInt(1, 20)));
                  final endedAt =
                      rng.nextBool(0.7) ? s.add(const Duration(minutes: 8)) : null;
                  final rec = await db.addHistoricalRecord(
                    pooperId: rng.pick(alive).id,
                    startedAt: s,
                    endedAt: endedAt,
                    endUnknown: endedAt == null,
                  );
                  await db.addNote(rec.id, '随机备注$step', syncWidget: false);
                }
              case 8: // 删除记录并入栈待撤销
                if (records.isNotEmpty) {
                  final target = rng.pick(records);
                  final detail = await db.recordById(target.id);
                  if (detail != null) {
                    deletedRecords.add(detail);
                    await db.deleteRecord(target.id);
                  }
                }
              case 9: // 撤销恢复记录（仅当所属成员仍存在时才应恢复并清除墓碑）
                if (deletedRecords.isNotEmpty) {
                  final detail = deletedRecords.removeLast();
                  final pooperStillExists = await (db.select(db.poopers)
                            ..where((t) => t.id.equals(detail.record.pooperId)))
                          .getSingleOrNull() !=
                      null;
                  await db.restoreRecord(detail);
                  if (pooperStillExists) {
                    final tomb = await (db.select(db.syncTombstones)
                          ..where(
                            (t) =>
                                t.entityType.equals(SyncEntityTypes.record) &
                                t.entityId.equals(detail.record.id),
                          ))
                        .getSingleOrNull();
                    expect(tomb, isNull);
                  }
                }
              case 10: // 彻底删除成员
                if (poopers.length > 1) {
                  await db.purgePooper(rng.pick(poopers).id);
                }
            }

            await _assertDbInvariants(db);
          }
        } finally {
          await db.close();
        }
      }
    });
  });

  group('属性测试 7：SyncMerger 幂等性、交换律与防复活/防丢失不变量', () {
    forAll<SyncSnapshot>(
      '幂等律：merge(X, X) 语义等价于再次 merge(merge(X, X).snapshot, X)',
      _snapshotGen(nonEmptyPoopers: true),
      (x) {
        final first = SyncMerger.merge(local: x, remote: x);
        final second = SyncMerger.merge(local: first.snapshot, remote: x);
        expect(
          SyncMerger.isEquivalent(first.snapshot, second.snapshot),
          isTrue,
        );
      },
      iterations: 150,
    );

    forAll2<SyncSnapshot, SyncSnapshot>(
      '非空壳场景交换律：π(merge(A, B)) == π(merge(B, A))，且无孤儿记录/备注、每成员至多1条活跃记录',
      _snapshotGen(nonEmptyPoopers: true),
      _snapshotGen(nonEmptyPoopers: true),
      (a, b) {
        // 排除单向空壳初始化场景（该场景按产品约定仅对首次接入空机生效）
        final aIsShell = b.poopers.isNotEmpty &&
            a.poopers.length == 1 &&
            a.poopers.first.archivedAt == null &&
            a.records.isEmpty &&
            a.notes.isEmpty &&
            a.tombstones.isEmpty &&
            b.poopers.every((rp) => rp.id != a.poopers.first.id);
        final bIsShell = a.poopers.isNotEmpty &&
            b.poopers.length == 1 &&
            b.poopers.first.archivedAt == null &&
            b.records.isEmpty &&
            b.notes.isEmpty &&
            b.tombstones.isEmpty &&
            a.poopers.every((rp) => rp.id != b.poopers.first.id);
        if (aIsShell || bIsShell) return;

        final fixedNow = DateTime.utc(2026, 6, 2, 12, 0);
        final ab = SyncMerger.merge(local: a, remote: b, now: fixedNow);
        final ba = SyncMerger.merge(local: b, remote: a, now: fixedNow);

        expect(_sharedProjection(ab.snapshot), _sharedProjection(ba.snapshot));

        // 校验输出快照结构不变量
        final pooperIds = {for (final p in ab.snapshot.poopers) p.id};
        final recordIds = {for (final r in ab.snapshot.records) r.id};
        final activeByPooper = <String, int>{};

        for (final r in ab.snapshot.records) {
          expect(pooperIds.contains(r.pooperId), isTrue);
          if (r.endedAt == null && !r.endUnknown) {
            activeByPooper[r.pooperId] = (activeByPooper[r.pooperId] ?? 0) + 1;
          }
        }
        for (final cnt in activeByPooper.values) {
          expect(cnt, lessThanOrEqualTo(1));
        }
        for (final n in ab.snapshot.notes) {
          expect(recordIds.contains(n.recordId), isTrue);
        }
      },
      iterations: 200,
    );
  });

  group('属性测试 8：备份脱敏、语义版本全序律、日志解析与 WCAG 对比度', () {
    forAllAsync<String>(
      '导出备份 JSON 永不包含明文 WebDAV 密码',
      Gens.cjkAndSpecialString(minLength: 6, maxLength: 20),
      (pwd) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        try {
          await db.ensureDefaultPooper();
          final data = await const BackupService().createBackupData(
            db: db,
            settings: const Settings(),
            webDavConfig: WebDavConfig(
              serverUrl: 'https://dav.example.com',
              username: 'tester',
              password: pwd,
              remotePath: 'pooped_yet',
            ),
            includeSettings: true,
          );
          final jsonStr = data.toPrettyJson();
          final webdavMap = data.settings?['webdav'] as Map<String, dynamic>?;
          expect(webdavMap?.containsKey('password') ?? false, isFalse);
          if (!'tester'.contains(pwd) && !'默认'.contains(pwd)) {
            expect(jsonStr.contains(pwd), isFalse);
          }
        } finally {
          await db.close();
        }
      },
      iterations: 25,
    );

    final semVerGen = Gens.tuple3(
      Gens.intRange(0, 20),
      Gens.intRange(0, 50),
      Gens.intRange(0, 99),
    ).map((t) => '${t.$1}.${t.$2}.${t.$3}');

    forAll3<String, String, String>(
      'compareSemVer 满足自反、反对称、传递全序律',
      semVerGen,
      semVerGen,
      semVerGen,
      (a, b, c) {
        expect(UpdateReleaseInfo.compareSemVer(a, a), 0);
        expect(UpdateReleaseInfo.compareSemVer('v$a', a), 0);
        final ab = UpdateReleaseInfo.compareSemVer(a, b);
        final ba = UpdateReleaseInfo.compareSemVer(b, a);
        expect(ab.sign, -ba.sign);
        final bc = UpdateReleaseInfo.compareSemVer(b, c);
        final ac = UpdateReleaseInfo.compareSemVer(a, c);
        if (ab <= 0 && bc <= 0) {
          expect(ac, lessThanOrEqualTo(0));
        }
        if (ab >= 0 && bc >= 0) {
          expect(ac, greaterThanOrEqualTo(0));
        }
      },
      iterations: 200,
    );

    forAll<String>(
      'ChangelogParser 对任意畸形 Markdown 永不抛异常且分类计数恒为非负',
      Gens.cjkAndSpecialString(minLength: 0, maxLength: 80),
      (md) {
        final blocks = parseChangelogBlocks(md);
        final summary = summarizeChangelog(blocks);
        expect(summary.feature, greaterThanOrEqualTo(0));
        expect(summary.improve, greaterThanOrEqualTo(0));
        expect(summary.fix, greaterThanOrEqualTo(0));
        for (final b in blocks) {
          final spans = parseInlineSpans(b.text);
          expect(spans, isA<List<ChangelogSpan>>());
        }
      },
      iterations: 150,
    );

    final colorGen = Gens.intRange(0, 0xFFFFFF).map((rgb) => Color(0xFF000000 | rgb));
    forAll2<Color, Color>(
      'WCAG 2.1 Wcag.ratio 满足对称性、自反为 1、值域 [1, 21]',
      colorGen,
      colorGen,
      (a, b) {
        expect(Wcag.ratio(a, a), closeTo(1.0, 1e-9));
        final cab = Wcag.ratio(a, b);
        final cba = Wcag.ratio(b, a);
        expect(cab, closeTo(cba, 1e-9));
        expect(cab, greaterThanOrEqualTo(1.0));
        expect(cab, lessThanOrEqualTo(21.0001));
      },
      iterations: 200,
    );
  });
}
