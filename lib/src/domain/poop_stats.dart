import '../calendar/calendar_math.dart';
import '../core/format.dart';
import '../data/database.dart';
import '../data/queries.dart';
import 'bristol_scale.dart';

/// 统计视图的时间周期选项。
enum StatsRange {
  week('本周'),
  month('本月'),
  days90('近90天'),
  year('今年'),
  all('全部');

  const StatsRange(this.label);

  final String label;
}

/// 解析指定周期对应的本地起止日期区间（含首含尾，`all` 返回双 null）。
({DateTime? from, DateTime? to}) resolveStatsRange(
  StatsRange range,
  DateTime now,
  WeekStart weekStart,
) {
  final today = startOfDay(now);
  return switch (range) {
    StatsRange.week => () {
        final days = weekDaysOf(today, weekStart);
        return (from: startOfDay(days.first), to: startOfDay(days.last));
      }(),
    StatsRange.month => (
        from: DateTime(today.year, today.month, 1),
        to: DateTime(today.year, today.month + 1, 0),
      ),
    StatsRange.days90 => (
        from: addDays(today, -89),
        to: today,
      ),
    StatsRange.year => (
        from: DateTime(today.year, 1, 1),
        to: DateTime(today.year, 12, 31),
      ),
    StatsRange.all => (from: null, to: null),
  };
}

/// 计算两个本地日期之间相隔的自然日天数（使用 UTC 消除夏令时 23/25 小时偏移）。
int _calendarDayDiff(DateTime a, DateTime b) =>
    DateTime.utc(b.year, b.month, b.day)
        .difference(DateTime.utc(a.year, a.month, a.day))
        .inDays;

/// 频次趋势柱状图单个分桶。
class StatsTrendBucket {
  const StatsTrendBucket({
    required this.label,
    required this.count,
    this.isCurrent = false,
  });

  final String label;
  final int count;
  final bool isCurrent;
}

/// 成员对比单行。
class StatsMemberCount {
  const StatsMemberCount({required this.pooper, required this.count});

  final Pooper pooper;
  final int count;
}

/// 备注/标签排行单行。
class StatsNoteCount {
  const StatsNoteCount({required this.label, required this.count});

  final String label;
  final int count;
}

/// 历史页统计汇总快照（纯数据对象，便于单测验证）。
class PoopStatsSummary {
  const PoopStatsSummary({
    required this.totalCount,
    required this.activeDays,
    required this.avgIntervalDays,
    required this.avgDurationMinutes,
    required this.durationSampleCount,
    required this.longestStreakDays,
    required this.currentStreakDays,
    required this.hourlyCounts,
    required this.periodCounts,
    required this.peakWindowLabel,
    required this.trendBuckets,
    required this.bristolCounts,
    required this.bristolTaggedCount,
    required this.dryCount,
    required this.idealCount,
    required this.looseCount,
    required this.topNotes,
    required this.memberBreakdown,
  });

  /// 总打卡次数。
  final int totalCount;

  /// 有记录的去重本地天数。
  final int activeDays;

  /// 相邻两次排便的平均间隔天数（记录 < 2 条时为 null）。
  final double? avgIntervalDays;

  /// 有效已完成记录的平均单次时长（分钟；自动剔除进行中、待确认与未记结束）。
  final double? avgDurationMinutes;

  /// 参与平均耗时计算的样本数。
  final int durationSampleCount;

  /// 所选区间内的最长连续记录天数。
  final int longestStreakDays;

  /// 截至今日（或昨日未断签）的当前连续记录天数。
  final int currentStreakDays;

  /// 24 小时（0~23）分布计数。
  final List<int> hourlyCounts;

  /// 四个自然时段计数：凌晨(0-5) / 上午(6-11) / 下午(12-17) / 晚间(18-23)。
  final List<int> periodCounts;

  /// 最高峰两小时窗口文案（如 `08:00–10:00`），空数据时为 `--`。
  final String peakWindowLabel;

  /// 按周期自适应的频次趋势桶。
  final List<StatsTrendBucket> trendBuckets;

  /// 布里斯托 1~7 型各自次数（key 固定 1..7）。
  final Map<int, int> bristolCounts;

  /// 已标记布里斯托分型的总记录数。
  final int bristolTaggedCount;

  /// 偏干（1~2 型）次数。
  final int dryCount;

  /// 理想/正常（3~5 型）次数。
  final int idealCount;

  /// 偏稀（6~7 型）次数。
  final int looseCount;

  /// 高频便便感受/备注 Top 5。
  final List<StatsNoteCount> topNotes;

  /// 多成员次数对比（按次数降序）。
  final List<StatsMemberCount> memberBreakdown;

  bool get isEmpty => totalCount == 0;
}

/// 统计专用轻量记录标量行（避免为 5 万条记录实例化完整 [RecordDetail] 与备注列表）。
class PoopStatsRow {
  const PoopStatsRow({
    required this.pooperId,
    required this.startedAtMs,
    this.endedAtMs,
    required this.endUnknown,
    this.bristolType,
  });

  final String pooperId;
  final int startedAtMs;
  final int? endedAtMs;
  final bool endUnknown;
  final int? bristolType;
}

/// 统计聚合所需的纯标量快照（由 SQL 标量查询 + 备注 `GROUP BY` 一次拉回）。
class PoopStatsQueryResult {
  const PoopStatsQueryResult({
    required this.rowsAsc,
    required this.poopersById,
    required this.topNotes,
  });

  final List<PoopStatsRow> rowsAsc;
  final Map<String, Pooper> poopersById;
  final List<StatsNoteCount> topNotes;
}

/// 使用轻量标量行计算统计汇总（零字符串日期键哈希、零多余排序），
/// 在 5 万条记录场景下显著降低查询与 GC 耗时。
PoopStatsSummary computePoopStatsFromRows(
  PoopStatsQueryResult data, {
  required StatsRange range,
  required DateTime now,
  required WeekStart weekStart,
}) {
  final rows = data.rowsAsc;
  final today = startOfDay(now);
  final totalCount = rows.length;

  // 1. 相邻两次排便的平均间隔（rows 已按 startedAtMs 升序）
  double? avgIntervalDays;
  if (totalCount >= 2) {
    var totalGapMinutes = 0;
    for (var i = 1; i < totalCount; i++) {
      final gapMin = (rows[i].startedAtMs - rows[i - 1].startedAtMs) ~/ 60000;
      if (gapMin > 0) totalGapMinutes += gapMin;
    }
    avgIntervalDays = (totalGapMinutes / (totalCount - 1)) / 1440.0;
  }

  // 2. 单次耗时、活跃自然日整数序号（epoch day，避免构造 String dayKey）、24h、布里斯托与成员分布
  var durSumMinutes = 0.0;
  var durCount = 0;
  final activeEpochDays = <int>{};
  final hourly = List<int>.filled(24, 0);
  final periods = List<int>.filled(4, 0);
  final bristol = <int, int>{for (var i = 1; i <= 7; i++) i: 0};
  var bristolTagged = 0;
  var dryCount = 0;
  var idealCount = 0;
  var looseCount = 0;
  final pooperCountMap = <String, int>{};

  // 趋势桶预分配（零二次遍历）
  final trendSpec = _prepareTrendBuckets(range: range, today: today, weekStart: weekStart);

  for (var i = 0; i < totalCount; i++) {
    final r = rows[i];
    final localDt = DateTime.fromMillisecondsSinceEpoch(r.startedAtMs);
    final epochDay =
        DateTime.utc(localDt.year, localDt.month, localDt.day).millisecondsSinceEpoch ~/
            86400000;
    activeEpochDays.add(epochDay);

    final endedMs = r.endedAtMs;
    if (endedMs != null && !r.endUnknown && endedMs >= r.startedAtMs) {
      durSumMinutes += ((endedMs - r.startedAtMs) / 1000.0) / 60.0;
      durCount++;
    }

    final h = localDt.hour.clamp(0, 23);
    hourly[h]++;
    periods[h ~/ 6]++;

    final bType = sanitizeBristolType(r.bristolType);
    if (bType != null) {
      bristol[bType] = (bristol[bType] ?? 0) + 1;
      bristolTagged++;
      switch (bristolInfoOf(bType)!.category) {
        case BristolCategory.dry:
          dryCount++;
        case BristolCategory.ideal:
          idealCount++;
        case BristolCategory.loose:
          looseCount++;
      }
    }

    pooperCountMap[r.pooperId] = (pooperCountMap[r.pooperId] ?? 0) + 1;
    trendSpec.add(localDt, epochDay);
  }

  // 3. 最长连续记录天数 & 当前连续记录天数（整数 epochDay 比较）
  final sortedDays = activeEpochDays.toList()..sort();
  var longestStreak = 0;
  var runStreak = 0;
  int? prevDay;
  for (final d in sortedDays) {
    if (prevDay != null && d - prevDay == 1) {
      runStreak++;
    } else {
      runStreak = 1;
    }
    if (runStreak > longestStreak) longestStreak = runStreak;
    prevDay = d;
  }

  final todayEpochDay =
      DateTime.utc(today.year, today.month, today.day).millisecondsSinceEpoch ~/
          86400000;
  var currentStreak = 0;
  var cursor = activeEpochDays.contains(todayEpochDay)
      ? todayEpochDay
      : todayEpochDay - 1;
  while (activeEpochDays.contains(cursor) && currentStreak < 3650) {
    currentStreak++;
    cursor--;
  }

  // 4. 高峰两小时窗口
  var peakLabel = '--';
  if (totalCount > 0) {
    var bestHour = 0;
    var bestSum = -1;
    for (var h = 0; h < 24; h++) {
      final s = hourly[h] + hourly[(h + 1) % 24];
      if (s > bestSum) {
        bestSum = s;
        bestHour = h;
      }
    }
    peakLabel = '${pad2(bestHour)}:00–${pad2((bestHour + 2) % 24)}:00';
  }

  // 5. 成员对比（次数降序，同次按姓名升序）
  final memberBreakdown = <StatsMemberCount>[
    for (final e in pooperCountMap.entries)
      if (data.poopersById[e.key] != null)
        StatsMemberCount(pooper: data.poopersById[e.key]!, count: e.value),
  ]..sort((a, b) {
      final byCount = b.count.compareTo(a.count);
      return byCount != 0 ? byCount : a.pooper.name.compareTo(b.pooper.name);
    });

  return PoopStatsSummary(
    totalCount: totalCount,
    activeDays: activeEpochDays.length,
    avgIntervalDays: avgIntervalDays,
    avgDurationMinutes: durCount > 0 ? durSumMinutes / durCount : null,
    durationSampleCount: durCount,
    longestStreakDays: longestStreak,
    currentStreakDays: currentStreak,
    hourlyCounts: hourly,
    periodCounts: periods,
    peakWindowLabel: peakLabel,
    trendBuckets: trendSpec.build(),
    bristolCounts: bristol,
    bristolTaggedCount: bristolTagged,
    dryCount: dryCount,
    idealCount: idealCount,
    looseCount: looseCount,
    topNotes: data.topNotes,
    memberBreakdown: memberBreakdown,
  );
}

class _TrendAccumulator {
  _TrendAccumulator(this.labels, this.currentIndex, this.onAdd)
      : counts = List<int>.filled(labels.length, 0);

  final List<String> labels;
  final int currentIndex;
  final List<int> counts;
  final void Function(DateTime localDt, int epochDay, List<int> counts) onAdd;

  void add(DateTime localDt, int epochDay) => onAdd(localDt, epochDay, counts);

  List<StatsTrendBucket> build() => [
        for (var i = 0; i < labels.length; i++)
          StatsTrendBucket(
            label: labels[i],
            count: counts[i],
            isCurrent: i == currentIndex,
          ),
      ];
}

_TrendAccumulator _prepareTrendBuckets({
  required StatsRange range,
  required DateTime today,
  required WeekStart weekStart,
}) {
  switch (range) {
    case StatsRange.week:
      final days = weekDaysOf(today, weekStart);
      final baseEpoch =
          DateTime.utc(days.first.year, days.first.month, days.first.day)
                  .millisecondsSinceEpoch ~/
              86400000;
      final todayEpoch =
          DateTime.utc(today.year, today.month, today.day).millisecondsSinceEpoch ~/
              86400000;
      return _TrendAccumulator(
        [for (final day in days) '周${weekdayCn(day)}'],
        todayEpoch - baseEpoch,
        (_, epochDay, counts) {
          final idx = epochDay - baseEpoch;
          if (idx >= 0 && idx < counts.length) counts[idx]++;
        },
      );

    case StatsRange.month:
      final daysInMonth = DateTime(today.year, today.month + 1, 0).day;
      const bucketSize = 5;
      final bucketCount = (daysInMonth / bucketSize).ceil();
      final labels = [
        for (var i = 0; i < bucketCount; i++)
          () {
            final s = i * bucketSize + 1;
            final e = (s + bucketSize - 1 > daysInMonth)
                ? daysInMonth
                : s + bucketSize - 1;
            return s == e ? '$s' : '$s-$e';
          }(),
      ];
      return _TrendAccumulator(
        labels,
        ((today.day - 1) ~/ bucketSize).clamp(0, bucketCount - 1),
        (localDt, _, counts) {
          if (localDt.year == today.year && localDt.month == today.month) {
            final idx = ((localDt.day - 1) ~/ bucketSize).clamp(0, bucketCount - 1);
            counts[idx]++;
          }
        },
      );

    case StatsRange.days90:
      const weeks = 13;
      final startWindow = addDays(today, -(weeks * 7 - 1));
      final startEpoch =
          DateTime.utc(startWindow.year, startWindow.month, startWindow.day)
                  .millisecondsSinceEpoch ~/
              86400000;
      final labels = [
        for (var i = 0; i < weeks; i++)
          () {
            final bStart = addDays(startWindow, i * 7);
            return i == weeks - 1
                ? '本周'
                : (i.isEven ? '${bStart.month}/${bStart.day}' : '');
          }(),
      ];
      return _TrendAccumulator(
        labels,
        weeks - 1,
        (_, epochDay, counts) {
          final diff = epochDay - startEpoch;
          if (diff >= 0 && diff < weeks * 7) counts[diff ~/ 7]++;
        },
      );

    case StatsRange.year:
      return _TrendAccumulator(
        [for (var m = 1; m <= 12; m++) '$m月'],
        today.month - 1,
        (localDt, _, counts) {
          if (localDt.year == today.year) counts[localDt.month - 1]++;
        },
      );

    case StatsRange.all:
      final months = [
        for (var i = 11; i >= 0; i--) DateTime(today.year, today.month - i, 1),
      ];
      final keyToIdx = <int, int>{
        for (var i = 0; i < months.length; i++)
          months[i].year * 12 + months[i].month: i,
      };
      return _TrendAccumulator(
        [for (final m in months) '${m.month}月'],
        months.length - 1,
        (localDt, _, counts) {
          final idx = keyToIdx[localDt.year * 12 + localDt.month];
          if (idx != null) counts[idx]++;
        },
      );
  }
}

/// 计算指定记录集合的全维度统计汇总。
PoopStatsSummary computePoopStats(
  List<RecordDetail> records, {
  required StatsRange range,
  required DateTime now,
  required WeekStart weekStart,
}) {
  final today = startOfDay(now);
  final totalCount = records.length;

  // 1. 按开始时间升序副本计算相邻间隔
  final sortedAsc = [...records]
    ..sort((a, b) => a.record.startedAt.compareTo(b.record.startedAt));
  double? avgIntervalDays;
  if (sortedAsc.length >= 2) {
    var totalGapMinutes = 0.0;
    for (var i = 1; i < sortedAsc.length; i++) {
      final gap = sortedAsc[i]
          .record
          .startedAt
          .difference(sortedAsc[i - 1].record.startedAt)
          .inMinutes;
      totalGapMinutes += gap < 0 ? 0 : gap;
    }
    avgIntervalDays = (totalGapMinutes / (sortedAsc.length - 1)) / 1440.0;
  }

  // 2. 单次平均耗时：仅统计有合法结束时间且非 endUnknown 的已完成记录
  var durSumMinutes = 0.0;
  var durCount = 0;

  // 3. 活跃日期集合、24h 分布、布里斯托分型、备注与成员统计
  final activeDayKeys = <String>{};
  final activeDays = <DateTime>[];
  final hourly = List<int>.filled(24, 0);
  final periods = List<int>.filled(4, 0); // 凌晨/上午/下午/晚间
  final bristol = <int, int>{for (var i = 1; i <= 7; i++) i: 0};
  var bristolTagged = 0;
  var dryCount = 0;
  var idealCount = 0;
  var looseCount = 0;
  final noteFreq = <String, int>{};
  final pooperFreq = <String, ({Pooper pooper, int count})>{};

  for (final detail in records) {
    final r = detail.record;
    final day = startOfDay(r.startedAt);
    final key = dayKey(day);
    if (activeDayKeys.add(key)) {
      activeDays.add(day);
    }

    if (r.endedAt != null && !r.endUnknown && !r.endedAt!.isBefore(r.startedAt)) {
      durSumMinutes += r.endedAt!.difference(r.startedAt).inSeconds / 60.0;
      durCount++;
    }

    final h = r.startedAt.hour.clamp(0, 23);
    hourly[h]++;
    periods[h ~/ 6]++;

    final bType = sanitizeBristolType(r.bristolType);
    if (bType != null) {
      bristol[bType] = (bristol[bType] ?? 0) + 1;
      bristolTagged++;
      switch (bristolInfoOf(bType)!.category) {
        case BristolCategory.dry:
          dryCount++;
        case BristolCategory.ideal:
          idealCount++;
        case BristolCategory.loose:
          looseCount++;
      }
    }

    // 单条记录内对备注去重计数，防止重复词条扭曲排行
    final seenInRec = <String>{};
    for (final n in detail.notes) {
      final text = n.content.trim();
      if (text.isNotEmpty && seenInRec.add(text)) {
        noteFreq[text] = (noteFreq[text] ?? 0) + 1;
      }
    }

    final prevPooper = pooperFreq[detail.pooper.id];
    pooperFreq[detail.pooper.id] = (
      pooper: detail.pooper,
      count: (prevPooper?.count ?? 0) + 1,
    );
  }

  // 4. 最长连续记录天数 & 当前连续记录天数
  activeDays.sort();
  var longestStreak = 0;
  var runStreak = 0;
  DateTime? prevDay;
  for (final d in activeDays) {
    if (prevDay != null && _calendarDayDiff(prevDay, d) == 1) {
      runStreak++;
    } else {
      runStreak = 1;
    }
    if (runStreak > longestStreak) longestStreak = runStreak;
    prevDay = d;
  }

  var currentStreak = 0;
  var cursor = activeDayKeys.contains(dayKey(today))
      ? today
      : addDays(today, -1);
  while (activeDayKeys.contains(dayKey(cursor)) && currentStreak < 3650) {
    currentStreak++;
    cursor = addDays(cursor, -1);
  }

  // 5. 高峰两小时窗口
  var peakLabel = '--';
  if (totalCount > 0) {
    var bestHour = 0;
    var bestSum = -1;
    for (var h = 0; h < 24; h++) {
      final s = hourly[h] + hourly[(h + 1) % 24];
      if (s > bestSum) {
        bestSum = s;
        bestHour = h;
      }
    }
    peakLabel = '${pad2(bestHour)}:00–${pad2((bestHour + 2) % 24)}:00';
  }

  // 6. 频次趋势分桶
  final trendBuckets = _buildTrendBuckets(
    records,
    range: range,
    today: today,
    weekStart: weekStart,
  );

  // 7. 高频备注 Top 5
  final noteEntries = noteFreq.entries.toList()
    ..sort((a, b) {
      final byCount = b.value.compareTo(a.value);
      return byCount != 0 ? byCount : a.key.compareTo(b.key);
    });
  final topNotes = [
    for (final e in noteEntries.take(5))
      StatsNoteCount(label: e.key, count: e.value),
  ];

  // 8. 成员对比（次数降序，同次按姓名升序）
  final memberList = pooperFreq.values.toList()
    ..sort((a, b) {
      final byCount = b.count.compareTo(a.count);
      return byCount != 0 ? byCount : a.pooper.name.compareTo(b.pooper.name);
    });
  final memberBreakdown = [
    for (final m in memberList)
      StatsMemberCount(pooper: m.pooper, count: m.count),
  ];

  return PoopStatsSummary(
    totalCount: totalCount,
    activeDays: activeDayKeys.length,
    avgIntervalDays: avgIntervalDays,
    avgDurationMinutes: durCount > 0 ? durSumMinutes / durCount : null,
    durationSampleCount: durCount,
    longestStreakDays: longestStreak,
    currentStreakDays: currentStreak,
    hourlyCounts: hourly,
    periodCounts: periods,
    peakWindowLabel: peakLabel,
    trendBuckets: trendBuckets,
    bristolCounts: bristol,
    bristolTaggedCount: bristolTagged,
    dryCount: dryCount,
    idealCount: idealCount,
    looseCount: looseCount,
    topNotes: topNotes,
    memberBreakdown: memberBreakdown,
  );
}

List<StatsTrendBucket> _buildTrendBuckets(
  List<RecordDetail> records, {
  required StatsRange range,
  required DateTime today,
  required WeekStart weekStart,
}) {
  switch (range) {
    case StatsRange.week:
      final days = weekDaysOf(today, weekStart);
      final byDay = <String, int>{};
      for (final d in records) {
        final k = dayKey(d.record.startedAt);
        byDay[k] = (byDay[k] ?? 0) + 1;
      }
      return [
        for (final day in days)
          StatsTrendBucket(
            label: '周${weekdayCn(day)}',
            count: byDay[dayKey(day)] ?? 0,
            isCurrent: isSameDay(day, today),
          ),
      ];

    case StatsRange.month:
      // 按当月自然日区间划分为 5~6 段（每 5~6 天一桶，最后一天并入末桶），清爽易读
      final daysInMonth = DateTime(today.year, today.month + 1, 0).day;
      const bucketSize = 5;
      final bucketCount = (daysInMonth / bucketSize).ceil();
      final counts = List<int>.filled(bucketCount, 0);
      for (final d in records) {
        final at = d.record.startedAt;
        if (at.year == today.year && at.month == today.month) {
          final idx = ((at.day - 1) ~/ bucketSize).clamp(0, bucketCount - 1);
          counts[idx]++;
        }
      }
      final curIdx = ((today.day - 1) ~/ bucketSize).clamp(0, bucketCount - 1);
      return [
        for (var i = 0; i < bucketCount; i++)
          () {
            final startD = i * bucketSize + 1;
            final endD =
                (startD + bucketSize - 1 > daysInMonth) ? daysInMonth : startD + bucketSize - 1;
            return StatsTrendBucket(
              label: startD == endD ? '$startD' : '$startD-$endD',
              count: counts[i],
              isCurrent: i == curIdx,
            );
          }(),
      ];

    case StatsRange.days90:
      // 近 90 天按最近 13 周分桶（每 7 天一桶，末尾截止今天）
      const weeks = 13;
      final counts = List<int>.filled(weeks, 0);
      final startWindow = addDays(today, -(weeks * 7 - 1));
      for (final d in records) {
        final diff = _calendarDayDiff(startWindow, startOfDay(d.record.startedAt));
        if (diff >= 0 && diff < weeks * 7) {
          counts[diff ~/ 7]++;
        }
      }
      return [
        for (var i = 0; i < weeks; i++)
          () {
            final bStart = addDays(startWindow, i * 7);
            return StatsTrendBucket(
              label: i == weeks - 1
                  ? '本周'
                  : (i.isEven ? '${bStart.month}/${bStart.day}' : ''),
              count: counts[i],
              isCurrent: i == weeks - 1,
            );
          }(),
      ];

    case StatsRange.year:
      final counts = List<int>.filled(12, 0);
      for (final d in records) {
        final at = d.record.startedAt;
        if (at.year == today.year) {
          counts[at.month - 1]++;
        }
      }
      return [
        for (var m = 1; m <= 12; m++)
          StatsTrendBucket(
            label: '$m月',
            count: counts[m - 1],
            isCurrent: m == today.month,
          ),
      ];

    case StatsRange.all:
      // 全部范围按最近 12 个月展示，便于一眼看出近期趋势
      final counts = List<int>.filled(12, 0);
      final months = <DateTime>[
        for (var i = 11; i >= 0; i--) DateTime(today.year, today.month - i, 1),
      ];
      final keyToIdx = <String, int>{
        for (var i = 0; i < months.length; i++)
          '${months[i].year}-${months[i].month}': i,
      };
      for (final d in records) {
        final idx = keyToIdx['${d.record.startedAt.year}-${d.record.startedAt.month}'];
        if (idx != null) counts[idx]++;
      }
      return [
        for (var i = 0; i < months.length; i++)
          StatsTrendBucket(
            label: '${months[i].month}月',
            count: counts[i],
            isCurrent: i == months.length - 1,
          ),
      ];
  }
}
