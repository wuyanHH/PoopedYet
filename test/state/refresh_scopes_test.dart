import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/data/database.dart';
import 'package:pooped_yet/src/data/pooper_actions.dart';
import 'package:pooped_yet/src/data/queries.dart';
import 'package:pooped_yet/src/data/record_actions.dart';
import 'package:pooped_yet/src/domain/history_filter.dart';
import 'package:pooped_yet/src/state/calendar_data.dart';
import 'package:pooped_yet/src/state/data_refresh.dart';
import 'package:pooped_yet/src/state/history.dart';
import 'package:pooped_yet/src/ui/widgets/poop_date_bounds.dart';

void main() {
  group('invalidateScopes 精细失效与 PoopDateBounds 契约', () {
    test('仅失效指定作用域时不会误触发其他作用域', () {
      final calls = <Object>[];
      invalidateScopes(
        calls.add,
        const {RefreshScope.notes},
      );
      expect(calls, contains(noteTemplatesProvider));
      expect(calls, contains(noteTemplateUsageCountsProvider));
      expect(calls, isNot(contains(monthBadgesProvider)));
      expect(calls, isNot(contains(allPoopersProvider)));
    });

    test('指定 affectedMonths 时仅失效对应月份与年份，不冲刷整家族', () {
      final calls = <Object>[];
      invalidateScopes(
        calls.add,
        const {RefreshScope.calendar},
        affectedMonths: {DateTime(2026, 4, 15)},
      );
      expect(calls, contains(monthBadgesProvider(DateTime(2026, 4, 1))));
      expect(calls, contains(monthsWithRecordsProvider(2026)));
      expect(calls, isNot(contains(monthBadgesProvider)));
      expect(calls, isNot(contains(monthsWithRecordsProvider)));
    });

    test('kPooperChangeScopes 覆盖 history 与 stats，保证成员改名后全链路刷新', () {
      final calls = <Object>[];
      invalidateScopes(calls.add, kPooperChangeScopes);
      expect(calls, contains(historyRecordsProvider));
      expect(calls, contains(historyStatsSummaryProvider));
      expect(calls, contains(allPoopersProvider));
    });

    test('PoopDateBounds.history 归一化与越界钳制', () {
      final b = PoopDateBounds.history;
      expect(b.minYear, 1900);
      expect(b.maxYear, 2100);
      expect(b.clampDay(DateTime(1850, 5, 5)), DateTime(1900, 1, 1));
      expect(b.clampDay(DateTime(2200, 1, 1)), DateTime(2100, 12, 31));
      final reversed = PoopDateBounds(
        first: DateTime(2027, 1, 1),
        last: DateTime(2025, 1, 1),
      ).normalize();
      expect(reversed.first, DateTime(2025, 1, 1));
      expect(reversed.last, DateTime(2027, 1, 1));
    });
  });

  test('ProviderContainer 下 invalidateAllRecordProviders 仍向后兼容', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(() => invalidateAllRecordProviders(container), returnsNormally);
  });

  test('PRAGMA data_version 可准确检测跨数据库连接写入', () async {
    final dir = Directory.systemTemp.createTempSync('pooped_yet_dv_');
    final dbFile = File('${dir.path}/test.db');
    final mainDb = AppDatabase.forTesting(NativeDatabase(dbFile));
    final bgDb = AppDatabase.forTesting(NativeDatabase(dbFile));
    try {
      final v0 = await mainDb.externalWriteVersion();
      await bgDb.createPooper(name: '小组件写入人');
      final v1 = await mainDb.externalWriteVersion();
      expect(v1, isNot(v0), reason: '另一连接提交写入后主连接 data_version 应变化');
      final v2 = await mainDb.externalWriteVersion();
      expect(v2, v1, reason: '无新外部写入时 data_version 应保持稳定');
    } finally {
      await mainDb.close();
      await bgDb.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    }
  });

  test('queryStatsData 正确裁剪全角空格/换行/制表符并与 Dart trim 口径归并一致', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    try {
      final p = await db.createPooper(name: '测试人', makeDefault: true);
      final r1 = await db.addHistoricalRecord(
        pooperId: p.id,
        startedAt: DateTime(2026, 12, 1, 9, 0),
        endedAt: DateTime(2026, 12, 1, 9, 5),
      );
      final r2 = await db.addHistoricalRecord(
        pooperId: p.id,
        startedAt: DateTime(2026, 12, 2, 9, 0),
        endedAt: DateTime(2026, 12, 2, 9, 5),
      );
      final r3 = await db.addHistoricalRecord(
        pooperId: p.id,
        startedAt: DateTime(2026, 12, 3, 9, 0),
        endedAt: DateTime(2026, 12, 3, 9, 5),
      );
      await db.addNote(r1.id, '顺畅');
      await db.addNote(r2.id, '\u3000顺畅\n\t');
      await db.addNote(r3.id, '\u3000\t\n');

      final res = await db.queryStatsData(const HistoryFilter());
      expect(res.topNotes.length, 1);
      expect(res.topNotes.first.label, '顺畅');
      expect(res.topNotes.first.count, 2);
    } finally {
      await db.close();
    }
  });

  test('B5：超过 25 个并列词条且含 \\u00A0 空白变体时，LIMIT 200 仍能正确归并至 Top 1', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    try {
      final p = await db.createPooper(name: '测试人', makeDefault: true);
      var day = 0;
      Future<void> addWithNote(String note) async {
        final r = await db.addHistoricalRecord(
          pooperId: p.id,
          startedAt: DateTime(2026, 1, 1).add(Duration(days: day++)),
          endedAt: DateTime(2026, 1, 1).add(Duration(days: day - 1, minutes: 5)),
        );
        await db.addNote(r.id, note);
      }

      // 25 个噪声词各出现 10 次
      for (var w = 0; w < 25; w++) {
        for (var k = 0; k < 10; k++) {
          await addWithNote('词条_${w.toString().padLeft(2, '0')}');
        }
      }
      // 目标词以普通形式 6 次 + \u00A0 前缀 6 次出现，归并后合计 12 次应稳居第 1
      for (var k = 0; k < 6; k++) {
        await addWithNote('顺畅');
        await addWithNote('\u00A0顺畅');
      }

      final res = await db.queryStatsData(const HistoryFilter());
      expect(res.topNotes.first.label, '顺畅');
      expect(res.topNotes.first.count, 12);
    } finally {
      await db.close();
    }
  });
}
