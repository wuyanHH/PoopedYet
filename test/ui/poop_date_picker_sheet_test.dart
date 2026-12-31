import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:pooped_yet/src/calendar/lunar_calendar.dart';
import 'package:pooped_yet/src/data/database.dart';
import 'package:pooped_yet/src/state/calendar_data.dart';
import 'package:pooped_yet/src/state/calendar_view.dart';
import 'package:pooped_yet/src/state/settings.dart';
import 'package:pooped_yet/src/theme/tokens.dart';
import 'package:pooped_yet/src/ui/records/record_form_widgets.dart';
import 'package:pooped_yet/src/ui/time_journal/time_entry_editor_sheet.dart';
import 'package:pooped_yet/src/ui/widgets/poop_date_bounds.dart';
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

  group('农历辅助函数与日期选择器内置历法切换', () {
    test('lunarLeapMonth 与 lunarMonthsOfYear 正确覆盖平年、闰年与超界年份', () {
      // 2023 年为闰二月，应有 13 个月且「闰二月」紧接在「二月」之后
      expect(lunarLeapMonth(2023), 2);
      final m2023 = lunarMonthsOfYear(2023);
      expect(m2023.length, 13);
      expect(m2023[1].label, '二月');
      expect(m2023[1].isLeap, isFalse);
      expect(m2023[2].label, '闰二月');
      expect(m2023[2].isLeap, isTrue);

      // 2026 年无闰月，应有 12 个月
      expect(lunarLeapMonth(2026), 0);
      expect(lunarMonthsOfYear(2026).length, 12);

      // 超界年份安全返回 0
      expect(lunarLeapMonth(1899), 0);
      expect(lunarLeapMonth(2101), 0);
    });

    testWidgets('showPoopDatePickerWithCalendar 公历切农历并返回正确结果', (tester) async {
      PoopDatePickResult? result;
      await tester.pumpWidget(
        _wrapApp(
          prefs: prefs,
          fakeToday: DateTime(2026, 12, 28),
          child: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                result = await showPoopDatePickerWithCalendar(
                  ctx,
                  initialDate: DateTime(2026, 12, 15),
                  firstDate: DateTime(2020, 1, 1),
                  lastDate: DateTime(2030, 12, 31),
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      // 顶部应可见「公历 / 农历」切换分段控件
      expect(find.text('公历'), findsOneWidget);
      expect(find.text('农历'), findsOneWidget);

      await tester.tap(find.text('农历'));
      await tester.pumpAndSettle();
      expect(find.textContaining('对应公历：2026年12月15日'), findsOneWidget);

      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.isLunar, isTrue);
      expect(result!.date, DateTime(2026, 12, 15));
      final expectedLunar = solarToLunar(DateTime(2026, 12, 15));
      expect(result!.lunar.year, expectedLunar.year);
      expect(result!.lunar.month, expectedLunar.month);
      expect(result!.lunar.day, expectedLunar.day);
    });

    testWidgets('闰二月初五初始化后切回公历精确对应 2023-03-26', (tester) async {
      PoopDatePickResult? result;
      final expectedSolar = lunarToSolar(2023, 2, lunarDay: 5, isLeap: true)!;
      expect(expectedSolar, DateTime(2023, 3, 26));

      await tester.pumpWidget(
        _wrapApp(
          prefs: prefs,
          fakeToday: DateTime(2023, 4, 1),
          child: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                result = await showPoopDatePickerWithCalendar(
                  ctx,
                  initialDate: expectedSolar,
                  initialIsLunar: true,
                  initialLunar: const LunarDate(
                    year: 2023,
                    month: 2,
                    day: 5,
                    isLeap: true,
                  ),
                  firstDate: DateTime(2020, 1, 1),
                  lastDate: DateTime(2030, 12, 31),
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.textContaining('2023年 闰二月初五'), findsOneWidget);

      await tester.tap(find.text('公历'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.isLunar, isFalse);
      expect(result!.date, DateTime(2023, 3, 26));
    });

    testWidgets('农历模式对应公历超界时禁用确定并提示超出范围', (tester) async {
      PoopDatePickResult? result;
      await tester.pumpWidget(
        _wrapApp(
          prefs: prefs,
          fakeToday: DateTime(2026, 12, 10),
          child: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                result = await showPoopDatePickerWithCalendar(
                  ctx,
                  initialDate: DateTime(2026, 12, 10),
                  firstDate: DateTime(2026, 12, 5),
                  lastDate: DateTime(2026, 12, 15),
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('农历'));
      await tester.pumpAndSettle();

      // 向下拨动日滚轮到超出 2026-12-15 的日期
      final wheels = find.byType(ListWheelScrollView);
      await tester.drag(wheels.at(2), const Offset(0, -380));
      await tester.pumpAndSettle();

      expect(find.textContaining('超出可选范围'), findsOneWidget);

      // 此时点击确定不应关闭弹窗
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(result, isNull);
      expect(find.textContaining('超出可选范围'), findsOneWidget);

      // 点击今天回到合法范围后可正常确认
      await tester.tap(find.text('今天'));
      await tester.pumpAndSettle();
      expect(find.textContaining('超出可选范围'), findsNothing);
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(result, isNotNull);
      expect(result!.date, DateTime(2026, 12, 10));
    });

    testWidgets('TimeEntryEditorSheet 里程碑日期框与目标天数框严格等高且重要日子无外置切农历', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPrefsProvider.overrideWithValue(prefs),
            activePoopersProvider.overrideWith(
              (ref) async => const <Pooper>[],
            ),
          ],
          child: MaterialApp(
            theme: ThemeData(extensions: const [PoopTokens.light]),
            home: Scaffold(
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () {
                    showTimeEntryEditorSheet(ctx, initialKind: 'event');
                  },
                  child: const Text('打开编辑'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开编辑'));
      await tester.pumpAndSettle();

      // 重要日子模式下不再存在外置「切农历 / 切公历」按钮，且支持展开「同时追踪第 N 天目标」
      expect(find.text('切农历'), findsNothing);
      expect(find.text('切公历'), findsNothing);
      expect(find.text('公历'), findsOneWidget);
      expect(find.text('同时追踪第 N 天目标'), findsOneWidget);
      final switchLabel = find.text('同时追踪第 N 天目标');
      await tester.ensureVisible(switchLabel);
      await tester.pumpAndSettle();
      // 打开 Switch（找到其右侧 Switch 开关并点击）
      final switchFinder = find.ancestor(
        of: switchLabel,
        matching: find.byType(Row),
      );
      final switchWidget =
          find.descendant(of: switchFinder.first, matching: find.byType(Switch));
      await tester.ensureVisible(switchWidget);
      await tester.pumpAndSettle();
      await tester.tap(switchWidget);
      await tester.pumpAndSettle();
      expect(find.textContaining('达成日 '), findsOneWidget);

      // 切换到第N天目标模式，断言基准日无冗余前缀且与目标天数框严格等高
      await tester.ensureVisible(find.text('第N天目标'));
      await tester.tap(find.text('第N天目标'));
      await tester.pumpAndSettle();

      expect(find.textContaining('基准日 '), findsNothing);
      final todayIso =
          '${DateTime.now().year.toString().padLeft(4, '0')}-${DateTime.now().month.toString().padLeft(2, '0')}-${DateTime.now().day.toString().padLeft(2, '0')}';
      final dateBoxFinder = find.ancestor(
        of: find.text(todayIso),
        matching: find.byType(InkWell),
      );
      final targetFieldFinder = find.widgetWithText(TextField, '10000');

      final dateBoxSize = tester.getSize(dateBoxFinder.first);
      final targetFieldSize = tester.getSize(targetFieldFinder.first);
      expect((dateBoxSize.height - targetFieldSize.height).abs(), lessThan(0.5));
    });

    testWidgets('公历模式传入不一致的 initialLunar 时不覆盖 initialDate', (tester) async {
      PoopDatePickResult? result;
      await tester.pumpWidget(
        _wrapApp(
          prefs: prefs,
          fakeToday: DateTime(2026, 6, 1),
          child: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                result = await showPoopDatePickerWithCalendar(
                  ctx,
                  initialDate: DateTime(2026, 6, 1),
                  initialIsLunar: false,
                  initialLunar: const LunarDate(
                    year: 2023,
                    month: 2,
                    day: 5,
                    isLeap: true,
                  ),
                  firstDate: DateTime(2020, 1, 1),
                  lastDate: DateTime(2030, 12, 31),
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.isLunar, isFalse);
      expect(result!.date, DateTime(2026, 6, 1));
    });

    testWidgets('农历跨 25 年从 2001 年点击「今天」精准落到目标今日', (tester) async {
      PoopDatePickResult? result;
      final fakeToday = DateTime(2026, 12, 28);
      final todayLunar = solarToLunar(fakeToday);
      final startSolar = lunarToSolar(2001, 1, lunarDay: 1)!;

      await tester.pumpWidget(
        _wrapApp(
          prefs: prefs,
          fakeToday: fakeToday,
          child: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                result = await showPoopDatePickerWithCalendar(
                  ctx,
                  initialDate: startSolar,
                  initialIsLunar: true,
                  initialLunar: const LunarDate(
                    year: 2001,
                    month: 1,
                    day: 1,
                    isLeap: false,
                  ),
                  firstDate: DateTime(1900, 1, 1),
                  lastDate: DateTime(2100, 12, 31),
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.textContaining('2001年 正月初一'), findsOneWidget);

      await tester.tap(find.text('今天'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.isLunar, isTrue);
      expect(result!.date, fakeToday);
      expect(result!.lunar.year, todayLunar.year);
      expect(result!.lunar.month, todayLunar.month);
      expect(result!.lunar.day, todayLunar.day);
      expect(result!.lunar.isLeap, todayLunar.isLeap);
    });

    testWidgets('PoopDateBounds.history 透传至弹窗与内部年月选择器可达 1900 年与 2100 年', (tester) async {
      // 使用整数逻辑宽度（避免 1080/2.625 在 2412 页 SliverFillViewport 上触发 Flutter 框架 1e-10 浮点断言）
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final prefs = await SharedPreferences.getInstance();
      DateTime? picked;

      await tester.pumpWidget(
        _wrapApp(
          prefs: prefs,
          fakeToday: DateTime(2026, 12, 30),
          child: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                picked = await showPoopDatePickerSheet(
                  ctx,
                  initialDate: DateTime(2026, 6, 15),
                  bounds: PoopDateBounds.history,
                  title: '历史日期',
                );
              },
              child: const Text('打开历史'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开历史'));
      await tester.pumpAndSettle();

      // 真正点击弹窗顶部「点击选择年份与月份」标题打开二级年月选择器
      await tester.tap(find.byTooltip('点击选择年份与月份'));
      await tester.pumpAndSettle();
      // 点击年份标题展开年代/年份网格（标题格式为「2026 年」，中间带空格），验证 1900s 与 2100s 可达
      final yearToggle = find.text('2026 年');
      expect(yearToggle, findsOneWidget);
      await tester.tap(yearToggle);
      await tester.pumpAndSettle();
      expect(find.text('1900s'), findsOneWidget);
      await tester.ensureVisible(find.text('1900s'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1900s'));
      await tester.pumpAndSettle();
      expect(find.text('1900'), findsOneWidget);

      await tester.ensureVisible(find.text('2100s'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2100s'));
      await tester.pumpAndSettle();
      expect(find.text('2100'), findsOneWidget);

      await tester.ensureVisible(find.text('1900s'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1900s'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1900'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1月').first);
      await tester.pumpAndSettle();
      // 切换年月只会移动视图到 1900-01，必须再点选 15 号才能把 _selected 改到 1900-01-15
      await tester.tap(find.text('15').first);
      await tester.pumpAndSettle();

      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(picked, DateTime(1900, 1, 15));
    });

    testWidgets('1900-01-15 早于农历表起点时，公历↔农历往返不得跳改至 1900-01-31', (tester) async {
      final prefs = await SharedPreferences.getInstance();
      PoopDatePickResult? result;

      await tester.pumpWidget(
        _wrapApp(
          prefs: prefs,
          fakeToday: DateTime(2026, 12, 30),
          child: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                result = await showPoopDatePickerWithCalendar(
                  ctx,
                  initialDate: DateTime(1900, 1, 15),
                  bounds: PoopDateBounds.history,
                  title: '边界测试',
                );
              },
              child: const Text('打开边界'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开边界'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('农历'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('公历'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(result?.date, DateTime(1900, 1, 15));
    });

    testWidgets('既不传 bounds 也不传 firstDate/lastDate 时抛 ArgumentError（release 同样生效）', (tester) async {
      final prefs = await SharedPreferences.getInstance();
      Object? caught;
      await tester.pumpWidget(
        _wrapApp(
          prefs: prefs,
          fakeToday: DateTime(2026, 12, 30),
          child: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                try {
                  await showPoopDatePickerSheet(
                    ctx,
                    initialDate: DateTime(2026, 1, 1),
                  );
                } catch (e) {
                  caught = e;
                }
              },
              child: const Text('无边界'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('无边界'));
      await tester.pump();
      expect(caught, isA<ArgumentError>());
    });
  });
}
