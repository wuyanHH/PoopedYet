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

  testWidgets('应用内从左半屏向右滑动不会触发返回，避免干扰页内横向交互', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final navKey = GlobalKey<NavigatorState>();
    try {
      await tester.pumpWidget(buildTestApp(navKey: navKey));
      await tester.tap(find.text('OpenSecond'));
      await tester.pumpAndSettle();

      final size = tester.getSize(find.byType(Scaffold).last);

      // 从左半屏起手向右拖动超过 50% 松手，应完全停留在当前页面，不劫持页内手势
      final gesture = await tester.startGesture(Offset(40, size.height / 2));
      await gesture.moveBy(const Offset(24, 0));
      await tester.pump();
      await gesture.moveBy(Offset(size.width * 0.50, 0));
      await tester.pump();

      expect(find.text('SecondPage'), findsOneWidget);
      expect(navKey.currentState!.userGestureInProgress, isFalse);

      await gesture.up();
      await tester.pumpAndSettle();

      expect(find.text('SecondPage'), findsOneWidget);
      expect(navKey.currentState!.userGestureInProgress, isFalse);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('push / pop / 预测性返回全流程零 Reparenting（不触发 deactivate）',
      (tester) async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    var firstDeactivate = 0;
    var secondDeactivate = 0;
    var secondDisposed = false;

    try {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            useMaterial3: true,
            pageTransitionsTheme: const PageTransitionsTheme(
              builders: {
                TargetPlatform.android: PoopPageTransitionsBuilder(),
              },
            ),
          ),
          home: _DeactivateCounterPage(
            label: 'FirstPage',
            onDeactivate: () => firstDeactivate++,
            onPressed: (ctx) => Navigator.of(ctx).push(
              smoothPageRoute(
                _DeactivateCounterPage(
                  label: 'SecondPage',
                  onDeactivate: () {
                    if (!secondDisposed) secondDeactivate++;
                  },
                  onDispose: () => secondDisposed = true,
                  onPressed: (c) => Navigator.of(c).maybePop(),
                ),
              ),
            ),
          ),
        ),
      );

      // 1. 推入第二页（过程中底页和前景页均不得触发 Reparenting）
      await tester.tap(find.text('FirstPage'));
      await tester.pumpAndSettle();
      expect(firstDeactivate, 0, reason: 'push 过程中底页不应发生 Reparenting');
      expect(secondDeactivate, 0, reason: 'push 过程中前景页不应发生 Reparenting');

      // 2. 预测性返回开始 → 更新 → 取消（前景页不得发生 Reparenting）
      await sendBackGesture(binding, 'startBackGesture', {
        'touchOffset': <double>[6.0, 300.0],
        'progress': 0.0,
        'swipeEdge': 0,
      });
      await tester.pump();
      await sendBackGesture(binding, 'updateBackGestureProgress', {
        'touchOffset': <double>[180.0, 300.0],
        'progress': 0.4,
        'swipeEdge': 0,
      });
      await tester.pump();
      await sendBackGesture(binding, 'cancelBackGesture');
      await tester.pumpAndSettle();
      expect(firstDeactivate, 0, reason: '预测性返回取消不应触发底页 Reparenting');
      expect(secondDeactivate, 0, reason: '预测性返回取消不应触发前景页 Reparenting');

      // 3. 常规返回退场，验证底页全程零 Reparenting
      await tester.tap(find.text('SecondPage'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      expect(firstDeactivate, 0, reason: 'pop 中途底页不应发生 Reparenting');
      // 尚未 dispose 前景页时的 deactivate 计数仍应为 0
      expect(secondDeactivate, 0, reason: 'pop 中途前景页不应发生 Reparenting');
      await tester.pumpAndSettle();
      expect(find.text('FirstPage'), findsOneWidget);
      expect(firstDeactivate, 0, reason: 'pop 结束后底页不应发生 Reparenting');
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

class _DeactivateCounterPage extends StatefulWidget {
  const _DeactivateCounterPage({
    required this.label,
    required this.onDeactivate,
    required this.onPressed,
    this.onDispose,
  });

  final String label;
  final VoidCallback onDeactivate;
  final VoidCallback? onDispose;
  final ValueChanged<BuildContext> onPressed;

  @override
  State<_DeactivateCounterPage> createState() => _DeactivateCounterPageState();
}

class _DeactivateCounterPageState extends State<_DeactivateCounterPage> {
  @override
  void deactivate() {
    widget.onDeactivate();
    super.deactivate();
  }

  @override
  void dispose() {
    widget.onDispose?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ElevatedButton(
          onPressed: () => widget.onPressed(context),
          child: Text(widget.label),
        ),
      ),
    );
  }
}
