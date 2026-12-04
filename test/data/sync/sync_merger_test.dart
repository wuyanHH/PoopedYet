import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/data/backup/backup_model.dart';
import 'package:pooped_yet/src/data/sync/sync_merger.dart';
import 'package:pooped_yet/src/data/sync/sync_model.dart';
import 'package:pooped_yet/src/data/tables.dart';

/// 构造测试用时间工具，保持毫秒单调递增直观可读。
DateTime _t(int minutesOffset) =>
    DateTime.utc(2026, 5, 1, 8, 0).add(Duration(minutes: minutesOffset));

int _ms(int minutesOffset) => _t(minutesOffset).millisecondsSinceEpoch;

BackupPooper _pooper(
  String id, {
  String name = '阿狗',
  String? iconKey,
  String? avatarBlobBase64,
  String? remark,
  bool isDefault = false,
  DateTime? archivedAt,
  int sortOrder = 0,
  int createdOffset = 0,
  int? updatedOffset,
}) =>
    BackupPooper(
      id: id,
      name: name,
      iconKey: iconKey,
      avatarBlobBase64: avatarBlobBase64,
      remark: remark,
      isDefault: isDefault,
      archivedAt: archivedAt,
      sortOrder: sortOrder,
      createdAt: _t(createdOffset),
      updatedAtMs: _ms(updatedOffset ?? createdOffset),
    );

BackupRecord _record(
  String id,
  String pooperId, {
  int startedOffset = 10,
  int? endedOffset,
  bool endUnknown = false,
  int createdOffset = 10,
  int? updatedOffset,
}) =>
    BackupRecord(
      id: id,
      pooperId: pooperId,
      startedAt: _t(startedOffset),
      endedAt: endedOffset == null ? null : _t(endedOffset),
      endUnknown: endUnknown,
      createdAt: _t(createdOffset),
      updatedAtMs: _ms(updatedOffset ?? (endedOffset ?? startedOffset)),
    );

BackupNote _note(
  String id,
  String recordId,
  String content, {
  int notedOffset = 12,
  int? updatedOffset,
}) =>
    BackupNote(
      id: id,
      recordId: recordId,
      content: content,
      notedAt: _t(notedOffset),
      createdAt: _t(notedOffset),
      updatedAtMs: _ms(updatedOffset ?? notedOffset),
    );

BackupNoteTemplate _template(
  String id,
  String content, {
  int useCount = 1,
  int sortOrder = 0,
  int createdOffset = 0,
  int? updatedOffset,
}) =>
    BackupNoteTemplate(
      id: id,
      content: content,
      useCount: useCount,
      sortOrder: sortOrder,
      createdAt: _t(createdOffset),
      updatedAtMs: _ms(updatedOffset ?? createdOffset),
    );

void main() {
  group('SyncMerger v2 LWW 更新同步', () {
    test('成员改名、换头像与归档状态按更晚 updatedAtMs 生效', () {
      final local = SyncSnapshot(
        poopers: [
          _pooper(
            'p1',
            name: '旧名字',
            iconKey: 'dog',
            isDefault: true,
            updatedOffset: 10,
          ),
        ],
        records: const [],
        notes: const [],
        templates: const [],
      );
      final remote = SyncSnapshot(
        poopers: [
          _pooper(
            'p1',
            name: '新昵称',
            avatarBlobBase64: 'AQI=',
            isDefault: true,
            archivedAt: _t(25),
            updatedOffset: 25,
          ),
        ],
        records: const [],
        notes: const [],
        templates: const [],
      );

      final result = SyncMerger.merge(local: local, remote: remote);
      expect(result.snapshot.poopers.single.name, '新昵称');
      expect(result.snapshot.poopers.single.avatarBlobBase64, 'AQI=');
      expect(result.snapshot.poopers.single.archivedAt, isNotNull);
      expect(result.poopersToWrite.single.name, '新昵称');
    });

    test('记录支持改短耗时、修改开始时间与转移所属人', () {
      final p1 = _pooper('p1', name: '甲', isDefault: true, updatedOffset: 1);
      final p2 = _pooper('p2', name: '乙', updatedOffset: 1);

      final local = SyncSnapshot(
        poopers: [p1, p2],
        records: [
          _record(
            'r1',
            'p1',
            startedOffset: 10,
            endedOffset: 40, // 30 分钟
            updatedOffset: 40,
          ),
        ],
        notes: const [],
        templates: const [],
      );
      final remote = SyncSnapshot(
        poopers: [p1, p2],
        records: [
          _record(
            'r1',
            'p2', // 转移所属人
            startedOffset: 15, // 推迟开始
            endedOffset: 20, // 改短到 5 分钟
            updatedOffset: 50,
          ),
        ],
        notes: const [],
        templates: const [],
      );

      final result = SyncMerger.merge(local: local, remote: remote);
      final merged = result.snapshot.records.single;
      expect(merged.pooperId, 'p2');
      expect(merged.startedAt, _t(15));
      expect(merged.endedAt, _t(20));
    });

    test('备注改短文本与模板修改均按 LWW 覆盖，不会退回较长旧文', () {
      final p = _pooper('p1', isDefault: true);
      final r = _record('r1', 'p1', endedOffset: 20);
      final local = SyncSnapshot(
        poopers: [p],
        records: [r],
        notes: [_note('n1', 'r1', '这是一条非常长非常详细的原始备注', updatedOffset: 21)],
        templates: [_template('t1', '原模板很长', updatedOffset: 5)],
      );
      final remote = SyncSnapshot(
        poopers: [p],
        records: [r],
        notes: [_note('n1', 'r1', '顺畅', updatedOffset: 30)],
        templates: [_template('t1', '简短', updatedOffset: 15)],
      );

      final result = SyncMerger.merge(local: local, remote: remote);
      expect(result.snapshot.notes.single.content, '顺畅');
      expect(result.snapshot.templates.single.content, '简短');
    });

    test('P0 回归测试：同成员不同记录 ID 指纹去重合并时，关联备注必须保留不丢失', () {
      final p = _pooper('p1', name: '我', isDefault: true);
      final local = SyncSnapshot(
        poopers: [p],
        records: [
          _record('r_local', 'p1', startedOffset: 100, endedOffset: 110),
        ],
        notes: [
          _note('n_local', 'r_local', '本地备注', notedOffset: 105),
        ],
        templates: const [],
      );
      final remote = SyncSnapshot(
        poopers: [p],
        records: [
          _record('r_remote', 'p1', startedOffset: 100, endedOffset: 115),
        ],
        notes: [
          _note('n_remote', 'r_remote', '远端备注', notedOffset: 106),
        ],
        templates: const [],
      );

      final result = SyncMerger.merge(local: local, remote: remote);
      expect(result.snapshot.poopers.length, 1);
      expect(result.snapshot.records.length, 1);
      final survivingRecordId = result.snapshot.records.single.id;
      expect(result.snapshot.notes.length, 2);
      expect(
        result.snapshot.notes.every((n) => n.recordId == survivingRecordId),
        isTrue,
      );
    });

    test('严格 UUID 匹配与首次接入空壳成员保护', () {
      // 1) 本机仅有 0 记录初始空壳“我”，首次接入非空云端时丢弃空壳并采纳云端成员
      final shellLocal = SyncSnapshot(
        poopers: [_pooper('shell_id', name: '我', isDefault: true)],
        records: const [],
        notes: const [],
        templates: const [],
      );
      final remoteWithUsers = SyncSnapshot(
        poopers: [_pooper('remote_a', name: '爸爸', isDefault: true)],
        records: [_record('r1', 'remote_a', startedOffset: 50, endedOffset: 55)],
        notes: const [],
        templates: const [],
      );
      final firstJoin = SyncMerger.merge(local: shellLocal, remote: remoteWithUsers);
      expect(firstJoin.snapshot.poopers.map((p) => p.id), ['remote_a']);
      expect(firstJoin.pooperIdsToDelete, ['shell_id']);
      expect(firstJoin.snapshot.poopers.single.isDefault, isTrue);

      // 2) 若本地已打过卡，即使同名也不模糊合并，严格按 UUID 保留双方成员
      final activeLocal = SyncSnapshot(
        poopers: [_pooper('local_a', name: '我', isDefault: true)],
        records: [_record('r_loc', 'local_a', startedOffset: 10, endedOffset: 15)],
        notes: const [],
        templates: const [],
      );
      final remoteSameName = SyncSnapshot(
        poopers: [_pooper('remote_b', name: '我', isDefault: true)],
        records: [_record('r_rem', 'remote_b', startedOffset: 20, endedOffset: 25)],
        notes: const [],
        templates: const [],
      );
      final strictUuid = SyncMerger.merge(local: activeLocal, remote: remoteSameName);
      expect(strictUuid.snapshot.poopers.length, 2);
      // 本地原默认保留，远端新增不抢占默认
      expect(
        strictUuid.snapshot.poopers.firstWhere((p) => p.id == 'local_a').isDefault,
        isTrue,
      );
      expect(
        strictUuid.snapshot.poopers.firstWhere((p) => p.id == 'remote_b').isDefault,
        isFalse,
      );
    });

    test('归档独立裁决：更晚改名/换头像或更晚记录均不唤醒已归档成员', () {
      final archivedLocal = SyncSnapshot(
        poopers: [
          BackupPooper(
            id: 'p1',
            name: '旧名',
            isDefault: false,
            archivedAt: _t(20),
            sortOrder: 0,
            createdAt: _t(0),
            updatedAtMs: _t(20).millisecondsSinceEpoch,
            archiveUpdatedAtMs: _t(20).millisecondsSinceEpoch,
          ),
        ],
        records: const [],
        notes: const [],
        templates: const [],
      );
      final editedRemote = SyncSnapshot(
        poopers: [
          BackupPooper(
            id: 'p1',
            name: '新头像新名字',
            isDefault: true,
            archivedAt: null,
            sortOrder: 5,
            createdAt: _t(0),
            updatedAtMs: _t(50).millisecondsSinceEpoch,
            archiveUpdatedAtMs: _t(10).millisecondsSinceEpoch, // 归档时间戳早于本地归档
          ),
        ],
        records: [_record('r1', 'p1', startedOffset: 60, endedOffset: 65, updatedOffset: 65)],
        notes: const [],
        templates: const [],
      );

      final merged = SyncMerger.merge(local: archivedLocal, remote: editedRemote);
      final p1 = merged.snapshot.poopers.single;
      // 名字按更晚 updatedAtMs 采纳新名，但归档状态按 archiveUpdatedAtMs 严格保留
      expect(p1.name, '新头像新名字');
      expect(p1.archivedAt, _t(20));
      // 默认与排序保持本地
      expect(p1.isDefault, isFalse);
      expect(p1.sortOrder, 0);
    });
  });

  group('SyncMerger 墓碑删除与冲突裁决', () {
    test('一端删除成员/记录/备注/模板生成墓碑后，另一端同步后物理删除且不复活', () {
      final p1 = _pooper('p1', name: '甲', isDefault: true, updatedOffset: 1);
      final p2 = _pooper('p2', name: '乙', updatedOffset: 1);
      final r1 = _record('r1', 'p1', endedOffset: 20, updatedOffset: 20);
      final n1 = _note('n1', 'r1', '备注', notedOffset: 21, updatedOffset: 21);
      final t1 = _template('t1', '模板', updatedOffset: 5);

      // 本地仍有全量旧数据
      final local = SyncSnapshot(
        poopers: [p1, p2],
        records: [r1],
        notes: [n1],
        templates: [t1],
      );
      // 远端在较晚时刻删除了 p2、r1（含 n1）和 t1
      final remote = SyncSnapshot(
        poopers: [p1],
        records: const [],
        notes: const [],
        templates: const [],
        tombstones: [
          BackupTombstone(
            entityType: SyncEntityTypes.pooper,
            entityId: 'p2',
            deletedAtMs: _ms(50),
          ),
          BackupTombstone(
            entityType: SyncEntityTypes.record,
            entityId: 'r1',
            deletedAtMs: _ms(50),
          ),
          BackupTombstone(
            entityType: SyncEntityTypes.note,
            entityId: 'n1',
            deletedAtMs: _ms(50),
          ),
          BackupTombstone(
            entityType: SyncEntityTypes.template,
            entityId: 't1',
            deletedAtMs: _ms(50),
          ),
        ],
      );

      final result = SyncMerger.merge(local: local, remote: remote);
      expect(result.snapshot.poopers.map((e) => e.id), ['p1']);
      expect(result.snapshot.records, isEmpty);
      expect(result.snapshot.notes, isEmpty);
      expect(result.snapshot.templates, isEmpty);
      expect(result.pooperIdsToDelete, contains('p2'));
      expect(result.recordIdsToDelete, contains('r1'));
      expect(result.noteIdsToDelete, contains('n1'));
      expect(result.templateIdsToDelete, contains('t1'));
      expect(result.tombstonesToWrite.length, 4);
    });

    test('撤销删除或另一端在删除之后修改实体，会推翻旧墓碑使实体复活', () {
      final p1 = _pooper('p1', isDefault: true, updatedOffset: 1);
      final r1EditedLater = _record(
        'r1',
        'p1',
        startedOffset: 10,
        endedOffset: 25,
        updatedOffset: 80, // t=80 撤销/修改，晚于 t=50 的删除
      );

      final local = SyncSnapshot(
        poopers: [p1],
        records: const [],
        notes: const [],
        templates: const [],
        tombstones: [
          BackupTombstone(
            entityType: SyncEntityTypes.record,
            entityId: 'r1',
            deletedAtMs: _ms(50),
          ),
        ],
      );
      final remote = SyncSnapshot(
        poopers: [p1],
        records: [r1EditedLater],
        notes: const [],
        templates: const [],
      );

      final result = SyncMerger.merge(local: local, remote: remote);
      expect(result.snapshot.records.map((e) => e.id), ['r1']);
      expect(result.snapshot.tombstones, isEmpty);
      expect(result.tombstoneKeysToDelete, contains((SyncEntityTypes.record, 'r1')));
    });

    test('已归档成员即使在另一端有更晚记录也保持归档状态不复活', () {
      final archivedPooper = _pooper(
        'p1',
        name: '阿狗',
        isDefault: true,
        archivedAt: _t(20),
        updatedOffset: 20,
      );
      final newerRecord = _record(
        'r1',
        'p1',
        startedOffset: 30,
        endedOffset: 35,
        updatedOffset: 35,
      );

      final local = SyncSnapshot(
        poopers: [archivedPooper],
        records: const [],
        notes: const [],
        templates: const [],
      );
      final remote = SyncSnapshot(
        poopers: [_pooper('p1', name: '阿狗', isDefault: true, updatedOffset: 1)],
        records: [newerRecord],
        notes: const [],
        templates: const [],
      );

      final result = SyncMerger.merge(local: local, remote: remote);
      expect(result.snapshot.poopers.single.archivedAt, _t(20));
      expect(result.snapshot.records.length, 1);
    });

    test('不同成员可并行「正在屙」，仅同一成员多条进行中记录会收敛保留最晚者', () {
      final p1 = _pooper('p1', name: '爸爸', isDefault: true);
      final p2 = _pooper('p2', name: '宝宝');

      final local = SyncSnapshot(
        poopers: [p1, p2],
        records: [
          _record('r_p1_old', 'p1', startedOffset: 10, updatedOffset: 10),
          _record('r_p2_live', 'p2', startedOffset: 12, updatedOffset: 12),
        ],
        notes: const [],
        templates: const [],
      );
      final remote = SyncSnapshot(
        poopers: [p1, p2],
        records: [
          _record('r_p1_new', 'p1', startedOffset: 20, updatedOffset: 20),
        ],
        notes: const [],
        templates: const [],
      );

      final result = SyncMerger.merge(local: local, remote: remote);
      final recordsById = {for (final r in result.snapshot.records) r.id: r};
      // p1 较早的一条必须被收敛为 endUnknown=true，最晚一条保持进行中
      expect(recordsById['r_p1_old']!.endUnknown, isTrue);
      expect(recordsById['r_p1_new']!.endUnknown, isFalse);
      expect(recordsById['r_p1_new']!.endedAt, isNull);
      // p2 的正在屙不受 p1 影响，依然保持进行中
      expect(recordsById['r_p2_live']!.endUnknown, isFalse);
      expect(recordsById['r_p2_live']!.endedAt, isNull);
    });

    test('合并满足对称收敛性：merge(A, B) 与 merge(B, A) 业务指纹完全一致', () {
      final p1 = _pooper('p1', name: '甲', isDefault: true, updatedOffset: 10);
      final p2 = _pooper('p2', name: '乙', updatedOffset: 20);
      final r1 = _record('r1', 'p1', startedOffset: 15, endedOffset: 22, updatedOffset: 22);
      final r2 = _record('r2', 'p2', startedOffset: 18, endedOffset: 25, updatedOffset: 25);

      final a = SyncSnapshot(
        poopers: [p1],
        records: [r1],
        notes: [_note('n1', 'r1', 'A端修改备注', updatedOffset: 30)],
        templates: [_template('t1', '模板A', useCount: 3, updatedOffset: 12)],
        tombstones: [
          BackupTombstone(
            entityType: SyncEntityTypes.pooper,
            entityId: 'p_deleted',
            deletedAtMs: _ms(40),
          ),
        ],
      );
      final b = SyncSnapshot(
        poopers: [
          _pooper('p1', name: '甲-改名', isDefault: true, updatedOffset: 35),
          p2,
        ],
        records: [r2],
        notes: [_note('n1', 'r1', '旧备注', updatedOffset: 16)],
        templates: [_template('t1', '模板B', useCount: 5, updatedOffset: 28)],
        tombstones: const [],
      );

      final ab = SyncMerger.merge(local: a, remote: b, now: _t(100));
      final ba = SyncMerger.merge(local: b, remote: a, now: _t(100));

      expect(SyncMerger.isEquivalent(ab.snapshot, ba.snapshot), isTrue);
    });
  });
}
