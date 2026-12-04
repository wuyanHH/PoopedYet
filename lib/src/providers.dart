import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'data/database.dart';
import 'widget/widget_snapshot_service.dart';

/// 应用数据库。全局单例，随 ProviderContainer 一起销毁。
///
/// 构造顺序上这里是**唯一**创建 AppDatabase 的地方 ——
/// 任何地方再 `AppDatabase()` 一次都会开出第二个连接，
/// 而外键的 `PRAGMA foreign_keys = ON` 是 per-connection 的，那样就漏了。
final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);

  // 库一就绪就同步一次桌面小组件快照。
  //
  // 为什么必须在这里做：快照此前只在「有写操作」时更新，而用户完全可能
  // 改完头像、归档完成员就直接退出 —— 桌面上那些组件会一直拿着旧数据，
  // 表现就是「头像不对」「人都归档了小组件里还选得到」。
  //
  // 挂在这里而不是某个页面：databaseProvider 是数据库的唯一创建点，
  // 任何用到数据库的路径都必然先经过它，不会再出现「没人 watch 就不执行」
  // 的情况。
  unawaited(WidgetSyncManager.sync(db));

  return db;
});
