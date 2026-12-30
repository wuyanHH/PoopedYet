import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/database.dart';
import '../data/record_actions.dart';
import '../data/security/credential_cipher.dart';
import '../data/sync/sync_service.dart';
import 'widget_snapshot_service.dart';

/// 桌面小组件动作的**无界面执行入口**。
///
/// 点小组件上的「现在开屙 / 完成打卡」不该把用户拽进 App —— 原生侧会临时拉起
/// 一个没有 UI 的 `FlutterEngine` 执行这个入口（见 `WidgetActionRunner.kt`），
/// 这里复用主 App 完全相同的数据访问代码（drift + 业务方法），写完把新快照
/// 推回原生。
///
/// ## 引擎保活与同步时序（彻底解决「开始传得上去、结束传不上去」）
///
/// ```
/// 取动作 → 写库 + 推快照(deferStopLiveService=true，桌面秒更新但暂缓停止前台服务)
///   ├─ 还有后续动作 → 置待补推标记 → actionDone(syncSucceeded=false) 立刻复用本引擎处理下一条
///   └─ 无后续动作   → 保持 goAsync() 与 PoopLiveService 保活，先跑排便极速云同步（跳过时光手帐，5.5s 超时）
///                    → 同步完成/超时/被打断后 → actionDone(syncSucceeded=ok)
///                    → 原生统一停掉已完成会话的前台服务，失败则自动排入 JobScheduler 联网补推
/// 无事可做 → finished（原生销毁引擎）
/// ```
///
/// 若为 `sync_only` 动作（由 `SyncRetryJobService` 触发），则不写业务库也不刷快照，
/// 直接以 12s 窗口执行一次排便极速同步并回报 `syncSucceeded`。
///
/// ## 为什么不在 Kotlin 里直接写 SQLite
///
/// 要复刻一整套业务契约：drift 的 DateTime 编码、`ux_active_record` 唯一索引、
/// 外键约束与各种边界。让 Dart 去写，规则永远只有一份。
///
/// ## ⚠ 这个函数本身不能直接当 entrypoint 用
///
/// Flutter 的 `DartEntrypoint` **只在根库（`main.dart`）的顶层作用域**按名字
/// 解析函数。真正的入口是 `main.dart` 里那个同名的转发函数，它再调到这里。
void runWidgetActionEntrypoint() {
  WidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.poopedyet.app/widget_action');

  // 原生在引擎忙时收到新点击会发 followUpArrived。用「标志 + 可选等待器」而不是单个
  // Completer，避免信号早于等待器创建而丢失。
  var followUpFlag = false;
  Completer<void>? idleWaiter;
  channel.setMethodCallHandler((call) async {
    if (call.method == 'followUpArrived') {
      followUpFlag = true;
      final waiter = idleWaiter;
      if (waiter != null && !waiter.isCompleted) waiter.complete();
    }
    return null;
  });

  Future<void> run() async {
    AppDatabase? db;
    try {
      while (true) {
        Map<dynamic, dynamic>? args;
        try {
          args = await channel.invokeMethod<Map<dynamic, dynamic>>(
            'getPendingAction',
          );
        } catch (e) {
          if (kDebugMode) debugPrint('[WIDGET-ACTION] 取待执行动作失败: $e');
          break;
        }
        if (args == null) break;
        followUpFlag = false;
        final isSyncOnly = args['action'] == 'sync_only';

        SharedPreferences? prefs;
        try {
          // 先重载跨进程 SharedPreferences 并预热凭据缓存，确保快照与云同步读到最新配置
          prefs = await SharedPreferences.getInstance();
          await prefs.reload();
          await CredentialCipher.hydrate(prefs);
          db ??= AppDatabase();
          await _performAction(db, args);
        } catch (e) {
          if (kDebugMode) debugPrint('[WIDGET-ACTION] 执行失败: $e');
        }

        // 检查是否已有后续点击排队（若有则立刻让出引擎优先处理新动作，不让用户干等云同步）
        var hasMoreNow = followUpFlag;
        if (!hasMoreNow && !isSyncOnly) {
          try {
            hasMoreNow =
                await channel.invokeMethod<bool>('hasPendingAction') ?? false;
          } catch (_) {
            hasMoreNow = false;
          }
        }

        var syncOk = false;
        if (hasMoreNow && !isSyncOnly) {
          try {
            await prefs?.setBool(SyncService.kWidgetPendingPushKey, true);
          } catch (_) {}
        } else if (prefs != null && db != null) {
          // 核心保活修复：先在 goAsync() 与 PoopLiveService 仍存活时执行排便极速云同步，
          // 跳过耗时的时光手帐与原图分片；若期间有新点击到达仍可立即中断。
          final waiter = Completer<void>();
          idleWaiter = waiter;
          final timeout = isSyncOnly
              ? const Duration(seconds: 12)
              : const Duration(milliseconds: 5500);
          final cloudSync = SyncService()
              .syncFromBackgroundAction(
                db: db,
                prefs: prefs,
                timeout: timeout,
                includeTimeEntries: false,
              )
              .then((ok) => syncOk = ok);
          await Future.any<void>([cloudSync, waiter.future]);
          idleWaiter = null;
        }

        final effectiveSyncOk = syncOk && !followUpFlag;

        // 回报当前动作已收尾：原生释放 goAsync()、按最新快照停掉不再活跃的前台服务，
        // 并在同步未成功时排入 JobScheduler 联网后台补推。
        bool more;
        try {
          more = await channel.invokeMethod<bool>(
                'actionDone',
                {'syncSucceeded': effectiveSyncOk},
              ) ??
              false;
        } catch (_) {
          break; // 引擎可能已被销毁
        }

        if (more || followUpFlag) {
          continue;
        }
        // 回到循环顶部：同步期间若有新动作入队会被取走，否则 getPendingAction 返回 null 退出。
      }
    } finally {
      // 云同步可能被放弃而仍在途，close 加短超时，避免它拖住引擎收尾。
      try {
        await db?.close().timeout(const Duration(milliseconds: 800));
      } catch (_) {}
      try {
        await channel.invokeMethod<void>('finished');
      } catch (_) {
        // 引擎可能已经被销毁，忽略
      }
    }
  }

  unawaited(run());
}

/// 真正落地：开一条新记录，或结束一条进行中的记录；写完把新快照推回原生。
Future<void> _performAction(AppDatabase db, Map<dynamic, dynamic> args) async {
  switch (args['action']) {
    case 'sync_only':
      // 由原生 JobScheduler 触发的纯补推任务：不写业务库，直接回到主循环执行云同步
      return;
    case 'start':
      final pooperId = (args['pooperId'] as String?)?.trim();
      // 禁止自动结单上一条：防止连点或并发触发时把刚创建的进行中记录顶成 0 分钟已完成数据
      await db.startPoop(
        pooperId: (pooperId == null || pooperId.isEmpty) ? null : pooperId,
        autoSettlePrevious: false,
        syncWidget: false,
      );
    case 'finish':
      var recordId = (args['recordId'] as String?)?.trim();
      if (recordId == null || recordId.isEmpty) {
        // 「开启中」时就点了结束：原生拿不到 recordId，改按成员定位其进行中的记录。
        // 队列保证开始动作先于它执行，所以这里一定查得到刚写入的那条。
        final pooperId = (args['pooperId'] as String?)?.trim();
        if (pooperId == null || pooperId.isEmpty) return;
        final active = await (db.select(db.poopRecords)
              ..where(
                (t) =>
                    t.pooperId.equals(pooperId) &
                    t.endedAt.isNull() &
                    t.endUnknown.equals(false),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.startedAt)])
              ..limit(1))
            .getSingleOrNull();
        recordId = active?.id;
        if (recordId == null) return;
      }
      await db.endPoop(recordId, syncWidget: false);
    default:
      return;
  }

  // 写完立刻把新快照推回原生，桌面组件秒变新状态；
  // 同时暂缓停止 PoopLiveService，留到本次极速云同步收尾后再由原生统一停掉。
  await WidgetSyncManager.sync(db, deferStopLiveService: true);
}
