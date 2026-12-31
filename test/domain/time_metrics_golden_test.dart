import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/data/database.dart';
import 'package:pooped_yet/src/domain/time_entry_calculator.dart';

/// 跨端 Golden 向量契约测试：
/// 读取 `test/fixtures/time_metrics_golden.json`，确保 Dart 侧计算口径与 Kotlin `TimeLiveMetrics` 100% 一致。
void main() {
  test('time_metrics_golden.json 全量向量与 Dart 计算结果严格一致', () {
    final raw = File('test/fixtures/time_metrics_golden.json').readAsStringSync();
    final json = jsonDecode(raw) as Map<String, dynamic>;
    final cases = (json['cases'] as List).cast<Map<String, dynamic>>();
    expect(cases, isNotEmpty);

    for (final c in cases) {
      final name = c['name'] as String;
      final todayParts = (c['today'] as String).split('-').map(int.parse).toList();
      final now = DateTime(todayParts[0], todayParts[1], todayParts[2]);
      final slotTemplate = c['slotTemplate'] as String;
      final override = (c['targetDaysOverride'] as num?)?.toInt() ?? 0;
      final eMap = c['entry'] as Map<String, dynamic>;
      final exp = c['expect'] as Map<String, dynamic>;

      final entry = TimeEntry(
        id: eMap['id'] as String,
        title: name,
        kind: eMap['kind'] as String,
        calendarType: 'solar',
        anchorDate: eMap['anchorDate'] as String,
        lunarIsLeap: false,
        repeatRule: (eMap['repeatRule'] as String?) ?? 'none',
        includeStartDay: eMap['includeStartDay'] != false,
        targetDays: (eMap['targetDays'] as num?)?.toInt(),
        autoMilestonesJson: eMap['autoMilestonesJson'] as String?,
        lastMetDate: eMap['lastMetDate'] as String?,
        nextMeetDate: (eMap['nextMeetDate'] as String?)?.isNotEmpty == true
            ? eMap['nextMeetDate'] as String
            : null,
        displayFormat: 'days',
        isPinned: false,
        sortOrder: 0,
        createdAt: now,
        updatedAtMs: now.millisecondsSinceEpoch,
      );

      final comp = slotTemplate == 'milestone' || entry.kind == 'milestone'
          ? computeMilestoneView(
              entry,
              now: now,
              targetDaysOverride: override > 0 ? override : null,
            )
          : computeTimeEntry(entry, now: now);

      expect(comp.primaryDays, exp['primaryDays'], reason: '$name.primaryDays');
      expect(comp.directionLabel, exp['directionLabel'], reason: '$name.directionLabel');

      if (exp.containsKey('ymdText')) {
        expect(formatYmdText(comp), exp['ymdText'], reason: '$name.ymdText');
      }
      if (exp.containsKey('targetDate')) {
        expect(
          comp.targetDate != null ? formatIsoDate(comp.targetDate!) : '',
          exp['targetDate'],
          reason: '$name.targetDate',
        );
      }
      if (exp.containsKey('nextMilestoneTarget')) {
        expect(
          comp.nextMilestoneTarget ?? 0,
          exp['nextMilestoneTarget'],
          reason: '$name.nextMilestoneTarget',
        );
      }
      if (exp.containsKey('nextMilestoneLeft')) {
        expect(
          comp.nextMilestoneLeft ?? 0,
          exp['nextMilestoneLeft'],
          reason: '$name.nextMilestoneLeft',
        );
      }
      if (exp.containsKey('nextMilestoneDate')) {
        expect(
          comp.nextMilestoneDate != null
              ? formatIsoDate(comp.nextMilestoneDate!)
              : '',
          exp['nextMilestoneDate'],
          reason: '$name.nextMilestoneDate',
        );
      }
      if (exp.containsKey('nextMilestoneProgress')) {
        final expectedProg = (exp['nextMilestoneProgress'] as num).toDouble();
        expect(
          comp.nextMilestoneProgress ?? 0.0,
          closeTo(expectedProg, 0.001),
          reason: '$name.nextMilestoneProgress',
        );
      }
      if (exp.containsKey('lastMetDaysAgo')) {
        expect(
          comp.lastMetDaysAgo ?? -1,
          exp['lastMetDaysAgo'],
          reason: '$name.lastMetDaysAgo',
        );
      }
    }
  });
}
