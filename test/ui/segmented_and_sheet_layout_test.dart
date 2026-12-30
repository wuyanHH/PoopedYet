import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/theme/tokens.dart';
import 'package:pooped_yet/src/ui/widgets/settings_widgets.dart';
import 'package:pooped_yet/src/ui/widgets/sheet_shell.dart';

/// 回归测试：
/// 1. `SettingsSegmented` 在极窄容器与系统大字号下严禁溢出；
/// 2. `SheetShell` 在全面屏底部安全区下仅保留紧凑小白条间距（+4dp）。
void main() {
  Widget wrapApp(
    Widget child, {
    EdgeInsets padding = EdgeInsets.zero,
    TextScaler textScaler = TextScaler.noScaling,
  }) {
    return MaterialApp(
      theme: ThemeData(extensions: const [PoopTokens.light]),
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(390, 844),
          padding: padding,
          textScaler: textScaler,
        ),
        child: Scaffold(body: child),
      ),
    );
  }

  group('SettingsSegmented 防溢出回归', () {
    testWidgets('窄容器 + 1.35x 大字号下 expanded=false 自动切换等宽且无溢出', (tester) async {
      var selected = 'wide';
      await tester.pumpWidget(
        wrapApp(
          Center(
            child: SizedBox(
              width: 320,
              child: SettingsSegmented<String>(
                expanded: false,
                options: const [
                  ('4×2 宽幅', 'wide'),
                  ('2×2 方卡', 'square'),
                  ('4×4 大卡', 'large'),
                ],
                value: selected,
                onChanged: (v) => selected = v,
              ),
            ),
          ),
          textScaler: const TextScaler.linear(1.35),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final segRect = tester.getRect(find.byType(SettingsSegmented<String>));
      expect(segRect.width, lessThanOrEqualTo(320.0));
      for (final label in ['4×2 宽幅', '2×2 方卡', '4×4 大卡']) {
        final textRect = tester.getRect(find.text(label));
        expect(textRect.left, greaterThanOrEqualTo(segRect.left - 0.5));
        expect(textRect.right, lessThanOrEqualTo(segRect.right + 0.5));
      }
    });

    testWidgets('窄容器 + 1.35x 大字号下 expanded=true 等宽且无溢出', (tester) async {
      var selected = 'wide';
      await tester.pumpWidget(
        wrapApp(
          Center(
            child: SizedBox(
              width: 280,
              child: SettingsSegmented<String>(
                expanded: true,
                itemHeight: 30,
                options: const [
                  ('4×2 宽幅', 'wide'),
                  ('2×2 方卡', 'square'),
                  ('4×4 大卡', 'large'),
                ],
                value: selected,
                onChanged: (v) => selected = v,
              ),
            ),
          ),
          textScaler: const TextScaler.linear(1.35),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final segRect = tester.getRect(find.byType(SettingsSegmented<String>));
      expect(segRect.width, closeTo(280.0, 0.5));
      for (final label in ['4×2 宽幅', '2×2 方卡', '4×4 大卡']) {
        final textRect = tester.getRect(find.text(label));
        expect(textRect.left, greaterThanOrEqualTo(segRect.left - 0.5));
        expect(textRect.right, lessThanOrEqualTo(segRect.right + 0.5));
      }
    });

    testWidgets('明细状态 4 项白玉分段胶囊在 320dp + 1.35x 字号下无溢出', (tester) async {
      await tester.pumpWidget(
        wrapApp(
          Center(
            child: SizedBox(
              width: 320,
              child: SettingsSegmented<String>(
                tone: SettingsSegmentedTone.surface,
                expanded: true,
                itemHeight: 30,
                options: const [
                  ('全部', 'all'),
                  ('已完成', 'done'),
                  ('进行中', 'ongoing'),
                  ('未记结束', 'endUnknown'),
                ],
                value: 'all',
                onChanged: (_) {},
              ),
            ),
          ),
          textScaler: const TextScaler.linear(1.35),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final segRect = tester.getRect(find.byType(SettingsSegmented<String>));
      for (final label in ['全部', '已完成', '进行中', '未记结束']) {
        final textRect = tester.getRect(find.text(label));
        expect(textRect.left, greaterThanOrEqualTo(segRect.left - 0.5));
        expect(textRect.right, lessThanOrEqualTo(segRect.right + 0.5));
      }
    });

    testWidgets('时光手帐 4 项带计数白玉分段胶囊在 320dp + 1.35x 字号下无溢出', (tester) async {
      await tester.pumpWidget(
        wrapApp(
          Center(
            child: SizedBox(
              width: 320,
              child: SettingsSegmented<int>(
                tone: SettingsSegmentedTone.surface,
                expanded: true,
                itemHeight: 30,
                options: const [
                  ('全部 12', 0),
                  ('重要日子 6', 1),
                  ('第N天 3', 2),
                  ('见面 3', 3),
                ],
                value: 0,
                onChanged: (_) {},
              ),
            ),
          ),
          textScaler: const TextScaler.linear(1.35),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final segRect = tester.getRect(find.byType(SettingsSegmented<int>));
      for (final label in ['全部 12', '重要日子 6', '第N天 3', '见面 3']) {
        final textRect = tester.getRect(find.text(label));
        expect(textRect.left, greaterThanOrEqualTo(segRect.left - 0.5));
        expect(textRect.right, lessThanOrEqualTo(segRect.right + 0.5));
      }
    });
  });

  group('SheetShell 小白条安全区紧凑留白回归', () {
    testWidgets('有 bottomBar 时全面屏底部仅留 bottomPadding + 4dp', (tester) async {
      await tester.pumpWidget(
        wrapApp(
          const Align(
            alignment: Alignment.bottomCenter,
            child: SheetShell(
              title: '手动添加',
              bottomBar: SizedBox(
                key: ValueKey('sheet_action_btn'),
                height: 44,
              ),
              child: SizedBox(height: 60),
            ),
          ),
          padding: const EdgeInsets.only(bottom: 24),
        ),
      );
      await tester.pumpAndSettle();

      final shellRect = tester.getRect(find.byType(SheetShell));
      final btnRect = tester.getRect(find.byKey(const ValueKey('sheet_action_btn')));
      expect(shellRect.bottom - btnRect.bottom, closeTo(28.0, 0.5));
    });

    testWidgets('无 bottomBar 时全面屏底部仅留 bottomPadding + 4dp', (tester) async {
      await tester.pumpWidget(
        wrapApp(
          const Align(
            alignment: Alignment.bottomCenter,
            child: SheetShell(
              title: '选择成员',
              child: SizedBox(
                key: ValueKey('sheet_body'),
                height: 120,
              ),
            ),
          ),
          padding: const EdgeInsets.only(bottom: 24),
        ),
      );
      await tester.pumpAndSettle();

      final shellRect = tester.getRect(find.byType(SheetShell));
      final bodyRect = tester.getRect(find.byKey(const ValueKey('sheet_body')));
      expect(shellRect.bottom - bodyRect.bottom, closeTo(28.0, 0.5));
    });
  });
}
