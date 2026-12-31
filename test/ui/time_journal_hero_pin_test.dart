import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/data/database.dart';
import 'package:pooped_yet/src/domain/time_entry_calculator.dart';
import 'package:pooped_yet/src/providers.dart';
import 'package:pooped_yet/src/state/calendar_data.dart';
import 'package:pooped_yet/src/state/settings.dart';
import 'package:pooped_yet/src/state/time_journal.dart';
import 'package:pooped_yet/src/theme/tokens.dart';
import 'package:pooped_yet/src/ui/time_journal/time_entry_detail_page.dart';
import 'package:pooped_yet/src/ui/time_journal/time_entry_editor_sheet.dart';
import 'package:pooped_yet/src/ui/time_journal/time_journal_page.dart';
import 'package:pooped_yet/src/ui/widgets/native_widget_preview.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late AppDatabase db;
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  Future<String> insertEntry({
    required String id,
    required String title,
    String kind = 'event',
    bool isPinned = false,
    String template = 'journal',
    String skinId = 'paper',
  }) {
    final styleJson = TimeWidgetStyle(
      template: template,
      skinId: skinId,
    ).toJsonString();
    return db.upsertTimeEntry(
      TimeEntriesCompanion(
        id: Value(id),
        title: Value(title),
        kind: Value(kind),
        calendarType: const Value('solar'),
        anchorDate: const Value('2025-05-20'),
        lunarIsLeap: const Value(false),
        repeatRule: const Value('none'),
        includeStartDay: const Value(true),
        displayFormat: const Value('days'),
        isPinned: Value(isPinned),
        sortOrder: const Value(0),
        widgetStyleJson: Value(styleJson),
        createdAt: Value(DateTime(2026, 1, 1)),
      ),
    );
  }

  Widget wrapApp(Widget home) {
    return ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
        allPoopersProvider.overrideWith((ref) async => const <Pooper>[]),
        activePoopersProvider.overrideWith((ref) async => const <Pooper>[]),
      ],
      child: MaterialApp(
        theme: ThemeData.light().copyWith(extensions: const [PoopTokens.light]),
        home: home,
      ),
    );
  }

  Future<void> disposeWidgetTree(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
  }

  test('setTimeEntryPinned(id, true) 自动取消旧置顶并保证全局唯一主卡', () async {
    await insertEntry(id: 'e1', title: '纪念日 A', isPinned: true);
    await insertEntry(id: 'e2', title: '纪念日 B', isPinned: false);

    await db.setTimeEntryPinned('e2', true);

    final all = await db.getAllTimeEntries();
    final e1 = all.firstWhere((e) => e.id == 'e1');
    final e2 = all.firstWhere((e) => e.id == 'e2');
    expect(e1.isPinned, isFalse);
    expect(e2.isPinned, isTrue);

    final outbox = await db.select(db.syncOutbox).get();
    final ids = outbox.map((row) => row.entityId).toSet();
    expect(ids, containsAll(['e1', 'e2']));
  });

  testWidgets('TimeEntryEditorSheet 不再展示置顶开关，且删除已置顶主卡时明确提醒',
      (tester) async {
    await insertEntry(id: 'pinned_1', title: '恋爱周年', isPinned: true);
    final existing = (await db.getTimeEntryById('pinned_1'))!;

    await tester.pumpWidget(
      wrapApp(
        Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () =>
                  showTimeEntryEditorSheet(ctx, existing: existing),
              child: const Text('打开编辑'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开编辑'));
    await tester.pumpAndSettle();

    expect(find.text('置顶为「时光手帐」英雄卡'), findsNothing);

    await tester.tap(find.byTooltip('删除'));
    await tester.pumpAndSettle();

    expect(find.text('删除置顶主卡「恋爱周年」？'), findsOneWidget);
    expect(find.textContaining('顶部主卡'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(await db.getTimeEntryById('pinned_1'), isNotNull);

    await disposeWidgetTree(tester);
  });

  testWidgets('TimeEntryDetailPage 右上角图钉支持一键置顶与确认取消置顶', (tester) async {
    await insertEntry(id: 'd1', title: '我们的夏天', isPinned: false);

    await tester.pumpWidget(
      wrapApp(const TimeEntryDetailPage(entryId: 'd1')),
    );
    await tester.pumpAndSettle();

    // 未置顶：点击右上角图钉直接置顶
    expect(find.byTooltip('置顶为主卡'), findsOneWidget);
    await tester.tap(find.byTooltip('置顶为主卡'));
    await tester.pumpAndSettle();

    expect((await db.getTimeEntryById('d1'))!.isPinned, isTrue);
    expect(find.byTooltip('取消置顶主卡'), findsOneWidget);

    // 已置顶：点击图钉必须先弹确认框；取消后保持置顶
    await tester.tap(find.byTooltip('取消置顶主卡'));
    await tester.pumpAndSettle();
    expect(find.text('移除置顶主卡？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect((await db.getTimeEntryById('d1'))!.isPinned, isTrue);

    // 再次点击并确认移除
    await tester.tap(find.byTooltip('取消置顶主卡'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认移除'));
    await tester.pumpAndSettle();
    expect((await db.getTimeEntryById('d1'))!.isPinned, isFalse);

    await disposeWidgetTree(tester);
  });

  testWidgets('TimeJournalPage 置顶主卡还原设定主题样式，点击移除需二次确认', (tester) async {
    await insertEntry(
      id: 'hero_1',
      title: '日历倒数',
      isPinned: true,
      template: 'journal',
      skinId: 'rose',
    );

    await tester.pumpWidget(wrapApp(const TimeJournalPage()));
    await tester.pumpAndSettle();

    final previewFinder = find.byType(NativeTimeWidgetPreview);
    expect(previewFinder, findsOneWidget);
    final previewWidget =
        tester.widget<NativeTimeWidgetPreview>(previewFinder);
    expect(previewWidget.style.template, 'journal');
    expect(previewWidget.style.skinId, 'rose');

    // 点击移除主卡：先弹确认框，取消则保留
    await tester.tap(find.text('移除'));
    await tester.pumpAndSettle();
    expect(find.text('移除置顶主卡？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect((await db.getTimeEntryById('hero_1'))!.isPinned, isTrue);
    expect(find.byType(NativeTimeWidgetPreview), findsOneWidget);

    // 再次点击并确认移除
    await tester.tap(find.text('移除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认移除'));
    await tester.pumpAndSettle();
    expect((await db.getTimeEntryById('hero_1'))!.isPinned, isFalse);
    expect(find.byType(NativeTimeWidgetPreview), findsNothing);

    await disposeWidgetTree(tester);
  });

  testWidgets('情书邮戳宽卡作为置顶主卡渲染零溢出', (tester) async {
    await insertEntry(
      id: 'hero_letter',
      title: '情书纪念',
      isPinned: true,
      template: 'love',
      skinId: 'love_letter',
    );

    await tester.pumpWidget(wrapApp(const TimeJournalPage()));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final previewWidget =
        tester.widget<NativeTimeWidgetPreview>(find.byType(NativeTimeWidgetPreview));
    expect(previewWidget.style.template, 'love');
    expect(previewWidget.style.skinId, 'love_letter');

    await disposeWidgetTree(tester);
  });

  test('pinnedTimeEntryProvider 并发存在多条置顶时取 updatedAtMs 最新一条', () async {
    final now = DateTime(2026, 1, 1);
    final older = TimeEntry(
      id: 'p_old',
      title: '旧置顶',
      kind: 'event',
      calendarType: 'solar',
      anchorDate: '2025-01-01',
      lunarIsLeap: false,
      repeatRule: 'none',
      includeStartDay: true,
      displayFormat: 'days',
      isPinned: true,
      sortOrder: 0,
      createdAt: now,
      updatedAtMs: 1000,
    );
    final newer = older.copyWith(
      id: 'p_new',
      title: '新置顶',
      updatedAtMs: 2000,
    );

    final container = ProviderContainer(
      overrides: [
        timeEntriesProvider.overrideWith((ref) => Stream.value([older, newer])),
      ],
    );
    addTearDown(container.dispose);

    final sub = container.listen(timeEntriesProvider, (_, _) {});
    addTearDown(sub.close);

    await container.read(timeEntriesProvider.future);
    final picked = container.read(pinnedTimeEntryProvider);
    expect(picked?.id, 'p_new');
  });
}
