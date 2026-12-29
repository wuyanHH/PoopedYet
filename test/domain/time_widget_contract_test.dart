import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/data/database.dart';
import 'package:pooped_yet/src/domain/time_entry_calculator.dart';

void main() {
  group('时光手帐小组件单一真理源契约', () {
    test('日子类型与合法模板映射严格隔离且支持一日多视', () {
      expect(allowedTemplatesForKind('event'), ['love', 'journal', 'milestone']);
      expect(allowedTemplatesForKind('milestone'), ['milestone', 'journal']);
      expect(allowedTemplatesForKind('meeting'), ['ticket']);

      expect(allowedKindsForTemplate('love'), ['event']);
      expect(allowedKindsForTemplate('milestone'), ['event', 'milestone']);
      expect(allowedKindsForTemplate('ticket'), ['meeting']);
      expect(allowedKindsForTemplate('journal'), ['event', 'milestone']);

      expect(supportsTargetDaysOverrideForTemplate('milestone'), isTrue);
      expect(supportsTargetDaysOverrideForTemplate('love'), isFalse);
      expect(supportsTargetDaysOverrideForTemplate('journal'), isFalse);
      expect(supportsTargetDaysOverrideForTemplate('ticket'), isFalse);
    });

    test('交通票根专属皮肤严禁出现在非票根模板', () {
      for (final tpl in ['love', 'journal', 'milestone']) {
        final skins = allowedSkinsForTemplate(tpl);
        expect(skins.contains('ticket_modern'), isFalse, reason: '$tpl 不应包含新式蓝票');
        expect(skins.contains('ticket_vintage'), isFalse, reason: '$tpl 不应包含老式红票');
        expect(skins.contains('ticket_boarding'), isFalse, reason: '$tpl 不应包含航空机票');
      }
      final ticketSkins = allowedSkinsForTemplate('ticket');
      expect(ticketSkins.contains('ticket_modern'), isTrue);
      expect(ticketSkins.contains('ticket_vintage'), isTrue);
      expect(ticketSkins.contains('ticket_boarding'), isTrue);
    });

    test('四大新增专属主题（情书/黑胶/撕页日历/机械里程表）严格按模板隔离且合法保留', () {
      expect(allowedSkinsForTemplate('love'), containsAll(['love_letter', 'love_vinyl']));
      expect(allowedSkinsForTemplate('love'), isNot(contains('journal_calendar')));
      expect(allowedSkinsForTemplate('love'), isNot(contains('milestone_odometer')));

      expect(allowedSkinsForTemplate('journal'), contains('journal_calendar'));
      expect(allowedSkinsForTemplate('journal'), isNot(contains('love_letter')));
      expect(allowedSkinsForTemplate('journal'), isNot(contains('milestone_odometer')));

      expect(allowedSkinsForTemplate('milestone'), contains('milestone_odometer'));
      expect(allowedSkinsForTemplate('milestone'), isNot(contains('love_vinyl')));
      expect(allowedSkinsForTemplate('milestone'), isNot(contains('journal_calendar')));

      expect(allowedSkinsForTemplate('ticket'), isNot(contains('love_letter')));
      expect(allowedSkinsForTemplate('ticket'), isNot(contains('journal_calendar')));
      expect(allowedSkinsForTemplate('ticket'), isNot(contains('milestone_odometer')));

      final kept = normalizeTimeWidgetStyle(
        kind: 'event',
        style: const TimeWidgetStyle(template: 'love', skinId: 'love_letter'),
      );
      expect(kept.skinId, 'love_letter');

      final fallback = normalizeTimeWidgetStyle(
        kind: 'milestone',
        style: const TimeWidgetStyle(template: 'milestone', skinId: 'love_vinyl'),
      );
      expect(fallback.skinId, 'follow_app');
    });

    test('normalizeTimeWidgetStyle 自动清洗历史脏模板与跨模板皮肤且保留扩展字段', () {
      const dirtyEvent = TimeWidgetStyle(
        template: 'ticket',
        skinId: 'ticket_modern',
        scrimOpacity: 0.6,
        extras: TimeEntryExtras(note: '周年纪念'),
      );
      final fixedEvent = normalizeTimeWidgetStyle(
        kind: 'event',
        style: dirtyEvent,
        memberCount: 2,
      );
      expect(fixedEvent.template, 'love');
      expect(fixedEvent.skinId, 'follow_app');
      expect(fixedEvent.extras.note, '周年纪念');
      expect(fixedEvent.scrimOpacity, 0.6);

      const dirtyMeeting = TimeWidgetStyle(
        template: 'milestone',
        skinId: 'paper',
      );
      final fixedMeeting = normalizeTimeWidgetStyle(
        kind: 'meeting',
        style: dirtyMeeting,
      );
      expect(fixedMeeting.template, 'ticket');
      expect(fixedMeeting.skinId, 'paper');

      const invalidSkinMeeting = TimeWidgetStyle(
        template: 'ticket',
        skinId: 'unknown_skin',
      );
      final fixedSkin = normalizeTimeWidgetStyle(
        kind: 'meeting',
        style: invalidSkinMeeting,
      );
      expect(fixedSkin.skinId, 'ticket_modern');
    });

    test('展示格式覆盖仅在 love 与 journal 生效', () {
      expect(supportsDisplayFormatForTemplate('love'), isTrue);
      expect(supportsDisplayFormatForTemplate('journal'), isTrue);
      expect(supportsDisplayFormatForTemplate('milestone'), isFalse);
      expect(supportsDisplayFormatForTemplate('ticket'), isFalse);
    });

    test('过去正数 event 计算阶梯里程碑进度与达成日', () {
      final now = DateTime(2026, 12, 29);
      final entry = TimeEntry(
        id: 'e1',
        title: '在一起',
        kind: 'event',
        calendarType: 'solar',
        anchorDate: '2026-04-13',
        lunarIsLeap: false,
        repeatRule: 'none',
        includeStartDay: true,
        displayFormat: 'ymd',
        isPinned: true,
        sortOrder: 0,
        createdAt: now,
        updatedAtMs: now.millisecondsSinceEpoch,
      );
      final comp = computeTimeEntry(entry, now: now);
      expect(comp.direction, TimeDirection.past);
      expect(comp.primaryDays, 261);
      expect(comp.nextMilestoneTarget, 300);
      expect(comp.nextMilestoneLeft, 39);
      expect(comp.nextMilestoneDate, DateTime(2027, 2, 6));
      expect(comp.nextMilestoneProgress, closeTo(0.61, 0.001));
    });

    test('见面记录三态按钮文案符合语义', () {
      const todayComp = TimeEntryComputation(
        direction: TimeDirection.today,
        primaryDays: 0,
        directionLabel: '就是今天',
        years: 0,
        months: 0,
        days: 0,
      );
      expect(meetingActionLabel(todayComp), '今天见面啦');

      final futureComp = TimeEntryComputation(
        direction: TimeDirection.future,
        primaryDays: 5,
        directionLabel: '距离重逢',
        years: 0,
        months: 0,
        days: 5,
        targetDate: DateTime(2027, 1, 3),
      );
      expect(meetingActionLabel(futureComp), '见面打卡');

      const pastComp = TimeEntryComputation(
        direction: TimeDirection.past,
        primaryDays: 12,
        directionLabel: '上次见面已',
        years: 0,
        months: 0,
        days: 12,
      );
      expect(meetingActionLabel(pastComp), '约下次见面');
    });

    test('一日多视：农历生日 event 支持计算显式 10000 天、小组件独立 30000 天与自动阶梯', () {
      final now = DateTime(2026, 12, 29);
      final birthday = TimeEntry(
        id: 'b1',
        title: '我的生日',
        kind: 'event',
        calendarType: 'lunar',
        anchorDate: '2001-01-15',
        lunarYear: 2000,
        lunarMonth: 12,
        lunarDay: 21,
        lunarIsLeap: false,
        repeatRule: 'yearly',
        includeStartDay: true,
        targetDays: 10000,
        displayFormat: 'days',
        isPinned: false,
        sortOrder: 0,
        createdAt: now,
        updatedAtMs: now.millisecondsSinceEpoch,
      );

      // 1) 显式 targetDays: 10000
      final ms10k = computeMilestoneView(birthday, now: now);
      expect(ms10k.nextMilestoneTarget, 10000);
      expect(ms10k.targetDate, DateTime(2028, 6, 1));
      expect(ms10k.direction, TimeDirection.future);

      // 2) 小组件实例独立覆写 targetDaysOverride: 30000
      final ms30k = computeMilestoneView(
        birthday,
        now: now,
        targetDaysOverride: 30000,
      );
      expect(ms30k.nextMilestoneTarget, 30000);
      expect(ms30k.targetDate, addCivilDays(DateTime(2001, 1, 15), 29999));

      // 3) 未设置 targetDays 的普通 event 自动选取下一个阶梯里程碑
      final autoBirthday = birthday.copyWith(targetDays: const Value(null));
      final elapsed = civilDaysBetween(DateTime(2001, 1, 15), now) + 1;
      expect(elapsed, greaterThan(5000));
      expect(elapsed, lessThan(10000));
      expect(resolveMilestoneTargetDays(autoBirthday, now: now), 10000);
    });

    test('双尺寸原图裁剪矩形序列化、越界夹取与旧数据向后兼容', () {
      const style = TimeWidgetStyle(
        template: 'love',
        skinId: 'photo',
        bgMediaHash: 'abc123',
        bgCropRect: [0.1, 0.2, 0.9, 0.7],
        bgCropRectSquare: [0.2, 0.1, 0.8, 0.9],
        scrimOpacity: 0.5,
      );
      final roundTrip = TimeWidgetStyle.parse(style.toJsonString());
      expect(roundTrip.bgCropRect, [0.1, 0.2, 0.9, 0.7]);
      expect(roundTrip.bgCropRectSquare, [0.2, 0.1, 0.8, 0.9]);
      expect(roundTrip.bgMediaHash, 'abc123');
      expect(roundTrip.scrimOpacity, 0.5);

      // clearBgCropRectSquare 独立清除方卡裁剪不影响宽卡
      final cleared = roundTrip.copyWith(clearBgCropRectSquare: true);
      expect(cleared.bgCropRect, [0.1, 0.2, 0.9, 0.7]);
      expect(cleared.bgCropRectSquare, isNull);

      // 旧版本 JSON 不含 bgCropRectSquare 时正常解析且不抛异常
      final legacy = TimeWidgetStyle.parse(
        '{"template":"love","skinId":"photo","bgCropRect":[0.0,0.15,1.0,0.65]}',
      );
      expect(legacy.bgCropRect, [0.0, 0.15, 1.0, 0.65]);
      expect(legacy.bgCropRectSquare, isNull);

      // 越界坐标自动 clamp 至 [0.0, 1.0]
      final clamped = TimeWidgetStyle.parse(
        '{"template":"journal","skinId":"photo","bgCropRectSquare":[-0.5,0.2,1.8,0.9]}',
      );
      expect(clamped.bgCropRectSquare, [0.0, 0.2, 1.0, 0.9]);
    });
  });
}
