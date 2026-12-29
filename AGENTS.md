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
