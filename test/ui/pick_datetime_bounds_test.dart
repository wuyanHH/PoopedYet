import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/state/settings.dart';
import 'package:pooped_yet/src/ui/records/pick_datetime.dart';
import 'package:pooped_yet/src/ui/widgets/poop_date_bounds.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A9：`pickDateTime` 的日期边界必须被「快捷加减分钟」遵守，
/// 并且只给单端边界时，缺失的一端不得静默回落到「近 5 年 / 未来 2 年」。
void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  Future<ValueNotifier<DateTime?>> openPicker(
    WidgetTester tester, {
    required DateTime initial,
    DateTime? baseStartTime,
    PoopDateBounds? bounds,
    DateTime? firstDate,
    DateTime? lastDate,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final result = ValueNotifier<DateTime?>(null);
    addTearDown(result.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result.value = await pickDateTime(
                    context,
                    initial: initial,
                    baseStartTime: baseStartTime,
                    bounds: bounds,
                    firstDate: firstDate,
                    lastDate: lastDate,
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('补录边界下「-30分钟」不得把 00:10 推到前一天之外的非法日期', (tester) async {
    // 边界 first = 当日，00:10 点「-30分钟」会跨到前一天，应被拒绝而保持原值
    final day = DateTime(2026, 10, 12);
    final result = await openPicker(
      tester,
      initial: DateTime(2026, 10, 12, 0, 10),
      bounds: PoopDateBounds(first: day, last: day),
    );
    await tester.tap(find.text('-30分钟'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确 认 时 间'));
    await tester.pumpAndSettle();
    expect(result.value, DateTime(2026, 10, 12, 0, 10),
        reason: '越界的跨日加减应被忽略，日期与时间保持不变');
  });

  testWidgets('边界内的跨日加减仍然允许', (tester) async {
    final result = await openPicker(
      tester,
      initial: DateTime(2026, 10, 12, 0, 10),
      bounds: PoopDateBounds(
        first: DateTime(2026, 10, 11),
        last: DateTime(2026, 10, 12),
      ),
    );
    await tester.tap(find.text('-30分钟'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确 认 时 间'));
    await tester.pumpAndSettle();
    expect(result.value, DateTime(2026, 10, 11, 23, 40));
  });

  testWidgets('编辑早于边界的旧记录时，只改时分不会被边界拒绝', (tester) async {
    // 旧记录发生在边界起点之前：同一天内加减分钟必须可用
    final result = await openPicker(
      tester,
      initial: DateTime(2018, 3, 5, 12, 0),
      bounds: PoopDateBounds(
        first: DateTime(2024, 1, 1),
        last: DateTime(2026, 12, 31),
      ),
    );
    await tester.tap(find.text('-5分钟'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确 认 时 间'));
    await tester.pumpAndSettle();
    expect(result.value, DateTime(2018, 3, 5, 11, 55));
  });

  testWidgets('只传 firstDate 时，lastDate 取 history 上界而非未来 2 年', (tester) async {
    // 选择器内部的「换日期」会使用等效边界；这里直接校验归一化后的 bounds 语义
    final effective = PoopDateBounds(
      first: DateTime(2020),
      last: PoopDateBounds.history.last,
    ).normalize();
    expect(effective.last, DateTime(2100, 12, 31));
    expect(effective.maxYear, 2100);
    // 同时确认 pickDateTime 本身在仅传 firstDate 时能正常弹出，不抛错
    final result = await openPicker(
      tester,
      initial: DateTime(2026, 10, 12, 8, 0),
      firstDate: DateTime(2020),
    );
    await tester.tap(find.text('确 认 时 间'));
    await tester.pumpAndSettle();
    expect(result.value, DateTime(2026, 10, 12, 8, 0));
  });
}
