# ==============================================================================
# PoopedYet (屙了么) R8 / ProGuard 混淆与保留规则
# ==============================================================================

# 保留泛型签名、内部类、外层方法及运行时注解（Drift / Kotlin 协程 / 插件反射依赖）
-keepattributes Signature,InnerClasses,EnclosingMethod,RuntimeVisibleAnnotations

# Flutter 引擎与插件基础保留规则
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.embedding.** { *; }

# 本项目 Android 四大组件、桌面小组件 Provider 与 XML 自定义视图
-keep class com.poopedyet.app.MainActivity { *; }
-keep class com.poopedyet.app.widget.WidgetConfigActivity { *; }
-keep class com.poopedyet.app.widget.WidgetFloatConfigActivity { *; }
-keep class com.poopedyet.app.widget.TimeWidgetConfigActivity { *; }
-keep class com.poopedyet.app.widget.TimeWidgetFloatConfigActivity { *; }
-keep class com.poopedyet.app.widget.*WidgetProvider { *; }
-keep class com.poopedyet.app.widget.WidgetActionReceiver { *; }
-keep class com.poopedyet.app.widget.WidgetPinReceiver { *; }
-keep class com.poopedyet.app.widget.TimeWidgetMidnightReceiver { *; }
-keep class com.poopedyet.app.widget.TimeWidgetAlarmReceiver { *; }
-keep class com.poopedyet.app.widget.TimeReminderReceiver { *; }
-keep class com.poopedyet.app.widget.MaxHeightScrollView { <init>(...); }
-keep class com.poopedyet.app.service.PoopLiveService { *; }
-keep class com.poopedyet.app.service.PoopTileService { *; }

# 常见 JDK / Kotlin / 插件无害缺失引用警告抑制
-dontwarn java.lang.invoke.**

# Flutter 引擎内嵌的 Play Store Deferred Components 可选类（本应用未使用动态模块分发）
-dontwarn com.google.android.play.core.splitcompat.**
-dontwarn com.google.android.play.core.splitinstall.**
-dontwarn com.google.android.play.core.tasks.**
