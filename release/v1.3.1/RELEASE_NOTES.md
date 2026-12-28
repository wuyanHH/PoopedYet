# 屙了么 PoopedYet v1.3.1 正式版发版说明

> 记录每一次舒畅时刻的温润手帐 · 纯本地优先 + 双通道多端云同步 · 温暖治愈系日历打卡

- 发布版本：v1.3.1（versionCode: 130100）
- 发版日期：2026 年 12 月
- 项目地址：[https://github.com/wuyanHH/PoopedYet](https://github.com/wuyanHH/PoopedYet)

---

## 升级说明

- **平滑覆盖升级**：本版本沿用 `v1.2.2` / `v1.3.0` 的同一正式 Release 签名密钥，从上述版本升级可直接覆盖安装，全部本地成员、记录与备注数据无损保留。（若仍在使用 `v1.2.1` 及更早 `debug` 签名版本，请先通过云同步或本地备份保存数据，卸载旧版后再安装本版。）
- **无数据库架构变更**：本地 SQLite 维持 Schema v3，无需迁移；Cloudflare D1 与 WebDAV v2 同步服务端无需重新部署。

---

## 本次更新内容

### 一、桌面小组件「开始 / 结束」底层提速与交互修复

- **无界面后台引擎复用循环**：将原本「每个点击冷启动一次 FlutterEngine」重构为单引擎循环处理队列——动作落库并回推快照后，立即出队并释放广播，若队列仍有后续动作则直接复用本引擎处理，彻底消除连续点击的重复冷启动耗时。
- **「开启中…」即可直接点结束**：解除此前乐观启动态绑定空操作广播的限制，结束动作支持在尚无 `recordId` 时按成员 ID（`pooperId`）入队，由队列顺序保证先开始后结束，大幅缩短刚开屙就结束的等待延迟。
- **可打断的后台云同步**：空闲时才执行后台云同步，若期间又有新点击到达（`followUpArrived`），立即放弃等待同步让出引擎（未完成同步由 `kWidgetPendingPushKey` 兜底交由主进程补推），避免后续点击被慢网阻塞最长 4 秒。
- **消除主线程卡顿与防抖误吞**：将 `PoopLiveService.stop()` 中的活跃通知与动态捷径清理（Binder 调用）迁移至独立后台线程且保持幂等防误删；`WidgetDataProvider.saveSnapshot` 直接返回已解析 `JSONObject` 供实时服务复用，消除主线程对含 base64 头像快照的重复解析；结束动作被接受后清除 `start:` 防抖记录并定期清理过期条目，避免结束后紧接开屙被静默吞掉。
- **小组件深色模式按钮配色修复**：三款小组件的「完成打卡」按钮统一改用高对比度翡翠绿底配纯白字（浅色 `#2F7A4F` / 深色 `#358858`），修复深色模式下复用 `widget_ink` 导致白底白字不可读的问题。
- **死代码清理**：移除已无调用方的 `WidgetRenderHelper.buildNoOpPendingIntent` 及 `WidgetActionReceiver.ACTION_NOOP` 分支与常量。

### 二、统计视图 320ms 物理补间动效与历史明细打磨

- **机械翻页数字滚轮（`RollingNumberText`）**：抽离复用自日历标题的机械翻页数字滚轮组件，统一服务于日历月 / 周标题与统计页核心指标、百分比与频次；仅变化数位垂直滚入/滚出，静态前后缀锚定不动。
- **五大图表平滑物理补间**：统计视图核心指标与五大图表全面接入 320ms 物理补间动画；切换成员或时间周期时保持旧值骨架原地渲染，彻底消除整屏闪烁与突兀跳变。
- **历史页交互优化**：「明细 | 统计」双视图新增 `KeepAlive` 页面状态保持；顶部成员筛选横条在仅单成员时自动隐藏以释放首屏空间；高级筛选条件胶囊仅展示关键词与日期范围并支持逐项点击 `×` 移除。

### 三、全应用手账风弹窗与日期选期体系重构

- **全量替换原生日期与区间选择器**：新增手账风 `PoopDatePickerSheet`（单日选择 `showPoopDatePickerSheet` 与日期区间选择 `showPoopDateRangePickerSheet`）及统一区间摘要格式化函数 `formatPoopDateRangeSummary`。
- **历史筛选单行合并区间选择**：历史筛选页将起始与结束日期合并为单行区间选择器，从根源避免「开始晚于结束」，快捷时间范围（今天 / 最近 7 天 / 本周 / 本月 / 不限）支持自动高亮当前命中项。
- **弹窗规范收口**：统一全应用底部弹层经由 `showPoopSheet` + `SheetShell` 弹出，同步更新 `docs/design-system.md` §6a 与 `docs/review.md` 规范记录。

### 四、Android 页面转场与预测性返回手势兼容优化

- **统一手账视差横滑转场**：Android 端统一采用自研 `PoopPageTransitionsBuilder` + `SmoothPageRoute`（推入 260ms / 退场 220ms），避免与官方 `FadeForwards` 混用造成观感不一致。
- **厂商 ROM 返回手势兼容**：当系统上报预测性返回进度时，呈现 24dp 圆角浮卡 + 暖调投影 + 底页显露跟手预览；针对实测不推送实时进度的厂商 ROM（如 vivo，进度恒为 `0.000`），提交返回时自动切换为缓动曲线，与按钮返回观感一致。
- **文档与更新日志对齐**：修正 `changelog_page.dart`（v1.1.1 / v1.1.3）与 `docs/widget-spec.md` 中关于页面转场的过时类名与描述。

### 五、测试与质量保障

- 新增 `test/ui/poop_date_picker_sheet_test.dart`，同步更新 `test/ui/history_page_test.dart`、`test/ui/record_card_test.dart` 与 `test/ui/smooth_page_route_test.dart`。
- `dart analyze` 零告警，全量 418 项单元测试 / 组件测试 / 属性测试全部通过。

---

## 各架构发布包

| 文件名称 | 说明与推荐受众 | 体积 |
| --- | --- | --- |
| `PoopedYet-v1.3.1-arm64-v8a.apk` | 现代 Android 智能手机（64 位 ARM，推荐首选） | 12.80 MB |
| `PoopedYet-v1.3.1-armeabi-v7a.apk` | 早期 32 位 Android 旧机型 | 12.47 MB |
| `PoopedYet-v1.3.1-x86_64.apk` | PC Android 模拟器、Intel / AMD x86_64 平板设备 | 13.02 MB |

---

## SHA-256 完整性校验和

```text
c3197c9af48d103ea496740c2dab38a82131c82cfe25edbce971d90647141e35  PoopedYet-v1.3.1-arm64-v8a.apk
68100ff5ffd58dba71edec44fe90c2d4792a1eb3e70c133a085621cca051f75a  PoopedYet-v1.3.1-armeabi-v7a.apk
639e9244860de5eb69268abdcbc47ff55e1bc8dc269e26d1c42ad08b7a87b4b4  PoopedYet-v1.3.1-x86_64.apk
```
