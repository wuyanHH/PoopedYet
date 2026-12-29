import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import worker, { allocateNextSeq, commitVisibleSeq, verifyBearerToken } from '../src/index.ts';

/**
 * 基于 Node 24 原生 `node:sqlite` 封装轻量 D1Database 适配器，
 * 用于在不依赖外部 Wrangler / miniflare 网络安装的前提下完整验证 Workers SQL 事务与 LWW 行为。
 */
function createInMemoryD1(): D1Database {
  const sqlite = new DatabaseSync(':memory:');
  const schemaPath = path.resolve(import.meta.dirname, '..', 'schema.sql');
  const schemaSql = fs.readFileSync(schemaPath, 'utf8');
  sqlite.exec(schemaSql);

  const normalizeValue = (v: unknown) => {
    if (v === undefined) return null;
    if (typeof v === 'boolean') return v ? 1 : 0;
    return v as string | number | Uint8Array | null;
  };

  class MockStatement {
    readonly #sql: string;
    readonly #params: Array<string | number | Uint8Array | null>;

    constructor(sql: string, params: Array<string | number | Uint8Array | null> = []) {
      this.#sql = sql;
      this.#params = params;
    }

    bind(...values: unknown[]) {
      return new MockStatement(
        this.#sql,
        values.map((v) => normalizeValue(v)),
      );
    }

    async first<T = Record<string, unknown>>(colName?: string): Promise<T | null> {
      const stmt = sqlite.prepare(this.#sql);
      const row = stmt.get(...this.#params) as Record<string, unknown> | undefined;
      if (!row) return null;
      if (colName) return (row[colName] as T) ?? null;
      return row as T;
    }

    async all<T = Record<string, unknown>>(): Promise<D1Result<T>> {
      const stmt = sqlite.prepare(this.#sql);
      const results = stmt.all(...this.#params) as T[];
      return {
        results,
        success: true,
        meta: {} as D1Result['meta'],
      };
    }

    async run<T = Record<string, unknown>>(): Promise<D1Result<T>> {
      const stmt = sqlite.prepare(this.#sql);
      const info = stmt.run(...this.#params);
      return {
        results: [] as T[],
        success: true,
        meta: { changes: Number(info.changes) } as D1Result['meta'],
      };
    }
  }

  return {
    prepare(query: string) {
      return new MockStatement(query) as unknown as D1PreparedStatement;
    },
    async batch<T = unknown>(statements: D1PreparedStatement[]) {
      const results: D1Result<T>[] = [];
      sqlite.exec('BEGIN IMMEDIATE');
      try {
        for (const s of statements) {
          results.push(await (s as unknown as MockStatement).all<T>());
        }
        sqlite.exec('COMMIT');
      } catch (err) {
        sqlite.exec('ROLLBACK');
        throw err;
      }
      return results;
    },
    async exec(query: string) {
      sqlite.exec(query);
      return { count: 1, duration: 0 };
    },
  } as unknown as D1Database;
}

describe('Cloudflare Sync Worker 鉴权与路由边界', () => {
  it('verifyBearerToken：缺失或错误 Token 拒绝访问，正确 Token 放行', async () => {
    const missing = await verifyBearerToken(
      new Request('https://sync.example.com/v2/ping'),
      'my-secret-token',
    );
    assert.equal(missing.ok, false);
    assert.equal(missing.status, 401);

    const wrong = await verifyBearerToken(
      new Request('https://sync.example.com/v2/ping', {
        headers: { Authorization: 'Bearer wrong-token' },
      }),
      'my-secret-token',
    );
    assert.equal(wrong.ok, false);
    assert.equal(wrong.status, 403);

    const noServerSecret = await verifyBearerToken(
      new Request('https://sync.example.com/v2/ping', {
        headers: { Authorization: 'Bearer my-secret-token' },
      }),
      undefined,
    );
    assert.equal(noServerSecret.ok, false);
    assert.equal(noServerSecret.status, 500);

    const valid = await verifyBearerToken(
      new Request('https://sync.example.com/v2/ping', {
        headers: { Authorization: 'Bearer my-secret-token' },
      }),
      'my-secret-token',
    );
    assert.equal(valid.ok, true);
    assert.equal(valid.status, 200);
  });

  it('GET /health 返回 v2 协议标识且无需 D1 绑定', async () => {
    const res = await worker.fetch(
      new Request('https://sync.example.com/health'),
      { DB: {} as D1Database, SYNC_TOKEN: 'test-token' },
    );
    assert.equal(res.status, 200);
    const body = (await res.json()) as { ok: boolean; protocol: number };
    assert.equal(body.ok, true);
    assert.equal(body.protocol, 2);
  });

  it('未授权请求访问 /v2/pull 返回 401，未知路由返回 404', async () => {
    const fakeEnv = { DB: {} as D1Database, SYNC_TOKEN: 'test-token' };

    const unauth = await worker.fetch(
      new Request('https://sync.example.com/v2/pull?since=0'),
      fakeEnv,
    );
    assert.equal(unauth.status, 401);

    const notFound = await worker.fetch(
      new Request('https://sync.example.com/v2/unknown', {
        headers: { Authorization: 'Bearer test-token' },
      }),
      fakeEnv,
    );
    assert.equal(notFound.status, 404);
  });
});

describe('Cloudflare Sync Worker D1 增量同步与冲突裁决端到端', () => {
  const token = 'secret-sync-token';
  const authHeaders = {
    Authorization: `Bearer ${token}`,
    'Content-Type': 'application/json',
  };

  async function callApi(db: D1Database, pathUrl: string, init?: RequestInit) {
    const res = await worker.fetch(
      new Request(`https://sync.example.com${pathUrl}`, init),
      { DB: db, SYNC_TOKEN: token },
    );
    const data = (await res.json()) as Record<string, any>;
    return { status: res.status, data };
  }

  it('支持推送更新 LWW 裁决、墓碑级联清理与删后更晚撤销复活', async () => {
    const db = createInMemoryD1();

    // 1. 初始推送成员与两条记录 + 备注
    const push1 = await callApi(db, '/v2/push', {
      method: 'POST',
      headers: authHeaders,
      body: JSON.stringify({
        clientId: 'dev-a',
        changes: {
          poopers: [
            {
              id: 'p1',
              name: '阿狗',
              isDefault: true,
              sortOrder: 0,
              createdAtMs: 1000,
              updatedAtMs: 2000,
            },
          ],
          records: [
            {
              id: 'r1',
              pooperId: 'p1',
              startedAtMs: 1500,
              endedAtMs: 1800,
              endUnknown: false,
              createdAtMs: 1500,
              updatedAtMs: 2000,
            },
          ],
          notes: [
            {
              id: 'n1',
              recordId: 'r1',
              content: '初始备注',
              notedAtMs: 1600,
              createdAtMs: 1600,
              updatedAtMs: 2000,
            },
          ],
        },
      }),
    });
    assert.equal(push1.status, 200);
    assert.equal(push1.data.serverSeq, 1);

    // 2. 旧时间戳覆盖尝试被 LWW 拒绝，更新时间戳改名与改短备注生效
    const push2 = await callApi(db, '/v2/push', {
      method: 'POST',
      headers: authHeaders,
      body: JSON.stringify({
        clientId: 'dev-b',
        changes: {
          poopers: [
            {
              id: 'p1',
              name: '过时老名',
              isDefault: true,
              sortOrder: 0,
              createdAtMs: 1000,
              updatedAtMs: 1500, // 早于 2000，应被拒绝
            },
          ],
          notes: [
            {
              id: 'n1',
              recordId: 'r1',
              content: '改短',
              notedAtMs: 1600,
              createdAtMs: 1600,
              updatedAtMs: 3000, // 晚于 2000，应胜出
            },
          ],
        },
      }),
    });
    assert.equal(push2.status, 200);
    assert.equal(push2.data.serverSeq, 2);

    const pullAfterLww = await callApi(db, '/v2/pull?since=0', {
      headers: { Authorization: `Bearer ${token}` },
    });
    assert.equal(pullAfterLww.data.changes.poopers[0].name, '阿狗');
    assert.equal(pullAfterLww.data.changes.notes[0].content, '改短');

    // 3. 物理删除 r1 -> 级联生成 n1 墓碑；随后 r1 以更晚时间戳复活，清理旧墓碑
    const pushDel = await callApi(db, '/v2/push', {
      method: 'POST',
      headers: authHeaders,
      body: JSON.stringify({
        clientId: 'dev-a',
        changes: {
          tombstones: [
            { entityType: 'record', entityId: 'r1', deletedAtMs: 4000 },
          ],
        },
      }),
    });
    assert.equal(pushDel.status, 200);

    const pullDeleted = await callApi(db, '/v2/pull?since=0', {
      headers: { Authorization: `Bearer ${token}` },
    });
    assert.equal(pullDeleted.data.changes.records.length, 0);
    assert.equal(pullDeleted.data.changes.notes.length, 0);
    assert.equal(pullDeleted.data.changes.tombstones.length, 2); // record + 级联 note

    // 更晚撤销复活 r1 (updatedAtMs=5000 > deletedAtMs=4000)
    const pushRevive = await callApi(db, '/v2/push', {
      method: 'POST',
      headers: authHeaders,
      body: JSON.stringify({
        clientId: 'dev-a',
        changes: {
          records: [
            {
              id: 'r1',
              pooperId: 'p1',
              startedAtMs: 1500,
              endedAtMs: 1800,
              endUnknown: false,
              createdAtMs: 1500,
              updatedAtMs: 5000,
            },
          ],
        },
      }),
    });
    assert.equal(pushRevive.status, 200);

    const pullRevived = await callApi(db, '/v2/pull?since=0', {
      headers: { Authorization: `Bearer ${token}` },
    });
    assert.equal(pullRevived.data.changes.records.length, 1);
    assert.equal(
      pullRevived.data.changes.tombstones.some(
        (t: { entityType: string; entityId: string }) =>
          t.entityType === 'record' && t.entityId === 'r1',
      ),
      false,
    );
  });

  it('已归档成员不因记录唤醒、归档与资料独立 LWW 及多进行中记录收敛', async () => {
    const db = createInMemoryD1();

    await callApi(db, '/v2/push', {
      method: 'POST',
      headers: authHeaders,
      body: JSON.stringify({
        clientId: 'dev-a',
        changes: {
          poopers: [
            {
              id: 'p1',
              name: '爸爸',
              isDefault: true,
              archivedAtMs: 3000,
              sortOrder: 0,
              createdAtMs: 1000,
              updatedAtMs: 3000,
              archiveUpdatedAtMs: 3000,
            },
            {
              id: 'p2',
              name: '宝宝',
              isDefault: false,
              archivedAtMs: null,
              sortOrder: 1,
              createdAtMs: 1000,
              updatedAtMs: 1000,
              archiveUpdatedAtMs: 0,
            },
          ],
          records: [
            {
              id: 'r_p1_old',
              pooperId: 'p1',
              startedAtMs: 4000,
              endedAtMs: null,
              endUnknown: false,
              createdAtMs: 4000,
              updatedAtMs: 4000, // 即使晚于归档 3000，也不应自动唤醒 p1
            },
            {
              id: 'r_p1_new',
              pooperId: 'p1',
              startedAtMs: 4500,
              endedAtMs: null,
              endUnknown: false,
              createdAtMs: 4500,
              updatedAtMs: 4500,
            },
            {
              id: 'r_p2_live',
              pooperId: 'p2',
              startedAtMs: 4100,
              endedAtMs: null,
              endUnknown: false,
              createdAtMs: 4100,
              updatedAtMs: 4100,
            },
          ],
        },
      }),
    });

    // 另一设备晚一点给 p1 改名，但归档时间戳更早，不应覆盖归档状态
    await callApi(db, '/v2/push', {
      method: 'POST',
      headers: authHeaders,
      body: JSON.stringify({
        clientId: 'dev-b',
        changes: {
          poopers: [
            {
              id: 'p1',
              name: '老爸',
              isDefault: false,
              archivedAtMs: null,
              sortOrder: 2,
              createdAtMs: 1000,
              updatedAtMs: 5000,
              archiveUpdatedAtMs: 1500,
            },
          ],
        },
      }),
    });

    const pull = await callApi(db, '/v2/pull?since=0', {
      headers: { Authorization: `Bearer ${token}` },
    });
    const poopersById = Object.fromEntries(
      pull.data.changes.poopers.map((p: any) => [p.id, p]),
    );
    const recordsById = Object.fromEntries(
      pull.data.changes.records.map((r: any) => [r.id, r]),
    );

    // p1 名字更新为老爸，但归档状态严格保持为 3000 不复活
    assert.equal(poopersById['p1'].name, '老爸');
    assert.equal(poopersById['p1'].archivedAtMs, 3000);
    // p1 较早的一条自动收敛成 endUnknown=true，最晚一条保持进行中
    assert.equal(recordsById['r_p1_old'].endUnknown, true);
    assert.equal(recordsById['r_p1_new'].endUnknown, false);
    // p2 的正在屙保持进行中
    assert.equal(recordsById['r_p2_live'].endUnknown, false);
  });

  it('非法 JSON 返回 400，超出大小限制返回 413', async () => {
    const db = createInMemoryD1();

    const invalid = await callApi(db, '/v2/push', {
      method: 'POST',
      headers: authHeaders,
      body: '{invalid-json',
    });
    assert.equal(invalid.status, 400);

    const tooLarge = await callApi(db, '/v2/push', {
      method: 'POST',
      headers: {
        ...authHeaders,
        'Content-Length': String(11 * 1024 * 1024),
      },
      body: '{}',
    });
    assert.equal(tooLarge.status, 413);
  });

  it('并发乱序提交水位线测试：高 seq 先完成时 visible seq 不得跃过未完成的低 seq', async () => {
    const db = createInMemoryD1();
    const nowMs = Date.now();
    const seq1 = await allocateNextSeq(db, nowMs);
    const seq2 = await allocateNextSeq(db, nowMs + 1);
    assert.equal(seq1, 1);
    assert.equal(seq2, 2);

    // 模拟 seq2 先写入并先提交
    await db
      .prepare(
        'INSERT INTO note_templates (id, content, use_count, sort_order, created_at, updated_at, seq) VALUES (?, ?, 0, 0, 1000, 1000, ?)',
      )
      .bind('t_seq2', '来自seq2', seq2)
      .run();
    await commitVisibleSeq(db, seq2, nowMs + 2);

    // 此时 seq1 仍在 in-flight（未超 5 分钟 TTL），pull 的 serverSeq 必须停在 0，绝不能跃升到 2
    const pullMid = await callApi(db, '/v2/pull?since=0', {
      headers: { Authorization: `Bearer ${token}` },
    });
    assert.equal(pullMid.data.serverSeq, 0);
    assert.equal(pullMid.data.changes.templates.length, 0);

    // seq1 完成并提交后，visible seq 原子跃升至 2，两端完整拿到两条变更
    await db
      .prepare(
        'INSERT INTO note_templates (id, content, use_count, sort_order, created_at, updated_at, seq) VALUES (?, ?, 0, 1, 1000, 1000, ?)',
      )
      .bind('t_seq1', '来自seq1', seq1)
      .run();
    await commitVisibleSeq(db, seq1, nowMs + 3);

    const pullFinal = await callApi(db, '/v2/pull?since=0', {
      headers: { Authorization: `Bearer ${token}` },
    });
    assert.equal(pullFinal.data.serverSeq, 2);
    assert.equal(pullFinal.data.changes.templates.length, 2);
  });

  it('僵尸 in-flight 超时后 pull 自动清理占位并推进安全水位线', async () => {
    const db = createInMemoryD1();
    const expiredMs = Date.now() - 10 * 60 * 1000;
    const seq1 = await allocateNextSeq(db, expiredMs);
    const seq2 = await allocateNextSeq(db, Date.now());
    assert.equal(seq1, 1);
    assert.equal(seq2, 2);

    await db
      .prepare(
        'INSERT INTO note_templates (id, content, use_count, sort_order, created_at, updated_at, seq) VALUES (?, ?, 0, 0, 1000, 1000, ?)',
      )
      .bind('t_after_zombie', '僵尸释放后可见', seq2)
      .run();
    await commitVisibleSeq(db, seq2);

    const pullAfterReap = await callApi(db, '/v2/pull?since=0', {
      headers: { Authorization: `Bearer ${token}` },
    });
    assert.equal(pullAfterReap.data.serverSeq, 2);
    assert.equal(pullAfterReap.data.changes.templates.length, 1);
    assert.equal(pullAfterReap.data.changes.templates[0].id, 't_after_zombie');
  });

  it('随机操作序列属性测试：服务端无孤儿备注、同成员活跃记录 <= 1、墓碑压制生效', async () => {
    const db = createInMemoryD1();
    let seed = 0x506f6f70;
    const nextInt = (max: number) => {
      seed = (seed * 1664525 + 1013904223) >>> 0;
      return seed % max;
    };

    const pooperIds = ['p1', 'p2'];
    const recIds = ['r1', 'r2', 'r3', 'r4'];
    let lastSeq = 0;

    for (let step = 0; step < 30; step++) {
      const ts = 10000 + step * 100 + nextInt(50);
      const pid = pooperIds[nextInt(pooperIds.length)];
      const rid = recIds[nextInt(recIds.length)];
      const nid = `n_${rid}`;

      const changes: Record<string, unknown[]> = {
        poopers: [
          {
            id: pid,
            name: `成员_${step % 3}`,
            isDefault: pid === 'p1',
            sortOrder: 0,
            createdAtMs: 5000,
            updatedAtMs: ts,
          },
        ],
        records: [
          {
            id: rid,
            pooperId: pid,
            startedAtMs: ts,
            endedAtMs: nextInt(2) === 0 ? null : ts + 60000,
            endUnknown: nextInt(3) === 0,
            createdAtMs: ts,
            updatedAtMs: ts,
          },
        ],
        notes: [
          {
            id: nid,
            recordId: rid,
            content: `备注_${step}`,
            notedAtMs: ts,
            createdAtMs: ts,
            updatedAtMs: ts,
          },
        ],
        tombstones:
          step % 5 === 0
            ? [{ entityType: 'record', entityId: recIds[nextInt(recIds.length)], deletedAtMs: ts + 10 }]
            : [],
      };

      const pushRes = await callApi(db, '/v2/push', {
        method: 'POST',
        headers: authHeaders,
        body: JSON.stringify({ clientId: `dev-${step % 2}`, changes }),
      });
      assert.equal(pushRes.status, 200);
      assert.ok(pushRes.data.serverSeq >= lastSeq);
      lastSeq = pushRes.data.serverSeq;

      const pull = await callApi(db, '/v2/pull?since=0', {
        headers: { Authorization: `Bearer ${token}` },
      });
      const pullRecIds = new Set(pull.data.changes.records.map((r: any) => r.id));
      for (const n of pull.data.changes.notes) {
        assert.ok(pullRecIds.has(n.recordId), `发现孤儿备注 ${n.id} -> ${n.recordId}`);
      }
      const activePerPooper = new Map<string, number>();
      for (const r of pull.data.changes.records) {
        if (r.endedAtMs == null && !r.endUnknown) {
          activePerPooper.set(r.pooperId, (activePerPooper.get(r.pooperId) ?? 0) + 1);
        }
      }
      for (const cnt of activePerPooper.values()) {
        assert.ok(cnt <= 1, `成员存在多条进行中记录: ${cnt}`);
      }
    }
  });

  it('成员墓碑级联删除受双时钟守卫：资料或归档时钟更新时不误删成员、记录与备注', async () => {
    const db = createInMemoryD1();
    const baseMs = Date.now();
    // 1. 写入成员与其名下记录、备注
    const push1 = await callApi(db, '/v2/push', {
      method: 'POST',
      headers: authHeaders,
      body: JSON.stringify({
        clientId: 'dev-a',
        changes: {
          poopers: [
            {
              id: 'p_guard',
              name: '受保护成员',
              isDefault: false,
              archivedAtMs: baseMs + 5000,
              archiveUpdatedAtMs: baseMs + 5000,
              sortOrder: 0,
              createdAtMs: baseMs,
              updatedAtMs: baseMs + 1000,
            },
          ],
          records: [
            {
              id: 'r_guard',
              pooperId: 'p_guard',
              startedAtMs: baseMs,
              endedAtMs: baseMs + 60000,
              endUnknown: false,
              createdAtMs: baseMs,
              updatedAtMs: baseMs + 1000,
            },
          ],
          notes: [
            {
              id: 'n_guard',
              recordId: 'r_guard',
              content: '受保护备注',
              notedAtMs: baseMs,
              createdAtMs: baseMs,
              updatedAtMs: baseMs + 1000,
            },
          ],
        },
      }),
    });
    assert.equal(push1.status, 200);

    // 2. 推送一个 deletedAtMs 小于 archiveUpdatedAtMs 的旧成员墓碑：成员、记录与备注均应存活
    const pushStaleArchiveTomb = await callApi(db, '/v2/push', {
      method: 'POST',
      headers: authHeaders,
      body: JSON.stringify({
        clientId: 'dev-b',
        changes: {
          tombstones: [
            {
              entityType: 'pooper',
              entityId: 'p_guard',
              deletedAtMs: baseMs + 3000,
            },
          ],
        },
      }),
    });
    assert.equal(pushStaleArchiveTomb.status, 200);

    let pull = await callApi(db, '/v2/pull?since=0', {
      headers: { Authorization: `Bearer ${token}` },
    });
    assert.equal(pull.data.changes.poopers.length, 1);
    assert.equal(pull.data.changes.records.length, 1);
    assert.equal(pull.data.changes.notes.length, 1);

    // 3. 写入另一个仅资料时钟 updatedAtMs 领先的成员：旧墓碑同样不得误删
    const pushProfileGuard = await callApi(db, '/v2/push', {
      method: 'POST',
      headers: authHeaders,
      body: JSON.stringify({
        clientId: 'dev-a',
        changes: {
          poopers: [
            {
              id: 'p_profile_guard',
              name: '资料受保护',
              isDefault: false,
              archivedAtMs: null,
              archiveUpdatedAtMs: baseMs + 1000,
              sortOrder: 1,
              createdAtMs: baseMs,
              updatedAtMs: baseMs + 6000,
            },
          ],
          records: [
            {
              id: 'r_profile_guard',
              pooperId: 'p_profile_guard',
              startedAtMs: baseMs,
              endedAtMs: baseMs + 60000,
              endUnknown: false,
              createdAtMs: baseMs,
              updatedAtMs: baseMs + 1000,
            },
          ],
        },
      }),
    });
    assert.equal(pushProfileGuard.status, 200);

    const pushStaleProfileTomb = await callApi(db, '/v2/push', {
      method: 'POST',
      headers: authHeaders,
      body: JSON.stringify({
        clientId: 'dev-b',
        changes: {
          tombstones: [
            {
              entityType: 'pooper',
              entityId: 'p_profile_guard',
              deletedAtMs: baseMs + 4000,
            },
          ],
        },
      }),
    });
    assert.equal(pushStaleProfileTomb.status, 200);

    pull = await callApi(db, '/v2/pull?since=0', {
      headers: { Authorization: `Bearer ${token}` },
    });
    assert.ok(pull.data.changes.poopers.some((p: any) => p.id === 'p_profile_guard'));
    assert.ok(pull.data.changes.records.some((r: any) => r.id === 'r_profile_guard'));

    // 4. 对照组：推送 deletedAtMs 同时 >= 资料与归档时钟的墓碑，应彻底级联删除成员、记录与备注
    const pushFreshTomb = await callApi(db, '/v2/push', {
      method: 'POST',
      headers: authHeaders,
      body: JSON.stringify({
        clientId: 'dev-c',
        changes: {
          tombstones: [
            {
              entityType: 'pooper',
              entityId: 'p_guard',
              deletedAtMs: baseMs + 9000,
            },
          ],
        },
      }),
    });
    assert.equal(pushFreshTomb.status, 200);

    pull = await callApi(db, '/v2/pull?since=0', {
      headers: { Authorization: `Bearer ${token}` },
    });
    assert.ok(!pull.data.changes.poopers.some((p: any) => p.id === 'p_guard'));
    assert.ok(!pull.data.changes.records.some((r: any) => r.id === 'r_guard'));
    assert.ok(!pull.data.changes.notes.some((n: any) => n.id === 'n_guard'));
  });

  it('备注复活守卫：父记录不存在时不得写入孤儿备注或误删备注墓碑', async () => {
    const db = createInMemoryD1();
    const baseMs = Date.now();
    // 先写入备注墓碑
    const tombPush = await callApi(db, '/v2/push', {
      method: 'POST',
      headers: authHeaders,
      body: JSON.stringify({
        clientId: 'dev-a',
        changes: {
          tombstones: [
            {
              entityType: 'note',
              entityId: 'n_orphan',
              deletedAtMs: baseMs + 500,
            },
          ],
        },
      }),
    });
    assert.equal(tombPush.status, 200);

    // 再推送父记录不存在、但 updatedAtMs 更晚的同 id 备注
    const orphanPush = await callApi(db, '/v2/push', {
      method: 'POST',
      headers: authHeaders,
      body: JSON.stringify({
        clientId: 'dev-b',
        changes: {
          notes: [
            {
              id: 'n_orphan',
              recordId: 'r_missing',
              content: '不应落库',
              notedAtMs: baseMs,
              createdAtMs: baseMs,
              updatedAtMs: baseMs + 1000,
            },
          ],
        },
      }),
    });
    assert.equal(orphanPush.status, 200);

    const pull = await callApi(db, '/v2/pull?since=0', {
      headers: { Authorization: `Bearer ${token}` },
    });
    assert.equal(pull.data.changes.notes.length, 0);
    assert.ok(
      pull.data.changes.tombstones.some(
        (t: any) => t.entityType === 'note' && t.entityId === 'n_orphan',
      ),
    );
  });

  it('/v2/pull 支持可选 limit 按 batch seq 原子分页并返回 hasMore / nextSince', async () => {
    const db = createInMemoryD1();
    const baseMs = Date.now();
    // 第 1 批同时包含多表实体（pooper + record + template），验证同 seq 绝不跨页撕裂
    const batch1 = await callApi(db, '/v2/push', {
      method: 'POST',
      headers: authHeaders,
      body: JSON.stringify({
        clientId: 'dev-a',
        changes: {
          poopers: [
            {
              id: 'p_batch1',
              name: '批次1成员',
              isDefault: false,
              sortOrder: 0,
              createdAtMs: baseMs + 1,
              updatedAtMs: baseMs + 1,
            },
          ],
          records: [
            {
              id: 'r_batch1',
              pooperId: 'p_batch1',
              startedAtMs: baseMs + 1,
              endedAtMs: baseMs + 60001,
              endUnknown: false,
              createdAtMs: baseMs + 1,
              updatedAtMs: baseMs + 1,
            },
          ],
          templates: [
            {
              id: 'tpl_1',
              content: '标签_1',
              useCount: 1,
              sortOrder: 1,
              createdAtMs: baseMs + 1,
              updatedAtMs: baseMs + 1,
            },
          ],
        },
      }),
    });
    assert.equal(batch1.status, 200);

    // 第 2、3 批各写入 1 条模板（共 3 个独立 seq）
    for (let i = 2; i <= 3; i++) {
      const res = await callApi(db, '/v2/push', {
        method: 'POST',
        headers: authHeaders,
        body: JSON.stringify({
          clientId: 'dev-a',
          changes: {
            templates: [
              {
                id: `tpl_${i}`,
                content: `标签_${i}`,
                useCount: i,
                sortOrder: i,
                createdAtMs: baseMs + i,
                updatedAtMs: baseMs + i,
              },
            ],
          },
        }),
      });
      assert.equal(res.status, 200);
    }

    const page1 = await callApi(db, '/v2/pull?since=0&limit=1', {
      headers: { Authorization: `Bearer ${token}` },
    });
    assert.equal(page1.status, 200);
    assert.equal(page1.data.hasMore, true);
    assert.equal(page1.data.changes.poopers.length, 1);
    assert.equal(page1.data.changes.records.length, 1);
    assert.equal(page1.data.changes.templates.length, 1);
    assert.equal(page1.data.changes.templates[0].id, 'tpl_1');

    const page2 = await callApi(
      db,
      `/v2/pull?since=${page1.data.nextSince}&limit=1`,
      { headers: { Authorization: `Bearer ${token}` } },
    );
    assert.equal(page2.data.hasMore, true);
    assert.equal(page2.data.changes.templates.length, 1);
    assert.equal(page2.data.changes.templates[0].id, 'tpl_2');

    const page3 = await callApi(
      db,
      `/v2/pull?since=${page2.data.nextSince}&limit=1`,
      { headers: { Authorization: `Bearer ${token}` } },
    );
    assert.equal(page3.data.hasMore, false);
    assert.equal(page3.data.changes.templates.length, 1);
    assert.equal(page3.data.changes.templates[0].id, 'tpl_3');
    assert.equal(page3.data.nextSince, page3.data.latestServerSeq);

    // 非法或超界 limit 退化为全量返回或钳制在 [1, 1000]，绝不报错
    for (const q of ['0', '-5', 'abc', '2000']) {
      const full = await callApi(db, `/v2/pull?since=0&limit=${q}`, {
        headers: { Authorization: `Bearer ${token}` },
      });
      assert.equal(full.status, 200);
      assert.equal(full.data.hasMore, false);
      assert.equal(full.data.changes.templates.length, 3);
    }
  });

  it('bristolType 支持推拉同步、置空同步与越界清洗', async () => {
    const db = createInMemoryD1();
    const baseMs = Date.now();
    const push1 = await callApi(db, '/v2/push', {
      method: 'POST',
      headers: authHeaders,
      body: JSON.stringify({
        clientId: 'dev-a',
        changes: {
          poopers: [
            {
              id: 'p_bristol',
              name: '形态测试',
              isDefault: false,
              sortOrder: 0,
              createdAtMs: baseMs,
              updatedAtMs: baseMs,
            },
          ],
          records: [
            {
              id: 'r_b_valid',
              pooperId: 'p_bristol',
              startedAtMs: baseMs,
              endedAtMs: baseMs + 60000,
              endUnknown: false,
              bristolType: 4,
              createdAtMs: baseMs,
              updatedAtMs: baseMs + 100,
            },
            {
              id: 'r_b_oob',
              pooperId: 'p_bristol',
              startedAtMs: baseMs + 120000,
              endedAtMs: baseMs + 180000,
              endUnknown: false,
              bristolType: 99,
              createdAtMs: baseMs,
              updatedAtMs: baseMs + 100,
            },
          ],
        },
      }),
    });
    assert.equal(push1.status, 200);

    let pull = await callApi(db, '/v2/pull?since=0', {
      headers: { Authorization: `Bearer ${token}` },
    });
    const rValid = pull.data.changes.records.find((r: any) => r.id === 'r_b_valid');
    const rOob = pull.data.changes.records.find((r: any) => r.id === 'r_b_oob');
    assert.equal(rValid.bristolType, 4);
    assert.equal(rOob.bristolType, null);

    // 较新更新时间把 bristolType 清空为 null，应正确覆盖
    const pushClear = await callApi(db, '/v2/push', {
      method: 'POST',
      headers: authHeaders,
      body: JSON.stringify({
        clientId: 'dev-b',
        changes: {
          records: [
            {
              id: 'r_b_valid',
              pooperId: 'p_bristol',
              startedAtMs: baseMs,
              endedAtMs: baseMs + 60000,
              endUnknown: false,
              bristolType: null,
              createdAtMs: baseMs,
              updatedAtMs: baseMs + 500,
            },
          ],
        },
      }),
    });
    assert.equal(pushClear.status, 200);

    pull = await callApi(db, '/v2/pull?since=0', {
      headers: { Authorization: `Bearer ${token}` },
    });
    const rCleared = pull.data.changes.records.find((r: any) => r.id === 'r_b_valid');
    assert.equal(rCleared.bristolType, null);
  });

  it('存量老库已有 archive_updated_at 但缺 sync_inflight 与 bristol_type 时自动升级成功', async () => {
    const legacyDb = createInMemoryD1();
    // 模拟线上老库：已有 poopers.archive_updated_at，但没有 sync_inflight 表与 poop_records.bristol_type 列
    await legacyDb.exec('DROP TABLE IF EXISTS sync_inflight;');
    await legacyDb.exec('ALTER TABLE poop_records DROP COLUMN bristol_type;');

    const baseMs = Date.now();
    const push = await callApi(legacyDb, '/v2/push', {
      method: 'POST',
      headers: authHeaders,
      body: JSON.stringify({
        clientId: 'dev-upgrade',
        changes: {
          poopers: [
            {
              id: 'p_up',
              name: '老库成员',
              isDefault: true,
              sortOrder: 0,
              createdAtMs: baseMs,
              updatedAtMs: baseMs,
            },
          ],
          records: [
            {
              id: 'r_up',
              pooperId: 'p_up',
              startedAtMs: baseMs,
              endedAtMs: baseMs + 60000,
              endUnknown: false,
              bristolType: 3,
              createdAtMs: baseMs,
              updatedAtMs: baseMs + 100,
            },
          ],
        },
      }),
    });
    assert.equal(push.status, 200);

    const pull = await callApi(legacyDb, '/v2/pull?since=0', {
      headers: { Authorization: `Bearer ${token}` },
    });
    assert.equal(pull.status, 200);
    const rec = pull.data.changes.records.find((r: any) => r.id === 'r_up');
    assert.equal(rec.bristolType, 3);
  });

  it('timeEntries 增量同步与旧版客户端隔离兼容（不传 include=time_entries 不下发）', async () => {
    const db = createInMemoryD1();
    const baseMs = Date.now();

    const push1 = await callApi(db, '/v2/push', {
      method: 'POST',
      headers: authHeaders,
      body: JSON.stringify({
        clientId: 'dev-time',
        changes: {
          timeEntries: [
            {
              id: 'te_1',
              title: '我们在一起',
              kind: 'event',
              calendarType: 'solar',
              anchorDate: '2025-07-26',
              repeatRule: 'none',
              includeStartDay: true,
              displayFormat: 'days',
              isPinned: true,
              sortOrder: 0,
              createdAtMs: baseMs,
              updatedAtMs: baseMs + 100,
            },
          ],
          tombstones: [
            {
              entityType: 'time_entry',
              entityId: 'te_deleted',
              deletedAtMs: baseMs + 200,
            },
          ],
        },
      }),
    });
    assert.equal(push1.status, 200);

    // 旧版客户端不传 include：不应返回 timeEntries 或 time_entry 墓碑
    const oldPull = await callApi(db, '/v2/pull?since=0', {
      headers: { Authorization: `Bearer ${token}` },
    });
    assert.equal(oldPull.status, 200);
    assert.equal(oldPull.data.changes.timeEntries, undefined);
    assert.ok(!oldPull.data.changes.tombstones.some((t: any) => t.entityType === 'time_entry'));

    // 新版客户端带 include=time_entries：完整返回条目与墓碑
    const newPull = await callApi(db, '/v2/pull?since=0&include=time_entries', {
      headers: { Authorization: `Bearer ${token}` },
    });
    assert.equal(newPull.status, 200);
    assert.equal(newPull.data.changes.timeEntries.length, 1);
    assert.equal(newPull.data.changes.timeEntries[0].title, '我们在一起');
    assert.ok(newPull.data.changes.tombstones.some((t: any) => t.entityType === 'time_entry' && t.entityId === 'te_deleted'));

    // 删后以更晚 updatedAtMs 复活同 ID 时光手帐，必须清理过期墓碑
    const revivePush = await callApi(db, '/v2/push', {
      method: 'POST',
      headers: authHeaders,
      body: JSON.stringify({
        clientId: 'dev-time',
        changes: {
          timeEntries: [
            {
              id: 'te_deleted',
              title: '已恢复的纪念日',
              kind: 'event',
              calendarType: 'solar',
              anchorDate: '2025-07-26',
              repeatRule: 'none',
              includeStartDay: true,
              displayFormat: 'days',
              isPinned: false,
              sortOrder: 0,
              createdAtMs: baseMs,
              updatedAtMs: baseMs + 500,
            },
          ],
        },
      }),
    });
    assert.equal(revivePush.status, 200);
    const afterRevive = await callApi(db, '/v2/pull?since=0&include=time_entries', {
      headers: { Authorization: `Bearer ${token}` },
    });
    assert.ok(afterRevive.data.changes.timeEntries.some((e: any) => e.id === 'te_deleted'));
    assert.ok(!afterRevive.data.changes.tombstones.some((t: any) => t.entityType === 'time_entry' && t.entityId === 'te_deleted'));
  });

  it('无损原图 D1 分片兜底：分片上传 → commit → meta → 逐片下载逐字节一致', async () => {
    const db = createInMemoryD1();
    const chunk0 = new Uint8Array([1, 2, 3, 4, 5]);
    const chunk1 = new Uint8Array([6, 7, 8, 9, 10]);
    const fullBytes = new Uint8Array([...chunk0, ...chunk1]);
    const hashBuf = await crypto.subtle.digest('SHA-256', fullBytes);
    const hash = Array.from(new Uint8Array(hashBuf))
      .map((b) => b.toString(16).padStart(2, '0'))
      .join('');

    const p0 = await worker.fetch(
      new Request(`https://sync.example.com/v2/media/${hash}/chunks/0`, {
        method: 'PUT',
        headers: {
          Authorization: `Bearer ${token}`,
          'Content-Type': 'application/octet-stream',
        },
        body: chunk0,
      }),
      { DB: db, SYNC_TOKEN: token },
    );
    assert.equal(p0.status, 200);

    const p1 = await worker.fetch(
      new Request(`https://sync.example.com/v2/media/${hash}/chunks/1`, {
        method: 'PUT',
        headers: {
          Authorization: `Bearer ${token}`,
          'Content-Type': 'application/octet-stream',
        },
        body: chunk1,
      }),
      { DB: db, SYNC_TOKEN: token },
    );
    assert.equal(p1.status, 200);

    // 模拟历史残留的高序号脏分片，验证 commit 会自动清理而不报 409 死锁
    const pStale = await worker.fetch(
      new Request(`https://sync.example.com/v2/media/${hash}/chunks/5`, {
        method: 'PUT',
        headers: {
          Authorization: `Bearer ${token}`,
          'Content-Type': 'application/octet-stream',
        },
        body: new Uint8Array([99, 98, 97]),
      }),
      { DB: db, SYNC_TOKEN: token },
    );
    assert.equal(pStale.status, 200);

    const commit = await callApi(db, `/v2/media/${hash}/commit`, {
      method: 'POST',
      headers: authHeaders,
      body: JSON.stringify({
        mimeType: 'image/png',
        totalBytes: 10,
        totalChunks: 2,
      }),
    });
    assert.equal(commit.status, 200);
    assert.equal(commit.data.storage, 'd1_chunks');

    // 校验错误 hash 的单步上传返回 400 HASH_MISMATCH
    const mismatchPut = await worker.fetch(
      new Request(`https://sync.example.com/v2/media/${'c'.repeat(64)}`, {
        method: 'PUT',
        headers: {
          Authorization: `Bearer ${token}`,
          'Content-Type': 'image/png',
        },
        body: chunk0,
      }),
      { DB: db, SYNC_TOKEN: token },
    );
    assert.equal(mismatchPut.status, 400);
    const mismatchBody = (await mismatchPut.json()) as any;
    assert.equal(mismatchBody.error, 'HASH_MISMATCH');

    const meta = await callApi(db, `/v2/media/${hash}/meta`, {
      headers: { Authorization: `Bearer ${token}` },
    });
    assert.equal(meta.status, 200);
    assert.equal(meta.data.exists, true);
    assert.equal(meta.data.totalChunks, 2);
    assert.equal(meta.data.storageMode, 'd1_chunks');
    assert.equal(meta.data.maxSingleBytes, 512 * 1024);

    // 校验 commit 字节总和不匹配时拒绝提交（409）
    const badCommit = await callApi(db, `/v2/media/${hash}/commit`, {
      method: 'POST',
      headers: authHeaders,
      body: JSON.stringify({
        mimeType: 'image/png',
        totalBytes: 999,
        totalChunks: 2,
      }),
    });
    assert.equal(badCommit.status, 409);

    // 校验未开 R2 且 Content-Length > 512KB 时直接秒回 413
    const oversizePut = await worker.fetch(
      new Request(`https://sync.example.com/v2/media/${'b'.repeat(64)}`, {
        method: 'PUT',
        headers: {
          Authorization: `Bearer ${token}`,
          'Content-Type': 'image/jpeg',
          'Content-Length': String(600 * 1024),
        },
        body: new Uint8Array(1),
      }),
      { DB: db, SYNC_TOKEN: token },
    );
    assert.equal(oversizePut.status, 413);

    const d0 = await worker.fetch(
      new Request(`https://sync.example.com/v2/media/${hash}/chunks/0`, {
        headers: { Authorization: `Bearer ${token}` },
      }),
      { DB: db, SYNC_TOKEN: token },
    );
    assert.equal(d0.status, 200);
    assert.deepEqual(new Uint8Array(await d0.arrayBuffer()), chunk0);

    const d1 = await worker.fetch(
      new Request(`https://sync.example.com/v2/media/${hash}/chunks/1`, {
        headers: { Authorization: `Bearer ${token}` },
      }),
      { DB: db, SYNC_TOKEN: token },
    );
    assert.equal(d1.status, 200);
    assert.deepEqual(new Uint8Array(await d1.arrayBuffer()), chunk1);
  });
});
