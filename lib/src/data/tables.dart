import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

/// 生成主键。
///
/// 必须是**公开**的顶层函数：`database.g.dart` 是 `database.dart` 的 part，
/// 引用不到本文件的私有成员，`_uuid` 会让生成代码报 undefined_identifier。
String newId() => const Uuid().v4();

/// 返回当前 UTC 毫秒时间戳，供 Drift 实体 [updatedAtMs] 默认填充与 LWW 同步使用。
int nowEpochMs() => DateTime.now().toUtc().millisecondsSinceEpoch;

/// 屙屎人。
///
/// **注意 [archivedAt] 而不是真删**：删人 = 归档。
/// 早期设计里 pooper 删除走外键 CASCADE，会把这个人几百条历史记录一起静默抹掉，
/// 那是不可接受的数据丢失。见 `docs/design-system.md` §9d。
@DataClassName('Pooper')
class Poopers extends Table {
  TextColumn get id => text().clientDefault(newId)();

  TextColumn get name => text().withLength(min: 1, max: 40)();

  /// 内置 Lucide 图标名（如 `dog`）。与 [avatarBlob] 二选一，都为 null 时用姓名首字。
  TextColumn get iconKey => text().nullable()();

  /// 上传头像的 96px 缩略图，**直接入库**。
  ///
  /// 不存文件路径：重装 App 或换机恢复后路径会失效，头像集体变默认，
  /// 用户会以为数据丢了。几十 KB 一张，几百个人也才几 MB。
  BlobColumn get avatarBlob => blob().nullable()();

  /// 备注，如"起床后、午饭后各一次"。
  TextColumn get remark => text().nullable()();

  /// 全局最多一个为 true。由 `ux_default_pooper` 部分唯一索引强制。
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();

  /// 有值 = 已归档。历史记录原样保留，但不再出现在选择器里。
  DateTimeColumn get archivedAt => dateTime().nullable()();

  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  DateTimeColumn get createdAt => dateTime().clientDefault(DateTime.now)();

  /// 最后一次业务修改时间戳（UTC 毫秒），用于 v2 多端增量同步 LWW 裁决。
  IntColumn get updatedAtMs => integer().clientDefault(nowEpochMs)();

  /// 最后一次归档/取消归档变更时间戳（UTC 毫秒），与资料编辑解耦，独立裁决归档状态。
  IntColumn get archiveUpdatedAtMs =>
      integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

/// 一次拉屎。
@DataClassName('PoopRecord')
class PoopRecords extends Table {
  TextColumn get id => text().clientDefault(newId)();

  /// ⚠ **故意不用 `KeyAction.cascade`。**
  ///
  /// 用 `restrict`：万一有人写了 `DELETE FROM poopers`，数据库会直接报错，
  /// 而不是把历史记录一起悄悄删掉。数据丢失应该是响亮的失败，不是静默的成功。
  /// 真要彻底删除，走设置页的「危险操作」，它会先明确删掉记录再删人。
  TextColumn get pooperId =>
      text().references(Poopers, #id, onDelete: KeyAction.restrict)();

  /// 开始时间。**必填**，也是这条记录归属哪一天的依据（跨零点按开始时间归属）。
  DateTimeColumn get startedAt => dateTime()();

  /// 结束时间。**非必填** —— 这是需求里明确要求的。
  ///
  /// 但"没有结束时间"**不等于**"正在屙"，见 [endUnknown]。
  DateTimeColumn get endedAt => dateTime().nullable()();

  /// 用户明确表示"没记结束时间"。
  ///
  /// 不加这个字段的话，"没有结束时间"会被当成"还在进行中"，
  /// 于是忘点一次结束，那条记录就永远挂着，还会被唯一索引挡住下一次记录。
  ///
  /// 不变式：`endedAt != null ⇒ endUnknown == false`。
  BoolColumn get endUnknown => boolean().withDefault(const Constant(false))();

  /// 布里斯托大便分类法分型（可选，`1..7` 或 `NULL`）。
  ///
  /// 1~2 偏干 / 3~5 正常理想 / 6~7 偏稀。留空不影响快速打卡体验，
  /// 旧版备份与未升级的同步端缺省时统一按 `NULL` 兼容处理。
  IntColumn get bristolType => integer().nullable()();

  DateTimeColumn get createdAt => dateTime().clientDefault(DateTime.now)();

  /// 最后一次业务修改时间戳（UTC 毫秒），用于 v2 多端增量同步 LWW 裁决。
  IntColumn get updatedAtMs => integer().clientDefault(nowEpochMs)();

  @override
  Set<Column> get primaryKey => {id};
}

/// 一条备注（自带时刻）。
///
/// 需求原文：「可以给每次拉屎添加备注，可以是多条备注，备注也有实时的时间和备注信息」。
/// 所以备注是**独立成表**的带时刻实体，不是在记录上挂一个 JSON 数组 ——
/// 独立成表才能单独增删改、单独排序、将来做备注级统计。
@DataClassName('PoopNote')
class PoopNotes extends Table {
  TextColumn get id => text().clientDefault(newId)();

  /// 备注**属于**记录，记录没了备注也没意义，所以这里用 CASCADE 是对的。
  TextColumn get recordId =>
      text().references(PoopRecords, #id, onDelete: KeyAction.cascade)();

  TextColumn get content => text()();

  /// 这条备注写下的时刻（"实时的时间"）。
  DateTimeColumn get notedAt => dateTime()();

  DateTimeColumn get createdAt => dateTime().clientDefault(DateTime.now)();

  /// 最后一次业务修改时间戳（UTC 毫秒），用于 v2 多端增量同步 LWW 裁决。
  IntColumn get updatedAtMs => integer().clientDefault(nowEpochMs)();

  @override
  Set<Column> get primaryKey => {id};
}

/// 默认备注模板（"拉肚子""很顺畅"…）。
@DataClassName('NoteTemplate')
class NoteTemplates extends Table {
  TextColumn get id => text().clientDefault(newId)();

  TextColumn get content => text()();

  /// 用过几次。用来排序和显示"常用"。
  IntColumn get useCount => integer().withDefault(const Constant(0))();

  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  DateTimeColumn get createdAt => dateTime().clientDefault(DateTime.now)();

  /// 最后一次业务修改时间戳（UTC 毫秒），用于 v2 多端增量同步 LWW 裁决。
  IntColumn get updatedAtMs => integer().clientDefault(nowEpochMs)();

  @override
  Set<Column> get primaryKey => {id};
}

/// 同步实体类型常量，与云端 D1 / WebDAV v2 协议保持一致。
abstract final class SyncEntityTypes {
  static const String pooper = 'pooper';
  static const String record = 'record';
  static const String note = 'note';
  static const String template = 'template';
  static const String timeEntry = 'time_entry';

  /// 墓碑在 `sync_outbox` 中的队列类型前缀：
  /// 与活实体主键隔离，确保 NTP 时钟回拨时删除操作仍通过 Outbox 可靠送达云端。
  static const String tombstoneOutboxPrefix = 'tombstone:';

  static String tombstoneOutboxType(String entityType) =>
      '$tombstoneOutboxPrefix$entityType';

  static String? unwrapTombstoneOutboxType(String outboxType) =>
      outboxType.startsWith(tombstoneOutboxPrefix)
          ? outboxType.substring(tombstoneOutboxPrefix.length)
          : null;
}

/// 本地物理删除墓碑表。
///
/// 每次彻底删除成员、记录、备注或快捷标签时写入一条记录，
/// 使删除意图能够传播给 Cloudflare D1 与 WebDAV v2，杜绝已删数据在同步后“复活”。
@DataClassName('SyncTombstone')
class SyncTombstones extends Table {
  TextColumn get entityType => text()();

  TextColumn get entityId => text()();

  /// 删除动作发生时的 UTC 毫秒时间戳，用于与另一端修改时间做 LWW 比对。
  IntColumn get deletedAtMs => integer()();

  @override
  Set<Column> get primaryKey => {entityType, entityId};
}

/// 本地待推送增量队列表（Outbox）。
///
/// 记录本端尚未确认送达 Cloudflare 的变更实体主键。
/// 同步落库写入不进入该表，防止云端拉取的数据反过来回声重推。
@DataClassName('SyncOutboxItem')
class SyncOutbox extends Table {
  TextColumn get entityType => text()();

  TextColumn get entityId => text()();

  IntColumn get updatedAtMs => integer()();

  @override
  Set<Column> get primaryKey => {entityType, entityId};
}

/// 时光手帐条目（纪念日 / 第 N 天里程碑 / 见面记录）。
///
/// 纯日期字段一律采用无时区 `yyyy-MM-dd` 文本存储，免疫跨时区与夏令时漂移。
/// 关联成员使用可空 JSON 数组，不建外键级联删除，避免彻底删除成员时连带抹掉纪念日。
@DataClassName('TimeEntry')
class TimeEntries extends Table {
  TextColumn get id => text().clientDefault(newId)();

  /// 事件标题（如「我们在一起」「距出生满 10,000 天」）。
  TextColumn get title => text().withLength(min: 1, max: 60)();

  /// 类型：`'event'`（重要日子） | `'milestone'`（第 N 天目标） | `'meeting'`（见面记录）。
  TextColumn get kind => text().withDefault(const Constant('event'))();

  /// 历法：`'solar'`（公历） | `'lunar'`（农历）。
  TextColumn get calendarType => text().withDefault(const Constant('solar'))();

  /// 无时区基准/目标日期（`yyyy-MM-dd`）。
  TextColumn get anchorDate => text()();

  /// 可选精确时间（`HH:mm`），仅开启「天+小时」等需要精确时分时使用。
  TextColumn get anchorTime => text().nullable()();

  /// 农历锚点字段（`calendarType == 'lunar'` 时生效）。
  IntColumn get lunarYear => integer().nullable()();
  IntColumn get lunarMonth => integer().nullable()();
  IntColumn get lunarDay => integer().nullable()();
  BoolColumn get lunarIsLeap => boolean().withDefault(const Constant(false))();

  /// 重复规则：`'none'` | `'yearly'` | `'monthly'`。
  TextColumn get repeatRule => text().withDefault(const Constant('none'))();

  /// 天数口径：true = 含起始日（当天算第 1 天），false = 纯日期差。
  BoolColumn get includeStartDay =>
      boolean().withDefault(const Constant(true))();

  /// `milestone` 模式的目标天数（如 `10000`）。
  IntColumn get targetDays => integer().nullable()();

  /// `event` 模式可选的自动派生里程碑 JSON 数组（如 `[100,520,1000,10000]`）。
  TextColumn get autoMilestonesJson => text().nullable()();

  /// `meeting` 模式：上次见面日期（`yyyy-MM-dd`）。
  TextColumn get lastMetDate => text().nullable()();

  /// `meeting` 模式：下次约定见面日期（`yyyy-MM-dd`）。
  TextColumn get nextMeetDate => text().nullable()();

  /// 地点或行程备注（如「上海 ⇄ 杭州西湖」）。
  TextColumn get locationNote => text().nullable()();

  /// 关联成员 ID 的 JSON 数组（最多 2 位，用于双人头像展示）。
  TextColumn get memberIdsJson => text().nullable()();

  /// 展示格式：`'days'`（纯天数） | `'ymd'`（年·月·天） | `'dh'`（天+小时）。
  TextColumn get displayFormat => text().withDefault(const Constant('days'))();

  /// 是否置顶为「时光手帐」主页英雄卡。
  BoolColumn get isPinned => boolean().withDefault(const Constant(false))();

  /// 桌面小组件默认装扮 JSON（`template` / `skinId` / `bgMediaHash` / `bgCropRect` / `scrimOpacity`）。
  TextColumn get widgetStyleJson => text().nullable()();

  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  DateTimeColumn get createdAt => dateTime().clientDefault(DateTime.now)();

  /// 最后一次业务修改时间戳（UTC 毫秒），用于多端 LWW 冲突裁决。
  IntColumn get updatedAtMs => integer().clientDefault(nowEpochMs)();

  @override
  Set<Column> get primaryKey => {id};
}

/// 中国法定节假日 / 调休上班日。打包进 APK，只读。
///
/// 三态：休（[isOffDay] = true）/ 班（[isOffDay] = false）/ 无记录（普通日子）。
/// 注意 `isOffDay = false` 的那批恰恰是**周末补班**，视觉上是蓝色「班」角标。
@DataClassName('Holiday')
class Holidays extends Table {
  /// `YYYY-MM-DD`
  TextColumn get date => text()();

  TextColumn get name => text().nullable()();

  BoolColumn get isOffDay => boolean()();

  @override
  Set<Column> get primaryKey => {date};
}
