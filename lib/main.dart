import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'src/app.dart';
import 'src/calendar/calendar_math.dart';
import 'src/data/security/credential_cipher.dart';
import 'src/legal/third_party_licenses.dart';
import 'src/state/calendar_data.dart';
import 'src/state/calendar_view.dart';
import 'src/state/settings.dart';
import 'src/state/time_journal.dart';
import 'src/widget/widget_action_entry.dart';

/// 桌面小组件「开屙 / 完成」的**后台入口**（原生按这个名字调用）。
///
/// ⚠ 必须定义在 `main.dart` 这个**根库**里，不能直接指向 `src/widget/` 下的函数：
/// Flutter 的 `DartEntrypoint` 只会在根库的顶层作用域解析函数名，
/// 放别处会直接报 `Could not resolve main entrypoint function`，
/// 表现就是「点了没反应、也不报错给你看」。
///
/// `@pragma('vm:entry-point')` 保证 AOT 构建不会把它当死代码瘦掉。
@pragma('vm:entry-point')
void widgetActionMain() => runWidgetActionEntrypoint();

Future<void> main() async {
  // SharedPreferences 的初始化是异步的。在这里 await 一次并通过 override 注入，
  // 业务代码里就能**同步**读设置 —— 否则每个用到设置的 widget 都得处理 loading 态，
  // 而设置项（每周起始日、字号）是日历布局的直接输入，不能等。
  WidgetsFlutterBinding.ensureInitialized();
  // 开启高刷屏幕触控重采样：对齐触控采样率与 120Hz VSync，消除慢速上下滑动时的阶梯微颤抖动
  GestureBinding.instance.resamplingEnabled = true;
  // 不阻塞 runApp()，尽快渲染首帧
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));

  // 把得意黑的 OFL 许可证注册进 Flutter 的许可系统，
  // 设置页的「开源许可」才能列出来（OFL 要求随分发附上）。
  registerThirdPartyLicenses();

  // 同步初始化轻量配置并预热 Keystore 凭据明文缓存（存量明文自动加密迁移）
  final prefs = await SharedPreferences.getInstance();
  await CredentialCipher.hydrate(prefs);

  // 创建根 ProviderContainer 并在首帧前极速并行预热主页本地 SQLite 数据（无启动页且零跳动）
  final container = ProviderContainer(
    overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
  );
  final today = container.read(todayProvider);
  final settings = container.read(settingsProvider);
  // dayRecordsProvider 为 autoDispose，先挂临时保活监听，待首帧 DaySection 接手后再释放
  final daySub = container.listen(dayRecordsProvider(today), (_, _) {});

  try {
    final futures = <Future<Object?>>[
      container.read(bootstrapProvider.future),
      container.read(activePoopersProvider.future),
      container.read(allPoopersProvider.future),
      container.read(holidaysProvider.future),
      container.read(dayRecordsProvider(today).future),
      container.read(staleRecordsProvider.future),
      container.read(monthBadgesProvider(normalizeMonth(today)).future),
      container.read(timeEntriesProvider.future),
    ];
    if (settings.defaultCalendarMode == CalendarMode.week) {
      final weekFirst = weekDaysOf(today, settings.weekStart).first;
      futures.add(container.read(weekBadgesProvider(weekFirst).future));
    }
    await Future.wait(futures).timeout(const Duration(milliseconds: 800));
  } catch (_) {
    // 预热超时或异常不阻断启动，首帧进入主页后仍会自然异步刷新
  }

  runApp(
    // 使用 UncontrolledProviderScope 复用已预热的根 container，首帧即可直接渲染完整日历与列表
    UncontrolledProviderScope(
      container: container,
      child: const PoopedYetApp(),
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback((_) => daySub.close());
}
