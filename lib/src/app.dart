// CupertinoPageTransitionsBuilder 在 cupertino 包里（material 不导出它）。
// 这里只借用它的转场实现，UI 仍然是 Material。
import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'state/settings.dart';
import 'state/sync_state.dart';
import 'theme/tokens.dart';
import 'ui/splash/splash_screen.dart';
import 'ui/widgets/smooth_page_route.dart';

/// 应用根组件。
class PoopedYetApp extends ConsumerWidget {
  const PoopedYetApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 仅订阅主题色与深浅模式，避免修改每周起始日/排序/通知等设置时整树重建 MaterialApp
    final (:themeColor, :themeMode) = ref.watch(
      settingsProvider.select(
        (s) => (themeColor: s.themeColor, themeMode: s.themeMode),
      ),
    );

    // 挂上自动同步协调器。watch 一次就够 —— 它在内部注册生命周期监听
    // 与数据表变更监听，整个 App 生命周期只跑一份。
    // 没配置 WebDAV 时它什么都不做，用户不会感知到它的存在。
    ref.watch(autoSyncCoordinatorProvider);

    final lightTokens = PoopTokens.create(
      color: themeColor,
      isDark: false,
    );
    final darkTokens = PoopTokens.create(
      color: themeColor,
      isDark: true,
    );

    // 确定当前的实际亮暗主题，设置沉浸式系统栏与底部导航条
    final isDark = switch (themeMode) {
      AppThemeMode.dark => true,
      AppThemeMode.light => false,
      AppThemeMode.system =>
        MediaQuery.platformBrightnessOf(context) == Brightness.dark,
    };

    final overlayStyle = SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarContrastEnforced: false,
      systemNavigationBarIconBrightness:
          isDark ? Brightness.light : Brightness.dark,
      systemNavigationBarDividerColor: Colors.transparent,
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: MaterialApp(
      title: '屙了么',
      debugShowCheckedModeBanner: false,

      // 不配这一段的话，Material 的日期/时间选择器会突然冒出英文界面 ——
      // 补录页要用到 showDatePicker / showTimePicker。
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('zh', 'CN')],
      locale: const Locale('zh', 'CN'),

      theme: _buildTheme(lightTokens, Brightness.light),
      darkTheme: _buildTheme(darkTokens, Brightness.dark),
      themeMode: themeMode.toFlutterThemeMode(),
      home: const SplashScreen(),
      ),
    );
  }

  ThemeData _buildTheme(PoopTokens t, Brightness brightness) {
    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: t.paper,
      colorScheme: ColorScheme.fromSeed(
        seedColor: t.brandFill,
        brightness: brightness,
        surface: t.surface,
      ),
    );

    return base.copyWith(
      // 设计令牌挂上 ThemeExtension，业务代码用 `context.tokens` 取。
      extensions: [t],

      // 各平台页面转场配置：
      // Android 采用专属 PoopPageTransitionsBuilder：常规进出为丝滑手账视差横滑，
      // 系统启用预测性返回手势时自动呈现 24dp 圆角 + 暖调投影 + 底页压暗浮卡预览；
      // iOS / macOS 保留原汁原味的 Cupertino 水平推入过渡；桌面端使用 FadeForwards。
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PoopPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.fuchsia: FadeForwardsPageTransitionsBuilder(),
        },
      ),

      textTheme: base.textTheme.apply(
        bodyColor: t.ink,
        displayColor: t.ink,
      ),

      appBarTheme: AppBarTheme(
        backgroundColor: t.paper,
        surfaceTintColor: Colors.transparent,
        foregroundColor: t.ink,
        elevation: 0,
        centerTitle: false,
      ),

      // 水波纹用主题强调色软底。
      splashColor: t.brandSoft,
      highlightColor: t.brandSoft.withValues(alpha: 0.5),

      dividerTheme: DividerThemeData(color: t.line, thickness: 1, space: 1),

      // 全局 SnackBar 规范：与手帐白玉卡片和温润质感完全同源，消除刺眼黑块
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: t.surface,
        contentTextStyle: TextStyle(
          color: t.ink,
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: t.lineSoft.withValues(alpha: t.isDark ? 0.35 : 0.8),
            width: 1.0,
          ),
        ),
        elevation: 6,
      ),
    );
  }
}
