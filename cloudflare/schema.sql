-- PoopedYet（屙了么）v2 同步后端 D1 表结构
-- 所有时间字段统一存为 UTC 毫秒整数时间戳，避免时区或字符串格式化歧义，
-- 并直接支持原子的 Last-Write-Wins (LWW) 数值大小比对。

-- 1. 全局同步元信息（维护服务端单调递增变更序号 seq 与数据库代次 generation）
CREATE TABLE IF NOT EXISTS sync_meta (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL
);

INSERT OR IGNORE INTO sync_meta (key, value) VALUES ('seq', '0');
INSERT OR IGNORE INTO sync_meta (key, value) VALUES ('generation', '1');

-- 2. 屙屎人（家庭成员）
CREATE TABLE IF NOT EXISTS poopers (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  icon_key TEXT,
  avatar_blob_base64 TEXT,
  remark TEXT,
  is_default INTEGER NOT NULL DEFAULT 0,
  archived_at INTEGER,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  archive_updated_at INTEGER NOT NULL DEFAULT 0,
  seq INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS ix_d1_poopers_seq ON poopers (seq);

-- 3. 排便记录
CREATE TABLE IF NOT EXISTS poop_records (
  id TEXT PRIMARY KEY,
  pooper_id TEXT NOT NULL,
  started_at INTEGER NOT NULL,
  ended_at INTEGER,
  end_unknown INTEGER NOT NULL DEFAULT 0,
  bristol_type INTEGER,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  seq INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS ix_d1_records_seq ON poop_records (seq);
CREATE INDEX IF NOT EXISTS ix_d1_records_pooper ON poop_records (pooper_id);
-- 加速推流收尾时按成员筛选“正在进行中”记录的局部索引
CREATE INDEX IF NOT EXISTS ix_d1_records_active ON poop_records (pooper_id, started_at DESC)
  WHERE ended_at IS NULL AND end_unknown = 0;

-- 4. 排便备注（挂在记录下）
CREATE TABLE IF NOT EXISTS poop_notes (
  id TEXT PRIMARY KEY,
  record_id TEXT NOT NULL,
  content TEXT NOT NULL,
  noted_at INTEGER NOT NULL,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  seq INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS ix_d1_notes_seq ON poop_notes (seq);
CREATE INDEX IF NOT EXISTS ix_d1_notes_record ON poop_notes (record_id);

-- 5. 便便感受快捷模板
CREATE TABLE IF NOT EXISTS note_templates (
  id TEXT PRIMARY KEY,
  content TEXT NOT NULL,
  use_count INTEGER NOT NULL DEFAULT 0,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  seq INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS ix_d1_templates_seq ON note_templates (seq);

-- 6. 同步墓碑表（传播物理删除动作，防止另一端旧数据重传导致“复活”）
-- entity_type 取值：'pooper' | 'record' | 'note' | 'template'
CREATE TABLE IF NOT EXISTS sync_tombstones (
  entity_type TEXT NOT NULL,
  entity_id TEXT NOT NULL,
  deleted_at INTEGER NOT NULL,
  seq INTEGER NOT NULL,
  PRIMARY KEY (entity_type, entity_id)
);

CREATE INDEX IF NOT EXISTS ix_d1_tombstones_seq ON sync_tombstones (seq);

-- 7. 进行中推送批次登记表（防止并发乱序提交导致可见游标 seq 跃过未完成批次）
CREATE TABLE IF NOT EXISTS sync_inflight (
  seq INTEGER PRIMARY KEY,
  created_at INTEGER NOT NULL
);

-- 8. 时光手帐表（纪念日 / 第 N 天里程碑 / 见面记录）
CREATE TABLE IF NOT EXISTS time_entries (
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
);

CREATE INDEX IF NOT EXISTS ix_d1_time_entries_seq ON time_entries (seq);

-- 9. 无损原图媒体元信息表（R2 优先；未开 R2 时自动使用下方 512KB BLOB 分片兜底）
CREATE TABLE IF NOT EXISTS sync_media_meta (
  hash TEXT PRIMARY KEY,
  mime_type TEXT NOT NULL,
  total_bytes INTEGER NOT NULL,
  total_chunks INTEGER NOT NULL,
  storage TEXT NOT NULL, -- 'r2' | 'd1_chunks'
  created_at INTEGER NOT NULL
);

-- 10. 无损原图 D1 分片存储表（单片 <= 512KB 原始二进制 BLOB）
CREATE TABLE IF NOT EXISTS sync_media_chunks (
  hash TEXT NOT NULL,
  chunk_index INTEGER NOT NULL,
  data BLOB NOT NULL,
  PRIMARY KEY (hash, chunk_index)
);
