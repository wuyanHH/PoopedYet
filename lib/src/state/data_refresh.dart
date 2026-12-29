import 'calendar_data.dart';
import 'calendar_view.dart';
import 'history.dart';
import 'time_journal.dart';

/// 刷新所有与打卡记录、日历角标、成员列表相关的缓存 Provider。
///
/// 适用场景：
///   1. App 从后台切回前台（`AppLifecycleState.resumed`）：桌面小组件通过独立的
///      后台引擎（`WidgetActionRunner`）直接读写了 SQLite 数据库，主引擎无从感知，
///      回到前台时必须整体失效重查，避免已结束的记录仍显示「正在屙」；
///   2. 详情页 / 列表页 / DeepLink / 云同步改库后，保证首页日历、当日列表与历史页
///      视图状态 100% 同步一致。
void invalidateAllRecordProviders(dynamic ref, {String? recordId}) {
  ref.invalidate(todayProvider);
  ref.invalidate(monthBadgesProvider);
  ref.invalidate(weekBadgesProvider);
  ref.invalidate(monthsWithRecordsProvider);
  ref.invalidate(dayRecordsProvider);
  ref.invalidate(staleRecordsProvider);
  ref.invalidate(historyRecordsProvider);
  ref.invalidate(historyCountProvider);
  ref.invalidate(historyStatsRecordsProvider);
  ref.invalidate(activePoopersProvider);
  ref.invalidate(allPoopersProvider);
  ref.invalidate(noteTemplateUsageCountsProvider);
  ref.invalidate(noteTemplatesProvider);
  ref.invalidate(timeEntriesProvider);
  if (recordId != null) {
    ref.invalidate(recordDetailProvider(recordId));
  } else {
    ref.invalidate(recordDetailProvider);
  }
}
