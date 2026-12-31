import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/data/database.dart';
import 'package:pooped_yet/src/domain/time_entry_calculator.dart';
import 'package:pooped_yet/src/providers.dart';
import 'package:pooped_yet/src/state/settings.dart';
import 'package:pooped_yet/src/ui/time_journal/time_entry_detail_page.dart';
import 'package:pooped_yet/src/ui/time_journal/time_poster_share_sheet.dart';
import 'package:pooped_yet/src/ui/time_journal/widget_studio_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 验证：
/// 1. A10：使用真实时刻（15:30）计算 `dh` 事件与零点（00:00）存在本质差异，
///    列表页传入真实 `DateTime.now()` 才能与详情页、桌面小组件一致。
/// 2. 窄屏证实：360×800 与 320×640 + `textScale = 1.5` 下渲染海报分享抽屉、
///    详情页舞台与装扮台舞台，检测是否出现 RenderFlex overflow。
void main() {
  test('A10：15:30 查看当日 09:00 事件时，dh 必须算出 0天6小时 而非零点结果', () {
    final entry = TimeEntry(
      id: 'dh_case',
      title: '晨间启程',
      kind: 'event',
      calendarType: 'solar',
      anchorDate: '2026-12-30',
      anchorTime: '09:00',
      lunarYear: null,
      lunarMonth: null,
      lunarDay: null,
      lunarIsLeap: false,
      repeatRule: 'none',
      includeStartDay: true,
      targetDays: null,
      lastMetDate: null,
      nextMeetDate: null,
      locationNote: null,
      memberIdsJson: null,
      displayFormat: 'dh',
      autoMilestonesJson: null,
      isPinned: false,
      sortOrder: 0,
      widgetStyleJson: null,
      createdAt: DateTime(2026, 12, 30, 9),
      updatedAtMs: 0,
    );

    final realNow = computeTimeEntry(entry, now: DateTime(2026, 12, 30, 15, 30));
    final midnight = computeTimeEntry(entry, now: DateTime(2026, 12, 30, 0, 0));

    expect(realNow.dhDays, 0);
    expect(realNow.hours, 6);
    expect(midnight.hours, isNot(realNow.hours), reason: '传零点会得到错误的 9 小时倒计时');
  });

  group('窄屏（360×800 与 320×640 + 1.5x 字号）证实性渲染测试', () {
    late AppDatabase db;
    late SharedPreferences prefs;
    late TimeEntry entry;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      final id = await db.upsertTimeEntry(
        TimeEntriesCompanion(
          id: const Value('narrow_e1'),
          title: const Value('跨城重逢纪念日'),
          kind: const Value('meeting'),
          anchorDate: const Value('2026-06-01'),
          nextMeetDate: const Value('2027-02-14'),
          locationNote: const Value('北京 ⇄ 上海'),
          widgetStyleJson: Value(
            const TimeWidgetStyle(template: 'ticket', skinId: 'ticket_modern')
                .toJsonString(),
          ),
        ),
      );
      entry = (await db.getTimeEntryById(id))!;
    });

    tearDown(() async => db.close());

    Widget wrap(Size logical, Widget child) => ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            sharedPrefsProvider.overrideWithValue(prefs),
          ],
          child: MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                size: logical,
                textScaler: const TextScaler.linear(1.5),
              ),
              child: Scaffold(body: child),
            ),
          ),
        );

    for (final logical in [const Size(360, 800), const Size(320, 640)]) {
      testWidgets('详情页在 ${logical.width.toInt()}×${logical.height.toInt()} 无异常溢出', (tester) async {
        tester.view.physicalSize = logical;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          wrap(logical, TimeEntryDetailPage(entryId: entry.id)),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        // 卸载子树并推进定时器，让 Drift StreamQueryStore 的 0ms markAsClosed 定时器自然结束
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 1));
      });

      testWidgets('装扮台在 ${logical.width.toInt()}×${logical.height.toInt()} 无异常溢出', (tester) async {
        tester.view.physicalSize = logical;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(wrap(logical, WidgetStudioPage(entry: entry)));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 1));
      });

      testWidgets('海报抽屉在 ${logical.width.toInt()}×${logical.height.toInt()} 无异常溢出', (tester) async {
        tester.view.physicalSize = logical;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          wrap(
            logical,
            Builder(
              builder: (ctx) => TextButton(
                onPressed: () => showTimePosterShareSheet(
                  ctx,
                  entry: entry,
                  linkedPoopers: const [],
                ),
                child: const Text('打开海报'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('打开海报'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 1));
      });
    }
  });
}
