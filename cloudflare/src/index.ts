/**
 * PoopedYet（屙了么）v2 多端增量同步服务（Cloudflare Workers + D1）
 *
 * 设计核心：
 * 1. 无账号共享密钥鉴权：使用 Web Crypto `SHA-256 + timingSafeEqual` 恒定时间比对 Bearer Token；
 * 2. 全局单调递增游标 `seq`：每次有效推送原子递增 `seq`，客户端仅拉取 `seq > lastSeq` 的增量变化；
 * 3. 数据库级原子 Last-Write-Wins (LWW)：直接用 SQL 条件 `WHERE NOT EXISTS (tombstone)` 与
 *    `WHERE excluded.updated_at > table.updated_at` 消除并发写竞态；
 * 4. 墓碑传播（Tombstones）：物理删除写入 `sync_tombstones` 并清理过期旧行，彻底根除“删后复活”；
 * 5. 不变量服务端收敛：同一成员在并发状态下出现多条「正在屙」时，自动保留最晚开启的那一条。
 */

export interface Env {
  DB: D1Database;
  SYNC_TOKEN?: string;
  /** 可选 R2 存储桶：未配置时自动降级使用 D1 sync_media_chunks（512KB 二进制分片）。 */
  MEDIA_BUCKET?: R2Bucket;
}

const PROTOCOL_VERSION = 2;
const MAX_BODY_BYTES = 10 * 1024 * 1024; // 10 MB 上限，防止超大负载触发 Worker 内存上限
const MAX_MEDIA_BYTES = 20 * 1024 * 1024; // 20 MB 单张无损原图上限
const MAX_MEDIA_CHUNK_BYTES = 512 * 1024; // 512 KB D1 二进制分片上限
const MEDIA_HASH_RE = /^[a-f0-9]{64}$/;

export interface SyncPooperPayload {
  id: string;
  name: string;
  iconKey?: string | null;
  avatarBlobBase64?: string | null;
  remark?: string | null;
  isDefault: boolean;
  archivedAtMs?: number | null;
  archiveUpdatedAtMs?: number | null;
  sortOrder: number;
  createdAtMs: number;
  updatedAtMs: number;
}

export interface SyncRecordPayload {
  id: string;
  pooperId: string;
  startedAtMs: number;
  endedAtMs?: number | null;
  endUnknown: boolean;
  bristolType?: number | null;
  createdAtMs: number;
  updatedAtMs: number;
}

export interface SyncNotePayload {
  id: string;
  recordId: string;
  content: string;
  notedAtMs: number;
  createdAtMs: number;
  updatedAtMs: number;
}

export interface SyncTemplatePayload {
  id: string;
  content: string;
  useCount: number;
  sortOrder: number;
  createdAtMs: number;
  updatedAtMs: number;
}

export interface SyncTimeEntryPayload {
  id: string;
  title: string;
  kind: string;
  calendarType: string;
  anchorDate: string;
  anchorTime?: string | null;
  lunarYear?: number | null;
  lunarMonth?: number | null;
  lunarDay?: number | null;
  lunarIsLeap?: boolean;
  repeatRule: string;
  includeStartDay: boolean;
  targetDays?: number | null;
  autoMilestonesJson?: string | null;
  lastMetDate?: string | null;
  nextMeetDate?: string | null;
  locationNote?: string | null;
  memberIdsJson?: string | null;
  displayFormat: string;
  isPinned: boolean;
  widgetStyleJson?: string | null;
  sortOrder: number;
  createdAtMs: number;
  updatedAtMs: number;
}

export type SyncEntityType = 'pooper' | 'record' | 'note' | 'template' | 'time_entry';

export interface SyncTombstonePayload {
  entityType: SyncEntityType;
  entityId: string;
  deletedAtMs: number;
}

export interface SyncChangesPayload {
  poopers: SyncPooperPayload[];
  records: SyncRecordPayload[];
  notes: SyncNotePayload[];
  templates: SyncTemplatePayload[];
  timeEntries?: SyncTimeEntryPayload[];
  tombstones: SyncTombstonePayload[];
}

interface PushRequestBody {
  clientId?: string;
  changes?: Partial<SyncChangesPayload>;
}

const VALID_ENTITY_TYPES = new Set<SyncEntityType>([
  'pooper',
  'record',
  'note',
  'template',
  'time_entry',
]);

function jsonResponse(data: unknown, status = 200): Response {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
    },
  });
}

function errorResponse(code: string, message: string, status: number): Response {
  return jsonResponse({ ok: false, error: code, message }, status);
}

/** 计算原始字节数组的 64 位小写 SHA-256 十六进制摘要（用于媒体端到端完整性校验）。 */
async function sha256HexOfBytes(buf: Uint8Array): Promise<string> {
  const exactBuf = buf.buffer.slice(
    buf.byteOffset,
    buf.byteOffset + buf.byteLength,
  ) as ArrayBuffer;
  const digest = await crypto.subtle.digest('SHA-256', exactBuf);
  const view = new Uint8Array(digest);
  let hex = '';
  for (let i = 0; i < view.length; i++) {
    hex += view[i].toString(16).padStart(2, '0');
  }
  return hex;
}

/**
 * 恒定时间比对 Token：
 * 先对输入与环境变量中的密钥分别计算 SHA-256 固定长度摘要，再使用 `timingSafeEqual`，
 * 避免通过响应耗时差异泄露密钥长度或前缀字符。
 */
export async function verifyBearerToken(
  request: Request,
  expectedToken: string | undefined,
): Promise<{ ok: boolean; status: number; code: string; message: string }> {
  if (!expectedToken || expectedToken.trim().length === 0) {
    return {
      ok: false,
      status: 500,
      code: 'SERVER_MISCONFIGURED',
      message: '服务端尚未设置 SYNC_TOKEN 密钥，请先执行 wrangler secret put SYNC_TOKEN',
    };
  }

  const authHeader = request.headers.get('Authorization') ?? '';
  const bearerMatch = /^Bearer\s+(.+)$/i.exec(authHeader);
  const provided =
    bearerMatch?.[1]?.trim() ?? request.headers.get('X-Sync-Token')?.trim() ?? '';

  if (!provided) {
    return {
      ok: false,
      status: 401,
      code: 'UNAUTHORIZED',
      message: '缺少同步密钥，请在请求头传入 Authorization: Bearer <token>',
    };
  }

  const encoder = new TextEncoder();
  const [providedDigest, expectedDigest] = await Promise.all([
    crypto.subtle.digest('SHA-256', encoder.encode(provided)),
    crypto.subtle.digest('SHA-256', encoder.encode(expectedToken.trim())),
  ]);

  const subtle = crypto.subtle as SubtleCrypto & {
    timingSafeEqual?: (a: BufferSource, b: BufferSource) => boolean;
  };
  let isEqual = false;
  if (typeof subtle.timingSafeEqual === 'function') {
    isEqual = subtle.timingSafeEqual(providedDigest, expectedDigest);
  } else {
    // 兼容非 Workers 运行时（如本地 Node 测试）：对定长 SHA-256 摘要做无早退恒定时间异或比较
    const a = new Uint8Array(providedDigest);
    const b = new Uint8Array(expectedDigest);
    let diff = a.length ^ b.length;
    for (let i = 0; i < a.length && i < b.length; i++) {
      diff |= a[i] ^ b[i];
    }
    isEqual = diff === 0;
  }

  if (!isEqual) {
    return {
      ok: false,
      status: 403,
      code: 'FORBIDDEN',
      message: '同步密钥校验失败，请检查 App 端填写的密钥是否与 Cloudflare Secret 一致',
    };
  }

  return { ok: true, status: 200, code: 'OK', message: 'ok' };
}

/** 读取服务端当前全局游标 seq 与代次 generation。 */
async function readMeta(db: D1Database): Promise<{ serverSeq: number; generation: number }> {
  const res = await db
    .prepare("SELECT key, value FROM sync_meta WHERE key IN ('seq', 'generation')")
    .all<{ key: string; value: string }>();

  let serverSeq = 0;
  let generation = 1;
  for (const row of res.results) {
    if (row.key === 'seq') serverSeq = Number.parseInt(row.value, 10) || 0;
    if (row.key === 'generation') generation = Number.parseInt(row.value, 10) || 1;
  }
  return { serverSeq, generation };
}

const INFLIGHT_TTL_MS = 5 * 60 * 1000;

/** 原子预分配下一个同步批次序号并登记为 in-flight，避免并发乱序提交导致 pull 跳过较小 seq。 */
export async function allocateNextSeq(db: D1Database, nowMs = Date.now()): Promise<number> {
  // 在单个 D1 原子事务（db.batch）内同时完成：初始化 next_seq、递增 next_seq、
  // 清理超时僵尸占位以及登记本批次 in-flight，彻底消除并发空窗。
  const results = await db.batch([
    db.prepare(
      "INSERT OR IGNORE INTO sync_meta (key, value) SELECT 'next_seq', COALESCE((SELECT value FROM sync_meta WHERE key = 'seq'), '0')",
    ),
    db.prepare(
      "UPDATE sync_meta SET value = CAST(CAST(value AS INTEGER) + 1 AS TEXT) WHERE key = 'next_seq' RETURNING CAST(value AS INTEGER) AS seq",
    ),
    db.prepare('DELETE FROM sync_inflight WHERE created_at < ?').bind(nowMs - INFLIGHT_TTL_MS),
    db
      .prepare(
        "INSERT OR REPLACE INTO sync_inflight (seq, created_at) VALUES (CAST((SELECT value FROM sync_meta WHERE key = 'next_seq') AS INTEGER), ?)",
      )
      .bind(nowMs),
  ]);

  const incRows = (results[1]?.results ?? []) as Array<{ seq?: unknown }>;
  const allocated = incRows[0]?.seq;
  if (typeof allocated !== 'number' || !Number.isFinite(allocated)) {
    throw new Error('无法分配服务端递增同步序号 seq');
  }

  return Math.trunc(allocated);
}

/** 清理超时的僵尸 in-flight 占位并按安全高水位线推进 visible seq（用于 pull 与 push 收尾）。 */
async function reapExpiredInflightAndAdvanceSeq(
  db: D1Database,
  nowMs = Date.now(),
): Promise<void> {
  await db.batch([
    db.prepare('DELETE FROM sync_inflight WHERE created_at < ?').bind(nowMs - INFLIGHT_TTL_MS),
    db.prepare("INSERT OR IGNORE INTO sync_meta (key, value) VALUES ('seq', '0')"),
    db.prepare(
      `UPDATE sync_meta
       SET value = CAST(
         MAX(
           CAST(value AS INTEGER),
           COALESCE(
             (SELECT MIN(seq) - 1 FROM sync_inflight),
             (SELECT CAST(value AS INTEGER) FROM sync_meta WHERE key = 'next_seq'),
             CAST(value AS INTEGER)
           )
         ) AS TEXT
       )
       WHERE key = 'seq'`,
    ),
  ]);
}

/**
 * 在批次收尾阶段注销 in-flight 占位，并仅按安全高水位线单调推进对外可见的全局游标 seq：
 * 若仍有更小编号批次正在进行中，visible seq 停在 `MIN(inflight.seq) - 1`，待其完成后再跃升。
 */
export async function commitVisibleSeq(
  db: D1Database,
  committedSeq: number,
  nowMs = Date.now(),
): Promise<void> {
  await db.batch([
    db.prepare('DELETE FROM sync_inflight WHERE seq = ? OR created_at < ?').bind(
      committedSeq,
      nowMs - INFLIGHT_TTL_MS,
    ),
    db.prepare("INSERT OR IGNORE INTO sync_meta (key, value) VALUES ('seq', '0')"),
    db.prepare(
      `UPDATE sync_meta
       SET value = CAST(
         MAX(
           CAST(value AS INTEGER),
           COALESCE(
             (SELECT MIN(seq) - 1 FROM sync_inflight),
             (SELECT CAST(value AS INTEGER) FROM sync_meta WHERE key = 'next_seq'),
             CAST(value AS INTEGER)
           )
         ) AS TEXT
       )
       WHERE key = 'seq'`,
    ),
  ]);
}

function asFiniteInt(v: unknown, fallback: number): number {
  return typeof v === 'number' && Number.isFinite(v) ? Math.trunc(v) : fallback;
}

function asOptionalInt(v: unknown): number | null {
  return typeof v === 'number' && Number.isFinite(v) ? Math.trunc(v) : null;
}

/** 规整布里斯托分型：仅接受 1~7 的有限整数，其余一律按 null 处理。 */
function asOptionalBristolType(v: unknown): number | null {
  if (typeof v !== 'number' || !Number.isFinite(v)) return null;
  const n = Math.trunc(v);
  return n >= 1 && n <= 7 ? n : null;
}

function asNonEmptyString(v: unknown): string | null {
  return typeof v === 'string' && v.trim().length > 0 ? v : null;
}

function asOptionalString(v: unknown): string | null {
  return typeof v === 'string' ? v : null;
}

/** 兼容存量 D1 数据库：按实例按需安全补齐增量列（各列独立 try/catch 避免前一列已存在时跳过后续列）。 */
const upgradedDbs = new WeakSet<object>();
async function ensureSchemaUpgraded(db: D1Database): Promise<void> {
  if (upgradedDbs.has(db as unknown as object)) return;
  await db
    .prepare(
      'CREATE TABLE IF NOT EXISTS sync_inflight (seq INTEGER PRIMARY KEY, created_at INTEGER NOT NULL)',
    )
    .run();

  try {
    await db
      .prepare('ALTER TABLE poopers ADD COLUMN archive_updated_at INTEGER NOT NULL DEFAULT 0')
      .run();
    await db
      .prepare(
        'UPDATE poopers SET archive_updated_at = updated_at WHERE archived_at IS NOT NULL AND archive_updated_at = 0',
      )
      .run();
  } catch (e) {
    const msg = e instanceof Error ? e.message : String(e);
    if (!msg.toLowerCase().includes('duplicate column')) {
      throw e;
    }
  }

  try {
    await db
      .prepare('ALTER TABLE poop_records ADD COLUMN bristol_type INTEGER')
      .run();
  } catch (e) {
    const msg = e instanceof Error ? e.message : String(e);
    if (!msg.toLowerCase().includes('duplicate column')) {
      throw e;
    }
  }

  // 安全创建时光手帐与无损原图分片表（存量 D1 实例零破坏升级）
  await db
    .prepare(
      `CREATE TABLE IF NOT EXISTS time_entries (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        kind TEXT NOT NULL DEFAULT 'event',
        calendar_type TEXT NOT NULL DEFAULT 'solar',
        anchor_date TEXT NOT NULL,
        anchor_time TEXT,
        lunar_year INTEGER,
        lunar_month INTEGER,
        lunar_day INTEGER,
        lunar_is_leap INTEGER NOT NULL DEFAULT 0,
        repeat_rule TEXT NOT NULL DEFAULT 'none',
        include_start_day INTEGER NOT NULL DEFAULT 1,
        target_days INTEGER,
        auto_milestones_json TEXT,
        last_met_date TEXT,
        next_meet_date TEXT,
        location_note TEXT,
        member_ids_json TEXT,
        display_format TEXT NOT NULL DEFAULT 'days',
        is_pinned INTEGER NOT NULL DEFAULT 0,
        widget_style_json TEXT,
        sort_order INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        seq INTEGER NOT NULL
      )`,
    )
    .run();
  await db
    .prepare('CREATE INDEX IF NOT EXISTS ix_d1_time_entries_seq ON time_entries (seq)')
    .run();
  await db
    .prepare(
      `CREATE TABLE IF NOT EXISTS sync_media_meta (
        hash TEXT PRIMARY KEY,
        mime_type TEXT NOT NULL,
        total_bytes INTEGER NOT NULL,
        total_chunks INTEGER NOT NULL,
        storage TEXT NOT NULL,
        created_at INTEGER NOT NULL
      )`,
    )
    .run();
  await db
    .prepare(
      `CREATE TABLE IF NOT EXISTS sync_media_chunks (
        hash TEXT NOT NULL,
        chunk_index INTEGER NOT NULL,
        data BLOB NOT NULL,
        PRIMARY KEY (hash, chunk_index)
      )`,
    )
    .run();

  upgradedDbs.add(db as unknown as object);
}

/** 处理增量拉取：返回 seq > since 的实体和墓碑。 */
async function handlePull(db: D1Database, url: URL): Promise<Response> {
  await ensureSchemaUpgraded(db);
  // 拉取时也顺手清理超时僵尸占位，防止无人再 push 导致可见水位线永久卡死
  await reapExpiredInflightAndAdvanceSeq(db);
  const sinceRaw = url.searchParams.get('since') ?? '0';
  const clientGenRaw = url.searchParams.get('generation');
  const since = Math.max(0, Number.parseInt(sinceRaw, 10) || 0);
  const parsedGen =
    clientGenRaw !== null ? Number.parseInt(clientGenRaw, 10) : Number.NaN;
  const clientGen = Number.isFinite(parsedGen) ? parsedGen : null;

  const includeParam = url.searchParams.get('include') ?? '';
  const includeTimeEntries = includeParam
    .split(',')
    .map((s) => s.trim())
    .includes('time_entries');

  const { serverSeq, generation } = await readMeta(db);

  // 如果服务端曾重建或游标倒退，通知客户端清零重拉全量状态
  const resetRequired =
    (clientGen !== null && clientGen !== generation) || since > serverSeq;
  const effectiveSince = resetRequired ? 0 : since;

  // 支持可选分页（?limit=<1..1000>）：按去重后的 batch seq 原子切分，确保同一批次绝不跨页撕裂；
  // 未传 limit 时保持全量返回，100% 兼容旧版客户端。
  const limitRaw = url.searchParams.get('limit');
  const parsedLimit =
    limitRaw !== null ? Number.parseInt(limitRaw, 10) : Number.NaN;
  const batchLimit =
    Number.isFinite(parsedLimit) && parsedLimit > 0
      ? Math.min(1000, parsedLimit)
      : null;

  let pageMaxSeq = serverSeq;
  let hasMore = false;
  if (batchLimit !== null && serverSeq > effectiveSince) {
    const unionParts = [
      'SELECT seq FROM poopers WHERE seq > ? AND seq <= ?',
      'SELECT seq FROM poop_records WHERE seq > ? AND seq <= ?',
      'SELECT seq FROM poop_notes WHERE seq > ? AND seq <= ?',
      'SELECT seq FROM note_templates WHERE seq > ? AND seq <= ?',
      'SELECT seq FROM sync_tombstones WHERE seq > ? AND seq <= ?',
    ];
    const bindArgs: number[] = [
      effectiveSince,
      serverSeq,
      effectiveSince,
      serverSeq,
      effectiveSince,
      serverSeq,
      effectiveSince,
      serverSeq,
      effectiveSince,
      serverSeq,
    ];
    if (includeTimeEntries) {
      unionParts.push('SELECT seq FROM time_entries WHERE seq > ? AND seq <= ?');
      bindArgs.push(effectiveSince, serverSeq);
    }
    bindArgs.push(batchLimit + 1);

    const seqRowsRes = await db
      .prepare(
        `SELECT seq FROM (\n           ${unionParts.join('\n           UNION\n           ')}\n         ) ORDER BY seq ASC LIMIT ?`,
      )
      .bind(...bindArgs)
      .all<{ seq: number }>();
    const seqRows = seqRowsRes.results ?? [];
    if (seqRows.length > batchLimit) {
      hasMore = true;
      pageMaxSeq = Number(seqRows[batchLimit - 1].seq);
    }
  }

  // 上限锁定在 pageMaxSeq（未分页时等于已提交的 serverSeq），避免并发 push 分片写入提前暴露未完成数据
  const [poopersRes, recordsRes, notesRes, templatesRes, tombstonesRes] =
    await db.batch([
      db
        .prepare(
          'SELECT id, name, icon_key, avatar_blob_base64, remark, is_default, archived_at, sort_order, created_at, updated_at, archive_updated_at FROM poopers WHERE seq > ? AND seq <= ? ORDER BY seq ASC, id ASC',
        )
        .bind(effectiveSince, pageMaxSeq),
      db
        .prepare(
          'SELECT id, pooper_id, started_at, ended_at, end_unknown, bristol_type, created_at, updated_at FROM poop_records WHERE seq > ? AND seq <= ? ORDER BY seq ASC, id ASC',
        )
        .bind(effectiveSince, pageMaxSeq),
      db
        .prepare(
          'SELECT id, record_id, content, noted_at, created_at, updated_at FROM poop_notes WHERE seq > ? AND seq <= ? ORDER BY seq ASC, id ASC',
        )
        .bind(effectiveSince, pageMaxSeq),
      db
        .prepare(
          'SELECT id, content, use_count, sort_order, created_at, updated_at FROM note_templates WHERE seq > ? AND seq <= ? ORDER BY seq ASC, id ASC',
        )
        .bind(effectiveSince, pageMaxSeq),
      db
        .prepare(
          'SELECT entity_type, entity_id, deleted_at FROM sync_tombstones WHERE seq > ? AND seq <= ? ORDER BY seq ASC',
        )
        .bind(effectiveSince, pageMaxSeq),
    ]);

  const changes: SyncChangesPayload = {
    poopers: (poopersRes.results as Record<string, unknown>[]).map((r) => ({
      id: String(r.id),
      name: String(r.name),
      iconKey: r.icon_key as string | null,
      avatarBlobBase64: r.avatar_blob_base64 as string | null,
      remark: r.remark as string | null,
      isDefault: Number(r.is_default) === 1,
      archivedAtMs: r.archived_at == null ? null : Number(r.archived_at),
      sortOrder: Number(r.sort_order ?? 0),
      createdAtMs: Number(r.created_at),
      updatedAtMs: Number(r.updated_at),
      archiveUpdatedAtMs: Number(r.archive_updated_at ?? 0),
    })),
    records: (recordsRes.results as Record<string, unknown>[]).map((r) => ({
      id: String(r.id),
      pooperId: String(r.pooper_id),
      startedAtMs: Number(r.started_at),
      endedAtMs: r.ended_at == null ? null : Number(r.ended_at),
      endUnknown: Number(r.end_unknown) === 1,
      bristolType: r.bristol_type == null ? null : asOptionalBristolType(Number(r.bristol_type)),
      createdAtMs: Number(r.created_at),
      updatedAtMs: Number(r.updated_at),
    })),
    notes: (notesRes.results as Record<string, unknown>[]).map((r) => ({
      id: String(r.id),
      recordId: String(r.record_id),
      content: String(r.content),
      notedAtMs: Number(r.noted_at),
      createdAtMs: Number(r.created_at),
      updatedAtMs: Number(r.updated_at),
    })),
    templates: (templatesRes.results as Record<string, unknown>[]).map((r) => ({
      id: String(r.id),
      content: String(r.content),
      useCount: Number(r.use_count ?? 0),
      sortOrder: Number(r.sort_order ?? 0),
      createdAtMs: Number(r.created_at),
      updatedAtMs: Number(r.updated_at),
    })),
    tombstones: [],
  };

  const tombstonesAll = (tombstonesRes.results as Record<string, unknown>[])
    .map((r) => ({
      entityType: String(r.entity_type) as SyncEntityType,
      entityId: String(r.entity_id),
      deletedAtMs: Number(r.deleted_at),
    }))
    .filter((t) => includeTimeEntries || t.entityType !== 'time_entry');

  if (includeTimeEntries) {
    const timeRes = await db
      .prepare(
        'SELECT id, title, kind, calendar_type, anchor_date, anchor_time, lunar_year, lunar_month, lunar_day, lunar_is_leap, repeat_rule, include_start_day, target_days, auto_milestones_json, last_met_date, next_meet_date, location_note, member_ids_json, display_format, is_pinned, widget_style_json, sort_order, created_at, updated_at FROM time_entries WHERE seq > ? AND seq <= ? ORDER BY seq ASC, id ASC',
      )
      .bind(effectiveSince, pageMaxSeq)
      .all<Record<string, unknown>>();
    changes.timeEntries = (timeRes.results ?? []).map((r) => ({
      id: String(r.id),
      title: String(r.title),
      kind: String(r.kind ?? 'event'),
      calendarType: String(r.calendar_type ?? 'solar'),
      anchorDate: String(r.anchor_date),
      anchorTime: r.anchor_time as string | null,
      lunarYear: r.lunar_year == null ? null : Number(r.lunar_year),
      lunarMonth: r.lunar_month == null ? null : Number(r.lunar_month),
      lunarDay: r.lunar_day == null ? null : Number(r.lunar_day),
      lunarIsLeap: Number(r.lunar_is_leap ?? 0) === 1,
      repeatRule: String(r.repeat_rule ?? 'none'),
      includeStartDay: Number(r.include_start_day ?? 1) === 1,
      targetDays: r.target_days == null ? null : Number(r.target_days),
      autoMilestonesJson: r.auto_milestones_json as string | null,
      lastMetDate: r.last_met_date as string | null,
      nextMeetDate: r.next_meet_date as string | null,
      locationNote: r.location_note as string | null,
      memberIdsJson: r.member_ids_json as string | null,
      displayFormat: String(r.display_format ?? 'days'),
      isPinned: Number(r.is_pinned ?? 0) === 1,
      widgetStyleJson: r.widget_style_json as string | null,
      sortOrder: Number(r.sort_order ?? 0),
      createdAtMs: Number(r.created_at),
      updatedAtMs: Number(r.updated_at),
    }));
  }
  changes.tombstones = tombstonesAll;

  return jsonResponse({
    ok: true,
    protocol: PROTOCOL_VERSION,
    serverSeq: pageMaxSeq,
    latestServerSeq: serverSeq,
    hasMore,
    nextSince: pageMaxSeq,
    generation,
    resetRequired,
    changes,
  });
}

/** 处理增量推送：在同一批次内基于 LWW 原子落库并收敛不变量。 */
async function handlePush(db: D1Database, request: Request): Promise<Response> {
  await ensureSchemaUpgraded(db);
  const contentLength = Number.parseInt(request.headers.get('Content-Length') ?? '0', 10);
  if (Number.isFinite(contentLength) && contentLength > MAX_BODY_BYTES) {
    return errorResponse('PAYLOAD_TOO_LARGE', '单次同步数据包超过 10MB 限制', 413);
  }

  let body: PushRequestBody;
  try {
    const rawText = await request.text();
    if (new TextEncoder().encode(rawText).byteLength > MAX_BODY_BYTES) {
      return errorResponse('PAYLOAD_TOO_LARGE', '单次同步数据包超过 10MB 限制', 413);
    }
    body = JSON.parse(rawText) as PushRequestBody;
  } catch {
    return errorResponse('INVALID_JSON', '请求体必须是合法的 JSON', 400);
  }

  const rawChanges = body.changes ?? {};
  const poopers = Array.isArray(rawChanges.poopers) ? rawChanges.poopers : [];
  const records = Array.isArray(rawChanges.records) ? rawChanges.records : [];
  const notes = Array.isArray(rawChanges.notes) ? rawChanges.notes : [];
  const templates = Array.isArray(rawChanges.templates) ? rawChanges.templates : [];
  const timeEntries = Array.isArray(rawChanges.timeEntries) ? rawChanges.timeEntries : [];
  const tombstones = Array.isArray(rawChanges.tombstones) ? rawChanges.tombstones : [];

  const totalItems =
    poopers.length +
    records.length +
    notes.length +
    templates.length +
    timeEntries.length +
    tombstones.length;
  if (totalItems === 0) {
    const { serverSeq, generation } = await readMeta(db);
    return jsonResponse({
      ok: true,
      protocol: PROTOCOL_VERSION,
      serverSeq,
      generation,
      pushedCount: 0,
    });
  }

  const batchSeq = await allocateNextSeq(db, Date.now());
  const statements: D1PreparedStatement[] = [];
  const touchedPooperIdsForRecords = new Set<string>();
  const nowMs = Date.now();

  try {

  // 1. 先处理删除墓碑（确保先清理被删数据，避免同一批的旧级联关系误触发）
  for (const raw of tombstones) {
    if (!raw || typeof raw !== 'object') continue;
    const entityType = raw.entityType;
    const entityId = asNonEmptyString(raw.entityId);
    if (!entityId || !VALID_ENTITY_TYPES.has(entityType)) continue;
    const deletedAtMs = asFiniteInt(raw.deletedAtMs, nowMs);

    statements.push(
      db
        .prepare(
          `INSERT INTO sync_tombstones (entity_type, entity_id, deleted_at, seq)
           VALUES (?, ?, ?, ?)
           ON CONFLICT(entity_type, entity_id) DO UPDATE SET
             deleted_at = excluded.deleted_at,
             seq = excluded.seq
           WHERE excluded.deleted_at > sync_tombstones.deleted_at`,
        )
        .bind(entityType, entityId, deletedAtMs, batchSeq),
    );

    if (entityType === 'pooper') {
      // 删除成员时同步清理其名下早于 deletedAtMs 的记录和备注并写入级联墓碑；
      // 必须校验成员本身双时钟（updated_at 与 archive_updated_at）均 <= deletedAtMs，
      // 防止另一端刚改名或归档/取消归档时成员虽保留但名下历史记录被级联清空。
      statements.push(
        db
          .prepare(
            `INSERT INTO sync_tombstones (entity_type, entity_id, deleted_at, seq)
             SELECT 'note', n.id, ?, ?
             FROM poop_notes n
             INNER JOIN poop_records r ON r.id = n.record_id
             WHERE r.pooper_id = ? AND n.updated_at <= ?
               AND NOT EXISTS (
                 SELECT 1 FROM poopers p
                 WHERE p.id = ? AND (p.updated_at > ? OR p.archive_updated_at > ?)
               )
             ON CONFLICT(entity_type, entity_id) DO UPDATE SET
               deleted_at = excluded.deleted_at,
               seq = excluded.seq
             WHERE excluded.deleted_at > sync_tombstones.deleted_at`,
          )
          .bind(deletedAtMs, batchSeq, entityId, deletedAtMs, entityId, deletedAtMs, deletedAtMs),
        db
          .prepare(
            `INSERT INTO sync_tombstones (entity_type, entity_id, deleted_at, seq)
             SELECT 'record', r.id, ?, ?
             FROM poop_records r
             WHERE r.pooper_id = ? AND r.updated_at <= ?
               AND NOT EXISTS (
                 SELECT 1 FROM poopers p
                 WHERE p.id = ? AND (p.updated_at > ? OR p.archive_updated_at > ?)
               )
             ON CONFLICT(entity_type, entity_id) DO UPDATE SET
               deleted_at = excluded.deleted_at,
               seq = excluded.seq
             WHERE excluded.deleted_at > sync_tombstones.deleted_at`,
          )
          .bind(deletedAtMs, batchSeq, entityId, deletedAtMs, entityId, deletedAtMs, deletedAtMs),
        db
          .prepare(
            `DELETE FROM poop_notes WHERE record_id IN (
               SELECT id FROM poop_records WHERE pooper_id = ?
             ) AND updated_at <= ?
               AND NOT EXISTS (
                 SELECT 1 FROM poopers p
                 WHERE p.id = ? AND (p.updated_at > ? OR p.archive_updated_at > ?)
               )`,
          )
          .bind(entityId, deletedAtMs, entityId, deletedAtMs, deletedAtMs),
        db
          .prepare(
            `DELETE FROM poop_records WHERE pooper_id = ? AND updated_at <= ?
             AND NOT EXISTS (
               SELECT 1 FROM poopers p
               WHERE p.id = ? AND (p.updated_at > ? OR p.archive_updated_at > ?)
             )`,
          )
          .bind(entityId, deletedAtMs, entityId, deletedAtMs, deletedAtMs),
        db
          .prepare(
            `DELETE FROM poopers WHERE id = ? AND updated_at <= ? AND archive_updated_at <= ?
             AND NOT EXISTS (SELECT 1 FROM poop_records WHERE pooper_id = ?)`,
          )
          .bind(entityId, deletedAtMs, deletedAtMs, entityId),
      );
    } else if (entityType === 'record') {
      statements.push(
        db
          .prepare(
            `INSERT INTO sync_tombstones (entity_type, entity_id, deleted_at, seq)
             SELECT 'note', id, ?, ?
             FROM poop_notes
             WHERE record_id = ? AND updated_at <= ?
             ON CONFLICT(entity_type, entity_id) DO UPDATE SET
               deleted_at = excluded.deleted_at,
               seq = excluded.seq
             WHERE excluded.deleted_at > sync_tombstones.deleted_at`,
          )
          .bind(deletedAtMs, batchSeq, entityId, deletedAtMs),
        db
          .prepare('DELETE FROM poop_notes WHERE record_id = ? AND updated_at <= ?')
          .bind(entityId, deletedAtMs),
        db
          .prepare('DELETE FROM poop_records WHERE id = ? AND updated_at <= ?')
          .bind(entityId, deletedAtMs),
      );
    } else if (entityType === 'note') {
      statements.push(
        db
          .prepare('DELETE FROM poop_notes WHERE id = ? AND updated_at <= ?')
          .bind(entityId, deletedAtMs),
      );
    } else if (entityType === 'template') {
      statements.push(
        db
          .prepare('DELETE FROM note_templates WHERE id = ? AND updated_at <= ?')
          .bind(entityId, deletedAtMs),
      );
    } else if (entityType === 'time_entry') {
      statements.push(
        db
          .prepare('DELETE FROM time_entries WHERE id = ? AND updated_at <= ?')
          .bind(entityId, deletedAtMs),
      );
    }
  }

  // 2. 写入/更新成员（资料按 updated_at LWW，归档按 archive_updated_at 独立 LWW，不覆盖本地偏好字段）
  for (const raw of poopers) {
    if (!raw || typeof raw !== 'object') continue;
    const id = asNonEmptyString(raw.id);
    const name = asNonEmptyString(raw.name);
    if (!id || !name) continue;
    const createdAtMs = asFiniteInt(raw.createdAtMs, nowMs);
    const updatedAtMs = asFiniteInt(raw.updatedAtMs, createdAtMs);
    const archivedAtMs = asOptionalInt(raw.archivedAtMs);
    const archiveUpdatedAtMs = asFiniteInt(
      raw.archiveUpdatedAtMs,
      archivedAtMs != null ? updatedAtMs : 0,
    );

    const effectivePooperMs = Math.max(updatedAtMs, archiveUpdatedAtMs);

    statements.push(
      db
        .prepare(
          `INSERT INTO poopers (
             id, name, icon_key, avatar_blob_base64, remark,
             is_default, archived_at, sort_order, created_at, updated_at, archive_updated_at, seq
           )
           SELECT ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?
           WHERE NOT EXISTS (
             SELECT 1 FROM sync_tombstones t
             WHERE t.entity_type = 'pooper' AND t.entity_id = ? AND t.deleted_at >= ?
           )
           ON CONFLICT(id) DO UPDATE SET
             name = CASE WHEN excluded.updated_at > poopers.updated_at THEN excluded.name ELSE poopers.name END,
             icon_key = CASE WHEN excluded.updated_at > poopers.updated_at THEN excluded.icon_key ELSE poopers.icon_key END,
             avatar_blob_base64 = CASE WHEN excluded.updated_at > poopers.updated_at THEN excluded.avatar_blob_base64 ELSE poopers.avatar_blob_base64 END,
             remark = CASE WHEN excluded.updated_at > poopers.updated_at THEN excluded.remark ELSE poopers.remark END,
             archived_at = CASE WHEN excluded.archive_updated_at > poopers.archive_updated_at THEN excluded.archived_at ELSE poopers.archived_at END,
             updated_at = MAX(poopers.updated_at, excluded.updated_at),
             archive_updated_at = MAX(poopers.archive_updated_at, excluded.archive_updated_at),
             seq = excluded.seq
           WHERE excluded.updated_at > poopers.updated_at
              OR excluded.archive_updated_at > poopers.archive_updated_at`,
        )
        .bind(
          id,
          name.trim(),
          asOptionalString(raw.iconKey),
          asOptionalString(raw.avatarBlobBase64),
          asOptionalString(raw.remark),
          raw.isDefault ? 1 : 0,
          archivedAtMs,
          asFiniteInt(raw.sortOrder, 0),
          createdAtMs,
          updatedAtMs,
          archiveUpdatedAtMs,
          batchSeq,
          id,
          effectivePooperMs,
        ),
      // 若实体比旧墓碑更晚恢复/重建，清理该实体的过期墓碑避免死墓碑长期堆积
      db
        .prepare(
          `DELETE FROM sync_tombstones
           WHERE entity_type = 'pooper' AND entity_id = ? AND deleted_at < ?`,
        )
        .bind(id, effectivePooperMs),
    );
  }

  // 3. 写入/更新记录（同样受 record 墓碑与 pooper 墓碑双重守卫，并支持自动唤醒已归档成员）
  for (const raw of records) {
    if (!raw || typeof raw !== 'object') continue;
    const id = asNonEmptyString(raw.id);
    const pooperId = asNonEmptyString(raw.pooperId);
    if (!id || !pooperId) continue;
    const startedAtMs = asFiniteInt(raw.startedAtMs, nowMs);
    const endedAtMs = asOptionalInt(raw.endedAtMs);
    const endUnknown = endedAtMs != null ? false : Boolean(raw.endUnknown);
    const bristolType = asOptionalBristolType(raw.bristolType);
    const createdAtMs = asFiniteInt(raw.createdAtMs, startedAtMs);
    const updatedAtMs = asFiniteInt(raw.updatedAtMs, createdAtMs);

    touchedPooperIdsForRecords.add(pooperId);

    statements.push(
      db
        .prepare(
          `INSERT INTO poop_records (
             id, pooper_id, started_at, ended_at, end_unknown, bristol_type, created_at, updated_at, seq
           )
           SELECT ?, ?, ?, ?, ?, ?, ?, ?, ?
           WHERE NOT EXISTS (
             SELECT 1 FROM sync_tombstones t
             WHERE (t.entity_type = 'record' AND t.entity_id = ? AND t.deleted_at >= ?)
                OR (t.entity_type = 'pooper' AND t.entity_id = ? AND t.deleted_at >= ?)
           )
           ON CONFLICT(id) DO UPDATE SET
             pooper_id = excluded.pooper_id,
             started_at = excluded.started_at,
             ended_at = excluded.ended_at,
             end_unknown = excluded.end_unknown,
             bristol_type = excluded.bristol_type,
             updated_at = excluded.updated_at,
             seq = excluded.seq
           WHERE excluded.updated_at > poop_records.updated_at`,
        )
        .bind(
          id,
          pooperId,
          startedAtMs,
          endedAtMs,
          endUnknown ? 1 : 0,
          bristolType,
          createdAtMs,
          updatedAtMs,
          batchSeq,
          id,
          updatedAtMs,
          pooperId,
          updatedAtMs,
        ),
      // 若本次写入比旧记录墓碑更晚且无所属人墓碑，移除过时 record 墓碑以支持撤销恢复
      db
        .prepare(
          `DELETE FROM sync_tombstones
           WHERE entity_type = 'record' AND entity_id = ? AND deleted_at < ?
             AND NOT EXISTS (
               SELECT 1 FROM sync_tombstones p
               WHERE p.entity_type = 'pooper' AND p.entity_id = ? AND p.deleted_at >= ?
             )`,
        )
        .bind(id, updatedAtMs, pooperId, updatedAtMs),
    );
  }

  // 4. 写入/更新备注
  for (const raw of notes) {
    if (!raw || typeof raw !== 'object') continue;
    const id = asNonEmptyString(raw.id);
    const recordId = asNonEmptyString(raw.recordId);
    const content = typeof raw.content === 'string' ? raw.content : '';
    if (!id || !recordId || content.trim().length === 0) continue;
    const notedAtMs = asFiniteInt(raw.notedAtMs, nowMs);
    const createdAtMs = asFiniteInt(raw.createdAtMs, notedAtMs);
    const updatedAtMs = asFiniteInt(raw.updatedAtMs, createdAtMs);

    statements.push(
      db
        .prepare(
          `INSERT INTO poop_notes (
             id, record_id, content, noted_at, created_at, updated_at, seq
           )
           SELECT ?, ?, ?, ?, ?, ?, ?
           WHERE NOT EXISTS (
             SELECT 1 FROM sync_tombstones t
             WHERE (t.entity_type = 'note' AND t.entity_id = ? AND t.deleted_at >= ?)
                OR (t.entity_type = 'record' AND t.entity_id = ? AND t.deleted_at >= ?)
           )
             AND EXISTS (SELECT 1 FROM poop_records pr WHERE pr.id = ?)
           ON CONFLICT(id) DO UPDATE SET
             record_id = excluded.record_id,
             content = excluded.content,
             noted_at = excluded.noted_at,
             updated_at = excluded.updated_at,
             seq = excluded.seq
           WHERE excluded.updated_at > poop_notes.updated_at`,
        )
        .bind(
          id,
          recordId,
          content,
          notedAtMs,
          createdAtMs,
          updatedAtMs,
          batchSeq,
          id,
          updatedAtMs,
          recordId,
          updatedAtMs,
          recordId,
        ),
      // 若备注复活且所属记录确实存在、未被墓碑删除，才清除该备注的过期墓碑
      db
        .prepare(
          `DELETE FROM sync_tombstones
           WHERE entity_type = 'note' AND entity_id = ? AND deleted_at < ?
             AND EXISTS (SELECT 1 FROM poop_records pr WHERE pr.id = ?)
             AND NOT EXISTS (
               SELECT 1 FROM sync_tombstones r
               WHERE r.entity_type = 'record' AND r.entity_id = ? AND r.deleted_at >= ?
             )`,
        )
        .bind(id, updatedAtMs, recordId, recordId, updatedAtMs),
    );
  }

  // 5. 写入/更新备注模板
  for (const raw of templates) {
    if (!raw || typeof raw !== 'object') continue;
    const id = asNonEmptyString(raw.id);
    const content = asNonEmptyString(raw.content);
    if (!id || !content) continue;
    const createdAtMs = asFiniteInt(raw.createdAtMs, nowMs);
    const updatedAtMs = asFiniteInt(raw.updatedAtMs, createdAtMs);

    statements.push(
      db
        .prepare(
          `INSERT INTO note_templates (
             id, content, use_count, sort_order, created_at, updated_at, seq
           )
           SELECT ?, ?, ?, ?, ?, ?, ?
           WHERE NOT EXISTS (
             SELECT 1 FROM sync_tombstones t
             WHERE t.entity_type = 'template' AND t.entity_id = ? AND t.deleted_at >= ?
           )
           ON CONFLICT(id) DO UPDATE SET
             content = excluded.content,
             updated_at = excluded.updated_at,
             seq = excluded.seq
           WHERE excluded.updated_at > note_templates.updated_at`,
        )
        .bind(
          id,
          content.trim(),
          Math.max(0, asFiniteInt(raw.useCount, 0)),
          asFiniteInt(raw.sortOrder, 0),
          createdAtMs,
          updatedAtMs,
          batchSeq,
          id,
          updatedAtMs,
        ),
      // 若模板复活，清理该模板的过期墓碑
      db
        .prepare(
          `DELETE FROM sync_tombstones
           WHERE entity_type = 'template' AND entity_id = ? AND deleted_at < ?`,
        )
        .bind(id, updatedAtMs),
    );
  }

  // 5.5 处理时光手帐条目（LWW 原子写入，免疫旧端覆盖）
  for (const raw of timeEntries) {
    if (!raw || typeof raw !== 'object') continue;
    const id = asNonEmptyString(raw.id);
    const title = asNonEmptyString(raw.title);
    const anchorDate = asNonEmptyString(raw.anchorDate);
    if (!id || !title || !anchorDate) continue;
    const updatedAt = asFiniteInt(raw.updatedAtMs, nowMs);
    const createdAt = asFiniteInt(raw.createdAtMs, updatedAt);

    statements.push(
      db
        .prepare(
          `INSERT INTO time_entries (
             id, title, kind, calendar_type, anchor_date, anchor_time,
             lunar_year, lunar_month, lunar_day, lunar_is_leap,
             repeat_rule, include_start_day, target_days, auto_milestones_json,
             last_met_date, next_meet_date, location_note, member_ids_json,
             display_format, is_pinned, widget_style_json, sort_order,
             created_at, updated_at, seq
           )
           SELECT ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?
           WHERE NOT EXISTS (
             SELECT 1 FROM sync_tombstones
             WHERE entity_type = 'time_entry' AND entity_id = ? AND deleted_at >= ?
           )
           ON CONFLICT(id) DO UPDATE SET
             title = excluded.title,
             kind = excluded.kind,
             calendar_type = excluded.calendar_type,
             anchor_date = excluded.anchor_date,
             anchor_time = excluded.anchor_time,
             lunar_year = excluded.lunar_year,
             lunar_month = excluded.lunar_month,
             lunar_day = excluded.lunar_day,
             lunar_is_leap = excluded.lunar_is_leap,
             repeat_rule = excluded.repeat_rule,
             include_start_day = excluded.include_start_day,
             target_days = excluded.target_days,
             auto_milestones_json = excluded.auto_milestones_json,
             last_met_date = excluded.last_met_date,
             next_meet_date = excluded.next_meet_date,
             location_note = excluded.location_note,
             member_ids_json = excluded.member_ids_json,
             display_format = excluded.display_format,
             is_pinned = excluded.is_pinned,
             widget_style_json = excluded.widget_style_json,
             sort_order = excluded.sort_order,
             updated_at = excluded.updated_at,
             seq = excluded.seq
           WHERE excluded.updated_at > time_entries.updated_at`,
        )
        .bind(
          id,
          title,
          asNonEmptyString(raw.kind) ?? 'event',
          asNonEmptyString(raw.calendarType) ?? 'solar',
          anchorDate,
          asOptionalString(raw.anchorTime),
          asOptionalInt(raw.lunarYear),
          asOptionalInt(raw.lunarMonth),
          asOptionalInt(raw.lunarDay),
          raw.lunarIsLeap ? 1 : 0,
          asNonEmptyString(raw.repeatRule) ?? 'none',
          raw.includeStartDay === false ? 0 : 1,
          asOptionalInt(raw.targetDays),
          asOptionalString(raw.autoMilestonesJson),
          asOptionalString(raw.lastMetDate),
          asOptionalString(raw.nextMeetDate),
          asOptionalString(raw.locationNote),
          asOptionalString(raw.memberIdsJson),
          asNonEmptyString(raw.displayFormat) ?? 'days',
          raw.isPinned ? 1 : 0,
          asOptionalString(raw.widgetStyleJson),
          asFiniteInt(raw.sortOrder, 0),
          createdAt,
          updatedAt,
          batchSeq,
          id,
          updatedAt,
        ),
      // 若时光手帐比旧墓碑更晚恢复/重建，清理该条目的过期墓碑避免死墓碑长期堆积
      db
        .prepare(
          `DELETE FROM sync_tombstones
           WHERE entity_type = 'time_entry' AND entity_id = ? AND deleted_at < ?`,
        )
        .bind(id, updatedAt),
    );
  }

  const BATCH_CHUNK_SIZE = 80;
  if (statements.length > 0) {
    // 分批提交，防止全量首次推送超出 D1 单次 batch 语句上限
    for (let i = 0; i < statements.length; i += BATCH_CHUNK_SIZE) {
      await db.batch(statements.slice(i, i + BATCH_CHUNK_SIZE));
    }
  }

  // 6. 收敛同一成员的多条「正在进行中」记录：
  // 同一成员只保留开始时间最晚的一条为进行中，其余标为 end_unknown=1（不同成员互不干扰）。
  if (touchedPooperIdsForRecords.size > 0) {
    const convergeStmts: D1PreparedStatement[] = [];
    for (const pooperId of touchedPooperIdsForRecords) {
      const activeRows = await db
        .prepare(
          `SELECT id, updated_at FROM poop_records
           WHERE pooper_id = ? AND ended_at IS NULL AND end_unknown = 0
           ORDER BY started_at DESC, updated_at DESC, id ASC`,
        )
        .bind(pooperId)
        .all<{ id: string; updated_at: number }>();

      if (activeRows.results.length > 1) {
        const losers = activeRows.results.slice(1);
        for (const loser of losers) {
          const bumpedUpdated = Math.max(nowMs, (loser.updated_at || 0) + 1);
          convergeStmts.push(
            db
              .prepare(
                'UPDATE poop_records SET end_unknown = 1, updated_at = ?, seq = ? WHERE id = ?',
              )
              .bind(bumpedUpdated, batchSeq, loser.id),
          );
        }
      }
    }
    if (convergeStmts.length > 0) {
      for (let i = 0; i < convergeStmts.length; i += BATCH_CHUNK_SIZE) {
        await db.batch(convergeStmts.slice(i, i + BATCH_CHUNK_SIZE));
      }
    }
  }

  } finally {
    // 无论成功或异常，必须注销 in-flight 占位并推进安全高水位线
    await commitVisibleSeq(db, batchSeq);
  }

  const { serverSeq, generation } = await readMeta(db);
  return jsonResponse({
    ok: true,
    protocol: PROTOCOL_VERSION,
    // 返回安全可见高水位线 serverSeq（若仍有更小批次 in-flight，绝不提前暴露未安全游标）
    serverSeq,
    generation,
    pushedCount: totalItems,
  });
}

/**
 * 处理无损原图二进制媒体路由（R2 优先 + D1 512KB 二进制分片自动兜底）：
 * - GET  /v2/media/:hash/meta          查询媒体是否存在与分片信息
 * - PUT  /v2/media/:hash               R2 直接流式写；≤512KB 时 D1 可一步直写
 * - GET  /v2/media/:hash               R2 直接流式读；≤1 片 D1 直接返回二进制
 * - PUT  /v2/media/:hash/chunks/:idx   D1 分片上传（原始二进制，单片 ≤ 512KB）
 * - GET  /v2/media/:hash/chunks/:idx   D1 分片下载（原始二进制）
 * - POST /v2/media/:hash/commit        D1 分片提交校验
 */
async function handleMediaRequest(
  env: Env,
  request: Request,
  path: string,
  _url: URL,
): Promise<Response | null> {
  const metaMatch = /^\/v2\/media\/([a-f0-9]{64})\/meta$/.exec(path);
  const chunkMatch = /^\/v2\/media\/([a-f0-9]{64})\/chunks\/(\d+)$/.exec(path);
  const commitMatch = /^\/v2\/media\/([a-f0-9]{64})\/commit$/.exec(path);
  const baseMatch = /^\/v2\/media\/([a-f0-9]{64})$/.exec(path);

  if (!metaMatch && !chunkMatch && !commitMatch && !baseMatch) return null;
  await ensureSchemaUpgraded(env.DB);
  const db = env.DB;

  if (metaMatch && request.method === 'GET') {
    const hash = metaMatch[1];
    const storageMode = env.MEDIA_BUCKET ? 'r2' : 'd1_chunks';
    const maxSingleBytes = env.MEDIA_BUCKET ? MAX_MEDIA_BYTES : MAX_MEDIA_CHUNK_BYTES;
    const row = await db
      .prepare('SELECT hash, mime_type, total_bytes, total_chunks, storage FROM sync_media_meta WHERE hash = ?')
      .bind(hash)
      .first<{ hash: string; mime_type: string; total_bytes: number; total_chunks: number; storage: string }>();
    if (!row) {
      if (env.MEDIA_BUCKET) {
        const obj = await env.MEDIA_BUCKET.head(hash);
        if (obj) {
          return jsonResponse({
            ok: true,
            exists: true,
            hash,
            mimeType: obj.httpMetadata?.contentType ?? 'application/octet-stream',
            totalBytes: obj.size,
            totalChunks: 1,
            storage: 'r2',
            storageMode,
            maxSingleBytes,
          });
        }
      }
      return jsonResponse({ ok: true, exists: false, hash, storageMode, maxSingleBytes });
    }
    return jsonResponse({
      ok: true,
      exists: true,
      hash: row.hash,
      mimeType: row.mime_type,
      totalBytes: Number(row.total_bytes),
      totalChunks: Number(row.total_chunks),
      storage: row.storage,
      storageMode,
      maxSingleBytes,
    });
  }

  if (chunkMatch) {
    const hash = chunkMatch[1];
    const idx = Number.parseInt(chunkMatch[2], 10);
    if (!Number.isFinite(idx) || idx < 0 || idx > 128) {
      return errorResponse('INVALID_CHUNK_INDEX', '分片索引不合法', 400);
    }
    if (request.method === 'PUT') {
      const buf = new Uint8Array(await request.arrayBuffer());
      if (buf.byteLength === 0 || buf.byteLength > MAX_MEDIA_CHUNK_BYTES) {
        return errorResponse('INVALID_CHUNK_SIZE', '分片大小必须在 1B ~ 512KB 之间', 413);
      }
      await db
        .prepare('INSERT OR REPLACE INTO sync_media_chunks (hash, chunk_index, data) VALUES (?, ?, ?)')
        .bind(hash, idx, buf)
        .run();
      return jsonResponse({ ok: true, hash, chunkIndex: idx, bytes: buf.byteLength });
    }
    if (request.method === 'GET') {
      const row = await db
        .prepare('SELECT data FROM sync_media_chunks WHERE hash = ? AND chunk_index = ?')
        .bind(hash, idx)
        .first<{ data: ArrayBuffer | Uint8Array | number[] }>();
      if (!row) return errorResponse('NOT_FOUND', '未找到媒体分片', 404);
      const bytes = row.data instanceof Uint8Array
        ? row.data
        : row.data instanceof ArrayBuffer
          ? new Uint8Array(row.data)
          : new Uint8Array(row.data);
      return new Response(
        bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) as ArrayBuffer,
        {
          status: 200,
          headers: {
            'Content-Type': 'application/octet-stream',
            'Cache-Control': 'private, max-age=31536000, immutable',
          },
        },
      );
    }
    return errorResponse('METHOD_NOT_ALLOWED', '不支持的请求方法', 405);
  }

  if (commitMatch && request.method === 'POST') {
    const hash = commitMatch[1];
    const body = (await request.json().catch(() => null)) as {
      mimeType?: string;
      totalBytes?: number;
      totalChunks?: number;
    } | null;
    const totalBytes = asFiniteInt(body?.totalBytes, 0);
    const totalChunks = asFiniteInt(body?.totalChunks, 0);
    const mimeType = asNonEmptyString(body?.mimeType) ?? 'application/octet-stream';
    if (totalBytes <= 0 || totalBytes > MAX_MEDIA_BYTES || totalChunks <= 0) {
      return errorResponse('INVALID_MEDIA_META', '媒体元信息不合法或超过 20MB 上限', 400);
    }
    // 先清理可能历史残留的高序号脏分片，避免重传较小内容时永久触发 409 死锁
    await db
      .prepare('DELETE FROM sync_media_chunks WHERE hash = ? AND chunk_index >= ?')
      .bind(hash, totalChunks)
      .run();
    const statsRow = await db
      .prepare(
        'SELECT COUNT(*) AS cnt, MIN(chunk_index) AS min_idx, MAX(chunk_index) AS max_idx, COALESCE(SUM(LENGTH(data)), 0) AS sum_bytes FROM sync_media_chunks WHERE hash = ?',
      )
      .bind(hash)
      .first<{ cnt: number; min_idx: number | null; max_idx: number | null; sum_bytes: number }>();
    const actualCount = Number(statsRow?.cnt ?? 0);
    const minIdx = statsRow?.min_idx == null ? -1 : Number(statsRow.min_idx);
    const maxIdx = statsRow?.max_idx == null ? -1 : Number(statsRow.max_idx);
    const sumBytes = Number(statsRow?.sum_bytes ?? 0);
    if (
      actualCount !== totalChunks ||
      minIdx !== 0 ||
      maxIdx !== totalChunks - 1 ||
      sumBytes !== totalBytes
    ) {
      return errorResponse(
        'INCOMPLETE_OR_MISMATCH_CHUNKS',
        `分片校验失败：count=${actualCount}/${totalChunks}, range=${minIdx}..${maxIdx}, bytes=${sumBytes}/${totalBytes}`,
        409,
      );
    }
    // 合并分片校验整体 SHA-256，防止残缺/错位数据入库污染其他端
    const chunksRes = await db
      .prepare('SELECT data FROM sync_media_chunks WHERE hash = ? ORDER BY chunk_index ASC')
      .bind(hash)
      .all<{ data: ArrayBuffer | Uint8Array | number[] }>();
    const merged = new Uint8Array(totalBytes);
    let offset = 0;
    for (const row of chunksRes.results ?? []) {
      const part = row.data instanceof Uint8Array
        ? row.data
        : row.data instanceof ArrayBuffer
          ? new Uint8Array(row.data)
          : new Uint8Array(row.data);
      if (offset + part.byteLength > totalBytes) {
        return errorResponse('INCOMPLETE_OR_MISMATCH_CHUNKS', '分片合并总长度溢出', 409);
      }
      merged.set(part, offset);
      offset += part.byteLength;
    }
    if (offset !== totalBytes) {
      return errorResponse('INCOMPLETE_OR_MISMATCH_CHUNKS', '分片合并总长度不匹配', 409);
    }
    const actualHash = await sha256HexOfBytes(merged);
    if (actualHash !== hash) {
      return errorResponse('HASH_MISMATCH', '合并后的媒体内容与 SHA-256 哈希不符', 400);
    }
    await db
      .prepare(
        'INSERT OR REPLACE INTO sync_media_meta (hash, mime_type, total_bytes, total_chunks, storage, created_at) VALUES (?, ?, ?, ?, ?, ?)',
      )
      .bind(hash, mimeType, totalBytes, totalChunks, 'd1_chunks', Date.now())
      .run();
    return jsonResponse({ ok: true, hash, storage: 'd1_chunks', totalBytes, totalChunks });
  }

  if (baseMatch) {
    const hash = baseMatch[1];
    if (!MEDIA_HASH_RE.test(hash)) {
      return errorResponse('INVALID_HASH', '非法的 SHA-256 哈希', 400);
    }
    if (request.method === 'PUT') {
      const contentType = request.headers.get('Content-Type') ?? 'application/octet-stream';
      const declaredLen = Number.parseInt(request.headers.get('Content-Length') ?? '0', 10);
      if (declaredLen > MAX_MEDIA_BYTES) {
        return errorResponse('PAYLOAD_TOO_LARGE', '单张原图不能超过 20 MB', 413);
      }
      // 未开通 R2 时：先按 Content-Length 秒拒 >512KB 请求，绝不把大原图整块读入 Worker 内存
      if (!env.MEDIA_BUCKET && declaredLen > MAX_MEDIA_CHUNK_BYTES) {
        return errorResponse('USE_CHUNKED_UPLOAD', '请使用 /chunks/:index 分片上传接口', 413);
      }
      if (env.MEDIA_BUCKET) {
        const buf = new Uint8Array(await request.arrayBuffer());
        if (buf.byteLength === 0 || buf.byteLength > MAX_MEDIA_BYTES) {
          return errorResponse('INVALID_MEDIA_SIZE', '原图大小不合法或超过 20 MB', 413);
        }
        const actualHash = await sha256HexOfBytes(buf);
        if (actualHash !== hash) {
          return errorResponse('HASH_MISMATCH', '上传内容与 SHA-256 哈希不符', 400);
        }
        await env.MEDIA_BUCKET.put(hash, buf, { httpMetadata: { contentType } });
        await db
          .prepare(
            'INSERT OR REPLACE INTO sync_media_meta (hash, mime_type, total_bytes, total_chunks, storage, created_at) VALUES (?, ?, ?, ?, ?, ?)',
          )
          .bind(hash, contentType, buf.byteLength, 1, 'r2', Date.now())
          .run();
        return jsonResponse({ ok: true, hash, storage: 'r2', totalBytes: buf.byteLength });
      }
      // 未开通 R2 时：≤512KB 支持单步写入 D1；超过则提示客户端走分片上传协议
      const buf = new Uint8Array(await request.arrayBuffer());
      if (buf.byteLength === 0) {
        return errorResponse('EMPTY_BODY', '原图内容为空', 400);
      }
      if (buf.byteLength > MAX_MEDIA_CHUNK_BYTES) {
        return errorResponse('USE_CHUNKED_UPLOAD', '请使用 /chunks/:index 分片上传接口', 413);
      }
      const actualHash = await sha256HexOfBytes(buf);
      if (actualHash !== hash) {
        return errorResponse('HASH_MISMATCH', '上传内容与 SHA-256 哈希不符', 400);
      }
      await db.batch([
        db
          .prepare('INSERT OR REPLACE INTO sync_media_chunks (hash, chunk_index, data) VALUES (?, 0, ?)')
          .bind(hash, buf),
        db
          .prepare(
            'INSERT OR REPLACE INTO sync_media_meta (hash, mime_type, total_bytes, total_chunks, storage, created_at) VALUES (?, ?, ?, 1, ?, ?)',
          )
          .bind(hash, contentType, buf.byteLength, 'd1_chunks', Date.now()),
      ]);
      return jsonResponse({ ok: true, hash, storage: 'd1_chunks', totalBytes: buf.byteLength, totalChunks: 1 });
    }
    if (request.method === 'GET') {
      if (env.MEDIA_BUCKET) {
        const obj = await env.MEDIA_BUCKET.get(hash);
        if (obj) {
          return new Response(obj.body, {
            status: 200,
            headers: {
              'Content-Type': obj.httpMetadata?.contentType ?? 'application/octet-stream',
              'Cache-Control': 'private, max-age=31536000, immutable',
            },
          });
        }
      }
      const meta = await db
        .prepare('SELECT mime_type, total_chunks FROM sync_media_meta WHERE hash = ?')
        .bind(hash)
        .first<{ mime_type: string; total_chunks: number }>();
      if (!meta) return errorResponse('NOT_FOUND', '未找到媒体文件', 404);
      if (Number(meta.total_chunks) === 1) {
        const chunk = await db
          .prepare('SELECT data FROM sync_media_chunks WHERE hash = ? AND chunk_index = 0')
          .bind(hash)
          .first<{ data: ArrayBuffer | Uint8Array | number[] }>();
        if (!chunk) return errorResponse('NOT_FOUND', '媒体内容缺失', 404);
        const bytes = chunk.data instanceof Uint8Array
          ? chunk.data
          : chunk.data instanceof ArrayBuffer
            ? new Uint8Array(chunk.data)
            : new Uint8Array(chunk.data);
        return new Response(
          bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) as ArrayBuffer,
          {
            status: 200,
            headers: {
              'Content-Type': meta.mime_type,
              'Cache-Control': 'private, max-age=31536000, immutable',
            },
          },
        );
      }
      return jsonResponse({
        ok: false,
        error: 'USE_CHUNKED_DOWNLOAD',
        totalChunks: Number(meta.total_chunks),
        mimeType: meta.mime_type,
      }, 409);
    }
  }

  return null;
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url);
    const path = url.pathname;

    try {
      // 公开轻量健康探测（不含任何业务数据）
      if (request.method === 'GET' && (path === '/health' || path === '/')) {
        return jsonResponse({
          ok: true,
          service: 'poopedyet-sync',
          protocol: PROTOCOL_VERSION,
        });
      }

      // 业务端点统一校验 Bearer Token
      const auth = await verifyBearerToken(request, env.SYNC_TOKEN);
      if (!auth.ok) {
        return errorResponse(auth.code, auth.message, auth.status);
      }

      if (request.method === 'GET' && path === '/v2/ping') {
        const meta = await readMeta(env.DB);
        return jsonResponse({
          ok: true,
          protocol: PROTOCOL_VERSION,
          serverSeq: meta.serverSeq,
          generation: meta.generation,
        });
      }

      if (request.method === 'GET' && path === '/v2/pull') {
        return await handlePull(env.DB, url);
      }

      if (request.method === 'POST' && path === '/v2/push') {
        return await handlePush(env.DB, request);
      }

      // 无损原图二进制媒体路由（R2 优先 + D1 512KB 分片自动兜底）
      const mediaResp = await handleMediaRequest(env, request, path, url);
      if (mediaResp !== null) return mediaResp;

      return errorResponse('NOT_FOUND', `未知接口：${request.method} ${path}`, 404);
    } catch (error) {
      const message = error instanceof Error ? error.message : String(error);
      console.error(
        JSON.stringify({
          message: 'sync worker error',
          method: request.method,
          path,
          error: message,
        }),
      );

      if (message.includes('no such table')) {
        return errorResponse(
          'SCHEMA_NOT_INITIALIZED',
          'D1 数据库表尚未初始化，请先在 cloudflare 目录执行 schema.sql',
          500,
        );
      }
      return errorResponse('INTERNAL_ERROR', `服务端处理失败：${message}`, 500);
    }
  },
} satisfies ExportedHandler<Env>;
