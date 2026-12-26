import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/calendar/calendar_math.dart';
import 'package:pooped_yet/src/data/backup/backup_model.dart';
import 'package:pooped_yet/src/data/database.dart';
import 'package:pooped_yet/src/data/export/csv_exporter.dart';
import 'package:pooped_yet/src/data/queries.dart';
import 'package:pooped_yet/src/data/sync/sync_merger.dart';
import 'package:pooped_yet/src/data/sync/sync_model.dart';
import 'package:pooped_yet/src/domain/bristol_scale.dart';
import 'package:pooped_yet/src/domain/poop_stats.dart';

void main() {
  Pooper makePooper(String id, String name) => Pooper(
        id: id,
        name: name,
        iconKey: null,
        avatarBlob: null,
        remark: null,
        isDefault: id == 'p1',
        archivedAt: null,
        sortOrder: 0,
        createdAt: DateTime(2026, 1, 1),
        updatedAtMs: 0,
        archiveUpdatedAtMs: 0,
      );

  RecordDetail makeDetail({
    required String id,
    required Pooper pooper,
    required DateTime start,
    DateTime? end,
    bool endUnknown = false,
    int? bristolType,
    List<String> notes = const [],
  }) =>
      RecordDetail(
        record: PoopRecord(
          id: id,
          pooperId: pooper.id,
          startedAt: start,
          endedAt: end,
          endUnknown: endUnknown,
          bristolType: bristolType,
          createdAt: start,
          updatedAtMs: start.millisecondsSinceEpoch,
        ),
        pooper: pooper,
        notes: [
          for (var i = 0; i < notes.length; i++)
            PoopNote(
              id: '${id}_n$i',
              recordId: id,
              content: notes[i],
              notedAt: start.add(Duration(minutes: i)),
              createdAt: start,
              updatedAtMs: start.millisecondsSinceEpoch,
            ),
        ],
      );

  group('sanitizeBristolType 与元数据', () {
    test('仅保留 1~7，越界与 null 一律返回 null', () {
      expect(sanitizeBristolType(null), isNull);
      expect(sanitizeBristolType(0), isNull);
      expect(sanitizeBristolType(-3), isNull);
      expect(sanitizeBristolType(8), isNull);
      for (var t = 1; t <= 7; t++) {
        expect(sanitizeBristolType(t), t);
        expect(bristolInfoOf(t)?.type, t);
      }
    });

    test('BackupRecord 兼容旧版缺少 bristolType 字段的 JSON', () {
      final legacy = BackupRecord.fromJson({
        'id': 'r1',
        'pooperId': 'p1',
        'startedAt': '2026-12-01T08:00:00.000',
        'endedAt': '2026-12-01T08:10:00.000',
        'endUnknown': false,
        'createdAt': '2026-12-01T08:00:00.000',
        'updatedAtMs': 1000,
      });
      expect(legacy.bristolType, isNull);

      final newer = BackupRecord.fromJson({
        'id': 'r2',
        'pooperId': 'p1',
        'startedAt': '2026-12-01T08:00:00.000',
        'endUnknown': true,
        'bristolType': 4,
        'createdAt': '2026-12-01T08:00:00.000',
        'updatedAtMs': 2000,
      });
      expect(newer.bristolType, 4);
      expect(newer.toJson()['bristolType'], 4);
      expect(newer.toCloudflareJson()['bristolType'], 4);
    });

    test('SyncMerger 合并与指纹正确追踪 bristolType 变化', () {
      final basePooper = BackupPooper(
        id: 'p1',
        name: '我',
        isDefault: true,
        sortOrder: 0,
        createdAt: DateTime(2026, 1, 1),
        updatedAtMs: 100,
      );
      final localRec = BackupRecord(
        id: 'r1',
        pooperId: 'p1',
        startedAt: DateTime(2026, 12, 10, 8, 0),
        endedAt: DateTime(2026, 12, 10, 8, 10),
        endUnknown: false,
        bristolType: null,
        createdAt: DateTime(2026, 12, 10, 8, 0),
        updatedAtMs: 1000,
      );
      final remoteRec = BackupRecord(
        id: 'r1',
        pooperId: 'p1',
        startedAt: DateTime(2026, 12, 10, 8, 0),
        endedAt: DateTime(2026, 12, 10, 8, 10),
        endUnknown: false,
        bristolType: 4,
        createdAt: DateTime(2026, 12, 10, 8, 0),
        updatedAtMs: 2000,
      );

      final localSnap = SyncSnapshot(
        poopers: [basePooper],
        records: [localRec],
        notes: const [],
        templates: const [],
      );
      final remoteSnap = SyncSnapshot(
        poopers: [basePooper],
        records: [remoteRec],
        notes: const [],
        templates: const [],
      );

      expect(SyncMerger.isEquivalent(localSnap, remoteSnap), isFalse);
      final merged = SyncMerger.merge(local: localSnap, remote: remoteSnap);
      expect(merged.recordsToWrite.single.bristolType, 4);
    });
  });

  group('computePoopStats', () {
    test('排除 endUnknown 与进行中记录，准确计算指标、连续天数与布里斯托分布', () {
      final me = makePooper('p1', '我');
      final dog = makePooper('p2', '阿狗');
      final now = DateTime(2026, 12, 26, 12, 0);

      final records = [
        makeDetail(
          id: 'r1',
          pooper: me,
          start: DateTime(2026, 12, 24, 8, 0),
          end: DateTime(2026, 12, 24, 8, 10),
          bristolType: 1,
          notes: ['有点干', '有点干'],
        ),
        makeDetail(
          id: 'r2',
          pooper: me,
          start: DateTime(2026, 12, 25, 8, 30),
          end: DateTime(2026, 12, 25, 8, 50),
          bristolType: 4,
          notes: ['很顺畅'],
        ),
        makeDetail(
          id: 'r3',
          pooper: dog,
          start: DateTime(2026, 12, 26, 9, 0),
          endUnknown: true,
          bristolType: 6,
          notes: ['很顺畅'],
        ),
        makeDetail(
          id: 'r4',
          pooper: me,
          start: DateTime(2026, 12, 26, 11, 55),
        ),
      ];

      final summary = computePoopStats(
        records,
        range: StatsRange.month,
        now: now,
        weekStart: WeekStart.monday,
      );

      expect(summary.totalCount, 4);
      expect(summary.activeDays, 3);
      expect(summary.durationSampleCount, 2);
      expect(summary.avgDurationMinutes, closeTo(15.0, 0.01));
      expect(summary.longestStreakDays, 3);
      expect(summary.currentStreakDays, 3);
      expect(summary.bristolTaggedCount, 3);
      expect(summary.dryCount, 1);
      expect(summary.idealCount, 1);
      expect(summary.looseCount, 1);
      expect(summary.topNotes.first.label, '很顺畅');
      expect(summary.topNotes.first.count, 2);
      expect(summary.memberBreakdown.first.pooper.name, '我');
      expect(summary.memberBreakdown.first.count, 3);
    });
  });

  group('buildRecordsCsv', () {
    test('输出 UTF-8 BOM、布里斯托列、RFC 4180 转义并防御公式注入', () {
      final me = makePooper('p1', '我,测试');
      final records = [
        makeDetail(
          id: 'r1',
          pooper: me,
          start: DateTime(2026, 12, 26, 8, 15),
          end: DateTime(2026, 12, 26, 8, 25),
          bristolType: 4,
          notes: ['=SUM(A1:A2)', '很"顺畅"'],
        ),
      ];

      final csv = buildRecordsCsv(records, now: DateTime(2026, 12, 26, 10, 0));
      expect(csv.startsWith('\uFEFF日期,开始时间,结束时间,时长(分),成员,状态,布里斯托分型,备注'), isTrue);
      expect(csv, contains('"我,测试"'));
      expect(csv, contains('4型·光滑软(理想)'));
      expect(csv, contains('"\'=SUM(A1:A2) ; 很""顺畅"""'));

      // 跨天记录：结束时间应携带完整 yyyy-MM-dd HH:mm 日期前缀
      final crossDay = [
        makeDetail(
          id: 'r_cross',
          pooper: makePooper('p1', '我'),
          start: DateTime(2026, 12, 26, 23, 50),
          end: DateTime(2026, 12, 27, 0, 5),
        ),
      ];
      final crossCsv = buildRecordsCsv(
        crossDay,
        now: DateTime(2026, 12, 27, 1, 0),
      );
      expect(crossCsv, contains('2026-12-26,23:50,2026-12-27 00:05,15,'));
    });
  });
}
