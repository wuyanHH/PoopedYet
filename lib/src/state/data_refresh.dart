import 'refresh_scopes.dart';

export 'refresh_scopes.dart'
    show RefreshScope, invalidateScopes, kPooperChangeScopes;

/// 刷新所有与打卡记录、日历角标、成员列表、时光手帐相关的缓存 Provider。
///
/// 适用场景：
///   1. App 从后台切回前台（`AppLifecycleState.resumed`）：桌面小组件通过独立的
///      后台引擎（`WidgetActionRunner`）直接读写了 SQLite 数据库，主引擎无从感知，
///      回到前台时必须整体失效重查，避免已结束的记录仍显示「正在屙」；
///   2. 详情页 / 列表页 / DeepLink / 云同步改库后，保证首页日历、当日列表与历史页
///      视图状态 100% 同步一致。
///
/// 若已知本次改动仅影响局部维度，请优先调用 [invalidateScopes]。
void invalidateAllRecordProviders(dynamic ref, {String? recordId}) {
  invalidateScopes(
    ref.invalidate,
    RefreshScope.values.toSet(),
    recordId: recordId,
  );
}
