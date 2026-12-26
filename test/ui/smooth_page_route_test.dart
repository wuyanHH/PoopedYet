import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/theme/tokens.dart';
import 'package:pooped_yet/src/ui/widgets/smooth_page_route.dart';

void main() {
  Future<void> sendBackGesture(
    TestWidgetsFlutterBinding binding,
    String method, [
    Map<String, dynamic>? args,
  ]) {
    final data = const StandardMethodCodec().encodeMethodCall(
      MethodCall(method, args),
    );
    return binding.defaultBinaryMessenger.handlePlatformMessage(
      'flutter/backgesture',
      data,
      (_) {},
    );
  }

  Widget buildTestApp({
    bool allowSwipeBack = true,
    GlobalKey<NavigatorState>? navKey,
  }) {
    return MaterialApp(
      navigatorKey: navKey,
      theme: ThemeData(
        useMaterial3: true,
        pageTransitionsTheme: const PageTransitionsTheme(
          builders: {
            TargetPlatform.android: PoopPageTransitionsBuilder(),
          },
        ),
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () {
                Navigator.of(context).push(
                  smoothPageRoute(
                    Scaffold(
                      body: Center(
                        child: Builder(
                          builder: (ctx) => ElevatedButton(
                            onPressed: () => Navigator.of(ctx).maybePop(),
                            child: const Text('SecondPage'),
                          ),
                        ),
                      ),
                    ),
                    allowSwipeBack: allowSwipeBack,
                  ),
                );
              },
              child: const Text('OpenSecond'),
            ),
          ),
        ),
      ),
    );
  }

  test('SmoothPageRoute 推入与退场时长收敛为轻快节奏', () {
    final route = smoothPageRoute(const SizedBox.shrink()) as SmoothPageRoute;
    expect(route.transitionDuration, PoopMotions.pagePushDuration);
    expect(route.reverseTransitionDuration, PoopMotions.pagePopDuration);
    expect(route.reverseTransitionDuration.inMilliseconds, lessThanOrEqualTo(250));
  });

  testWidgets('常规返回按手账视差横滑退场（而非居中缩放）并在 220ms 内干脆完成', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await tester.pumpWidget(buildTestApp());
      await tester.tap(find.text('OpenSecond'));
      await tester.pumpAndSettle();
      final rectBefore = tester.getRect(find.byType(Scaffold).last);
      expect(find.text('SecondPage'), findsOneWidget);

      await tester.tap(find.text('SecondPage'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));

      final rectMid = tester.getRect(find.byType(Scaffold).last);
      expect(rectMid.left, greaterThan(rectBefore.left),
          reason: '横滑退场期间前景页应向右滑动');
      expect(rectMid.width, closeTo(rectBefore.width, 0.5),
          reason: '常规横滑退场不应缩小页面宽度');

      await tester.pump(const Duration(milliseconds: 160));
      await tester.pump();

      expect(find.text('SecondPage'), findsNothing);
      expect(find.text('OpenSecond'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('PoopPageTransitionsBuilder 正常响应预测性返回圆角浮卡预览、取消与提交',
      (tester) async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final navKey = GlobalKey<NavigatorState>();
    try {
      await tester.pumpWidget(buildTestApp(navKey: navKey));
      await tester.tap(find.text('OpenSecond'));
      await tester.pumpAndSettle();

      final rectBefore = tester.getRect(find.byType(Scaffold).last);

      // 1. 左缘预测性返回预览并取消
      await sendBackGesture(binding, 'startBackGesture', {
        'touchOffset': <double>[6.0, 300.0],
        'progress': 0.0,
        'swipeEdge': 0,
      });
      await tester.pump();
      await sendBackGesture(binding, 'updateBackGestureProgress', {
        'touchOffset': <double>[180.0, 330.0],
        'progress': 0.45,
        'swipeEdge': 0,
      });
      await tester.pump();

      final rectLeftMid = tester.getRect(find.byType(Scaffold).last);
      expect(rectLeftMid.width, lessThan(rectBefore.width));
      expect(rectLeftMid.left, greaterThan(rectBefore.left));

      await sendBackGesture(binding, 'cancelBackGesture');
      await tester.pumpAndSettle();
      expect(find.text('SecondPage'), findsOneWidget);
      expect(navKey.currentState!.userGestureInProgress, isFalse);

      // 2. 右缘预测性返回并提交
      await sendBackGesture(binding, 'startBackGesture', {
        'touchOffset': <double>[794.0, 300.0],
        'progress': 0.0,
        'swipeEdge': 1,
      });
      await tester.pump();
      await sendBackGesture(binding, 'updateBackGestureProgress', {
        'touchOffset': <double>[580.0, 300.0],
        'progress': 0.55,
        'swipeEdge': 1,
      });
      await tester.pump();

      final rectRightMid = tester.getRect(find.byType(Scaffold).last);
      expect(rectRightMid.width, lessThan(rectBefore.width));

      await sendBackGesture(binding, 'commitBackGesture');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 230));
      await tester.pumpAndSettle();

      expect(find.text('SecondPage'), findsNothing);
      expect(find.text('OpenSecond'), findsOneWidget);
      expect(navKey.currentState!.userGestureInProgress, isFalse);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('allowSwipeBack 为 false 时拒绝系统预测性手势接管', (tester) async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await tester.pumpWidget(buildTestApp(allowSwipeBack: false));
      await tester.tap(find.text('OpenSecond'));
      await tester.pumpAndSettle();

      final rectBefore = tester.getRect(find.byType(Scaffold).last);

      await sendBackGesture(binding, 'startBackGesture', {
        'touchOffset': <double>[6.0, 300.0],
        'progress': 0.0,
        'swipeEdge': 0,
      });
      await tester.pump();
      await sendBackGesture(binding, 'updateBackGestureProgress', {
        'touchOffset': <double>[200.0, 300.0],
        'progress': 0.5,
        'swipeEdge': 0,
      });
      await tester.pump();

      final rectAfter = tester.getRect(find.byType(Scaffold).last);
      expect(rectAfter, equals(rectBefore));
      expect(find.text('SecondPage'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('应用内从左半屏向右滑动可实时预览上一页并支持回弹取消与提交返回', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final navKey = GlobalKey<NavigatorState>();
    try {
      await tester.pumpWidget(buildTestApp(navKey: navKey));
      await tester.tap(find.text('OpenSecond'));
      await tester.pumpAndSettle();

      final size = tester.getSize(find.byType(Scaffold).last);
      final rectBefore = tester.getRect(find.byType(Scaffold).last);

      // 1. 从左侧起手分步向右拖 22%，断言底页已真实唤醒且前景页向右跟随偏移；松手回弹取消
      final cancelGesture = await tester.startGesture(Offset(40, size.height / 2));
      await cancelGesture.moveBy(const Offset(24, 0));
      await tester.pump();
      await cancelGesture.moveBy(Offset(size.width * 0.20, 0));
      await tester.pump();

      expect(find.text('OpenSecond'), findsOneWidget,
          reason: '拖动期间底页应从 Offstage 唤醒并可见');
      final rectMid = tester.getRect(find.byType(Scaffold).last);
      expect(rectMid.left, greaterThan(rectBefore.left));
      expect(navKey.currentState!.userGestureInProgress, isTrue);

      await cancelGesture.up();
      await tester.pumpAndSettle();
      expect(find.text('SecondPage'), findsOneWidget);
      expect(navKey.currentState!.userGestureInProgress, isFalse);

      // 2. 再次从左侧分步向右拖 52% 松手，断言成功返回首页
      final commitGesture = await tester.startGesture(Offset(40, size.height / 2));
      await commitGesture.moveBy(const Offset(24, 0));
      await tester.pump();
      await commitGesture.moveBy(Offset(size.width * 0.50, 0));
      await tester.pump();
      await commitGesture.up();
      await tester.pumpAndSettle();

      expect(find.text('SecondPage'), findsNothing);
      expect(find.text('OpenSecond'), findsOneWidget);
      expect(navKey.currentState!.userGestureInProgress, isFalse);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
