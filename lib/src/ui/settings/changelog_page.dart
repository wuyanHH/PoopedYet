import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../theme/tokens.dart';
import '../widgets/settings_widgets.dart';

/// 版本更新日志数据项
class ChangelogItem {
  const ChangelogItem({
    required this.version,
    required this.date,
    required this.title,
    required this.highlights,
    this.isMilestone = false,
  });

  final String version;
  final String date;
  final String title;
  final List<String> highlights;
  final bool isMilestone;
}

/// 离线版本历史更新日志
const List<ChangelogItem> kAppChangelogs = [
  ChangelogItem(
    version: '1.4.0',
    date: '2026年12月',
    title: '全主题材质矩阵 · 14 款新皮肤与两款极简桌面小组件',
    isMilestone: true,
    highlights: [
      '【主题色彩与纸张材质矩阵】新增「樱粉 / 石墨 / 靛蓝」三套手账主题色（共 8 色），新增「暖米 / 冷白 / 灰蓝 / OLED 纯黑」四档纸张材质维度（独立叠加深浅模式，共 56 组有效矩阵全量通过 WCAG AA 对比度与 CIEDE2000 色差守卫）；修复抹茶/陶土/焦糖撞色问题，并新增深色头像色板与统一阴影/圆角/间距令牌；切主题即刻同步全部桌面小组件。',
      '【打卡小组件全量皮肤化与两款新形态】既有 2×2 / 4×2 / 4×4 打卡小组件均支持独立切换「经典 / 跟随主题 / 动态取色(Android 12+) / 卷纸手帐 / 健康色带 / 连续打卡 / 便签贴纸」7 套皮肤（老用户默认保留经典零变化）；新增「快捷胶囊 (2×1)」一键开屙实时计时与「本周热力条 (4×1)」7 格打卡强度直达历史页对应日期。',
      '【时光手帐 10 款新专属主题 + 4 款节日自动换肤】新增拍立得、黑板粉笔、植物生长(5 阶段)、登山海拔、集章册、双星星图、胶片三帧、电影票、演唱会门票、地铁卡 10 款原生高清 Canvas 直绘专属皮肤（App 内 1:1 同源预览）；新增春节红金、中秋月夜、圣诞松红、樱花季 4 款节日/季节限定自动换肤（预计算未来 400 天窗口，跨午夜自动退出恢复原皮肤）。',
      '【通用皮肤暗色适配与原图自动暗角】为暖纸、玫瑰、抹茶与通透磨砂补齐完整深色护眼色阶（可选「随深浅模式自动切暗」），提升磨砂底色不透明度确保白/中/黑三色壁纸下均 ≥ 4.5:1 对比度；原图背景新增基于 16×16 感知亮度的自动暗角调节。',
      '【工程底座与统计性能跃升】建立 skins.json → tool/gen_skins.dart 跨端皮肤单一真理源与一致性测试；拆分 Kotlin 渲染器并建立 16 条跨端 Golden 向量测试；统计升级为 SQL 标量聚合 + Isolate.run（5 万条查询与聚合从 2274ms 提速至 346ms）；引入 PRAGMA data_version 回前台增量感知与全仓 UI 规范守卫测试。',
      '【全系小组件高保真精修、装扮吸顶与细节体验升级】重构 17 款时光专属与 4 款节日主题高保真质感绘制并拆分线程安全工艺原语；装扮工坊预览区升级为固定吸顶紧凑舞台，补齐未保存离开确认抽屉、拍立得默认风景重置与海报设置同步；桌面三点浮窗补齐全部专属/节日主题网格与直达装扮台入口；小组件深链返回先回时光日子列表；车票/票根智能 520 语义防串味、动态见面表单标签、职场隐身模式全面脱敏与纪念日/整百/520/1314 限定彩蛋。',
      '【打卡小组件深浅模式原子同步与对比度全面加固】改造 5 款打卡小组件采用 API 31+ 动态资源与双模式原子着色（setClassicTextColorRes / setColorInt）并监听系统 uiMode 变更，彻底根除切换深浅模式后的黑底黑字/白底白字撕裂；分离进行中按钮底色与计时亮绿并提亮深色三级字色，全量通过 WCAG AA 对比度单测守卫；同步修复非经典皮肤下胶囊底图偶发消失与 Android 12+ 节日皮肤 Binder 超限隐患。',
    ],
  ),
  ChangelogItem(
    version: '1.3.3',
    date: '2026年12月',
    title: '真·单引擎原生小组件预览 · 离线可靠补推与体验精修',
    highlights: [
      '【App 内小组件 1:1 原生离屏预览】新增 WidgetPreviewRenderer 与 NativeTimeWidgetPreview / NativePoopWidgetPreview，管理页、装扮工坊与分享海报直接复用真实桌面 RemoteViews / Canvas 引擎纯内存出图（零磁盘副作用）；支持槽位级请求合并防积压、14 条 / 10MB 有界 LRU 内存缓存、滑块防抖与松手即时精确帧、跨午夜/整点及深浅色切换自动失效、海报导出预解码防空白帧，并在非 Android 或异常时平滑回退。',
      '【后台离线/弱网可靠补推与跨端 LWW 加固】新增 Android 原生 JobScheduler 补推服务（SyncRetryJobService），切后台有未送达变更时联网后自动按指数退避静默补传（兼容持久化受限 ROM）；后台/补推同步支持仅拉推排便核心增量提速至数百毫秒级；云同步面板新增本地待上传变更条数提示；24h 超时自动收敛改为仅对本机默认成员执行且时间戳仅 +1ms，杜绝跨端 LWW 反杀对方真实结束时间。',
      '【历史状态筛选与转场/统计性能提升】历史明细新增「全部 / 已完成 / 进行中 / 未记结束」记录状态筛选（同步打通筛选页、抽屉与 SQLite 查询）；统计页新增聚合结果缓存与路由推入动画门控消除冷进页卡顿；SmoothPageRoute 支持小组件 Deep Link 零闪跳直达（instantPush），并用 RepaintBoundary 与 14px 渐变边缘阴影替代整屏高斯模糊阴影消除进页掉帧。',
      '【细节打磨与防溢出/安全区规范固化】SettingsSegmented 改为基于 TextPainter + 真实 TextScaler 测量并统一 FittedBox(scaleDown) 防大字号溢出；SheetShell 统一收紧全面屏小白条安全区留白（+4dp）；修复机械里程表方向词拼接错误与未置顶强行抓第一条问题；补充 31 个城市机场三字码并汉化兜底词「出发 / 抵达」；支持自定义桌面时光小组件右上角三点配置按钮显隐。',
      '【检查更新抽屉重构与测速精度修复】将更新弹窗重构为手帐风底部抽屉（UpdateSheet），统一收拢固定底部操作栏；移除启动自动静默检查与跳过版本冗余入口，仅保留主动点击「检查新版本」；重构下载测速器为基于单调时钟的滑动时间窗口算法（DownloadSpeedMeter）并改用 250ms 定时采样，彻底修复微秒级 TCP 突发小包导致的速度虚高与停滞冻结问题；移除多余尺寸动画并为操作栏增加独立 Key，消除点击下载后的按钮切态跳动残影。',
    ],
  ),
  ChangelogItem(
    version: '1.3.2',
    date: '2026年12月',
    title: '时光手帐专属艺术主题 · 双尺寸原图裁剪与全规格自由缩放',
    highlights: [
      '【新增四大专属艺术主题（兼容 2×2 / 4×2 / 4×4）】相恋时光新增「情书邮戳」（暖米棉纸、航空红蓝细边、锯齿邮票邮戳与火漆蜡封，4×4 展开 5 节点时间轴与手帐便签）与「黑胶情歌」（暗酒红唱片、同心反光纹理、红标头像与音乐播放条）；手帐倒数新增「复古撕页日历」（朱红金属装订头、双活页环孔与叠页纸边，4×4 内嵌真实高亮迷你月历）；里程碑进度新增「机械里程表」（炭黑金属机身、凹陷翻页滚轮数字格、游标刻度槽，4×4 精确 100 格灯阵）。',
      '【全幅 Canvas 直绘与零偏移排版】四大专属主题与登机牌顶带全部采用高清 Canvas 直绘（TimeSpecialThemeRenderer），彻底免疫国产 ROM 字体度量偏移；全面避让右上角三点配置按钮，按真机 dp 换算放大辅文字号；相恋方卡改为上中下三段式舒展分布（头像放大至 36dp），宽卡头像翻倍放大至 40dp 且方向词同行对齐不重叠。',
      '【双尺寸原图独立裁剪与 EXIF 高清扶正】复用统一暗房裁剪内核支持 4×2 与 2×2 两套独立裁剪框（0 帧切换、附文字避让参考区）；原生端引入 ExifInterface 方向扶正与 BitmapRegionDecoder 局部高清解码，杜绝竖拍照片横倒与特写发糊；补齐未设原图防呆引导与全链路 widgetId 自动同步。',
      '【8 款互补规格预览与全量自由缩放】时光手帐桌面选择器补齐 2×2 / 4×2 互补入口与真实高清预览图；全系组件恢复 horizontal|vertical 自由缩放与随时切换组件风格，装扮台同步支持 4×2 / 2×2 / 4×4 三档实时预览；并固化公共日期/时间选择器 1900~2100 全链路边界透传铁律。',
    ],
  ),
  ChangelogItem(
    version: '1.3.1',
    date: '2026年12月',
    title: '桌面小组件极速响应 · 统计物理动效与手账选期升级',
    highlights: [
      '【桌面小组件点击「开始 / 结束」极速提速】后台无界面引擎新增连续动作复用循环与可打断云同步（pending 标记兜底补推），消除连续点击重复冷启动与最多 4 秒云同步阻塞；点击开始处于「开启中…」时即可直接点结束；前台通知与动态捷径清理迁至后台线程，消除主线程快照 JSON 重复解析与结束后防抖误吞。',
      '【小组件深色模式按钮配色修复】「完成打卡」按钮统一改用高对比度翡翠绿底配纯白字（浅色 #2F7A4F / 深色 #358858），修复深色模式下复用文字色导致白底白字不可读的问题。',
      '【统计物理补间动效与历史页升级】抽离机械翻页数字滚轮（RollingNumberText）至日历月/周标题与统计核心指标；统计五大图表全面接入 320ms 物理补间并保持切换成员/周期原地骨架渲染，消除整屏闪烁；历史「明细 | 统计」支持页面状态保持，单成员自动隐藏筛选条、高级条件支持单胶囊逐项移除。',
      '【全应用手账风弹窗与日期选期统一】全量替换原生日期与区间选择器为手账风 PoopDatePickerSheet，历史筛选改为单行合并日期区间选择并支持快捷区间高亮；统一全应用底部弹层为 showPoopSheet + SheetShell。',
      '【Android 转场与返回手势兼容优化】统一 Android 进出场为 PoopPageTransitionsBuilder 手账视差横滑；系统上报手势进度时展示 24dp 圆角浮卡预览，不推送进度的厂商 ROM 退场自动切换为缓动曲线，与按钮返回观感一致。',
    ],
  ),
  ChangelogItem(
    version: '1.3.0',
    date: '2026年12月',
    title: '布里斯托分型与健康统计 · 快捷磁贴与极速零跳动秒开',
    isMilestone: true,
    highlights: [
      '【布里斯托大便分类法（1~7 型）】新建、补录、详情与卡片支持一键选择布里斯托分型，自动划分为「偏干 / 理想 / 偏稀」健康区间；SQLite 升级至 Schema v3 自动迁移，全面打通本地 JSON 备份、Cloudflare D1 与 WebDAV v2 跨端同步。',
      '【健康趋势统计与 CSV 导出】历史页升级为「明细 | 统计」双视图并共享成员筛选，内置本周/本月/近90天/今年/全部多周期统计（核心指标、布里斯托形态分布、24h 高峰时段、频次趋势、高频标签 Top 5 与多成员对比），支持一键导出 UTF-8 BOM 防公式注入的 RFC 4180 标准 CSV 表格。',
      '【下拉控制中心快捷磁贴】新增 Android Quick Settings 快捷磁贴，任意界面下拉控制中心即可一键开屙或结束打卡（同步支持暗号模式与实时状态刷新）；长按磁贴直达应用内「新建记录（开屙）」界面；设置页「通知与实时胶囊」提供一键添加入口。',
      '【无启动页极速零跳动秒开】彻底移除耗时 1.4 秒的启动页浮动图标占位，改为纯底色无缝冷启动 + 首帧前极速预热本地 SQLite 数据，打开软件即一步呈现完整日历与记录列表。',
      '【图标精修、无损瘦身与桌面小组件体验升级】彻底消除品牌插画与 5 套自适应前景的边缘白晕与锯齿毛刺，桌面图标统一升级为日夜一致的暖纸微渐变（#FFFBF4 → #EFE4D2）；图片资产全量无损 WebP/PNG 压缩瘦身 48%+；小组件补齐 configuration_optional、新增系统添加成功回执接收器 WidgetPinReceiver，并针对 vivo OriginOS 等国产桌面升级 3 步手动添加指引与「立即回到桌面去添加」一键直达。',
    ],
  ),
  ChangelogItem(
    version: '1.2.2',
    date: '2026年12月',
    title: '正式签名与 R8 包体瘦身 · 同步内核加固与界面交互精修',
    highlights: [
      '【正式签名与 R8 极速瘦身】启用 Android 正式 Release 签名密钥与 R8 代码混淆及资源裁剪，配套完备的 ProGuard/Keep 保护规则与 WebP 启动图替换，主流 arm64-v8a 安装包体积由 14.66 MB 精简至约 13 MB；首次从旧版 debug 签名包升级需先通过云同步或本地备份保存数据，卸载旧版后再安装新版，后续版本可永久平滑覆盖升级。',
      '【云同步内核与 D1 服务端加固】同步写库升级为 ON CONFLICT DO UPDATE 消除外键级联误删备注风险，拆分为独立 Cloudflare/WebDAV 同步引擎与批量 DAO，修复游标代次与补拉漏点；Cloudflare D1 补充 archive_updated_at 字段、原子序号分配与僵尸并发锁自动回收。',
      '【启动页、预测性返回与视觉打磨】消除冷启动首帧白屏与模糊图标遮罩，修复深浅色自适应图标与 Android 预测性返回手势；优化日历格信息胶囊全圆通栏对齐与头像弧角匹配，日期栏休/班角标升级为 1:1 印章并像素级垂直居中，修复设置页切换默认视图时预览高度跳动。',
      '【标签排序与弹层体验升级】标签管理页新增「手动 | 常用」切换排序（常用按真实历史使用次数降序，含导入记录统计），锁定前导槽宽消除切换抖动并修复标签名称过早截断；新建/补录/详情页的「便便感受」标签区重构为精确两行折叠 + 最右端极简小圆箭头展开/收起，且会话内锁定顺序防勾选跳动。',
      '【工程瘦身与全面回归测试】Android 原生代码模块化拆分并补齐 20 个桌面小组件与启动图标入库，移除未使用的 Windows 桌面端目录与冗余设计草稿，补充同步、备份、更新、图标与小组件全套回归测试。',
    ],
  ),
  ChangelogItem(
    version: '1.2.1',
    date: '2026年12月',
    title: '多人并发灵动胶囊 · 跨端实时同步与全链路稳定性加固',
    highlights: [
      '【多人并发实时灵动胶囊】Android 实时通知升级支持单人与多人同时如厕成组展示（GroupSummary），每位成员均拥有独立圆头像、独立跳秒计时器与一键「完成打卡」按钮；标准计时卡片绑定动态 Conversation 布局消除双圆冲突，通知渠道升级为 v7 静默常驻，彻底杜绝顶部悬浮弹窗与重复闪烁。',
      '【跨端实时云同步再提速】桌面小组件与通知栏后台引擎写库后支持直接静默推送上云（兼容 Cloudflare D1 与 WebDAV v2），并自动维护跨进程游标与待补推标记；进行中记录开启前台活跃轮询与详情页按需拉取，另一台设备可秒级感知状态变化；新增 SQLite 分块批量写库（Bulk Upsert），大幅提升大批量同步吞吐。',
      '【Cloudflare D1 并发水位线防护】服务端引入提交水位线表（sync_seq_commits），彻底杜绝高 seq 并发乱序先完成时导致拉取游标跳过未完成低 seq 变更的隐患。',
      '【全局轻提示与删除撤销】新增统一悬浮轻提示与操作通知组件（AppNotice）全面替换原生黑底 SnackBar，首页自动避让并对齐右下角悬浮按钮；补齐记录、备注与成员物理删除的无损撤销恢复（Undo）与同步墓碑撤回闭环。',
      '【22 条核心不变量加固与测试】系统梳理并加固数据库、合并引擎与公农历历法 22 条核心不变量（含 setDefaultPooper 防空默认、结束态互斥非负时长校验与严格单调时间戳），新增属性状态机与性能基准测试覆盖。',
    ],
  ),
  ChangelogItem(
    version: '1.2.0',
    date: '2026年12月',
    title: '统一云同步中心 · Cloudflare D1 实时同步与同步 v2 内核',
    isMilestone: true,
    highlights: [
      '【新增 Cloudflare Workers + D1 增量同步】接入自建 Cloudflare 云端增量推拉通道：本地改动 2 秒防抖上传、切后台自动冲刷、回前台静默拉取，支持多设备毫秒级 LWW 冲突裁决与跨端即时同步。',
      '【WebDAV 同步彻底升级为 v2】数据库底层全面升级为 Schema v2，引入实体修改时间戳与物理删除墓碑表（sync_tombstones）：删除、改名、换头像、修改起止时间/所属人、改短备注均可准确双向同步，彻底解决删除复活与覆盖回退问题；新增 HTTP ETag 乐观锁并发重试，防止多端同时写入互相覆盖。',
      '【不同成员支持并行「正在屙」】修复多端合并和本地约束边界，家里不同成员可同时各自进行中计时；若归档成员在另一端有更晚新记录会自动唤醒，避免历史记录变成孤儿。',
      '【修复】农历历法计算修复带闰月年份下半年循环锁死与夏令时偏移问题，传统大节与超范围日期稳定精确；修复左滑未记结束记录误填当前时间、跨天进行中漏检、历史筛选“本周”及小组件周起始日与用户设置不一致的问题。',
      '【隐私安全与内存优化】导出本地备份 JSON 默认剔除 WebDAV 明文密码与同步密钥，防范分享文件泄露凭据；头像裁剪输出封顶 192×192px 并及时释放离屏 GPU 图像纹理；收紧 Android FileProvider 共享目录与外链协议白名单校验。',
    ],
  ),
  ChangelogItem(
    version: '1.1.5',
    date: '2026年10月',
    title: '关于页新增开源主页入口 · 自动检查间隔缩短至 6 小时',
    highlights: [
      '【开源项目主页入口】「关于屙了么」的协议与致谢区新增 GitHub 仓库主页入口：点击唤起浏览器直达项目主页，浏览器不可用时自动复制链接兜底；长按任意位置可直接复制仓库地址。',
      '【自动检查更勤快】启动静默检查更新的节流间隔由 24 小时缩短为 6 小时——发版节奏加快后，新版本能更快送达，仍保持无更新时全程无声、不打扰；设置页副标题同步更新。',
    ],
  ),
  ChangelogItem(
    version: '1.1.4',
    date: '2026年10月',
    title: '灵动胶囊全新表盘图标 · 更新检查重试与包体瘦身',
    highlights: [
      '【灵动胶囊大图标焕新】通知大图标改为动态绘制的「落叶黄表盘卷纸时钟」圆形徽章，与主页、开屙按钮及桌面小组件的视觉规范同源，告别老旧的闹钟便便图标；状态栏小图标同步重绘。',
      '【不再亮起桌面角标】通知渠道升级为 v6，关闭桌面图标小红点与未读数字角标——进行中的如厕计时是前台服务，不是未读消息；同时关闭通知灯光，仅保留静默计时；旧渠道 v3 / v4 / v5 一并清理。',
      '【修复】断网或请求超时时，启动自动检查不再把「检查时间」提前落盘。原先失败也算「查过了」，二十四小时节流会吞掉网络恢复后的第一次检查；现在只有成功拿到线上版本信息才落盘，恢复联网后下次启动即可重新检查。',
      '【更新检查自动重试】检查更新的网络请求在超时后自动重试一次（连接超时放宽到 12 秒），弱网环境下首次冷启动的检查成功率明显提高。',
      '【修复】物理删除成员后不再出现「全家没有默认人」的空档：删除事务内补上兜底闭环，若删掉的是唯一默认人或最后一名成员，会自动提拔或补建「我」，日历打卡立即可用。',
      '【修复】补录历史记录后，桌面小组件与锁屏灵动胶囊立即同步刷新，与打卡、编辑、删除行为保持同一推流闭环。',
      '【安装包瘦身约 2.37MB】五张设计过程草稿与重复大图（品牌规范底稿、9:16 启动底图等）从打包资源目录迁出归档，安装包体积直接下降；工程内未被引用的历史兼容组件一并移除。',
    ],
  ),
  ChangelogItem(
    version: '1.1.3',
    date: '2026年10月',
    title: '设置页拆分四个专页 · 日历字号溢出修复与胶囊过渡打磨',
    highlights: [
      '【设置页拆分成四个专页】原先一整页的长列表按用途拆开：「外观与主题」负责深浅模式与五套手账色系，「日历与打卡视图」负责默认视图、每周起始日、排序、格内字号与角标，「通知与实时胶囊」负责实时胶囊开关与厂商适配说明，「关于屙了么」负责版本、更新与开源许可。找设置项不用再一路往下滚。',
      '【实时胶囊可单独关闭】新增「开屙实时灵动胶囊」总开关，默认开启。关闭后开屙不再展示前台通知，也不再启动前台服务；原生侧补充 stopLiveIsland 通道方法，运行中可立即收掉胶囊。',
      '【修复】系统字号放大到 1.3× 时，日历格底部溢出 1 像素（真机上表现为格子下方一条黄黑警戒条）。格高预算漏算了徽标行实际的 15px 行高与日期数字外层 1px 内边距，两处补齐后 1.3× 下仍有余量。',
      '【修复】左右滑动切换月份时偶发的布局时序异常。日历卡的高度动画原先用零时长，会走 AnimationController 的同步通知分支，在布局过程中把自身标脏；改为 1ms 后走 ticker 分支，值的变化发生在帧回调里。',
      '【便便感受胶囊】选中与取消改为整套联动过渡：底色、描边、阴影与文字颜色同时淡入淡出，不再出现「胶囊变色了但文字还在跳」；点击时也不再引起位置重排。',
      '【页面转场】接入统一 PageTransitionsTheme 与 SmoothPageRoute：Android 使用自研 PoopPageTransitionsBuilder（手账视差横滑 + 系统预测性返回预览，兼容不推送手势进度的厂商 ROM），iOS 使用原生 Cupertino 滑入，桌面使用 FadeForwards，方向关系在各平台都符合直觉。',
      '【沉浸式边到边】接入 edgeToEdge 与透明系统导航栏，关闭导航栏对比度强制，内容延伸到状态栏与手势条之后，不再出现一条硬边色带。',
      '【记录详情】已完成的记录，底部主按钮由「完成」降为次要样式的「关闭」。它本来就只是关掉弹层，不该以焦糖渐变大按钮的姿态冒充一个可执行的动作；只有进行中的记录才保留「完成打卡」。',
      '【防社死暗号入口迁移】暗号模式开关并入「桌面小组件」管理页，切换后立即重推小组件快照，桌面文案即时生效。',
      '【厂商胶囊兼容】通知渠道升级为 v5 并显式清理 v3 / v4 残留，避免旧渠道被系统静音降级的设置带过来；补齐 vivo 原子岛、小米焦点通知与 ColorOS 流体云的识别字段。',
    ],
  ),
  ChangelogItem(
    version: '1.1.2',
    date: '2026年10月',
    title: '桌面小组件交互全面修复 · 换人浮层重做与冷启动稳定性',
    highlights: [
      '【换人不再打开 App】点小组件成员区改为在独立任务里弹出浮层，不再把整个应用拽到前台，关掉浮层即回到桌面；',
      '【换人浮层重做】遮罩改为随窗口淡入、卡片自下而上滑入，去掉系统 Dialog 那套没有过渡的变暗与老旧缩放动画；',
      '【换人浮层不再卡顿】成员头像改为后台解码 + 内存缓存，列表高度在测量阶段一次算好，消除弹出时先铺满再缩回的抖动；',
      '【修复】记录详情里点底部「完成」只关闭弹层、并没有真正结束记录的问题，进行中的记录现在会真的写入结束时间；',
      '【修复】锁屏胶囊 / 通知栏的「完成打卡」在应用冷启动时被丢弃的问题，改为主界面就绪后再交付待处理动作；',
      '【修复】应用进程未在后台时，点小组件「现在开屙 / 完成打卡」毫无反应的问题，后台引擎初始化回归主线程并保活到动作落库；',
      '【修复】换人浮层点卡片空白处会误把浮层关掉的问题，并补齐成员行的按压反馈。',
    ],
  ),
  ChangelogItem(
    version: '1.1.1',
    date: '2026年10月',
    title: '应用内直下安装 · 预测性返回手势与滚动性能治理',
    highlights: [
      '【应用内直下安装】更新弹窗支持应用内流式下载 APK，实时显示百分比、速度与剩余时间，下载完一键拉起系统安装器；',
      '【静默后台下载】点「后台下载并隐藏」后弹窗关闭、下载继续，通知栏不出现任何下载通知，主页只留一条可收起的迷你进度环；',
      '【断点续传】下载中断或进程被杀后，下次从已下载字节处继续，不必重下整个安装包；',
      '【富文本更新日志】发布说明以手帐风富文本渲染（标题、列表、加粗、代码、链接），顶部给出体积与「新增 / 优化 / 修复」条目计数；',
      '【预测性返回手势】页面转场接入 PageTransitionsTheme 与 SmoothPageRoute（PoopPageTransitionsBuilder），Android 14+ 在系统上报手势进度时拖动返回可实时预览上一页；',
      '【滚动流畅度治理】打卡卡片刻意去掉整卡阴影与多余裁剪、日历格改用常驻容器、当日列表去掉外层 AnimatedSwitcher，翻月与滑动更跟手；',
      '【修复】点击「其他架构安装包」连续切换时，旧任务的取消与失败不再覆盖新任务的下载状态。',
    ],
  ),
  ChangelogItem(
    version: '1.1.0',
    date: '2026年10月',
    title: '桌面小组件 2.0 体系 · 专属成员绑定与自动云同步',
    isMilestone: true,
    highlights: [
      '【桌面小组件 2.0 全面进化】新增 34 种成员专属矢量图标头像体系，支持按成员定制专属小组件；',
      '【长按小组件配置向导】新增 WidgetConfigActivity，长按桌面小组件即可即时指派成员与偏好；',
      '【桌面小组件管理专页】设置页新增「桌面小组件」预览与管理面板，包含高清实机渲染效果与添加指南；',
      '【全场景自动云同步】新增轻量后台自动云同步，打卡、编辑、删除后自动静默推送到 WebDAV；',
      '【应用内智能更新与芯片架构识别】深度联动 GitHub Releases，按手机芯片（arm64-v8a 等）精准分发与下载更新；',
      '【手帐转场动画与触觉体验打磨】全链路接入自研 SmoothPageRoute 平滑手帐翻页转场动效。',
    ],
  ),
  ChangelogItem(
    version: '1.0.0',
    date: '2025年03月',
    title: '正式版里程碑首发 · 身心畅快之作',
    isMilestone: true,
    highlights: [
      '【桌面小组件就绪】小号撕历打卡 (2×2)、中号手帐周历 (4×2)、大号健康工作台 (4×4) 全面就绪，支持桌面一键开屙与完事；',
      '【状态栏胶囊与锁屏秒表】开始排便时常驻系统级秒表，支持各大厂商胶囊识别，锁屏支持一键完成打卡；',
      '【WebDAV 云端同步与恢复】支持坚果云/自建 NAS 备份与分类细粒度还原，新增智能折叠与紧凑排版；',
      '【暗号模式】开启后将便便词汇转化为“深度放空”与“身心减负”，公共场合随心记；',
      '【自研头像裁剪与便签速记】支持自定义成员头像圆形裁剪缩放，便便感受标签智能高频排序；',
      '【首启体验优化】修复首启日历提示条响应式收起 Bug，升级为丝滑平滑收折；',
      '【绝对纯单机隐私承诺】无任何后台恶意识别、无埋点无网络追踪，数据 100% 存在本地。',
    ],
  ),
  ChangelogItem(
    version: '0.3.3',
    date: '2025年03月',
    title: '小组件深度集成与厂商胶囊优化',
    highlights: [
      '深度适配 vivo OriginOS、小米 HyperOS、OPPO 流体云状态栏胶囊；',
      '新增小组件深链路由，桌面点击秒级跳转打卡；',
      '优化节假日排班数据离线打包，节假日角标展示更准确。',
    ],
  ),
  ChangelogItem(
    version: '0.3.0',
    date: '2025年02月',
    title: '暗号模式与多成员手帐周历',
    highlights: [
      '新增多成员管理体系，全家每个人拥有独立便便色彩与头像；',
      '上线经典撕历与周历手帐视图，顺畅连击天数 (Streak) 实时统计；',
      '引入得意黑斜体展示字体，强化复古手帐美学。',
    ],
  ),
  ChangelogItem(
    version: '0.2.0',
    date: '2025年01月',
    title: '本地 JSON 备份与离线分享',
    highlights: [
      '支持全量本地数据导出为通用 JSON 备份文件；',
      '集成系统级安全 FileProvider，支持通过微信、QQ、本地文件管理器分享与导入；',
      '支持补录过去历史时间段的排便记录。',
    ],
  ),
  ChangelogItem(
    version: '0.1.0',
    date: '2024年12月',
    title: '屙了么初代诞生',
    highlights: [
      '“一次点击开屙，轻松记录身心”，确立极简操作交互；',
      '纯本地 SQLite 数据库架构建立，极速秒启，告别臃肿。',
    ],
  ),
];

/// 离线版本历史更新日志页面
class ChangelogPage extends StatelessWidget {
  const ChangelogPage({super.key});

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return SettingsScaffold(
      title: '版本更新日志',
      child: ListView.builder(
        padding: EdgeInsets.fromLTRB(16, 12, 16, 24 + bottomInset),
        itemCount: kAppChangelogs.length,
        itemBuilder: (context, index) {
          final item = kAppChangelogs[index];
          final isLast = index == kAppChangelogs.length - 1;

          return _TimelineNode(
            item: item,
            isLast: isLast,
          );
        },
      ),
    );
  }
}

class _TimelineNode extends StatelessWidget {
  const _TimelineNode({
    required this.item,
    required this.isLast,
  });

  final ChangelogItem item;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 左侧时间线轴
          SizedBox(
            width: 24,
            child: Column(
              children: [
                Container(
                  width: item.isMilestone ? 14 : 10,
                  height: item.isMilestone ? 14 : 10,
                  decoration: BoxDecoration(
                    color: item.isMilestone ? t.brandFill : t.brandSoft,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: item.isMilestone ? Colors.white : t.brandInk,
                      width: 2,
                    ),
                    boxShadow: item.isMilestone
                        ? [
                            BoxShadow(
                              color: t.brandFill.withValues(alpha: 0.35),
                              blurRadius: 6,
                              spreadRadius: 1,
                            ),
                          ]
                        : null,
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      color: t.lineSoft.withValues(alpha: 0.7),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),

          // 右侧卡片内容
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 20),
              child: RepaintBoundary(
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: t.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: item.isMilestone
                          ? t.brandInk.withValues(alpha: 0.35)
                          : (t.isDark ? t.line : t.lineSoft),
                    ),
                  ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: item.isMilestone ? t.brandFill : t.paperDeep,
                            borderRadius: BorderRadius.circular(PoopRadii.pill),
                          ),
                          child: Text(
                            'v${item.version}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: item.isMilestone ? Colors.white : t.ink,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          item.date,
                          style: TextStyle(fontSize: 11.5, color: t.ink3),
                        ),
                        if (item.isMilestone) ...[
                          const Spacer(),
                          Icon(LucideIcons.crown, size: 14, color: t.brandInk),
                        ],
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      item.title,
                      style: displayStyle(
                        size: 14.5,
                        letterSpacing: 0.3,
                        color: item.isMilestone ? t.brandInk : t.ink,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...item.highlights.map(
                      (h) => Padding(
                        padding: const EdgeInsets.only(bottom: 5),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '• ',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: t.brandInk,
                              ),
                            ),
                            Expanded(
                              child: Text(
                                h,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: t.ink2,
                                  height: 1.45,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            ),
          ),
        ],
      ),
    );
  }
}
