# 屙了么 PoopedYet v1.2.2 正式版发版说明

> 记录每一次舒畅时刻的温润手帐 · 纯本地优先 + 双通道多端云同步 · 温暖治愈系日历打卡

- 发布版本：v1.2.2（versionCode: 120200）
- 发版日期：2026 年 12 月
- 项目地址：[https://github.com/wuyanHH/PoopedYet](https://github.com/wuyanHH/PoopedYet)

---

## 升级与签名重要说明

- **首次启用正式 Release 签名密钥**：`v1.2.2` 起已切换为独立正式签名密钥（`release` 构建同步开启 R8 压缩）。从旧版（`v1.2.1` 及更早 `debug` 签名版本）首次升级到本版时，Android 系统会提示签名不一致：
  1. 请先在旧版中完成**云同步**或**导出本地 JSON 备份**；
  2. 卸载旧版后安装本版 `v1.2.2`；
  3. 恢复云同步或导入备份即可无损还原全部成员、记录、备注与快捷模板；
  4. **从 `v1.2.2` 起，后续所有新版本均可直接平滑覆盖升级。**
- **自建 Cloudflare Workers 后端提示**：如部署了自建 Cloudflare D1 同步服务端，请同步应用最新 `cloudflare/schema.sql`（含 `archive_updated_at` 字段）并重新部署 Worker。

---

## 本次更新内容

### 一、正式签名与 R8 包体极速瘦身

- **启用正式签名与 R8 混淆/资源裁剪**：配置正式 Release 签名自动加载（缺失密钥时平滑回退 `debug` 签名以保持干净检出可用），并开启 `isMinifyEnabled` 与 `isShrinkResources`，配套完整的 `proguard-rules.pro` 与 `keep.xml` 保护规则，确保四大组件、小组件 Provider 及 40 个动态查表图标零误删。
- **启动资源 WebP 化瘦身**：透明启动 Logo 与启动图转为高效 WebP 格式，主流 `arm64-v8a` 安装包体积由 14.66 MB 精简至 **12.99 MB**（全架构均瘦身约 1.6~1.7 MB）。

### 二、云同步内核与 Cloudflare D1 服务端加固

- **消除外键级联误删风险**：同步写库将 `_bulkUpsertRecords` / `_bulkUpsertNotes` 由 `INSERT OR REPLACE` 升级为 `ON CONFLICT DO UPDATE`，彻底杜绝同步更新记录时意外触发级联删除关联备注的隐患；修复推送游标代次与补拉漏点。
- **同步引擎模块化拆分**：将 Cloudflare D1 与 WebDAV v2 同步逻辑拆分为独立引擎（`cloudflare_sync_engine.dart` / `cloudflare_delta_applier.dart` / `webdav_sync_engine.dart`）与批量 DAO（`sync_batch_dao.dart`），结构更清晰、可测试性更强。
- **Cloudflare D1 并发与双时钟守卫**：`schema.sql` 补充 `archive_updated_at` 字段；服务端实现 `allocateNextSeq` 原子批处理、僵尸 `sync_inflight` 超时自动回收、成员墓碑级联删除双时钟守卫、备注复活孤儿守卫及 `/v2/pull` 按 batch seq 原子分页。

### 三、启动页、预测性返回与视觉交互精修

- **冷启动与深浅色图标优化**：消除冷启动首帧白屏与模糊图标遮罩，优化深浅色自适应启动图标表现，修复 Android 预测性返回手势预览与轻快横向退场体验。
- **日历与角标视觉打磨**：日历格信息胶囊改为全圆药丸通栏对齐并匹配成员头像弧角；日期栏「休/班」角标升级为 1:1 近似正方形印章并实现像素级垂直居中；修复设置页切换默认展示视图时实时预览高度跳动的问题。
- **标签管理排序与弹层体验升级**：标签管理页新增「手动 | 常用」排序切换（常用按真实历史使用次数降序，包含导入记录统计），统一前导槽宽消除切换抖动并修复标签名称过早截断问题；新建/补录/详情页的「便便感受」标签区重构为精确两行折叠 + 末行最右端极简小圆箭头展开/收起，且会话内锁定顺序防止勾选时原地乱跳。

### 四、工程架构拆分与全面回归测试

- **Android 原生模块化拆分**：拆分出 `ApkInstallHelper`、`BackupChannelHandler`、`NotificationPermissionHelper`、`LiveNotificationFactory`、`LiveSessionResolver`、`BasePoopWidgetProvider` 与 `WidgetRenderHelper`，并补齐 20 个桌面小组件动作图标与自适应启动图标入库。
- **仓库大幅瘦身**：移除未使用的 Windows 桌面端工程目录、重复设计字体与早期草稿大图，仅保留活跃生成脚本与参考原型。
- **测试体系补强**：新增同步、备份、更新、图标一致性与小组件快照全套回归测试（Flutter `391/391` 通过，Cloudflare Worker `12/12` 通过）。

---

## 各架构发布包

| 文件名称 | 说明与推荐受众 | 体积 |
| --- | --- | --- |
| `PoopedYet-v1.2.2-arm64-v8a.apk` | 现代 Android 智能手机（64 位 ARM，推荐首选） | 12.99 MB |
| `PoopedYet-v1.2.2-armeabi-v7a.apk` | 早期 32 位 Android 旧机型 | 12.67 MB |
| `PoopedYet-v1.2.2-x86_64.apk` | PC Android 模拟器、Intel / AMD x86_64 平板设备 | 13.21 MB |

---

## SHA-256 完整性校验和

```text
49651fefe418b4d641a5d3e7855526b47afd77e57179d8c874c326634305c28d  PoopedYet-v1.2.2-arm64-v8a.apk
9d7a5a618e28824e3c9add466d677443f3b4ee15b8015b209095ed20efb94922  PoopedYet-v1.2.2-armeabi-v7a.apk
90bec562e6c9bdc911a6b415a77246039e88cefe5e6f239afbd17283ad72be39  PoopedYet-v1.2.2-x86_64.apk
```
