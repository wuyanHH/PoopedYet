import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/data/database.dart';
import 'package:pooped_yet/src/data/record_actions.dart';
import 'package:pooped_yet/src/providers.dart';
import 'package:pooped_yet/src/state/calendar_data.dart';
import 'package:pooped_yet/src/state/calendar_view.dart';
import 'package:pooped_yet/src/state/settings.dart';
import 'package:pooped_yet/src/ui/calendar/calendar_card.dart';
import 'package:pooped_yet/src/ui/calendar/calendar_grid.dart';
import 'package:pooped_yet/src/ui/calendar/swipe_to_navigate.dart';
import 'package:pooped_yet/src/ui/records/day_section.dart';
import 'package:pooped_yet/src/ui/records/record_card.dart';
import 'package:pooped_yet/src/ui/widgets/smooth_page_route.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 左右滑动切月 / 切周 / 切天，以及路由时长验证。
void main() {
  group('resolveSwipe —— 纯函数阈值', () {
    test('快速轻扫：位移很小也认（看速度）', () {
      expect(
        resolveSwipe(totalDx: 8, velocity: 900),
        SwipeDirection.prev,
        reason: '轻扫的位移本来就小，只看位移会漏掉它',
      );
      expect(resolveSwipe(totalDx: -8, velocity: -900), SwipeDirection.next);
    });

    test('慢速拖动：速度很小也认（看位移）', () {
      expect(
        resolveSwipe(totalDx: 120, velocity: 5),
        SwipeDirection.prev,
        reason: '慢拖的速度本来就小，只看速度会漏掉它',
      );
      expect(resolveSwipe(totalDx: -120, velocity: 5), SwipeDirection.next);
    });

    test('两个都不够 → 不动（误触保护）', () {
      expect(resolveSwipe(totalDx: 10, velocity: 30), SwipeDirection.none);
      expect(resolveSwipe(totalDx: 0, velocity: 0), SwipeDirection.none);
    });

    test('速度够但方向相反时，以速度为准', () {
      expect(resolveSwipe(totalDx: 20, velocity: -800), SwipeDirection.next);
    });

    test('阈值边界是闭区间（正好等于阈值就算数）', () {
      expect(
        resolveSwipe(totalDx: kSwipeDistanceThreshold, velocity: 0),
        SwipeDirection.prev,
      );
      expect(
        resolveSwipe(totalDx: 0, velocity: kSwipeVelocityThreshold),
        SwipeDirection.prev,
      );
    });

    test('带 minFlingDistance 保护时，仅瞬时速度高但位移微弱不误触', () {
      expect(
        resolveSwipe(
          totalDx: 12,
          velocity: 800,
          minFlingDistance: 28,
        ),
        SwipeDirection.none,
      );
      expect(
        resolveSwipe(
          totalDx: 32,
          velocity: 800,
          minFlingDistance: 28,
        ),
        SwipeDirection.prev,
      );
    });

    test('反方向同样处理', () {
      expect(
        resolveSwipe(totalDx: -kSwipeDistanceThreshold, velocity: 0),
        SwipeDirection.next,
      );
      expect(
        resolveSwipe(totalDx: 0, velocity: -kSwipeVelocityThreshold),
        SwipeDirection.next,
      );
    });
  });

  group('接线：日历横向 PageView 滑动切月 / 切周', () {
    late AppDatabase db;
    late SharedPreferences prefs;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      await db.customSelect('SELECT 1').get();
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
    });
    tearDown(() async => db.close());

    Future<ProviderContainer> pump(WidgetTester tester) async {
      final container = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          databaseProvider.overrideWithValue(db),
          holidaysProvider.overrideWith((ref) async => const <String, Holiday>{}),
          todayProvider.overrideWithValue(DateTime(2026, 10, 12)),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: SingleChildScrollView(child: CalendarCard())),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return container;
    }

    CalendarViewState state(ProviderContainer c) => c.read(calendarViewProvider);

    testWidgets('基线：初始是今天所在月', (tester) async {
      final c = await pump(tester);
      expect(state(c).visibleMonth, DateTime(2026, 10, 1));
      expect(state(c).selectedDate, DateTime(2026, 10, 12));
    });

    testWidgets('向左甩 → 下一个月', (tester) async {
      final c = await pump(tester);

      await tester.fling(
        find.byType(PageView),
        const Offset(-300, 0),
        1200,
      );
      await tester.pumpAndSettle();

      expect(state(c).visibleMonth, DateTime(2026, 11, 1));
      expect(state(c).selectedDate, DateTime(2026, 11, 12),
          reason: '翻月要保留日号，否则日历和下面的列表会错位');
    });

    testWidgets('向右甩 → 上一个月', (tester) async {
      final c = await pump(tester);

      await tester.fling(
        find.byType(PageView),
        const Offset(300, 0),
        1200,
      );
      await tester.pumpAndSettle();

      expect(state(c).visibleMonth, DateTime(2026, 9, 1));
      expect(state(c).selectedDate, DateTime(2026, 9, 12));
    });

    testWidgets('竖向拖拽日历网格不再误切月', (tester) async {
      final c = await pump(tester);

      await tester.fling(
        find.byType(PageView),
        const Offset(0, -220),
        1000,
      );
      await tester.pumpAndSettle();

      expect(state(c).visibleMonth, DateTime(2026, 10, 1));
    });

    testWidgets('小幅误触不切换', (tester) async {
      final c = await pump(tester);

      await tester.drag(find.byType(PageView), const Offset(12, 0));
      await tester.pumpAndSettle();

      expect(state(c).visibleMonth, DateTime(2026, 10, 1), reason: '不该切');
    });

    testWidgets('★ 滑动装了之后，点日期仍然能选中（没被手势吃掉）', (tester) async {
      final c = await pump(tester);

      await tester.tap(find.text('20'));
      await tester.pumpAndSettle();

      expect(state(c).selectedDate, DateTime(2026, 10, 20));
      expect(state(c).visibleMonth, DateTime(2026, 10, 1),
          reason: '同月内点选不该翻月');
    });

    testWidgets('周视图下横向滑动切周', (tester) async {
      final c = await pump(tester);
      c.read(calendarViewProvider.notifier).setMode(CalendarMode.week);
      await tester.pumpAndSettle();

      await tester.fling(
        find.byType(PageView),
        const Offset(-300, 0),
        1200,
      );
      await tester.pumpAndSettle();

      expect(state(c).selectedDate, DateTime(2026, 10, 19),
          reason: '周一 +7 天还是周一');
      expect(state(c).mode, CalendarMode.week);
    });

    testWidgets('滑到 6 行的月份不会崩（3 月是 6 行）', (tester) async {
      final c = await pump(tester);

      for (var i = 0; i < 3; i++) {
        await tester.fling(
          find.byType(PageView),
          const Offset(300, 0),
          1200,
        );
        await tester.pumpAndSettle();
      }

      expect(state(c).visibleMonth, DateTime(2026, 7, 1));
      expect(find.byType(CalendarGrid), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  group('记录页空白区左右滑切天与卡片手势共存', () {
    late AppDatabase db;
    late SharedPreferences prefs;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      await db.customSelect('SELECT 1').get();
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
    });
    tearDown(() async => db.close());

    Future<ProviderContainer> pumpDaySection(
      WidgetTester tester, {
      required DateTime initialToday,
    }) async {
      final container = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          databaseProvider.overrideWithValue(db),
          holidaysProvider.overrideWith((ref) async => const <String, Holiday>{}),
          todayProvider.overrideWithValue(initialToday),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: DaySection(onTapRecord: (_) {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return container;
    }

    testWidgets('在空状态区向右滑切前一天、向左滑切后一天，并支持跨月同步', (tester) async {
      final c = await pumpDaySection(
        tester,
        initialToday: DateTime(2026, 11, 1),
      );

      // 11 月 1 日向右滑 → 10 月 31 日（自动跨月）
      await tester.fling(find.byType(DaySection), const Offset(240, 0), 900);
      await tester.pumpAndSettle();

      expect(c.read(calendarViewProvider).selectedDate, DateTime(2026, 10, 31));
      expect(c.read(calendarViewProvider).visibleMonth, DateTime(2026, 10, 1));

      // 再向左滑 → 回到 11 月 1 日
      await tester.fling(find.byType(DaySection), const Offset(-240, 0), 900);
      await tester.pumpAndSettle();

      expect(c.read(calendarViewProvider).selectedDate, DateTime(2026, 11, 1));
      expect(c.read(calendarViewProvider).visibleMonth, DateTime(2026, 11, 1));
    });

    testWidgets('在记录区小幅慢滑未达 88dp 阈值时弹性回位，不误切天', (tester) async {
      final c = await pumpDaySection(
        tester,
        initialToday: DateTime(2026, 11, 15),
      );

      // 横向慢拖 48dp（过去 36dp 就会误触发，现在应保持原日期）
      await tester.drag(find.byType(DaySection), const Offset(48, 0));
      await tester.pumpAndSettle();

      expect(c.read(calendarViewProvider).selectedDate, DateTime(2026, 11, 15));
    });

    testWidgets('在记录卡片上右滑触发备注回调，不误触外层切前一天', (tester) async {
      final p = await db.ensureDefaultPooper();
      await db.startPoop(
        pooperId: p.id,
        at: DateTime(2026, 11, 12, 9, 30),
        syncWidget: false,
      );

      final c = await pumpDaySection(
        tester,
        initialToday: DateTime(2026, 11, 12),
      );

      expect(find.byType(RecordCard), findsOneWidget);

      // 拖拽卡片向右超过触发阈值
      await tester.drag(find.byType(RecordCard), const Offset(160, 0));
      await tester.pumpAndSettle();

      // 日期必须保持在 11 月 12 日不被外层切走
      expect(c.read(calendarViewProvider).selectedDate, DateTime(2026, 11, 12));
    });

    testWidgets('切换日期时 DaySection 仅列表区触发水平翻页过渡，顶部日期栏固定不动', (tester) async {
      final c = await pumpDaySection(
        tester,
        initialToday: DateTime(2026, 11, 10),
      );
      final headerInitialDx = tester.getTopLeft(find.text('11月10日')).dx;

      // 向后一天（11 日）：新列表页从右侧进入（dx > 0），旧列表页向左退场，顶部日期栏保持固定
      c.read(calendarViewProvider.notifier).selectDay(DateTime(2026, 11, 11));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(tester.getTopLeft(find.text('11月11日')).dx, headerInitialDx);
      final incomingNextLeft =
          tester.getTopLeft(find.byKey(const ValueKey('day_page_2026_11_11'))).dx;
      final outgoingPrevLeft =
          tester.getTopLeft(find.byKey(const ValueKey('day_page_2026_11_10'))).dx;
      expect(incomingNextLeft, greaterThan(outgoingPrevLeft));

      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('day_page_2026_11_10')), findsNothing);

      // 再往前一天（10 日）：新列表页从左侧进入（dx < 0），旧列表页向右退场
      c.read(calendarViewProvider.notifier).selectDay(DateTime(2026, 11, 10));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(tester.getTopLeft(find.text('11月10日')).dx, headerInitialDx);
      final incomingBackLeft =
          tester.getTopLeft(find.byKey(const ValueKey('day_page_2026_11_10'))).dx;
      final outgoingCurrLeft =
          tester.getTopLeft(find.byKey(const ValueKey('day_page_2026_11_11'))).dx;
      expect(incomingBackLeft, lessThan(outgoingCurrLeft));

      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('day_page_2026_11_11')), findsNothing);
    });
  });

  group('二级页路由转场规范', () {
    test('smoothPageRoute 返回标准 MaterialPageRoute', () {
      final route = smoothPageRoute(const SizedBox.shrink());
      expect(route, isA<MaterialPageRoute<dynamic>>());
    });

    testWidgets('Android PredictiveBackPageTransitionsBuilder 正常响应预测性返回预览、取消与提交',
        (tester) async {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              pageTransitionsTheme: const PageTransitionsTheme(
                builders: {
                  TargetPlatform.android:
                      PredictiveBackPageTransitionsBuilder(),
                },
              ),
            ),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () {
                      Navigator.of(context).push(
                        smoothPageRoute(
                          const Scaffold(
                            body: Center(child: Text('sub_page')),
                          ),
                        ),
                      );
                    },
                    child: const Text('open_sub'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('open_sub'));
        await tester.pumpAndSettle();
        expect(find.text('sub_page'), findsOneWidget);

        final rectBefore = tester.getRect(find.byType(Scaffold).last);

        Future<void> sendGesture(String method, [Map<String, dynamic>? args]) {
          final data = const StandardMethodCodec().encodeMethodCall(
            MethodCall(method, args),
          );
          return binding.defaultBinaryMessenger.handlePlatformMessage(
            'flutter/backgesture',
            data,
            (_) {},
          );
        }

        await sendGesture('startBackGesture', {
          'touchOffset': <double>[6.0, 300.0],
          'progress': 0.0,
          'swipeEdge': 0,
        });
        await tester.pump();

        await sendGesture('updateBackGestureProgress', {
          'touchOffset': <double>[220.0, 340.0],
          'progress': 0.45,
          'swipeEdge': 0,
        });
        await tester.pump();

        final rectMid = tester.getRect(find.byType(Scaffold).last);
        // 预测性返回手势触发时，前景页应发生缩放与位移以预览上一页
        expect(rectMid.width, lessThan(rectBefore.width));
        expect(rectMid.left, greaterThan(rectBefore.left));

        // 取消返回应平滑恢复全屏尺寸
        await sendGesture('cancelBackGesture');
        await tester.pumpAndSettle();
        final rectCanceled = tester.getRect(find.byType(Scaffold).last);
        expect(rectCanceled.width, closeTo(rectBefore.width, 0.5));
        expect(find.text('sub_page'), findsOneWidget);

        // 再次发起并提交：应顺利退出至首页
        await sendGesture('startBackGesture', {
          'touchOffset': <double>[6.0, 300.0],
          'progress': 0.0,
          'swipeEdge': 0,
        });
        await tester.pump();
        await sendGesture('updateBackGestureProgress', {
          'touchOffset': <double>[260.0, 300.0],
          'progress': 0.55,
          'swipeEdge': 0,
        });
        await tester.pump();

        await sendGesture('commitBackGesture');
        await tester.pumpAndSettle();
        expect(find.text('sub_page'), findsNothing);
        expect(find.text('open_sub'), findsOneWidget);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });
}
