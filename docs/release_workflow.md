# 屙了么 PoopedYet 标准版本发布流程规范 (Release Workflow SOP)

> 本文档定义「屙了么 PoopedYet」项目从日常开发完毕到正式上线发版的标准作业程序（SOP）。  
> 后续所有新版本（如 `v1.0.1`、`v1.1.0` 等）的构建、归档、提交与发布，均严格遵循以下 6 个标准化阶段执行。

---

## 流程概览

```
                       「屙了么 PoopedYet」标准发版流水线
 ┌─────────────┐     ┌─────────────┐     ┌─────────────┐     ┌─────────────┐
 │ 1.版本与日志 │ ──> │ 2.生产编译   │ ──> │ 3.本地归档   │ ──> │ 4.Git打标   │
 │   规范对齐  │     │   架构分包  │     │   哈希校验  │     │   推送到云端│
 └─────────────┘     └─────────────┘     └─────────────┘     └─────────────┘
                                                                    │
                                                                    ▼
                                                         ┌──────────────────┐
                                                         │ 5.GitHub Release │
                                                         │   资产上传与验证 │
                                                         └──────────────────┘
                                                                    │
                                                                    ▼
                                                         ┌──────────────────┐
                                                         │ 6.移动端闭环验收 │
                                                         │   架构与下载检查 │
                                                         └──────────────────┘
```

---

## 阶段一：版本号与更新日志对齐

发版前需对齐代码中 3 处版本信息：

1. **`pubspec.yaml`**：
   - 遵循工业标准**万位语义映射规范**（`MAJOR * 100000 + MINOR * 10000 + PATCH * 100`）：
     - `1.0.1` ➔ `version: 1.0.1+100100`
     - `1.1.0` ➔ `version: 1.1.0+101000`
     - `2.0.0` ➔ `version: 2.0.0+200000`
2. **应用版本常量** (`lib/src/data/update/app_version.dart`)：
   - 修改 `const String kAppVersion = 'X.Y.Z';`
   - 这是代码里唯一的版本号来源：设置页展示、手动检查更新、启动自动检查都读它。
3. **离线更新日志数据源** (`lib/src/ui/settings/changelog_page.dart`)：
   - 在 `kAppChangelogs` 列表头部追加新版本的发版年月、核心亮点与说明条目。

---

## 阶段二：生产级编译构建（Release Build）

执行多架构分包命令，产出体积精简（约 17MB）、运行性能最优的专属 APK：

```powershell
flutter build apk --split-per-abi
```

**构建产物路径**：`build\app\outputs\flutter-apk\`
- `app-arm64-v8a-release.apk`（主流手机首选）
- `app-armeabi-v7a-release.apk`（32 位旧设备）
- `app-x86_64-release.apk`（PC 模拟器）
- 可选通用包：再执行 `flutter build apk --release` 可生成 `app-release.apk`（归档命名为 `PoopedYet-vX.Y.Z-universal.apk`）。

> **正式签名与 R8 压缩说明**：
> - `android/app/build.gradle.kts` 的 `release` 构建已启用 R8 代码混淆/压缩（`isMinifyEnabled = true`）与资源裁剪（`isShrinkResources = true`），并通过 `android/app/proguard-rules.pro` 与 `android/app/src/main/res/raw/keep.xml` 保护四大组件及动态查找的 40 个 `ic_pooper_*` 矢量图标。
> - 若本机存在 `android/key.properties` 及其指向的密钥库文件（均已被 `.gitignore` 忽略，**绝不入库**，请务必离线备份），构建自动使用正式签名；缺失时自动回退至 `debug` 签名以保持干净检出可用。
> - 首次从旧版 `debug` 签名安装包升级到正式签名包时，Android 会提示签名不一致，需先通过云同步或本地备份保存数据，卸载旧版后再安装新版，后续版本即可平滑覆盖升级。

---

## 阶段三：本地归档与 SHA256 哈希校验

在项目 `release\` 目录下建立版本专属归档仓，并将编译文件规范重命名：

```powershell
# 1. 创建目标版本归档文件夹（以 v1.0.1 为例）
New-Item -ItemType Directory -Force -Path "release\v1.0.1"

# 2. 复制并重命名为标准发布文件名
Copy-Item "build\app\outputs\flutter-apk\app-arm64-v8a-release.apk" "release\v1.0.1\PoopedYet-v1.0.1-arm64-v8a.apk"
Copy-Item "build\app\outputs\flutter-apk\app-armeabi-v7a-release.apk" "release\v1.0.1\PoopedYet-v1.0.1-armeabi-v7a.apk"
Copy-Item "build\app\outputs\flutter-apk\app-x86_64-release.apk" "release\v1.0.1\PoopedYet-v1.0.1-x86_64.apk"

# 3. 自动生成 SHA256 完整性校验和文件
Get-ChildItem "release\v1.0.1\*.apk" | ForEach-Object { 
    $h = (Get-FileHash $_.FullName -Algorithm SHA256).Hash.ToLower(); 
    "$h  $($_.Name)" 
} | Set-Content "release\v1.0.1\SHA256SUMS.txt" -Encoding utf8

# 4. 创建发版说明文档
# 在 release\v1.0.1\RELEASE_NOTES.md 中记录本次发布核心内容与架构说明
```

---

## 阶段四：Git 代码提交与版本打标（Tag）

```powershell
# 1. 提交所有变更代码与归档文本（APK 资产受 .gitignore 保护，不入库）
git add .
git commit -m "feat(release): 发布正式版 vX.Y.Z"
git push origin main

# 2. 创建附注版本 Tag 并推送至 GitHub
git tag -a vX.Y.Z -m "Release vX.Y.Z"
git push origin vX.Y.Z
```

---

## 阶段五：GitHub Releases 云端发布

使用 GitHub CLI (`gh`) 一键创建 Release 并上传 3 架构 APK 附件：

```powershell
gh release create vX.Y.Z `
  "release\vX.Y.Z\PoopedYet-vX.Y.Z-arm64-v8a.apk" `
  "release\vX.Y.Z\PoopedYet-vX.Y.Z-armeabi-v7a.apk" `
  "release\vX.Y.Z\PoopedYet-vX.Y.Z-x86_64.apk" `
  --title "PoopedYet vX.Y.Z 正式版" `
  --notes-file "release\vX.Y.Z\RELEASE_NOTES.md"
```

> **注**：Release 标题保持简短精练（如 `PoopedYet vX.Y.Z 正式版`），防止 GitHub 侧边栏过长截断。

---

## 阶段六：移动端闭环验收

1. 打开安装了前序版本的手机应用；
2. 进入 **「设置」 ➔ 点击「检查新版本」**；
3. **核查点**：
   - 识别本机 CPU 指令集架构（如 `arm64-v8a`）；
   - 正常唤起自适应手帐风格更新弹窗，正文以富文本渲染（标题/列表/加粗/代码/链接），
     顶部摘要显示安装包体积与「新增 / 优化 / 修复」条目计数；
   - 点击「立即下载」**不再跳转浏览器**，弹窗内直接出现实时进度（百分比、速度、剩余时间）；
   - 点击「后台下载并隐藏」后弹窗关闭、下载继续，主页顶部出现可收起的迷你进度条
     （收起后只剩一颗带进度的小圆环），通知栏不应出现任何下载通知；
   - 下载完成后点击「已下载，点击安装」，首次会引导到「安装未知应用」授权页，
     授权返回后能正常拉起系统安装器；
   - 展开“其他架构安装包”，验证备选包列表与体积显示正确，且同样走应用内下载。
4. **启动自动检查验收**（`lib/src/data/update/auto_update_checker.dart`）：
   - 冷启动约 3 秒后自动请求 GitHub Releases，**无更新/失败时全程静默**；
   - 距上次检查不足 6 小时时不再发请求（`AutoUpdateChecker.interval`，设置页「自动检查更新」副标题会显示上次检查时间）；
   - 发现新版本时自动弹出更新弹窗，同一版本只弹一次；
   - 点「跳过此版本，不再自动提醒」后，重启不再为该版本弹窗；
   - 关闭设置页「自动检查更新」开关后，冷启动不再自动发请求，仅保留手动检查。
