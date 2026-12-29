import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/database.dart';
import '../domain/time_entry_calculator.dart';
import '../providers.dart';

/// 实时监听全部时光手帐条目（置顶优先）。
final timeEntriesProvider = StreamProvider<List<TimeEntry>>((ref) {
  return ref.watch(databaseProvider).watchAllTimeEntries();
});

/// 置顶英雄卡（无置顶时取第一条，列表为空返回 null）。
final pinnedTimeEntryProvider = Provider<TimeEntry?>((ref) {
  final list = ref.watch(timeEntriesProvider).value ?? const <TimeEntry>[];
  if (list.isEmpty) return null;
  for (final e in list) {
    if (e.isPinned) return e;
  }
  return list.first;
});

/// 全局展示格式切换（仅影响时光手帐页实时预览：`days` / `ymd` / `dh`）。
class TimeDisplayFormatNotifier extends Notifier<String> {
  @override
  String build() => 'days';

  void cycle() {
    state = switch (state) {
      'days' => 'ymd',
      'ymd' => 'dh',
      _ => 'days',
    };
  }

  void select(String next) => state = next;
}

final timeDisplayFormatProvider =
    NotifierProvider<TimeDisplayFormatNotifier, String>(
  TimeDisplayFormatNotifier.new,
);

/// 判断某公历日是否命中任意时光手帐的关键标记（供日历格零占位微点与日期栏胶囊使用）。
final dayTimeMarkersProvider =
    Provider.family<List<({TimeEntry entry, String shortBadge})>, DateTime>(
  (ref, day) {
    final entries = ref.watch(timeEntriesProvider).value ?? const <TimeEntry>[];
    if (entries.isEmpty) return const [];
    return matchCalendarDayMarkers(entries, day);
  },
);
