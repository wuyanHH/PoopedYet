import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/ui/records/active_minute_ticker.dart';

void main() {
  testWidgets('hasActive 为 false 时不触发周期性重建', (tester) async {
    var buildCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: ActiveMinuteTicker(
          hasActive: false,
          builder: (_, _) {
            buildCount++;
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    expect(buildCount, 1);

    await tester.pump(const Duration(minutes: 2));
    expect(buildCount, 1);
  });

  testWidgets('hasActive 为 true 时跨越整分钟后自动触发局部刷新', (tester) async {
    var buildCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: ActiveMinuteTicker(
          hasActive: true,
          builder: (_, _) {
            buildCount++;
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    expect(buildCount, 1);

    // 等待超过一个整分钟间隔，确认定时器准时触发重建
    await tester.pump(const Duration(seconds: 61));
    expect(buildCount, greaterThanOrEqualTo(2));

    // 切换为 hasActive=false 后不再继续触发重建
    final countBeforeStop = buildCount;
    await tester.pumpWidget(
      MaterialApp(
        home: ActiveMinuteTicker(
          hasActive: false,
          builder: (_, _) {
            buildCount++;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(buildCount, countBeforeStop + 1);

    await tester.pump(const Duration(minutes: 2));
    expect(buildCount, countBeforeStop + 1);
  });
}
