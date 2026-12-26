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
}

const PROTOCOL_VERSION = 2;
const MAX_BODY_BYTES = 10 * 1024 * 1024; // 10 MB 上限，防止超大负载触发 Worker 内存上限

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

export type SyncEntityType = 'pooper' | 'record' | 'note' | 'template';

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
    const seqRowsRes = await db
      .prepare(
        `SELECT seq FROM (
           SELECT seq FROM poopers WHERE seq > ? AND seq <= ?
           UNION
           SELECT seq FROM poop_records WHERE seq > ? AND seq <= ?
           UNION
           SELECT seq FROM poop_notes WHERE seq > ? AND seq <= ?
           UNION
           SELECT seq FROM note_templates WHERE seq > ? AND seq <= ?
           UNION
           SELECT seq FROM sync_tombstones WHERE seq > ? AND seq <= ?
         ) ORDER BY seq ASC LIMIT ?`,
      )
      .bind(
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
        batchLimit + 1,
      )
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
    tombstones: (tombstonesRes.results as Record<string, unknown>[]).map((r) => ({
      entityType: String(r.entity_type) as SyncEntityType,
      entityId: String(r.entity_id),
      deletedAtMs: Number(r.deleted_at),
    })),
  };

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
  const tombstones = Array.isArray(rawChanges.tombstones) ? rawChanges.tombstones : [];

  const totalItems =
    poopers.length + records.length + notes.length + templates.length + tombstones.length;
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
