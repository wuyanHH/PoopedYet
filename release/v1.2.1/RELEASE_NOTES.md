# 屙了么 PoopedYet v1.2.1 正式版发版说明

> 记录每一次舒畅时刻的温润手帐 · 纯本地优先 + 双通道多端云同步 · 温暖治愈系日历打卡

- 发布版本：v1.2.1（versionCode: 120100）
- 发版日期：2026 年 12 月
- 项目地址：[https://github.com/wuyanHH/PoopedYet](https://github.com/wuyanHH/PoopedYet)

---

## 本次更新内容

### 一、多人并发实时灵动胶囊与静默常驻通知体验升级

- **多人并发成组展示**：Android 实时通知（`PoopLiveService`）全面支持单人与多人同时如厕并发展示；2 人及以上同时计时时自动以 `GroupSummary` 成组呈现，每位成员拥有独立圆形头像、独立跳秒计时器与独立「完成打卡」操作按钮，结束其中一位后无缝退回或清理。
- **动态 Conversation 主位头像**：标准计时卡片绑定动态 `ShortcutInfoCompat` 激活系统 Conversation 布局，将成员正圆头像直接渲染在最左侧主位，彻底消除双圆冲突；自定义快捷卡片维持右侧抹茶绿「完成打卡」胶囊，锁屏及折叠态下无需展开即可一触完成。
- **静默常驻渠道 v7 与幂等去重**：通知渠道升级至 `poop_live_capsule_v7`，彻底杜绝顶部悬浮弹窗与提示音；新增展示签名幂等去重，消除重复刷新带来的视觉闪烁。

### 二、跨端实时云同步再提速 · 后台直传与水位线防护

- **小组件/通知栏后台直传上云**：在桌面小组件或通知栏点击「开屙 / 完成打卡」后，后台无界面引擎（`WidgetActionEntry`）立即尝试直传推送至云端（同时支持 Cloudflare D1 与 WebDAV v2），并自动维护跨进程游标与待补推标记（`sync.widgetPendingPush`），彻底解决“小组件打卡后不进 App 导致另一台手机一直显示进行中”的问题。
- **进行中记录活跃轮询与按需拉取**：前台协调器在存在进行中记录时自动启用活跃周期拉取；点开进行中记录详情页时按需触发静默拉取对齐。
- **Cloudflare D1 并发水位线防护**：服务端新增 `sync_seq_commits` 提交水位线表与单调推进机制，彻底杜绝高 `seq` 并发乱序先完成时导致拉取游标永久跳过未完成低 `seq` 变更的隐患。
- **SQLite 分块批量写库提速**：同步入库（成员、记录、备注、快捷模板与墓碑）全面升级为分块 Bulk Upsert，显著降低大批量同步时的事务与 SQL 开销。

### 三、全局轻提示与无损删除撤销体系

- **统一悬浮轻提示组件（`AppNotice`）**：全面替换原生黑底白字 `SnackBar`，与手帐白玉卡片及暖调弥散阴影保持视觉同源；首页单行轻提示自动停靠在右下角「开屙」悬浮按钮左侧空位并与其等高齐平，带操作按钮或双行富信息通知平滑贴底悬浮。
- **无损撤销恢复（Undo）**：补齐记录、备注与成员物理删除后的短时间撤销恢复能力（`restoreRecord` / `restoreNote` / `restorePooper`），点击「撤销」立即无损还原本地数据与关联备注，并同步撤回云端墓碑。

### 四、核心不变量加固、UI 精简与测试体系完善

- **22 条核心不变量形式化梳理与加固**：新增 [docs/invariants-and-proofs.md](https://github.com/wuyanHH/PoopedYet/blob/main/docs/invariants-and-proofs.md)，加固 `setDefaultPooper` 防空默认、记录结束态互斥与非负时长约束、严格单调时间戳及外键完整性；新增属性状态机测试（`test/property/`）与性能基准测试套件（`test/benchmarks/`）。
- **表单与设置页公共组件抽离**：抽离记录表单组件（`record_form_widgets.dart`）与设置页通用组件（`settings_widgets.dart`），大幅消除重复代码；更新检查复用本机 ABI 信息减少重复原生通道调用。

---

## 各架构发布包

| 文件名称 | 说明与推荐受众 | 体积 |
| --- | --- | --- |
| `PoopedYet-v1.2.1-arm64-v8a.apk` | 现代 Android 智能手机（64 位 ARM，推荐首选） | 14.66 MB |
| `PoopedYet-v1.2.1-universal.apk` | 全架构集成通用版（兼容所有 Android 32 / 64 位设备） | 33.71 MB |
| `PoopedYet-v1.2.1-armeabi-v7a.apk` | 早期 32 位 Android 旧机型 | 14.33 MB |
| `PoopedYet-v1.2.1-x86_64.apk` | PC Android 模拟器、Intel / AMD x86_64 平板设备 | 14.89 MB |

---

## SHA-256 完整性校验和

```text
2314129ba7bc522d2c756c939c73bf728e7d7ab0d22f85758ead1c29aa971de8  PoopedYet-v1.2.1-arm64-v8a.apk
60e96d6fc05ca3254491e8620e9ef851bde82e3e35fd24349b466314ea85cc11  PoopedYet-v1.2.1-armeabi-v7a.apk
9c88553294067ec30c58a0d3f190a727e59cb7678b5b0699d56d7747f4ecfa08  PoopedYet-v1.2.1-universal.apk
9b6485a0407f6faf4305109f1603b268ff453e78a8c4d73a442a79c0b96af01a  PoopedYet-v1.2.1-x86_64.apk
```

---

## 升级与数据安全说明

- 支持从 `v1.2.0` 及更早版本直接覆盖安装，内置自动数据库迁移，历史成员、记录、备注与快捷模板全部无损保留。
- 如同时部署了自建 Cloudflare Workers 同步后端，请同步应用最新的 `cloudflare/schema.sql`（含 `sync_seq_commits` 水位线表）并重新部署 Worker。
