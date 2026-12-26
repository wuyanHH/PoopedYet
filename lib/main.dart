import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'src/app.dart';
import 'src/legal/third_party_licenses.dart';
import 'src/state/settings.dart';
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

  // 与 SharedPreferences 并行预热启动页高清插画资产字节，零额外耗时消除首帧空白闪烁
  final prefsFuture = SharedPreferences.getInstance();
  await Future.wait([
    prefsFuture,
    rootBundle
        .load('assets/images/splash_logo_transparent.webp')
        .then<void>((_) {})
        .catchError((_) {}),
  ]);
  final prefs = await prefsFuture;

  runApp(
    // ProviderScope 必须包在最外层：databaseProvider 的生命周期挂在它上面，
    // ProviderScope 销毁时数据库连接才会跟着关掉。
    ProviderScope(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      child: const PoopedYetApp(),
    ),
  );
}
