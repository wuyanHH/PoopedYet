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
    const seq1 = await allocateNextSeq(db, 10000);
    const seq2 = await allocateNextSeq(db, 10001);
    assert.equal(seq1, 1);
    assert.equal(seq2, 2);

    // 模拟 seq2 先写入并先提交
    await db
      .prepare(
        'INSERT INTO note_templates (id, content, use_count, sort_order, created_at, updated_at, seq) VALUES (?, ?, 0, 0, 1000, 1000, ?)',
      )
      .bind('t_seq2', '来自seq2', seq2)
      .run();
    await commitVisibleSeq(db, seq2);

    // 此时 seq1 仍在 in-flight，pull 的 serverSeq 必须停在 0，绝不能跃升到 2 而永久跳过 seq1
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
    await commitVisibleSeq(db, seq1);

    const pullFinal = await callApi(db, '/v2/pull?since=0', {
      headers: { Authorization: `Bearer ${token}` },
    });
    assert.equal(pullFinal.data.serverSeq, 2);
    assert.equal(pullFinal.data.changes.templates.length, 2);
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
});
