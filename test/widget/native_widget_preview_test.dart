import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/data/database.dart';
import 'package:pooped_yet/src/domain/time_entry_calculator.dart';
import 'package:pooped_yet/src/theme/tokens.dart';
import 'package:pooped_yet/src/ui/time_journal/time_card_preview.dart';
import 'package:pooped_yet/src/ui/widgets/native_widget_preview.dart';
import 'package:pooped_yet/src/widget/widget_binding.dart';
import 'package:pooped_yet/src/widget/widget_snapshot_service.dart';

/// 1×1 合法透明 PNG 字节（供 `Image.memory` 测试真实解码显示）。
final Uint8List _pngA = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

/// 1×1 合法蓝色 PNG 字节（与 [_pngA] 字节内容不同，便于断言未回跳）。
final Uint8List _pngB = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

TimeEntry _sampleEntry({String id = 'e1', String title = '纪念日'}) {
  final now = DateTime(2026, 12, 30);
  return TimeEntry(
    id: id,
    title: title,
    kind: 'event',
    calendarType: 'solar',
    anchorDate: '2026-01-01',
    lunarIsLeap: false,
    repeatRule: 'none',
    includeStartDay: true,
    displayFormat: 'days',
    isPinned: false,
    sortOrder: 0,
    createdAt: now,
    updatedAtMs: now.millisecondsSinceEpoch,
    widgetStyleJson:
        const TimeWidgetStyle(template: 'journal', skinId: 'paper')
            .toJsonString(),
  );
}

Pooper _samplePooper() => Pooper(
      id: 'p1',
      name: '小橘',
      iconKey: 'cat',
      isDefault: true,
      sortOrder: 0,
      createdAt: DateTime(2026, 1, 1),
      updatedAtMs: 1,
      archiveUpdatedAtMs: 0,
    );

Widget _wrap(Widget child) => MaterialApp(
      theme: ThemeData.light().copyWith(extensions: const [PoopTokens.light]),
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  setUp(() {
    NativeWidgetPreviewCache.clear();
  });

  group('NativeWidgetPreviewCache LRU 上限与淘汰', () {
    test('超过 14 条上限时按最久未使用淘汰', () {
      for (var i = 0; i < 16; i++) {
        NativeWidgetPreviewCache.put('k$i', Uint8List(64));
      }
      expect(NativeWidgetPreviewCache.length, NativeWidgetPreviewCache.maxEntries);
      expect(NativeWidgetPreviewCache.get('k0'), isNull);
      expect(NativeWidgetPreviewCache.get('k1'), isNull);
      expect(NativeWidgetPreviewCache.get('k15'), isNotNull);
    });

    test('命中读取会将条目提升为最近使用，避免被提前淘汰', () {
      for (var i = 0; i < 14; i++) {
        NativeWidgetPreviewCache.put('k$i', Uint8List(32));
      }
      // 读取 k0 刷新其活跃度
      expect(NativeWidgetPreviewCache.get('k0'), isNotNull);
      NativeWidgetPreviewCache.put('k14', Uint8List(32));
      expect(NativeWidgetPreviewCache.get('k0'), isNotNull);
      expect(NativeWidgetPreviewCache.get('k1'), isNull);
    });

    test('超过 10MB 总字节上限时自动淘汰旧条目', () {
      final chunk = Uint8List(4 * 1024 * 1024); // 4MB
      NativeWidgetPreviewCache.put('a', chunk);
      NativeWidgetPreviewCache.put('b', chunk);
      NativeWidgetPreviewCache.put('c', chunk);
      expect(
        NativeWidgetPreviewCache.totalBytes,
        lessThanOrEqualTo(NativeWidgetPreviewCache.maxTotalBytes),
      );
      expect(NativeWidgetPreviewCache.get('a'), isNull);
      expect(NativeWidgetPreviewCache.get('b'), isNotNull);
      expect(NativeWidgetPreviewCache.get('c'), isNotNull);
    });

    test('clearPoopPreviews 仅清理打卡缓存不影响时光缓存', () {
      NativeWidgetPreviewCache.put('poop|small||2.00|0', Uint8List(16));
      NativeWidgetPreviewCache.put('time|wide|1|e1', Uint8List(16));
      NativeWidgetPreviewCache.clearPoopPreviews();
      expect(NativeWidgetPreviewCache.get('poop|small||2.00|0'), isNull);
      expect(NativeWidgetPreviewCache.get('time|wide|1|e1'), isNotNull);
    });
  });

  group('buildTimeEntryWidgetPayload / buildPooperWidgetMemberPayload 契约', () {
    test('序列化包含原生渲染所需完整字段', () {
      final entry = _sampleEntry();
      final style = const TimeWidgetStyle(
        template: 'love',
        skinId: 'love_letter',
        scrimOpacity: 0.6,
      );
      final payload = buildTimeEntryWidgetPayload(
        entry: entry,
        style: style,
        bgLocalPath: '/tmp/bg.jpg',
        now: DateTime(2026, 12, 30),
      );
      expect(payload['id'], 'e1');
      expect(payload['title'], '纪念日');
      expect(payload['bgLocalPath'], '/tmp/bg.jpg');
      expect(payload['widgetStyle'], isA<Map<String, dynamic>>());
      expect((payload['computed'] as Map)['primaryDays'], isA<int>());
      expect((payload['computed'] as Map)['directionLabel'], isA<String>());

      final member = buildPooperWidgetMemberPayload(_samplePooper());
      expect(member['id'], 'p1');
      expect(member['name'], '小橘');
      expect(member['iconKey'], 'cat');
      expect(member['colorBg'], startsWith('#'));
      expect(member['colorFg'], startsWith('#'));
    });
  });

  group('NativeTimeWidgetPreview 防乱序 / 防抖 / 优雅降级', () {
    testWidgets('慢请求晚于快请求返回时丢弃过期帧不回跳', (tester) async {
      final c1 = Completer<Uint8List?>();
      final c2 = Completer<Uint8List?>();
      final calls = <TimeWidgetPreviewRequest>[];
      Future<Uint8List?> loader(TimeWidgetPreviewRequest req) {
        calls.add(req);
        return calls.length == 1 ? c1.future : c2.future;
      }

      final entry = _sampleEntry();
      await tester.pumpWidget(
        _wrap(
          NativeTimeWidgetPreview(
            slotKey: 'test_race',
            entry: entry,
            style: const TimeWidgetStyle(template: 'journal', skinId: 'paper'),
            linkedPoopers: [_samplePooper()],
            renderLoader: loader,
          ),
        ),
      );
      expect(calls.length, 1);

      // 立刻切换到第二种皮肤，触发第 2 次请求
      await tester.pumpWidget(
        _wrap(
          NativeTimeWidgetPreview(
            slotKey: 'test_race',
            entry: entry,
            style: const TimeWidgetStyle(template: 'journal', skinId: 'rose'),
            linkedPoopers: [_samplePooper()],
            renderLoader: loader,
          ),
        ),
      );
      expect(calls.length, 2);

      // 第 2 个请求先返回 _pngB
      c2.complete(_pngB);
      await tester.pump();
      await tester.pump();
      final imgAfter2 = tester.widget<Image>(find.byType(Image));
      expect((imgAfter2.image as MemoryImage).bytes, equals(_pngB));

      // 第 1 个慢请求后返回 _pngA，必须被丢弃
      c1.complete(_pngA);
      await tester.pump();
      await tester.pump();
      final imgAfter1 = tester.widget<Image>(find.byType(Image));
      expect((imgAfter1.image as MemoryImage).bytes, equals(_pngB));
    });

    testWidgets('滑块防抖 80ms 内多次更新只触发一次原生请求', (tester) async {
      var callCount = 0;
      Future<Uint8List?> loader(TimeWidgetPreviewRequest req) async {
        callCount++;
        return _pngA;
      }

      final entry = _sampleEntry();
      for (final opacity in [0.2, 0.35, 0.5, 0.65]) {
        await tester.pumpWidget(
          _wrap(
            NativeTimeWidgetPreview(
              slotKey: 'test_debounce',
              entry: entry,
              style: TimeWidgetStyle(
                template: 'journal',
                skinId: 'photo',
                scrimOpacity: opacity,
              ),
              linkedPoopers: [_samplePooper()],
              debounce: const Duration(milliseconds: 80),
              renderLoader: loader,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(callCount, 0);

      await tester.pump(const Duration(milliseconds: 90));
      expect(callCount, 1);
    });

    testWidgets('滑块松手切回 Duration.zero 时无需等完防抖立刻发起同 key 精确帧请求', (tester) async {
      var callCount = 0;
      Future<Uint8List?> loader(TimeWidgetPreviewRequest req) async {
        callCount++;
        return callCount == 1 ? _pngA : _pngB;
      }

      final entry = _sampleEntry();
      // 1. 先稳定加载 A 帧
      await tester.pumpWidget(
        _wrap(
          NativeTimeWidgetPreview(
            slotKey: 'test_release',
            entry: entry,
            style: const TimeWidgetStyle(
              template: 'journal',
              skinId: 'photo',
              scrimOpacity: 0.3,
            ),
            linkedPoopers: [_samplePooper()],
            renderLoader: loader,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(callCount, 1);
      expect(
        (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
        equals(_pngA),
      );

      // 2. 拖动中以 80ms 防抖切换到 B 帧（0.7）
      await tester.pumpWidget(
        _wrap(
          NativeTimeWidgetPreview(
            slotKey: 'test_release',
            entry: entry,
            style: const TimeWidgetStyle(
              template: 'journal',
              skinId: 'photo',
              scrimOpacity: 0.7,
            ),
            linkedPoopers: [_samplePooper()],
            debounce: const Duration(milliseconds: 80),
            renderLoader: loader,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 20));
      expect(callCount, 1);

      // 3. 20ms 后松手（debounce 切回 zero，参数仍为 0.7），必须立刻发起第 2 次请求并更新为 B 帧
      await tester.pumpWidget(
        _wrap(
          NativeTimeWidgetPreview(
            slotKey: 'test_release',
            entry: entry,
            style: const TimeWidgetStyle(
              template: 'journal',
              skinId: 'photo',
              scrimOpacity: 0.7,
            ),
            linkedPoopers: [_samplePooper()],
            debounce: Duration.zero,
            renderLoader: loader,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(callCount, 2);
      expect(
        (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
        equals(_pngB),
      );
    });

    testWidgets('通道返回 null 或抛 MissingPluginException 时降级至 TimeCardPreview 并标记就绪',
        (tester) async {
      final ready = ValueNotifier<bool>(false);
      await tester.pumpWidget(
        _wrap(
          NativeTimeWidgetPreview(
            slotKey: 'test_fallback',
            entry: _sampleEntry(),
            style: const TimeWidgetStyle(template: 'journal', skinId: 'paper'),
            linkedPoopers: [_samplePooper()],
            readyNotifier: ready,
            renderLoader: (_) async => throw MissingPluginException('no channel'),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.byType(TimeCardPreview), findsOneWidget);
      expect(ready.value, isTrue);
      ready.dispose();
    });

    testWidgets('跨午夜日期变化时不误命中旧日 LRU 缓存并重新渲染', (tester) async {
      var callCount = 0;
      var now = DateTime(2026, 12, 30, 23, 59);
      Future<Uint8List?> loader(TimeWidgetPreviewRequest req) async {
        callCount++;
        return callCount == 1 ? _pngA : _pngB;
      }

      final entry = _sampleEntry();
      await tester.pumpWidget(
        _wrap(
          NativeTimeWidgetPreview(
            slotKey: 'test_midnight',
            entry: entry,
            style: const TimeWidgetStyle(template: 'journal', skinId: 'paper'),
            linkedPoopers: [_samplePooper()],
            clock: () => now,
            renderLoader: loader,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(callCount, 1);

      // 模拟跨入次日
      now = DateTime(2026, 12, 31, 0, 1);
      await tester.pumpWidget(
        _wrap(
          NativeTimeWidgetPreview(
            slotKey: 'test_midnight',
            entry: entry,
            style: const TimeWidgetStyle(template: 'journal', skinId: 'paper'),
            linkedPoopers: [_samplePooper()],
            clock: () => now,
            renderLoader: loader,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(callCount, 2);
      expect(
        (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
        equals(_pngB),
      );
    });

    testWidgets('displayFormat 为 dh 时跨整点自动失效并重新渲染', (tester) async {
      var callCount = 0;
      var now = DateTime(2026, 12, 30, 11, 59);
      Future<Uint8List?> loader(TimeWidgetPreviewRequest req) async {
        callCount++;
        return callCount == 1 ? _pngA : _pngB;
      }

      final entry = _sampleEntry().copyWith(displayFormat: 'dh');
      await tester.pumpWidget(
        _wrap(
          NativeTimeWidgetPreview(
            slotKey: 'test_hourly',
            entry: entry,
            style: const TimeWidgetStyle(template: 'journal', skinId: 'paper'),
            linkedPoopers: [_samplePooper()],
            clock: () => now,
            renderLoader: loader,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(callCount, 1);

      // 跨入 12:00 必须刷新
      now = DateTime(2026, 12, 30, 12, 0);
      await tester.pumpWidget(
        _wrap(
          NativeTimeWidgetPreview(
            slotKey: 'test_hourly',
            entry: entry,
            style: const TimeWidgetStyle(template: 'journal', skinId: 'paper'),
            linkedPoopers: [_samplePooper()],
            clock: () => now,
            renderLoader: loader,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(callCount, 2);
    });

    testWidgets('NativePoopWidgetPreview 切换系统深浅色时自动失效重绘', (tester) async {
      var callCount = 0;
      Future<Uint8List?> loader({
        required String type,
        String? pooperId,
        required String slotKey,
        required double scale,
      }) async {
        callCount++;
        return callCount == 1 ? _pngA : _pngB;
      }

      Widget buildWithBrightness(Brightness brightness) => MaterialApp(
            theme: ThemeData.light()
                .copyWith(extensions: const [PoopTokens.light]),
            home: MediaQuery(
              data: MediaQueryData(platformBrightness: brightness),
              child: Scaffold(
                body: Center(
                  child: NativePoopWidgetPreview(
                    type: 'small',
                    width: 100,
                    height: 100,
                    fallbackAsset:
                        'assets/widget_previews/widget_preview_small.webp',
                    slotKey: 'test_poop_brightness',
                    clock: () => DateTime(2026, 12, 30),
                    renderLoader: loader,
                  ),
                ),
              ),
            ),
          );

      await tester.pumpWidget(buildWithBrightness(Brightness.light));
      await tester.pump();
      await tester.pump();
      expect(callCount, 1);

      await tester.pumpWidget(buildWithBrightness(Brightness.dark));
      await tester.pump();
      await tester.pump();
      expect(callCount, 2);
    });

    testWidgets('readyNotifier 绑定 ValueListenableBuilder 在 build 期零异常',
        (tester) async {
      final ready = ValueNotifier<bool>(false);
      await tester.pumpWidget(
        _wrap(
          ValueListenableBuilder<bool>(
            valueListenable: ready,
            builder: (context, isReady, child) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(isReady ? 'READY' : 'LOADING'),
                child!,
              ],
            ),
            child: NativeTimeWidgetPreview(
              slotKey: 'test_ready_build_safe',
              entry: _sampleEntry(),
              style: const TimeWidgetStyle(template: 'journal', skinId: 'paper'),
              linkedPoopers: [_samplePooper()],
              readyNotifier: ready,
              renderLoader: (_) async => _pngA,
            ),
          ),
        ),
      );
      await tester.pump();
      // clear() 现已同步驱逐 ImageCache 中的解码纹理，因此需给真实异步 PNG 解码留出完成时间
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(ready.value, isTrue);
      expect(find.text('READY'), findsOneWidget);
      ready.dispose();
    });

    testWidgets('readyToRender 为 false 时暂不发请求，转为 true 后仅发一次', (tester) async {
      var callCount = 0;
      final ready = ValueNotifier<bool>(false);
      Future<Uint8List?> loader(TimeWidgetPreviewRequest req) async {
        callCount++;
        return _pngA;
      }

      final entry = _sampleEntry();
      await tester.pumpWidget(
        _wrap(
          NativeTimeWidgetPreview(
            slotKey: 'test_ready_to_render',
            entry: entry,
            style: const TimeWidgetStyle(template: 'journal', skinId: 'paper'),
            linkedPoopers: [_samplePooper()],
            readyToRender: false,
            readyNotifier: ready,
            renderLoader: loader,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(callCount, 0);
      expect(ready.value, isFalse);

      await tester.pumpWidget(
        _wrap(
          NativeTimeWidgetPreview(
            slotKey: 'test_ready_to_render',
            entry: entry,
            style: const TimeWidgetStyle(template: 'journal', skinId: 'paper'),
            linkedPoopers: [_samplePooper()],
            readyToRender: true,
            readyNotifier: ready,
            renderLoader: loader,
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      await tester.pump();
      expect(callCount, 1);
      expect(ready.value, isTrue);
      ready.dispose();
    });

    testWidgets('路由推入动画进行中未命中缓存时暂缓渲染，动画结束后发起；命中缓存则 0ms 直出',
        (tester) async {
      var callCount = 0;
      Future<Uint8List?> loader(TimeWidgetPreviewRequest req) async {
        callCount++;
        return _pngA;
      }

      final entry = _sampleEntry();
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light()
              .copyWith(extensions: const [PoopTokens.light]),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).push(
                    PageRouteBuilder<void>(
                      transitionDuration: const Duration(milliseconds: 260),
                      pageBuilder: (_, _, _) => Scaffold(
                        body: Center(
                          child: NativeTimeWidgetPreview(
                            slotKey: 'test_route_defer',
                            entry: entry,
                            style: const TimeWidgetStyle(
                              template: 'journal',
                              skinId: 'paper',
                            ),
                            linkedPoopers: [_samplePooper()],
                            clock: () => DateTime(2026, 12, 30),
                            renderLoader: loader,
                          ),
                        ),
                      ),
                    ),
                  ),
                  child: const Text('PushPreview'),
                ),
              ),
            ),
          ),
        ),
      );

      // 1. 首次冷进页（未命中缓存）：推入动画进行中不得发起原生渲染
      await tester.tap(find.text('PushPreview'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(callCount, 0);

      // 2. 推入动画结束后自动发起 1 次原生渲染
      await tester.pumpAndSettle();
      expect(callCount, 1);

      // 3. 返回后再次推入（已命中 LRU 缓存）：首帧即直接展示 Image，不再发起新 IPC
      Navigator.of(tester.element(find.byType(NativeTimeWidgetPreview))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('PushPreview'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(callCount, 1);
      expect(find.byType(Image), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('路由动画结束异步回调命中 LRU 缓存时也能正确触发重建显示 Image', (tester) async {
      var callCount = 0;
      Future<Uint8List?> loader(TimeWidgetPreviewRequest req) async {
        callCount++;
        return _pngA;
      }

      final entry = _sampleEntry();
      final showWarmer = ValueNotifier<bool>(false);
      addTearDown(showWarmer.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light()
              .copyWith(extensions: const [PoopTokens.light]),
          home: Builder(
            builder: (context) => Scaffold(
              body: Stack(
                children: [
                  Center(
                    child: ElevatedButton(
                      onPressed: () => Navigator.of(context).push(
                        PageRouteBuilder<void>(
                          transitionDuration: const Duration(milliseconds: 260),
                          pageBuilder: (_, _, _) => Scaffold(
                            body: Center(
                              child: NativeTimeWidgetPreview(
                                slotKey: 'test_async_cache_hit',
                                entry: entry,
                                style: const TimeWidgetStyle(
                                  template: 'journal',
                                  skinId: 'paper',
                                ),
                                linkedPoopers: [_samplePooper()],
                                clock: () => DateTime(2026, 12, 30),
                                renderLoader: loader,
                              ),
                            ),
                          ),
                        ),
                      ),
                      child: const Text('PushAsyncCache'),
                    ),
                  ),
                  ValueListenableBuilder<bool>(
                    valueListenable: showWarmer,
                    builder: (_, visible, _) => visible
                        ? NativeTimeWidgetPreview(
                            slotKey: 'test_async_cache_warmer',
                            entry: entry,
                            style: const TimeWidgetStyle(
                              template: 'journal',
                              skinId: 'paper',
                            ),
                            linkedPoopers: [_samplePooper()],
                            clock: () => DateTime(2026, 12, 30),
                            deferDuringRouteTransition: false,
                            renderLoader: loader,
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      // 1. 缓存为空时推入路由：目标组件因路由推入动画挂起
      await tester.tap(find.text('PushAsyncCache'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(callCount, 0);

      // 2. 在推入动画尚未结束时，由底页同款预热组件填满同一缓存键
      showWarmer.value = true;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(callCount, 1);

      // 3. 推入动画结束回调命中 LRU 缓存：不得再发第 2 次 IPC，且目标页面必须重建出 Image
      await tester.pumpAndSettle();
      expect(callCount, 1);
      final targetPreview = find.byWidgetPredicate(
        (w) =>
            w is NativeTimeWidgetPreview &&
            w.slotKey == 'test_async_cache_hit',
      );
      expect(
        find.descendant(of: targetPreview, matching: find.byType(Image)),
        findsOneWidget,
      );
    });
  });
}
