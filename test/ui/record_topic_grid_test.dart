import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/data/database.dart';
import 'package:pooped_yet/src/ui/records/record_form_widgets.dart';

/// 便便感受标签区（方案 A：干净标题行 + 第 2 行/末行最右端绝对贴边小圆箭头）交互测试。
void main() {
  List<NoteTemplate> makeTemplates(List<String> labels, {List<String>? ids}) {
    final baseTime = DateTime(2026, 12, 7, 8, 0);
    return List.generate(
      labels.length,
      (i) => NoteTemplate(
        id: ids != null ? ids[i] : 'tpl_$i',
        content: labels[i],
        useCount: 0,
        sortOrder: i,
        createdAt: baseTime,
        updatedAtMs: baseTime.millisecondsSinceEpoch,
      ),
    );
  }

  Future<void> pumpSection(
    WidgetTester tester, {
    required List<NoteTemplate> templates,
    Set<String> selected = const {},
    double width = 360,
    double textScale = 1.0,
    int maxCollapsedRows = 2,
    VoidCallback? onAddTopic,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                child: RecordTopicSection(
                  title: '便便感受',
                  subtitle: '轻点切换',
                  templates: templates,
                  selectedContents: selected,
                  maxCollapsedRows: maxCollapsedRows,
                  onAddTopic: onAddTopic ?? () {},
                  onToggleTag: (_) async {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('2 行内放得下全部标签时不显示小圆展开箭头', (tester) async {
    final labels = ['拉', '畅', '干', '稳'];
    await pumpSection(tester, templates: makeTemplates(labels), width: 360);

    for (final label in labels) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('topicExpandToggle')), findsNothing);
    expect(find.text('自定义'), findsOneWidget);
  });

  testWidgets('超过 2 行时严格排满 2 行，小圆箭头绝对贴死最右端且不遮挡标签', (tester) async {
    final labels = [
      '拉肚子',
      '很顺畅',
      '有点干',
      '带薪摸鱼',
      '玩手机',
      '吃了火龙果',
      '昨晚吃辣了',
      '吃辣了',
      '肚子有点痛',
      '没拉出来',
      '带薪拉屎',
    ];
    await pumpSection(tester, templates: makeTemplates(labels), width: 360);

    final toggleFinder = find.byKey(const ValueKey('topicExpandToggle'));
    expect(toggleFinder, findsOneWidget);
    final btnRect = tester.getRect(toggleFinder);

    // 标题行保持干净，不再出现「展开(...)」文字胶囊
    expect(find.textContaining('展开('), findsNothing);
    // 小圆箭头必须绝对贴死最右边缘
    expect((btnRect.right - 360.0).abs(), lessThanOrEqualTo(1.0));

    // 所有可见标签的垂直 top 坐标去重后严格为 2 行，且同行标签不与按钮重叠
    final topYs = <double>{};
    for (final label in labels) {
      final f = find.text(label);
      if (f.evaluate().isNotEmpty) {
        final chipFinder = find.ancestor(
          of: f,
          matching: find.byType(RecordTopicChip),
        );
        final chipRect = tester.getRect(chipFinder);
        topYs.add(chipRect.top.roundToDouble());
        if ((chipRect.center.dy - btnRect.center.dy).abs() < 12) {
          expect(chipRect.right, lessThanOrEqualTo(btnRect.left),
              reason: '标签「$label」不应与最右端展开小圆箭头重叠');
        }
      }
    }
    expect(topYs.length, 2, reason: '折叠态应严格排满 2 行，零额外占行');

    // 点击展开显示全部 11 项，收起小圆箭头依然贴死最右边缘
    await tester.tap(toggleFinder);
    await tester.pumpAndSettle();

    for (final label in labels) {
      expect(find.text(label), findsOneWidget);
    }
    final expandedBtnRect = tester.getRect(toggleFinder);
    expect((expandedBtnRect.right - 360.0).abs(), lessThanOrEqualTo(1.0));

    // 再次点击收起恢复 2 行折叠态
    await tester.tap(toggleFinder);
    await tester.pumpAndSettle();
    expect(find.text('带薪拉屎'), findsNothing);
  });

  testWidgets('320dp 窄屏 + 1.5x 大字号下标题行与标签流零溢出', (tester) async {
    final labels = [
      '拉肚子',
      '很顺畅',
      '有点干',
      '带薪摸鱼',
      '玩手机',
      '吃了火龙果',
      '昨晚吃辣了',
    ];
    await pumpSection(
      tester,
      templates: makeTemplates(labels),
      width: 320,
      textScale: 1.5,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('会话期顺序锁定：外部顺序变化时标签不乱跳，新增标签正常追加', (tester) async {
    final labels = ['标签A', '标签B', '标签C'];
    final ids = ['id_a', 'id_b', 'id_c'];
    await pumpSection(
      tester,
      templates: makeTemplates(labels, ids: ids),
      width: 360,
    );

    final rectABefore = tester.getRect(find.text('标签A'));
    final rectCBefore = tester.getRect(find.text('标签C'));

    // 模拟详情页点选后外部按使用量倒序重排并新增一条标签D
    await pumpSection(
      tester,
      templates: makeTemplates(
        ['标签C', '标签B', '标签A', '标签D'],
        ids: ['id_c', 'id_b', 'id_a', 'id_d'],
      ),
      width: 360,
    );

    expect(tester.getRect(find.text('标签A')).left, rectABefore.left);
    expect(tester.getRect(find.text('标签C')).left, rectCBefore.left);
    expect(find.text('标签D'), findsOneWidget);
  });

  testWidgets('隐藏区内的已选标签在折叠态依然保持可见', (tester) async {
    final labels = [
      '拉肚子',
      '很顺畅',
      '有点干',
      '带薪摸鱼',
      '玩手机',
      '吃了火龙果',
      '昨晚吃辣了',
      '吃辣了',
      '肚子有点痛',
      '没拉出来',
      '带薪拉屎',
    ];
    await pumpSection(
      tester,
      templates: makeTemplates(labels),
      selected: const {'带薪拉屎'},
      width: 360,
    );

    expect(find.text('带薪拉屎'), findsOneWidget);
    expect(find.byKey(const ValueKey('topicExpandToggle')), findsOneWidget);
  });
}
