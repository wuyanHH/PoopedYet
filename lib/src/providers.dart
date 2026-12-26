import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'data/database.dart';

/// 应用数据库。全局单例，随 ProviderContainer 一起销毁。
///
/// 构造顺序上这里是**唯一**创建 AppDatabase 的地方 ——
/// 任何地方再 `AppDatabase()` 一次都会开出第二个连接，
/// 而外键的 `PRAGMA foreign_keys = ON` 是 per-connection 的，那样就漏了。
final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});
