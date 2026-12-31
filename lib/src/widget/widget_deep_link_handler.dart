import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/format.dart';
import '../data/record_actions.dart';
import '../domain/time_entry_calculator.dart' show parseIsoDate;
import '../providers.dart';
import '../state/calendar_view.dart';
import '../state/data_refresh.dart';
import '../state/sync_state.dart';
import 'widget_snapshot_service.dart';

/// 桌面小组件 / 快捷磁贴请求主界面执行的 UI 动作
enum WidgetUiAction {
  backfill,
  createNew,
  openTimeJournal,
  openTimeEntry,
  confirmTimeMeeting,
  openTimeStudio,
  openHistory,
}

/// 桌面小组件成功钉到桌面时的递增信号（由原生 `WidgetPinReceiver` 经统一通道派发）。
class WidgetPinnedSignalNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void notifyPinned() => state = state + 1;
}

final widgetPinnedSignalProvider =
    NotifierProvider<WidgetPinnedSignalNotifier, int>(
  WidgetPinnedSignalNotifier.new,
);

/// 桌面小组件 UI 动作分发通知器
class WidgetActionTriggerNotifier extends Notifier<WidgetUiAction?> {
  @override
  WidgetUiAction? build() => null;

  String? pendingTimeEntryId;
  bool pendingAutoPickPhoto = false;
  int? pendingWidgetId;

  /// 【A6】热力条深链携带的目标日期（已通过 parseIsoDate 校验合法）。
  DateTime? pendingFocusDay;

  void trigger(
    WidgetUiAction action, {
    String? entryId,
    bool autoPickPhoto = false,
    int? widgetId,
    DateTime? focusDay,
  }) {
    pendingTimeEntryId = entryId;
    pendingAutoPickPhoto = autoPickPhoto;
    pendingWidgetId = widgetId;
    pendingFocusDay = focusDay;
    state = action;
  }

  void clear() {
    pendingTimeEntryId = null;
    pendingAutoPickPhoto = false;
    pendingWidgetId = null;
    pendingFocusDay = null;
    state = null;
  }
}

final widgetActionTriggerProvider =
    NotifierProvider<WidgetActionTriggerNotifier, WidgetUiAction?>(
  WidgetActionTriggerNotifier.new,
);

/// 桌面小组件 Deep Link 调度器 Provider
final widgetDeepLinkHandlerProvider = Provider<WidgetDeepLinkHandler>((ref) {
  final handler = WidgetDeepLinkHandler(ref);
  handler.init();
  ref.onDispose(handler.dispose);
  return handler;
});

class WidgetDeepLinkHandler with WidgetsBindingObserver {
  WidgetDeepLinkHandler(this._ref);

  final Ref _ref;
  static const _channel = MethodChannel('com.poopedyet.app/widget');
  bool _initialized = false;
  int? _lastExternalDataVersion;
  String? _lastResumeDayKey;

  void init() {
    if (_initialized) return;
    _initialized = true;

    _channel.setMethodCallHandler(_onMethodCall);

    // 回到前台时补一次拉取。
    //
    // 原生侧只在「Dart 已就绪」之后才主动推链接，就绪之前一律排队。
    // 这里的 resume 补拉是第二道保险：某些 ROM 会在 Activity 冷启动的
    // 极早期就把 intent 交过来，那一刻 Flutter 引擎可能还没跑起来。
    WidgetsBinding.instance.addObserver(this);

    // 检查是否有冷启动时排队的 Deep Link
    unawaited(_checkPendingLink());
  }

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _channel.setMethodCallHandler(null);
    _initialized = false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // 回到前台时通过 PRAGMA data_version 轻量判断是否真的存在跨连接写入（如小组件后台写库），
      // 仅在版本变化、跨天或首次进入时才失效全量缓存，避免每次切回前台白白重查 14 个 Provider。
      unawaited(_refreshOnResumeIfChanged());
      unawaited(_checkPendingLink());
    }
  }

  Future<void> _refreshOnResumeIfChanged() async {
    final todayKey = formatYmd(DateTime.now());
    try {
      // 权衡说明：PRAGMA data_version 仅在「其他数据库连接」（如小组件后台引擎）写入后递增，
      // 不响应本连接自身写入；前提是所有主进程写库入口均显式调用 invalidateScopes/invalidateAllRecordProviders。
      final version = await _ref.read(databaseProvider).externalWriteVersion();
      final unchanged = _lastExternalDataVersion != null &&
          _lastResumeDayKey == todayKey &&
          version == _lastExternalDataVersion;
      _lastExternalDataVersion = version;
      _lastResumeDayKey = todayKey;
      if (unchanged) return;
    } catch (e) {
      if (kDebugMode) debugPrint('[WIDGET-DEEPLINK] 读取 data_version 失败，回退全量刷新: $e');
    }
    _invalidateDataProviders();
  }

  /// 记录当前外部写入游标（在 `poopedyet://sync` 已主动全量刷新后调用，防止紧接的 `resumed` 重复刷新）。
  Future<void> _recordExternalWriteCursor() async {
    try {
      _lastExternalDataVersion =
          await _ref.read(databaseProvider).externalWriteVersion();
      _lastResumeDayKey = formatYmd(DateTime.now());
    } catch (_) {}
  }

  Future<void> _checkPendingLink() async {
    try {
      final pending = await _channel.invokeMethod<String>('getPendingDeepLink');
      if (pending != null && pending.isNotEmpty) {
        await handleUri(pending);
      }
    } catch (e) {
      if (kDebugMode) debugPrint('[WIDGET-DEEPLINK] 检查排队链接异常: $e');
    }
  }

  Future<dynamic> _onMethodCall(MethodCall call) async {
    if (call.method == 'onDeepLink') {
      final link = call.arguments as String?;
      if (link != null) {
        await handleUri(link);
      }
    } else if (call.method == 'onWidgetPinned') {
      _ref.read(widgetPinnedSignalProvider.notifier).notifyPinned();
    }
  }

  Future<void> handleUri(String link) async {
    if (kDebugMode) debugPrint('[WIDGET-DEEPLINK] 收到小组件交互请求: $link');
    final uri = Uri.tryParse(link);
    if (uri == null || uri.scheme != 'poopedyet') return;

    final db = _ref.read(databaseProvider);

    try {
      if (uri.host == 'action') {
        if (uri.path == '/start') {
          // 一键开屙（支持指定家庭成员）：由 startPoop 内部统一触发一次快照同步，避免重复全量查询
          final pooperId = uri.queryParameters['pooperId'];
          await db.startPoop(
            pooperId:
                (pooperId != null && pooperId.isNotEmpty) ? pooperId : null,
          );
          _invalidateDataProviders();
          _ref.read(autoSyncCoordinatorProvider).requestImmediatePush('开屙打卡');
          if (kDebugMode) {
            debugPrint('[WIDGET-DEEPLINK] 一键开屙成功 (pooperId=$pooperId)');
          }
        } else if (uri.path == '/finish') {
          // 一键完成记录（批量结束时延后统一刷新一次快照）
          final recordId = uri.queryParameters['recordId'];
          if (recordId != null && recordId.isNotEmpty) {
            await db.endPoop(recordId, syncWidget: false);
          } else {
            // 缺少 recordId 时仅结束默认成员的进行中记录，避免误伤其他成员计时
            final defPooper = await (db.select(db.poopers)
                  ..where((t) => t.isDefault.equals(true)))
                .getSingleOrNull();
            if (defPooper != null) {
              final actives = await (db.select(db.poopRecords)
                    ..where(
                      (t) =>
                          t.pooperId.equals(defPooper.id) &
                          t.endedAt.isNull() &
                          t.endUnknown.equals(false),
                    ))
                  .get();
              for (final a in actives) {
                await db.endPoop(a.id, syncWidget: false);
              }
            }
          }
          _invalidateDataProviders();
          unawaited(WidgetSyncManager.sync(db));
          _ref.read(autoSyncCoordinatorProvider).requestImmediatePush('完成打卡');
          if (kDebugMode) debugPrint('[WIDGET-DEEPLINK] 一键完成记录成功');
        } else if (uri.path == '/create_manual') {
          // 呼起补录历史便签底表
          _ref
              .read(widgetActionTriggerProvider.notifier)
              .trigger(WidgetUiAction.backfill);
          if (kDebugMode) debugPrint('[WIDGET-DEEPLINK] 触发呼起补录便签底表');
        } else if (uri.path == '/create_new') {
          // 长按控制中心快捷磁贴：直接呼起「新建记录（开屙）」底表
          _ref
              .read(widgetActionTriggerProvider.notifier)
              .trigger(WidgetUiAction.createNew);
          if (kDebugMode) debugPrint('[WIDGET-DEEPLINK] 触发呼起新建记录底表');
        }
      } else if (uri.host == 'time_journal') {
        _ref
            .read(widgetActionTriggerProvider.notifier)
            .trigger(WidgetUiAction.openTimeJournal);
      } else if (uri.host == 'time_entry') {
        final entryId = uri.queryParameters['id'];
        final widgetId = int.tryParse(uri.queryParameters['widgetId'] ?? '');
        _ref.read(widgetActionTriggerProvider.notifier).trigger(
              WidgetUiAction.openTimeEntry,
              entryId: entryId,
              widgetId: widgetId,
            );
      } else if (uri.host == 'time_studio') {
        final entryId = uri.queryParameters['id'];
        final pickPhoto = uri.queryParameters['pickPhoto'] == '1';
        final widgetId = int.tryParse(uri.queryParameters['widgetId'] ?? '');
        _ref.read(widgetActionTriggerProvider.notifier).trigger(
              WidgetUiAction.openTimeStudio,
              entryId: entryId,
              autoPickPhoto: pickPhoto,
              widgetId: widgetId,
            );
      } else if (uri.host == 'time_meeting_confirm') {
        final entryId = uri.queryParameters['id'];
        _ref
            .read(widgetActionTriggerProvider.notifier)
            .trigger(WidgetUiAction.confirmTimeMeeting, entryId: entryId);
      } else if (uri.host == 'history') {
        // 本周热力条 (4×1) 点击：直达历史「明细」并筛出该日，同时定位首页日历
        // 日期用 parseIsoDate 校验合法性（拒绝 2026-02-31 这类会被静默进位的非法值）
        final targetDay = parseIsoDate(uri.queryParameters['date']);
        if (targetDay != null) {
          _ref
              .read(calendarViewProvider.notifier)
              .selectDay(targetDay, syncMonth: true);
        }
        _ref
            .read(widgetActionTriggerProvider.notifier)
            .trigger(WidgetUiAction.openHistory, focusDay: targetDay);
      } else if (uri.host == 'calendar') {
        // 定位日历某天（支持指定日期与默认今天）
        final dateStr = uri.queryParameters['date'];
        if (dateStr != null) {
          final parts = dateStr.split('-');
          if (parts.length == 3) {
            final y = int.tryParse(parts[0]);
            final m = int.tryParse(parts[1]);
            final d = int.tryParse(parts[2]);
            if (y != null && m != null && d != null) {
              final targetDay = DateTime(y, m, d);
              _ref.read(calendarViewProvider.notifier).selectDay(targetDay, syncMonth: true);
              if (kDebugMode) debugPrint('[WIDGET-DEEPLINK] 已定位日历到 $dateStr');
            }
          }
        } else {
          _ref.read(calendarViewProvider.notifier).selectDay(DateTime.now(), syncMonth: true);
          if (kDebugMode) debugPrint('[WIDGET-DEEPLINK] 已定位日历到今天');
        }
      } else if (uri.host == 'main') {
        // 仅唤醒主界面，保留用户当前浏览的日期上下文
        _invalidateDataProviders();
      } else if (uri.host == 'sync') {
        // 通知栏或小组件后台引擎完成写库后的应用内刷新指令：
        // 1. 失效数据缓存，不改变当前所在页签或日期；
        // 2. 先重载磁盘游标，若后台直传未完成再由主进程补推上云，避免重复推送或游标回退。
        _invalidateDataProviders();
        unawaited(_recordExternalWriteCursor());
        unawaited(
          _ref.read(autoSyncCoordinatorProvider).handleExternalWidgetMutation(),
        );
      }
    } catch (e) {
      if (kDebugMode) debugPrint('[WIDGET-DEEPLINK] 处理小组件动作失败: $e');
    }
  }

  void _invalidateDataProviders() {
    invalidateAllRecordProviders(_ref);
  }
}
