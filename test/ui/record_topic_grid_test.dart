import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/data/database.dart';
import 'package:pooped_yet/src/ui/records/record_form_widgets.dart';

/// 便便感受主题网格（内联折叠/展开）交互测试。
void main() {
  List<NoteTemplate> makeTemplates(int count) {
    final baseTime = DateTime(2026, 12, 7, 8, 0);
    return List.generate(
      count,
      (i) => NoteTemplate(
        id: 'tpl_$i',
        content: '感受${i + 1}',
        useCount: 0,
        sortOrder: i,
        createdAt: baseTime,
        updatedAtMs: baseTime.millisecondsSinceEpoch,
      ),
    );
  }

  Future<void> pumpGrid(
    WidgetTester tester, {
    required List<NoteTemplate> templates,
    Set<String> selected = const {},
    bool pinSelectedToTop = false,
    int collapseThreshold = 7,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: RecordTopicGrid(
              templates: templates,
              selectedContents: selected,
              pinSelectedToTop: pinSelectedToTop,
              collapseThreshold: collapseThreshold,
              onToggleTag: (_) async {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('多于阈值仅 1 项时不折叠，避免多余展开开关', (tester) async {
    await pumpGrid(tester, templates: makeTemplates(8), collapseThreshold: 7);

    for (var i = 1; i <= 8; i++) {
      expect(find.text('感受$i'), findsOneWidget);
    }
    expect(find.textContaining('更多'), findsNothing);
    expect(find.text('收起'), findsNothing);
  });

  testWidgets('超过阈值+1项时展示内联更多胶囊，点击平滑展开与收起', (tester) async {
    await pumpGrid(tester, templates: makeTemplates(11), collapseThreshold: 7);

    // 默认展示前 7 项 + 内联「更多 (4)」
    for (var i = 1; i <= 7; i++) {
      expect(find.text('感受$i'), findsOneWidget);
    }
    for (var i = 8; i <= 11; i++) {
      expect(find.text('感受$i'), findsNothing);
    }
    expect(find.text('更多 (4)'), findsOneWidget);

    // 点击「更多 (4)」展开全部 11 项，开关变为「收起」
    await tester.tap(find.text('更多 (4)'));
    await tester.pumpAndSettle();

    for (var i = 1; i <= 11; i++) {
      expect(find.text('感受$i'), findsOneWidget);
    }
    expect(find.text('更多 (4)'), findsNothing);
    expect(find.text('收起'), findsOneWidget);

    // 再次点击「收起」还原紧凑折叠状态
    await tester.tap(find.text('收起'));
    await tester.pumpAndSettle();

    expect(find.text('感受8'), findsNothing);
    expect(find.text('更多 (4)'), findsOneWidget);
  });

  testWidgets('不置顶模式下，位于阈值之后的已选标签在折叠态依然保持可见', (tester) async {
    await pumpGrid(
      tester,
      templates: makeTemplates(11),
      selected: const {'感受10'},
      pinSelectedToTop: false,
      collapseThreshold: 7,
    );

    expect(find.text('感受10'), findsOneWidget);
    expect(find.text('感受8'), findsNothing);
    expect(find.text('更多 (3)'), findsOneWidget);
  });
}
