# PoopedYet v1.3.3 正式版

> 发布日期：2026 年 12 月 30 日  
> 亮点：App 内小组件 1:1 原生离屏预览 · 后台离线可靠补推 · 历史状态筛选与全链路体验精修

---

## 更新内容

### 新增
- **App 内小组件 1:1 原生离屏预览**：新增 `WidgetPreviewRenderer` 与 `NativeTimeWidgetPreview` / `NativePoopWidgetPreview`，管理页、装扮工坊与分享海报直接复用真实桌面 `RemoteViews` / `Canvas` 引擎纯内存出图（零磁盘副作用），支持槽位级合并淘汰、14 条 / 10MB 有界 LRU 缓存、滑块防抖与松手即时精确帧、跨午夜 / 整点与深浅色自动失效及海报导出预解码防空白帧。
- **后台离线/弱网可靠补推**：新增基于 Android 原生 `JobScheduler` 的 `SyncRetryJobService`（零三方依赖），切后台存在未送达变更时，联网后自动按指数退避静默补传；云同步面板同步透明展示本地待上传 `sync_outbox` 条数。
- **历史明细记录状态筛选**：新增「全部 / 已完成 / 进行中 / 未记结束」四态过滤（`HistoryRecordStatus`），打通筛选页、抽屉与 SQLite 查询，排查漏传或忘点结束记录更高效。
- **时光小组件配置按钮显隐控制**：新增 `getTimeWidgetConfig` 与 `configBtnMode`（`show` / `hide`），设置页可按需显示或隐藏桌面时光小组件右上角三点配置按钮。

### 优化
- **后台同步极速通道**：小组件 / 通知栏 / 补推任务支持 `includeTimeEntries: false` 仅同步排便核心增量，数百毫秒内完成推送。
- **进页转场与统计性能**：`SmoothPageRoute` 新增 `instantPush` 实现桌面小组件 Deep Link 零闪跳直达（返回仍保留完整手账视差手势）；以 `RepaintBoundary` + 14px 渐变边缘阴影替代整屏高斯模糊阴影消除掉帧；统计视图新增聚合结果缓存与路由推入动画门控。
- **分段胶囊与安全区统一**：`SettingsSegmented` 改为基于 `TextPainter` 与真实 `TextScaler` 测量并统一 `FittedBox(scaleDown)` 防大字号溢出；`SheetShell` 统一收紧全面屏小白条留白（`+4dp`）。
- **票根机场三字码补全**：补充丽江、大理、西双版纳、桂林等 31 个城市三字码，并将未匹配兜底词汉化为「出发 / 抵达」。
- **检查更新抽屉重构与精简**：将居中的 `AlertDialog` 更新弹窗重构为手帐风底部抽屉（`UpdateSheet`），展示版本跃迁胶囊、单一滚动富文本日志与底部固定操作栏；彻底移除启动自动静默检查、6 小时节流与「跳过此版本」冗余逻辑，仅保留主动按需检查。

### 修复
- **跨端 LWW 反杀防护**：24 小时超时自动收敛（`settleStaleRecords`）改为仅对本机默认成员执行，且兜底时间戳仅在原 `updatedAtMs` 上 `+1ms`，彻底杜绝反杀对方真实结束时间。
- **时光手帐置顶与文案修复**：修复 `pinnedTimeEntryProvider` 未置顶时强行抓第一条冒充置顶的问题；修复「机械里程表」方向词拼接错误（「还剩天」→「还剩 · 天」/ 4×4 方向词置顶）。
- **下载测速严重失真修复**：弃用逐 TCP chunk 微秒级 EWMA 测速，重构为基于单调时钟的滑动时间窗口测速器（`DownloadSpeedMeter`）+ 250ms 定时采样刷新（停滞超窗自动回落归零、断点续传隔离历史字节），并补齐小时档剩余时间格式化。
- **更新按钮切态动画异常修复**：移除下载状态面板外层 `AnimatedSize` 与底部操作栏高度的反向拉扯，并为各阶段操作栏补充独立 `ValueKey` 防止跨状态复用 `PressScaleTap` 缩放回弹残影；起步连接中提示「正在连接服务器…」。

---

## 安装包架构说明

- `PoopedYet-v1.3.3-arm64-v8a.apk`：主流 64 位 Android 手机首选
- `PoopedYet-v1.3.3-armeabi-v7a.apk`：32 位旧设备兼容包
- `PoopedYet-v1.3.3-x86_64.apk`：PC 模拟器 / x86_64 设备专用

> 完整校验值见同目录 `SHA256SUMS.txt`。本版本为正式签名 Release 构建，支持从 v1.2.2+ 平滑无损覆盖升级。
