# 屙了么 PoopedYet v1.2.0 正式版发版说明

> 记录每一次舒畅时刻的温润手帐 · 纯本地优先 + 双通道多端云同步 · 温暖治愈系日历打卡

- 发布版本：v1.2.0（versionCode: 106009）
- 发版日期：2026 年 12 月
- 项目地址：[https://github.com/wuyanHH/PoopedYet](https://github.com/wuyanHH/PoopedYet)

---

## 本次更新内容

### 一、统一「云同步」中心 · 新增 Cloudflare Workers + D1 多端增量同步

- 新增自建 **Cloudflare Workers + D1** 云端增量同步通道，支持无账号共享密钥接入；
- 本地发生增删改后 2 秒自动防抖推送、切后台立即冲刷挂起变更、回到前台 10 秒增量静默拉取；
- 云端以原子 LWW（Last-Write-Wins）与单调递增游标 `seq` 裁决并发写入，毫秒级多端对齐。

### 二、WebDAV 同步彻底重构升级为 v2

- 数据库底层从 Schema v1 平滑升级至 **Schema v2**，引入实体 `updated_at_ms` 毫秒时间戳、物理删除墓碑表（`sync_tombstones`）与增量账本（`sync_outbox`）；
- 成员改名/换头像/归档与取消归档、记录修改起止时间/改短耗时/更换所属人、备注改字/改短、快捷模板编辑以及物理删除均可准确双向同步，彻底根除“删后复活”与“只增不减”问题；
- 新增 HTTP `ETag` / `If-Match` 乐观锁自动重拉重试机制（兼容不支持条件请求的网盘返回 501 时自动降级直写）。

### 三、关键 Bug 与多端不变量修复

- **不同成员支持并行「正在屙」**：修复多端合并与服务端收敛边界，家里多个成员可同时开启各自进行中的计时，仅同成员并发多条进行中记录时保留最晚一条；
- **归档成员防孤儿唤醒**：某成员在甲端归档后若乙端新增更晚的打卡记录，同步后自动取消归档；
- **农历历法大修**：修复带闰月农历年份（如 2025 闰六月）离开闰月后下半年重入死循环及除夕识别失败 Bug，并改用 UTC 零点对齐规避夏令时偏移与 1900~2100 越界异常；
- **界面与筛选修复**：禁止对「未记结束 (`endUnknown`)」记录左滑误填入当前时间；修复跨天进行中漏检、历史筛选“本周”及桌面小组件不尊重用户每周起始日设置的问题；消除成员记录/备注 N+1 查询。

### 四、安全、隐私与性能细节加固

- **备份导出默认脱敏**：导出本地备份 JSON 默认剔除明文 WebDAV 密码与同步密钥，防止分享备份文件时泄露凭据；
- **头像裁剪压缩与纹理释放**：输出头像封顶 `192×192px`，释放旧解码纹理与临时裁剪 `ui.Image` 防 OOM；
- **Android 原生安全加固**：收紧 `FileProvider` 共享路径配置（移除高风险 `<root-path>`），外链跳转限制仅放行 `http` / `https`。

---

## 各架构发布包

| 文件名称 | 说明与推荐受众 | 体积 |
| --- | --- | --- |
| `PoopedYet-v1.2.0-arm64-v8a.apk` | 现代 Android 智能手机（64 位 ARM，推荐首选） | 14.66 MB |
| `PoopedYet-v1.2.0-universal.apk` | 全架构集成通用版（兼容所有 Android 32 / 64 位设备） | 33.70 MB |
| `PoopedYet-v1.2.0-armeabi-v7a.apk` | 早期 32 位 Android 旧机型 | 14.32 MB |
| `PoopedYet-v1.2.0-x86_64.apk` | PC Android 模拟器、Intel / AMD x86_64 平板设备 | 14.88 MB |

---

## SHA-256 完整性校验和

```text
1274f34329c15f39b3c869a0da88d6ed8a75a4ec527fca0244e3d98eb6d433d4  PoopedYet-v1.2.0-arm64-v8a.apk
4508d9a23df72d9120f04bd18ad6cc79c5f3b21130ea82c224e5438f91408149  PoopedYet-v1.2.0-armeabi-v7a.apk
b29eff912a25bf1d017ae2946ee5e198b24400943306085c111c27763c939ba3  PoopedYet-v1.2.0-universal.apk
b6b9c100a21685f489aadc2a6d4b76eeb4f3e58ea4891d11f4d82ec9cd7cb4bf  PoopedYet-v1.2.0-x86_64.apk
```

---

## 升级与数据安全说明

- 支持从 `v1.1.5` 及更早版本直接覆盖安装，内置 **Drift Schema v1 → v2** 自动升级迁移，历史成员、记录、备注与快捷模板全部无损保留。
- 如需接入自建 Cloudflare 实时云同步，请在安装后前往 **设置 → 云同步 → Cloudflare D1** 填写你的服务地址与 `SYNC_TOKEN`。
