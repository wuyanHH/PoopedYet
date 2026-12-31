import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;

import 'calendar_data.dart';
import 'calendar_view.dart';
import 'history.dart';
import 'time_journal.dart';

/// UI 层缓存失效作用域（避免任意局部改动都全量冲刷 14 个 Provider）。
enum RefreshScope {
  /// 首页日历网格（月/周角标、有记录月份点）与「今天」基准。
  calendar,

  /// 单日记录列表与过期挂起扫描。
  dayRecords,

  /// 历史记录分页列表与计数。
  history,

  /// 历史统计聚合数据。
  stats,

  /// 成员列表（在册 / 全部）。
  poopers,

  /// 快捷备注模板与使用次数。
  notes,

  /// 时光手帐条目列表。
  timeEntries,
}

/// 按类型安全的作用域集合统一失效 Riverpod Provider。
///
/// 调用方式：
/// - 在 `Widget` 中：`invalidateScopes(ref.invalidate, {RefreshScope.notes})`
/// - 在 `Provider` / `ProviderContainer` 中：`invalidateScopes(container.invalidate, ...)`
///
/// 可选传入 [affectedMonths]（归一化到月初 `DateTime(y, m, 1)`）以仅失效对应月份的
/// `monthBadgesProvider` 与 `monthsWithRecordsProvider` 缓存（注意：因周范围可能跨月，
/// `weekBadgesProvider` 仍按整家族失效）；省略时失效全部月份。
void invalidateScopes(
  void Function(ProviderOrFamily provider) invalidate,
  Set<RefreshScope> scopes, {
  String? recordId,
  Set<DateTime>? affectedMonths,
}) {
  if (scopes.contains(RefreshScope.calendar)) {
    invalidate(todayProvider);
    if (affectedMonths != null && affectedMonths.isNotEmpty) {
      for (final raw in affectedMonths) {
        final month = DateTime(raw.year, raw.month, 1);
        invalidate(monthBadgesProvider(month));
        invalidate(monthsWithRecordsProvider(raw.year));
      }
    } else {
      invalidate(monthBadgesProvider);
      invalidate(monthsWithRecordsProvider);
    }
    invalidate(weekBadgesProvider);
  }

  if (scopes.contains(RefreshScope.dayRecords)) {
    invalidate(dayRecordsProvider);
    invalidate(staleRecordsProvider);
    if (recordId != null) {
      invalidate(recordDetailProvider(recordId));
    } else {
      invalidate(recordDetailProvider);
    }
  }

  if (scopes.contains(RefreshScope.history)) {
    invalidate(historyRecordsProvider);
    invalidate(historyCountProvider);
  }

  if (scopes.contains(RefreshScope.stats)) {
    invalidate(historyStatsRecordsProvider);
    invalidate(historyStatsSummaryProvider);
  }

  if (scopes.contains(RefreshScope.poopers)) {
    invalidate(activePoopersProvider);
    invalidate(allPoopersProvider);
  }

  if (scopes.contains(RefreshScope.notes)) {
    invalidate(noteTemplateUsageCountsProvider);
    invalidate(noteTemplatesProvider);
  }

  if (scopes.contains(RefreshScope.timeEntries)) {
    invalidate(timeEntriesProvider);
  }
}

/// 人员信息变更（新增/编辑/排序/归档/删除）后的标准最小失效集合。
///
/// 同时包含 `history` 与 `stats`，确保成员名称/头像/归档变更后，
/// 若历史明细或统计视图存在存活监听者也能立即刷新 `memberBreakdown`。
const Set<RefreshScope> kPooperChangeScopes = {
  RefreshScope.poopers,
  RefreshScope.calendar,
  RefreshScope.dayRecords,
  RefreshScope.history,
  RefreshScope.stats,
};
