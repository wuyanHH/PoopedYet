# PoopedYet Cloudflare Workers + D1 多端增量同步后端

本目录为 **屙了么 (PoopedYet)** 的无服务器个人/家庭增量云同步后端。依托 Cloudflare Workers 与 D1 托管 SQLite，实现多台设备低延迟并发增删改与墓碑同步（Cloudflare Free 套餐每日 10 万次请求、D1 免费 5GB 存储）。

---

## 快速部署步骤（约 3 分钟）

进入本目录：
```bash
cd cloudflare
npm install
```

### 1. 创建 D1 数据库
```bash
npx wrangler login
npx wrangler d1 create poopedyet-sync-db
```
将命令输出中的 `database_id` 填入 [`wrangler.jsonc`](./wrangler.jsonc) 的 `d1_databases[0].database_id` 字段。

### 2. 初始化 D1 表结构
```bash
npx wrangler d1 execute poopedyet-sync-db --remote --file=./schema.sql
```

### 3. 设置共享访问密钥（Token）
```bash
npx wrangler secret put SYNC_TOKEN
```
输入一串仅自己/家人知晓的高强度密钥（建议 16 位以上随机字符），**切勿把密钥写入 `wrangler.jsonc` 或提交到 Git**。

### 4. 部署并绑定你的域名
```bash
npx wrangler deploy
```
部署完成后，前往 Cloudflare 控制台 → **Workers 和 Pages** → `poopedyet-sync` → **设置 → 域与路由**：
- 添加你自己的自定义域（例如 `sync.yourdomain.com`），Cloudflare 会自动签发 HTTPS 证书；
- 或者在 `wrangler.jsonc` 中取消 `routes` 注释并重新 `npx wrangler deploy`。

---

## 客户端连接方式

在 **屙了么 App → 设置 → 云同步** 中选择 **Cloudflare 自建同步**：
- **服务地址**：填入你的域名地址（如 `https://sync.yourdomain.com`）
- **同步密钥**：填入第 3 步设置的 `SYNC_TOKEN`
- 点击「测试连接并保存」即可启用多端秒级增量同步！同一密钥下的多台手机自动共享家庭成员、记录、备注与快捷标签，**删除操作与编辑修改均实时通过墓碑和 LWW 时间戳可靠传播**。

---

## 接口概览（协议 v2）

| 端点 | 方法 | 鉴权 | 说明 |
| :--- | :--- | :--- | :--- |
| `/health` | `GET` | 公开 | 服务健康检查 |
| `/v2/ping` | `GET` | Bearer Token | 验证密钥并返回当前服务端 `serverSeq` |
| `/v2/pull?since=<seq>` | `GET` | Bearer Token | 拉取游标之后发生更新/删除的所有实体与墓碑 |
| `/v2/push` | `POST` | Bearer Token | 提交本地变更列表并在 D1 原子执行 LWW 与墓碑传播 |
