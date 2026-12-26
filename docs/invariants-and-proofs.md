# PoopedYet 隐式不变量清单、形式化证明与反例分析

本文档系统梳理了 `PoopedYet`（屙了么）在数据库、领域状态机、公农历与日历数学、多端合并引擎（WebDAV v2）、Cloudflare Workers + D1 分布式游标、备份安全及 UI 自适应布局中的 **18 条核心隐式不变量**。

每条不变量均给出**形式化命题**、**证明过程**或**曾发现的反例与修复方案**，以及**自动化属性/穷举测试锚点**。

---

## 一、数据库与持久化层不变量

### INV-DB-1：全局默认成员唯一性与活跃性
- **形式化命题**：
  $$\bigl|\{p \in \text{Poopers} \mid p.\text{isDefault} = \text{true}\}\bigr| \le 1$$
  且当 $\{p \in \text{Poopers} \mid p.\text{archivedAt} = \text{null}\} \neq \emptyset$ 时：
  $$\exists!\, p \in \text{Poopers}:\; p.\text{isDefault} = \text{true} \land p.\text{archivedAt} = \text{null}$$
- **反例与修复**：
  - **曾违背位置**：`lib/src/data/database.dart` 的 `setDefaultPooper(id)`。
  - **最小反例**：传入一个已归档成员的 `id` 或不存在的 `id` `'non_existent'`。旧实现会先清空所有 `isDefault = true`，然后要么把已归档成员设为默认，要么因找不到目标而导致全局 0 个默认成员。
  - **修复**：`setDefaultPooper` 在事务开头检查 `target != null && target.archivedAt == null`，不满足则提前返回；部分唯一索引 `ux_default_pooper` 在 SQLite 层兜底上界 $\le 1$。
- **验证锚点**：`test/property/bug_regression_properties_test.dart`（属性测试 6：15×80 步随机状态机）。

### INV-DB-2：单成员最多一条进行中记录
- **形式化命题**：
  $$\forall p \in \text{Poopers}:\; \bigl|\{r \in \text{PoopRecords} \mid r.\text{pooperId} = p.\text{id} \land r.\text{endedAt} = \text{null} \land \neg r.\text{endUnknown}\}\bigr| \le 1$$
- **证明**：
  1. SQLite 部分唯一索引 `ux_active_record ON poop_records(pooper_id) WHERE ended_at IS NULL AND end_unknown = 0` 在物理存储层禁止违反。
  2. 所有写路径（`startPoop`、`reopenRecord`、`changePooper`、`restoreRecord`、`sync_batch_dao.dart` / `cloudflare_delta_applier.dart`）在写入活跃记录前均于同一事务内先收敛或检测冲突。 $\blacksquare$

### INV-DB-3：外键引用完整性（无孤儿记录与孤儿备注）
- **形式化命题**：
  $$(\forall r \in \text{PoopRecords},\; r.\text{pooperId} \in \text{dom}(\text{Poopers})) \;\land\; (\forall n \in \text{PoopNotes},\; n.\text{recordId} \in \text{dom}(\text{PoopRecords}))$$
- **证明**：
  - `beforeOpen` 对每个连接强制执行 `PRAGMA foreign_keys = ON`。
  - `poop_records.pooper_id` 设为 `KeyAction.restrict`，`poop_notes.record_id` 设为 `KeyAction.cascade`，`purgePooper` 按 `poop_notes -> poop_records -> poopers` 顺序清理，且 `restoreRecord`/`restoreNote` 在事务内检查父实体存在性。 $\blacksquare$

### INV-DB-4：记录结束态互斥与非负时长
- **形式化命题**：
  $$\forall r \in \text{PoopRecords}:\; \bigl(r.\text{endedAt} \neq \text{null} \implies \neg r.\text{endUnknown} \land r.\text{endedAt} \ge r.\text{startedAt}\bigr)$$
- **反例与修复**：
  - **曾违背位置**：`lib/src/data/record_actions.dart` 的 `endPoop` 与 `addHistoricalRecord`。
  - **最小反例**：1) 若传入 `endPoop(id, at: startedAt - 10m)`，旧实现直接落库产生负时长；2) 在 Release 构建下 `assert` 被剥离，`addHistoricalRecord(..., endedAt: t, endUnknown: true)` 可写入矛盾状态。
  - **修复**：`endPoop` 将 `endedAt` 钳位到 `max(rawEnd, startedAt)`；`addHistoricalRecord` 改为运行时 `ArgumentError` 校验并强制 `endedAt != null ? false : endUnknown`。

### INV-DB-5：撤销删除时间戳严格压制自生墓碑
- **形式化命题**：
  设在时刻 $t_1$ 调用 `deleteRecord(r)` 生成墓碑 $T = (\text{record}, r.\text{id}, d)$，紧接着在事务 $t_2$ 调用 `restoreRecord(detail)` 生成新时间戳 $u'$，必有 $u' > d$ 且本地墓碑 $T$ 被清除。
- **反例与修复**：
  - **曾违背位置**：`lib/src/data/record_actions.dart` 的 `restoreRecord` / `restoreNote`。
  - **最小反例**：若记录子备注的 `note.updatedAtMs = M > record.updatedAtMs`，`deleteRecord` 取 `max(record, notes) + 1 = M + 1` 作为墓碑时间戳；随后同毫秒内 `restoreRecord` 仅计算 `record.updatedAtMs + 1 < M + 1`，一旦同步到云端，云端会认为墓碑更新而将刚恢复的记录再度删除！
  - **修复**：`restoreRecord` / `restoreNote` 在事务内查询当前 `syncTombstones` 的 `deletedAtMs`，令 $u' = \text{nextUpdatedAtMs}(\max(\text{entity.updatedAtMs}, \text{tomb.deletedAtMs}))$。

---

## 二、领域状态机与历法层不变量

### INV-DOM-1：记录四态全分割与优先级
- **形式化命题**：
  `recordStateOf(r, now)` 将任意 `(r, now)` 精确划分为互不相交的四态之一：
  `endUnknown`（最高优先：`r.endUnknown == true`） $\sqcup$ `done`（`r.endedAt != null`） $\sqcup$ `pending`（`now - r.startedAt >= 2h`） $\sqcup$ `active`（否则）。
- **验证锚点**：`test/property/bug_regression_properties_test.dart`（属性测试 4：400 次随机迭代）。

### INV-DOM-2：时长计算与展示一致性（无负时长、未记结束必为 null、进行中不提前跳变）
- **形式化命题**：
  1. $r.\text{endUnknown} \lor r.\text{endedAt} = \text{null} \implies \text{durationOf}(r) = \text{null}$
  2. $\text{durationOf}(r) = d \neq \text{null} \implies d \ge 0$
  3. $\text{recordStateOf}(r, \text{now}) = \text{active} \implies \text{durationLabel}(r, \text{now}) \neq \text{「已 2 小时」}$
- **反例与修复**：
  - **最小反例**：1) 同步构造出 `endedAt != null && endUnknown == true` 的脏数据时，旧版 `durationOf` 返回非空时长而 UI 显示「时长不详」；2) `startedAt = 10:00:50`, `now = 12:00:10` 时，`elapsed = 1h59m20s < 2h`（`active`），但 `minutesBetween` 按分钟截断得 `120` 分钟，旧版会显示「已 2 小时」与状态冲突。
  - **修复**：`durationOf` 首行检查 `if (r.endUnknown)`；`formatDuration` 下界钳位 0；`durationLabel` 在 `active` 分支上界钳位至 `kPendingAfter.inMinutes - 1 = 119` 分钟。

### INV-CAL-1：日历网格行数、连续性与当月全覆盖
- **形式化命题**：
  $$\forall y \in [1900, 2100],\; m \in [1, 12],\; w \in \{\text{mon}, \text{sun}\}:$$
  1. $\text{monthGridRows}(y, m, w) \in \{5, 6\}$
  2. $\text{days} = \text{monthGridDays}(y, m, w)$ 满足 $|\text{days}| = 7 \cdot \text{rows}$，$\text{days}[i] = \text{addDays}(\text{days}[0], i)$
  3. $\{DateTime(y, m, d) \mid 1 \le d \le \text{daysInMonth}(y, m)\} \subseteq \text{days}$
- **证明**：由 $\text{leadingBlanks} \in [0, 6]$ 与 $\text{daysInMonth} \in [28, 31]$，自然行数 $\lceil (\text{leadingBlanks} + \text{daysInMonth}) / 7 \rceil \in \{4, 5, 6\}$，经 `[5, 6]` 钳位后恒在 $\{5, 6\}$，且 5 行 $\ge 35$ 格足以覆盖任意 4 行自然月。 $\blacksquare$

### INV-CAL-2：跨夏令时（DST）日期与周数免疫性
- **形式化命题**：
  `weekOfYear(d)`、`addDays(d, n)` 与区间终点计算仅依赖日历年月日而非 24 小时 `Duration` 算术，在存在 23h/25h 夏令时切换日的时区中不发生跨日或少周错位。
- **反例与修复**：
  - **最小反例**：原 `weekOfYear` 在本地时区使用 `.add(Duration(days: ...))` 与 `.difference().inDays`，在春季 DST 切换周（23 小时日）导致 `daysDiff` 少 1；原 `queries.dart` 与 `HistoryFilter.toExclusiveInstant` 使用 `startOfDay(...).add(const Duration(days: 1))` 在 DST 日落于 23:00 或次日 01:00。
  - **修复**：`weekOfYear` 改用 `DateTime.utc`，`queries.dart` 与 `HistoryFilter` 全部改用 `addDays(..., 1)`。

### INV-CAL-3：农历 1900–2100 全域单调性与节气/春节完备性
- **形式化命题**：
  对 1900-01-31 至 2100-12-31 全部 73,384 天：
  1. `solarToLunar(d)` 必终止且 `year ∈ [1900, 2100]`, `month ∈ [1, 12]`, `day ∈ [1, 30]`；
  2. 相邻两天要么同月 `day + 1`，要么跨入下月 `day = 1`；
  3. 每个农历年恰有 1 个「春节」（正月初一）和 1 个「除夕」（腊月廿九/三十），且除夕次日必为次年春节。
- **验证**：已由 `test/property/bug_regression_properties_test.dart` 属性测试 3 对全部 73,384 天 100% 穷举证明成立。 $\blacksquare$

---

## 三、多端合并引擎（SyncMerger / WebDAV v2）不变量

### INV-SYNC-1：墓碑查询只读性与防擦除
- **形式化命题**：
  孤儿记录（所属成员已被墓碑删除）绝不能在合并过程中擦除其所属 `pooper` 的有效墓碑。
- **反例与修复**：
  - **最小反例**：本地存在 `pooper p1` 的墓碑 `deletedAtMs = 5000`，同时存在一条幽灵旧记录 `r1 (pooperId: p1, updatedAtMs: 6000)`。旧版阶段 B 用 `r1.updatedAtMs (6000)` 调用带副作用的 `checkDeletedByTombstone('pooper', 'p1', 6000)`，直接 `activeTombstones.remove('pooper#p1')`，导致 `p1` 的删除墓碑永久丢失并在下次同步复活。
  - **修复**：拆分为只读 `_isTombstoned` 与显式复活清墓碑逻辑，阶段 B 不再碰 `pooper` 墓碑表。

### INV-SYNC-2：合并代数幂等律与非空壳交换律
- **形式化命题**：
  1. **幂等律**：$\forall X,\; \text{isEquivalent}(\text{merge}(X, X).\text{snapshot}, X)$
  2. **非空壳交换律**：若 $A, B$ 均不触发首次接入单向空壳规则 `isLocalBootstrapShell`，则共享语义投影 $\pi$ 满足：
     $$\pi\bigl(\text{merge}(A, B).\text{snapshot}\bigr) = \pi\bigl(\text{merge}(B, A).\text{snapshot}\bigr)$$
- **反例与修复**：
  - **最小反例**：1) 旧版先按 `local` 再按 `remote` 逐个删除过时墓碑且去重直接保留 `local.id`，当 `A`、`B` 有同指纹不同 ID 记录或交错墓碑时，`merge(A, B)` 保留 `r_A.id` 而 `merge(B, A)` 保留 `r_B.id`；2) `contentFingerprint` 原先用秒级时间戳和 `pooper.name` 作键，导致亚秒级修改判等失败与同名成员碰撞。
  - **修复**：双端预先求最大有效时间戳统一裁决墓碑；指纹去重保留字典序较小 ID 并同步重映射；`contentFingerprint` 改用实体 `id` 与毫秒时间戳。
- **注（刻意保留的非对称前提）**：`isLocalBootstrapShell` 仅当 `local` 为全新安装 0 记录空壳 `"我"` 且 `remote` 非空时舍弃本地空壳，属单向初始化策略。

### INV-SYNC-3：WebDAV 与 Cloudflare 归档策略一致性
- **形式化命题**：
  已归档成员不因另一端写入更晚的记录而自动取消归档（归档状态仅由 `archiveUpdatedAtMs` 独立 LWW 裁决）。
- **反例与修复**：
  - **最小反例**：`SyncMerger` 与 `cloudflare/src/index.ts` 已严格遵守该策略，但客户端 `cloudflare_delta_applier.dart`（原 `SyncService._applyCloudflareDelta`）残留一段旧逻辑会在 `r.updatedAtMs > owner.archivedAt` 时把 `archivedAt` 清为 `null`（且未推进 `archiveUpdatedAtMs`），导致两端乒乓覆盖。
  - **修复**：已删除该自动唤醒分支，三端 100% 对齐。

---

## 四、Cloudflare Workers + D1 分布式游标不变量

### INV-CF-1：并发推送可见游标无空洞单调性（高水位线）
- **形式化命题**：
  对任意客户端在任意时刻调用 `GET /v2/pull?since=s` 返回的 `serverSeq = S`，所有 `seq ≤ S` 的推送批次必已完全落库提交，不存在仍在进行中的批次 $q \le S$。
- **反例与修复**：
  - **最小反例**：并发请求 A 预分配 `seq = 10`（仍在分片写入），请求 B 预分配 `seq = 11` 并先完成。旧实现用 `MAX(seq, 11)` 将可见 `seq` 推进至 `11`。此时客户端 C 拉取增量拿到 `serverSeq = 11`，本地游标更新为 `11`；随后 A 提交 `seq = 10` 的数据，C 此后每次拉取 `since=11` 将**永久丢失 `seq = 10` 的全部变更**。
  - **修复**：引入 `sync_inflight(seq, created_at)` 登记表，`commitVisibleSeq` 仅推进到 $\min(\text{inflight.seq}) - 1$（无在途批次时推进到 `next_seq`）；并在 `/v2/pull` 前执行 `reapExpiredInflightAndAdvanceSeq`，自动回收超过 5 分钟 TTL 的僵尸 `sync_inflight` 占位并推进水位线。
- **验证锚点**：`cloudflare/test/sync.test.ts`（并发乱序提交水位线测试、僵尸 `in-flight` 超时回收测试）。

### INV-CF-2：服务端实体引用完整性与归档/资料双时钟守卫
- **形式化命题**：
  1. 服务端 `poop_notes` 写入时必须存在对应 `poop_records`；
  2. 删除 `pooper` 墓碑时，若名下存在 `updated_at > deletedAtMs` 的记录则保留 `pooper` 行防止孤儿；
  3. 推送 `pooper` 时以 `max(updatedAtMs, archiveUpdatedAtMs)` 对抗旧墓碑，防止仅变更归档状态被误拦。
- **验证锚点**：`cloudflare/test/sync.test.ts`（30 步随机操作序列属性测试）。

---

## 五、安全、版本与 UI 布局不变量

### INV-SEC-1：本地备份导出密钥零泄漏
- **形式化命题**：导出 JSON 永不包含明文 WebDAV 密码（`webdav.password`）或同步密钥。
- **验证锚点**：`test/property/bug_regression_properties_test.dart`（属性测试 8）。

### INV-VER-1：语义版本比较全序律
- **形式化命题**：`UpdateReleaseInfo.compareSemVer` 满足自反性、反对称性与传递性。
- **验证锚点**：`test/property/bug_regression_properties_test.dart`（属性测试 8）。

### INV-UI-1：日历格防溢出与 WCAG 对比度对称有界性
- **形式化命题**：
  1. $\forall s_{\text{sys}}, s_{\text{usr}} \in \mathbb{R},\; \text{cellHeightFor}(\text{effectiveCalendarScale}(s_{\text{sys}}, s_{\text{usr}})) \ge \max(58, \text{minCellHeightFor}(\dots))$，保证 1.3× 系统字号下零 `RenderFlex overflow`。
  2. $\forall c_1, c_2,\; \text{Wcag.ratio}(c_1, c_2) = \text{Wcag.ratio}(c_2, c_1) \in [1, 21]$ 且 $\text{Wcag.ratio}(c, c) = 1$。
- **验证锚点**：`test/property/bug_regression_properties_test.dart`（属性测试 2 与 8）、`test/theme/tokens_contrast_test.dart`。
