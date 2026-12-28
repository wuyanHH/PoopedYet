import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:pooped_yet/src/state/calendar_view.dart';
import 'package:pooped_yet/src/state/settings.dart';
import 'package:pooped_yet/src/theme/tokens.dart';
import 'package:pooped_yet/src/ui/records/record_form_widgets.dart';
import 'package:pooped_yet/src/ui/widgets/poop_date_picker_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 通过 Semantics Widget 属性直接匹配指定日期格，无需强制开启全局 SemanticsTree。
Finder _findDay(String label) => find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.label == label,
    );

/// 构造用于弹窗测试的最小宿主页面。
Widget _wrapApp({
  required SharedPreferences prefs,
  required Widget child,
  DateTime? fakeToday,
}) {
  return ProviderScope(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      if (fakeToday != null) todayProvider.overrideWithValue(fakeToday),
    ],
    child: MaterialApp(
      theme: ThemeData(extensions: const [PoopTokens.light]),
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  group('纯函数测试', () {
    test('formatPoopDateRangeSummary 覆盖空值、单侧、单日、同年与跨年', () {
      expect(formatPoopDateRangeSummary(null, null), '不限时间');
      expect(
        formatPoopDateRangeSummary(DateTime(2026, 5, 1), null),
        '从 2026年5月1日 起',
      );
      expect(
        formatPoopDateRangeSummary(null, DateTime(2026, 5, 10)),
        '至 2026年5月10日 止',
      );
      expect(
        formatPoopDateRangeSummary(DateTime(2026, 5, 3), DateTime(2026, 5, 3)),
        '2026年5月3日 · 共 1 天',
      );
      expect(
        formatPoopDateRangeSummary(DateTime(2026, 5, 1), DateTime(2026, 5, 5)),
        '2026年5月1日 – 5月5日 · 共 5 天',
      );
      // 反向输入也能正确归一化
      expect(
        formatPoopDateRangeSummary(DateTime(2026, 5, 5), DateTime(2026, 5, 1)),
        '2026年5月1日 – 5月5日 · 共 5 天',
      );
      expect(
        formatPoopDateRangeSummary(DateTime(2025, 12, 30), DateTime(2026, 1, 2)),
        '2025年12月30日 – 2026年1月2日 · 共 4 天',
      );
    });

    test('rebaseRecordTimesToDay 改日期后保留时分与跨天持续时长', () {
      final result = rebaseRecordTimesToDay(
        pickedDay: DateTime(2026, 12, 20, 15, 30),
        start: DateTime(2026, 12, 28, 23, 55),
        end: DateTime(2026, 12, 29, 0, 5),
      );
      expect(result.day, DateTime(2026, 12, 20));
      expect(result.start, DateTime(2026, 12, 20, 23, 55));
      expect(result.end, DateTime(2026, 12, 21, 0, 5));

      final openRecord = rebaseRecordTimesToDay(
        pickedDay: DateTime(2026, 12, 18),
        start: DateTime(2026, 12, 28, 9, 10),
        end: null,
      );
      expect(openRecord.day, DateTime(2026, 12, 18));
      expect(openRecord.start, DateTime(2026, 12, 18, 9, 10));
      expect(openRecord.end, isNull);
    });
  });

  group('showPoopDatePickerSheet 单日模式', () {
    testWidgets('点选日期并确认返回归一化 DateTime，取消返回 null', (tester) async {
      DateTime? picked;
      final fakeToday = DateTime(2026, 12, 28);

      await tester.pumpWidget(
        _wrapApp(
          prefs: prefs,
          fakeToday: fakeToday,
          child: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                picked = await showPoopDatePickerSheet(
                  ctx,
                  initialDate: DateTime(2026, 12, 10),
                  firstDate: DateTime(2026, 10, 1),
                  lastDate: DateTime(2026, 12, 31),
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      );

      // 打开并选 15 日后确认
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      await tester.tap(_findDay('2026年12月15日'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(picked, DateTime(2026, 12, 15));

      // 再次打开并取消，返回 null
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(picked, isNull);
    });

    testWidgets('初始日期超界自动钳制且超界日期点击无效', (tester) async {
      DateTime? picked;

      await tester.pumpWidget(
        _wrapApp(
          prefs: prefs,
          fakeToday: DateTime(2026, 12, 20),
          child: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                picked = await showPoopDatePickerSheet(
                  ctx,
                  initialDate: DateTime(2027, 2, 1),
                  firstDate: DateTime(2026, 12, 5),
                  lastDate: DateTime(2026, 12, 20),
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      // 尝试点击超界未来日期 25 日与过早日期 2 日，均应无效
      await tester.tap(_findDay('2026年12月25日'));
      await tester.pump();
      await tester.tap(_findDay('2026年12月2日'));
      await tester.pump();

      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(picked, DateTime(2026, 12, 20));
    });
  });

  group('showPoopDateRangePickerSheet 区间模式', () {
    testWidgets('正向点选与反向点选均自动归一化为 start <= end', (tester) async {
      DateTimeRange? picked;

      await tester.pumpWidget(
        _wrapApp(
          prefs: prefs,
          fakeToday: DateTime(2026, 12, 28),
          child: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                picked = await showPoopDateRangePickerSheet(
                  ctx,
                  firstDate: DateTime(2026, 10, 1),
                  lastDate: DateTime(2026, 12, 31),
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      );

      // 正向：先 10 日再 18 日
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      await tester.tap(_findDay('2026年12月10日'));
      await tester.pump();
      await tester.tap(_findDay('2026年12月18日'));
      await tester.pumpAndSettle();
      expect(find.text('2026年12月10日 – 12月18日 · 共 9 天'), findsOneWidget);
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(picked, DateTimeRange(start: DateTime(2026, 12, 10), end: DateTime(2026, 12, 18)));

      // 反向：先 22 日再 8 日
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      await tester.tap(_findDay('2026年12月22日'));
      await tester.pump();
      await tester.tap(_findDay('2026年12月8日'));
      await tester.pumpAndSettle();
      expect(find.text('2026年12月8日 – 12月22日 · 共 15 天'), findsOneWidget);
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(picked, DateTimeRange(start: DateTime(2026, 12, 8), end: DateTime(2026, 12, 22)));
    });

    testWidgets('只点一天直接确定返回单日区间', (tester) async {
      DateTimeRange? picked;

      await tester.pumpWidget(
        _wrapApp(
          prefs: prefs,
          fakeToday: DateTime(2026, 12, 28),
          child: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                picked = await showPoopDateRangePickerSheet(
                  ctx,
                  firstDate: DateTime(2026, 10, 1),
                  lastDate: DateTime(2026, 12, 31),
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      await tester.tap(_findDay('2026年12月12日'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(
        picked,
        DateTimeRange(start: DateTime(2026, 12, 12), end: DateTime(2026, 12, 12)),
      );
    });

    testWidgets('点击「不限时间」触发 onClear 并关闭弹窗', (tester) async {
      var cleared = false;
      DateTimeRange? picked = DateTimeRange(
        start: DateTime(2026, 12, 1),
        end: DateTime(2026, 12, 10),
      );

      await tester.pumpWidget(
        _wrapApp(
          prefs: prefs,
          fakeToday: DateTime(2026, 12, 28),
          child: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                picked = await showPoopDateRangePickerSheet(
                  ctx,
                  initialRange: picked,
                  firstDate: DateTime(2026, 10, 1),
                  lastDate: DateTime(2026, 12, 31),
                  onClear: () => cleared = true,
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('不限时间'));
      await tester.pumpAndSettle();
      expect(cleared, isTrue);
      expect(picked, isNull);
    });

    testWidgets('点击上个月按钮翻月并可跨月选取区间', (tester) async {
      DateTimeRange? picked;

      await tester.pumpWidget(
        _wrapApp(
          prefs: prefs,
          fakeToday: DateTime(2026, 12, 28),
          child: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                picked = await showPoopDateRangePickerSheet(
                  ctx,
                  firstDate: DateTime(2026, 10, 1),
                  lastDate: DateTime(2026, 12, 31),
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      await tester.tap(_findDay('2026年12月5日'));
      await tester.pump();
      await tester.tap(find.byIcon(LucideIcons.chevronLeft));
      await tester.pumpAndSettle();
      await tester.tap(_findDay('2026年11月25日'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(
        picked,
        DateTimeRange(start: DateTime(2026, 11, 25), end: DateTime(2026, 12, 5)),
      );
    });
  });
}
