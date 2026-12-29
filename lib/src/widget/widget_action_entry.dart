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
/// ## 引擎复用循环（降低「结束」延迟的关键）
///
/// 冷启一个 FlutterEngine 要 0.5~1.5s。以前每个动作一次冷启，而且上一个动作的
/// 慢云同步（最多 4s）会让下一个动作白白排队。现在改成一个引擎内循环：
///
/// ```
/// 取动作 → 写库 + 推快照 → actionDone（原生出队、放走广播、告知是否还有后续）
///   ├─ 还有后续动作 → 直接复用本引擎处理（零冷启动、跳过云同步）
///   └─ 空闲 → 云同步；期间若又有点击到达（followUpArrived）立刻放弃同步回到循环
/// 无事可做 → finished（原生销毁引擎）
/// ```
///
/// 云同步没做完的部分由 [SyncService.kWidgetPendingPushKey] 兜底，主进程会补推。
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

        // 无论成败都要回报：原生出队、放走 goAsync，并告知是否还有后续动作。
        bool more;
        try {
          more = await channel.invokeMethod<bool>('actionDone') ?? false;
        } catch (_) {
          break; // 引擎可能已被销毁
        }

        if (more || followUpFlag) {
          // 后续动作马上要用引擎：本轮不做慢云同步，留标记给之后补推。
          try {
            await prefs?.setBool(SyncService.kWidgetPendingPushKey, true);
          } catch (_) {}
          continue;
        }

        // 空闲窗口：做云同步，但随时可被新点击打断。
        if (prefs != null && db != null) {
          final waiter = Completer<void>();
          idleWaiter = waiter;
          final cloudSync = SyncService().syncFromBackgroundAction(
            db: db,
            prefs: prefs,
            timeout: const Duration(seconds: 4),
          );
          await Future.any<void>([cloudSync, waiter.future]);
          idleWaiter = null;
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

  // 写完立刻把新快照推回原生，桌面上的组件和通知栏马上就能看到结果。
  await WidgetSyncManager.sync(db);
}
