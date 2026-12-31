# PoopedYet 项目工程与真机联调约束

## 1. 真机打包与无损覆盖安装
- **按需编译铁律**：日常代码修改、视觉调整或文档更新后，**未经用户明确指令，严禁自动执行 APK 编译或真机安装**；仅做静态分析（`flutter analyze`）、单元测试与 XML/语法校验。
- **应用包名**：`com.poopedyet.app`
- **正式签名**：真机默认安装正式签名 Release 包，密钥配置位于本地未入库的 `android/key.properties`（**严禁入库或泄露**）。
- **覆装流程**：用户要求打包/安装且检测到 ADB 真机在线时，必须先查真机 `versionCode` 与 `pkgFlags`（无 `DEBUGGABLE` 即正式签名），构建前清理 `build\app`，使用 `max(真机 versionCode, 本地 versionCode) + 1` 执行：
  ```powershell
  flutter build apk --release --target-platform android-arm64 --build-number=<N>
  adb -s <serial> install -r build\app\outputs\flutter-apk\app-release.apk
  ```
- **数据保护**：严禁擅自执行 `adb uninstall com.poopedyet.app` 清空本地记录；仅在确认版本更新、主进程拉起、`logcat` 无异常后才通知用户实测。

## 2. 公共日期/时间选择器全链路边界透传铁律
- 涉及以下公共组件时，必须保证边界参数（`firstDate` / `lastDate` / `minYear` / `maxYear`）沿调用链**逐级 100% 透传**：
  - `showPoopDatePickerSheet`（[poop_date_picker_sheet.dart](lib/src/ui/widgets/poop_date_picker_sheet.dart)）
  - `showYearMonthPickerSheet`（[year_month_picker.dart](lib/src/ui/calendar/year_month_picker.dart)）
  - `pickDateTime`（[pick_datetime.dart](lib/src/ui/records/pick_datetime.dart)）
  - `_LunarDatePickerSheet`（[time_entry_editor_sheet.dart](lib/src/ui/time_journal/time_entry_editor_sheet.dart)）
- **时光手帐等历史/远期日期场景**（如出生日期、纪念日、目标基准日）：调用每一级弹窗都必须显式传入 `firstDate: DateTime(1900, 1, 1)` 与 `lastDate: DateTime(2100, 12, 31)`，严禁在二级弹窗静默回落 `2015` 或 `now.year - 5`。

## 3. 分段胶囊 Tab 防溢出与全页面小白条安全区铁律
- **分段胶囊（`SettingsSegmented`）严禁按字符数硬算宽度**：必须基于 `TextPainter` 按当前真实 `TextScaler` 与 `TextDirection` 测量文案宽度；当父容器 `maxWidth` 小于自然宽度时自动切入等宽 `expanded` 模式，且每个选项文案**一律包裹 `FittedBox(fit: BoxFit.scaleDown)`**（严禁保留无缩放裸文字分支），彻底杜绝任何屏宽与字号下文字超出 Tab 滑块。
- **底部抽屉（`SheetShell`）唯一托管小白条安全区**：`SheetShell` 已统一处理 `MediaQuery.paddingOf(context).bottom`（仅留出舒适小白条间距 `+4.0`），业务子组件禁止再重复叠加底部大 `padding`，底部按钮组优先放入 `SheetShell.bottomBar` 并设置 `tapTargetSize: MaterialTapTargetSize.shrinkWrap`。
- **全屏列表页面统一兼容小白条**：所有使用 `SafeArea(bottom: false)` 的页面，若无 `bottomNavigationBar`，其可滚动列表底部 `padding` 必须叠加 `MediaQuery.paddingOf(context).bottom`，防止末行内容被全面屏手势横条遮挡。

## 4. 桌面小组件日夜间原子同步与对比度铁律
- **禁止经典模式写死文字色**：在 5 款打卡小组件（`QuickStart` / `Small` / `Medium` / `Large` / `WeekHeat`）的 `useClassic` 分支中，严禁使用 `ContextCompat.getColor` 将 ARGB 整数写死到 `RemoteViews`；必须走 `PoopWidgetStyler.setClassicTextColorRes`（API 31+ 动态 `@color/widget_*` 资源引用），防止系统切换深浅色时底色与文字色撕裂。
- **非经典模式强制双模式原子着色**：非 `classic` 皮肤一律走 `PoopWidgetStyler.resolvePair` + `setDynamicTextColor` / `setDynamicColorFilter` / `setDynamicBackgroundColor`（API 31+ 使用 `RemoteViews.setColorInt`）；`MainActivity.onConfigurationChanged` 在 `uiMode` 变更时异步触发全量刷新兜底。
- **进行中按钮与计时语义分离**：进行中按钮底色（`liveFill`）与计时文本色（`live`）必须分离，确保按钮白字对比度 ≥ `4.5:1` 且全量通过 `PoopWidgetStylerContrastTest`。
