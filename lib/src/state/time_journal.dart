import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/database.dart';
import '../domain/time_entry_calculator.dart';
import '../providers.dart';

/// 实时监听全部时光手帐条目（置顶优先）。
final timeEntriesProvider = StreamProvider<List<TimeEntry>>((ref) {
  return ref.watch(databaseProvider).watchAllTimeEntries();
});

/// 置顶英雄卡：仅返回用户显式开启了 `isPinned` 的记录；未置顶时返回 `null`。
/// 若极端跨端并发下短暂存在多条 `isPinned == true`，优先取 `updatedAtMs` 最新的一条。
final pinnedTimeEntryProvider = Provider<TimeEntry?>((ref) {
  final list = ref.watch(timeEntriesProvider).value ?? const <TimeEntry>[];
  TimeEntry? latest;
  for (final e in list) {
    if (!e.isPinned) continue;
    if (latest == null || e.updatedAtMs > latest.updatedAtMs) {
      latest = e;
    }
  }
  return latest;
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
