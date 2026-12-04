import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' as drift;
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../state/settings.dart';
import '../../widget/widget_snapshot_service.dart';
import '../database.dart';
import '../tables.dart';
import 'backup_model.dart';
import 'webdav_config.dart';

/// 本地备份文件信息。
class LocalBackupFileInfo {
  const LocalBackupFileInfo({
    required this.file,
    required this.name,
    required this.sizeBytes,
    required this.modifiedAt,
    this.metadata,
  });

  final File file;
  final String name;
  final int sizeBytes;
  final DateTime modifiedAt;
  final BackupMetadata? metadata;

  String get formattedSize {
    if (sizeBytes < 1024) return '$sizeBytes B';
    if (sizeBytes < 1024 * 1024) {
      return '${(sizeBytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  String get formattedDate =>
      DateFormat('yyyy-MM-dd HH:mm').format(modifiedAt);
}

/// 备份与恢复服务。
class BackupService {
  const BackupService();

  // ==========================================================================
  //  创建备份数据
  // ==========================================================================

  /// 从当前数据库和设置生成完整备份对象。支持按分类按需导出。
  Future<BackupData> createBackupData({
    required AppDatabase db,
    required Settings settings,
    WebDavConfig? webDavConfig,
    bool includePoopers = true,
    bool includeRecords = true,
    bool includeTemplates = true,
    bool includeSettings = true,
  }) async {
    // 1. 查询人员（含归档）
    final poopers = includePoopers
        ? (await db.select(db.poopers).get())
            .map(
              (p) => BackupPooper(
                id: p.id,
                name: p.name,
                iconKey: p.iconKey,
                avatarBlobBase64:
                    p.avatarBlob != null ? base64Encode(p.avatarBlob!) : null,
                remark: p.remark,
                isDefault: p.isDefault,
                archivedAt: p.archivedAt,
                sortOrder: p.sortOrder,
                createdAt: p.createdAt,
                updatedAtMs: p.updatedAtMs,
                archiveUpdatedAtMs: p.archiveUpdatedAtMs,
              ),
            )
            .toList()
        : <BackupPooper>[];

    // 2. 查询全部记录
    final records = includeRecords
        ? (await db.select(db.poopRecords).get())
            .map(
              (r) => BackupRecord(
                id: r.id,
                pooperId: r.pooperId,
                startedAt: r.startedAt,
                endedAt: r.endedAt,
                endUnknown: r.endUnknown,
                createdAt: r.createdAt,
                updatedAtMs: r.updatedAtMs,
              ),
            )
            .toList()
        : <BackupRecord>[];

    // 3. 查询全部备注
    final notes = includeRecords
        ? (await db.select(db.poopNotes).get())
            .map(
              (n) => BackupNote(
                id: n.id,
                recordId: n.recordId,
                content: n.content,
                notedAt: n.notedAt,
                createdAt: n.createdAt,
                updatedAtMs: n.updatedAtMs,
              ),
            )
            .toList()
        : <BackupNote>[];

    // 4. 查询全部模板
    final templates = includeTemplates
        ? (await db.select(db.noteTemplates).get())
            .map(
              (t) => BackupNoteTemplate(
                id: t.id,
                content: t.content,
                useCount: t.useCount,
                sortOrder: t.sortOrder,
                createdAt: t.createdAt,
                updatedAtMs: t.updatedAtMs,
              ),
            )
            .toList()
        : <BackupNoteTemplate>[];

    // 5. 序列化应用设置（安全策略：默认不导出明文同步密码与 Token，防止分享备份文件时泄露凭据）
    final settingsMap = includeSettings
        ? <String, dynamic>{
            'weekStart': settings.weekStart.name,
            'showBadges': settings.showBadges,
            'showHolidayTags': settings.showHolidayTags,
            'weekendBrandColor': settings.weekendBrandColor,
            'hideArchivedPoopers': settings.hideArchivedPoopers,
            'calendarTextSize': settings.calendarTextSize.name,
            'themeMode': settings.themeMode.name,
            'themeColor': settings.themeColor.name,
            if (webDavConfig != null && webDavConfig.isConfigured)
              'webDav': {
                'serverUrl': webDavConfig.serverUrl,
                'username': webDavConfig.username,
                'remotePath': webDavConfig.remotePath,
                'allowSelfSignedCert': webDavConfig.allowSelfSignedCert,
              },
          }
        : null;

    final now = DateTime.now();
    final metadata = BackupMetadata(
      version: kBackupFormatVersion,
      app: kBackupAppId,
      createdAt: now,
      pooperCount: poopers.length,
      recordCount: records.length,
      noteCount: notes.length,
      templateCount: templates.length,
    );

    return BackupData(
      metadata: metadata,
      settings: settingsMap,
      poopers: poopers,
      records: records,
      notes: notes,
      templates: templates,
    );
  }

  // ==========================================================================
  //  还原备份数据
  // ==========================================================================

  /// 将备份包还原入库。
  /// [overrideAll] 为 true 时清空并完全覆盖现有数据；为 false 时安全增量合并。
  /// 支持通过布尔开关精确选择恢复哪些分类。
  Future<void> restoreBackupData({
    required AppDatabase db,
    required BackupData data,
    required SharedPreferences prefs,
    required bool overrideAll,
    bool restorePoopers = true,
    bool restoreRecords = true,
    bool restoreTemplates = true,
    bool restoreSettings = true,
  }) async {
    await db.transaction(() async {
      if (overrideAll) {
        // ---- 覆盖模式：按勾选分类分别清空与重建 ----
        if (restoreRecords) {
          await db.delete(db.poopNotes).go();
          await db.delete(db.poopRecords).go();
        }
        if (restorePoopers) {
          if (restoreRecords) {
            await db.delete(db.poopers).go();
          } else {
            // 未清空记录时，仅删除没有历史记录外键依赖的人员，防止 restrict 约束失败
            final referencedIds = (await (db.selectOnly(db.poopRecords)
                      ..addColumns([db.poopRecords.pooperId]))
                    .map((r) => r.read(db.poopRecords.pooperId)!)
                    .get())
                .toSet();
            if (referencedIds.isEmpty) {
              await db.delete(db.poopers).go();
            } else {
              await (db.delete(db.poopers)
                    ..where((t) => t.id.isIn(referencedIds).not()))
                  .go();
            }
          }
        }
        if (restoreTemplates) {
          await db.delete(db.noteTemplates).go();
        }

        // 若是全量覆盖还原，清掉旧同步墓碑与 Outbox，让本机数据作为新状态同步
        if (restorePoopers && restoreRecords && restoreTemplates) {
          await db.delete(db.syncTombstones).go();
          await db.delete(db.syncOutbox).go();
        }

        // 插入所有人员
        if (restorePoopers) {
          if (!restoreRecords) {
            // 先清空残留人员的 isDefault，避免导入新默认人时撞 ux_default_pooper
            await db.update(db.poopers).write(
                  const PoopersCompanion(isDefault: drift.Value(false)),
                );
          }
          var assignedDefault = false;
          final sanitizedPoopers = data.poopers.map((p) {
            final shouldBeDefault =
                !assignedDefault && p.isDefault && p.archivedAt == null;
            if (shouldBeDefault) assignedDefault = true;
            return (pooper: p, isDefault: shouldBeDefault);
          }).toList();

          for (final item in sanitizedPoopers) {
            final p = item.pooper;
            // 使用 insertOnConflictUpdate 而非 insertOrReplace，
            // 避免底层 DELETE 触发 ON DELETE RESTRICT 外键约束失败
            await db.into(db.poopers).insertOnConflictUpdate(
                  PoopersCompanion.insert(
                    id: drift.Value(p.id),
                    name: p.name,
                    iconKey: drift.Value(p.iconKey),
                    avatarBlob: drift.Value(p.avatarBlob),
                    remark: drift.Value(p.remark),
                    isDefault: drift.Value(item.isDefault),
                    archivedAt: drift.Value(p.archivedAt),
                    sortOrder: drift.Value(p.sortOrder),
                    createdAt: drift.Value(p.createdAt),
                    updatedAtMs: drift.Value(p.updatedAtMs),
                    archiveUpdatedAtMs: drift.Value(p.archiveUpdatedAtMs),
                  ),
                );
            await db.markSyncOutbox(
              SyncEntityTypes.pooper,
              p.id,
              atMs: p.updatedAtMs,
            );
          }
        }

        // 插入所有记录
        if (restoreRecords) {
          final validPooperIds = (await (db.selectOnly(db.poopers)
                    ..addColumns([db.poopers.id]))
                  .map((r) => r.read(db.poopers.id)!)
                  .get())
              .toSet();

          final activePooperRecorded = <String>{};
          final sortedRecords = data.records
              .where((r) => validPooperIds.contains(r.pooperId))
              .toList()
            ..sort((a, b) => b.startedAt.compareTo(a.startedAt));

          final sanitizedRecords = sortedRecords.map((r) {
            final isLive = r.endedAt == null && !r.endUnknown;
            if (isLive) {
              if (activePooperRecorded.contains(r.pooperId)) {
                return (record: r, endUnknown: true);
              }
              activePooperRecorded.add(r.pooperId);
            }
            return (record: r, endUnknown: r.endUnknown);
          }).toList();

          await db.batch((b) {
            for (final item in sanitizedRecords) {
              final r = item.record;
              b.insert(
                db.poopRecords,
                PoopRecordsCompanion.insert(
                  id: drift.Value(r.id),
                  pooperId: r.pooperId,
                  startedAt: r.startedAt,
                  endedAt: drift.Value(item.endUnknown ? null : r.endedAt),
                  endUnknown: drift.Value(item.endUnknown),
                  createdAt: drift.Value(r.createdAt),
                  updatedAtMs: drift.Value(r.updatedAtMs),
                ),
              );
            }
          });
          for (final item in sanitizedRecords) {
            await db.markSyncOutbox(
              SyncEntityTypes.record,
              item.record.id,
              atMs: item.record.updatedAtMs,
            );
          }

          final validRecordIds = sanitizedRecords
              .map((e) => e.record.id)
              .toSet();
          final validNotes = data.notes
              .where((n) => validRecordIds.contains(n.recordId))
              .toList();

          // 插入所有备注
          await db.batch((b) {
            for (final n in validNotes) {
              b.insert(
                db.poopNotes,
                PoopNotesCompanion.insert(
                  id: drift.Value(n.id),
                  recordId: n.recordId,
                  content: n.content,
                  notedAt: n.notedAt,
                  createdAt: drift.Value(n.createdAt),
                  updatedAtMs: drift.Value(n.updatedAtMs),
                ),
              );
            }
          });
          for (final n in validNotes) {
            await db.markSyncOutbox(
              SyncEntityTypes.note,
              n.id,
              atMs: n.updatedAtMs,
            );
          }
        }

        // 插入所有模板
        if (restoreTemplates) {
          await db.batch((b) {
            for (final t in data.templates) {
              b.insert(
                db.noteTemplates,
                NoteTemplatesCompanion.insert(
                  id: drift.Value(t.id),
                  content: t.content,
                  useCount: drift.Value(t.useCount),
                  sortOrder: drift.Value(t.sortOrder),
                  createdAt: drift.Value(t.createdAt),
                  updatedAtMs: drift.Value(t.updatedAtMs),
                ),
              );
            }
          });
          for (final t in data.templates) {
            await db.markSyncOutbox(
              SyncEntityTypes.template,
              t.id,
              atMs: t.updatedAtMs,
            );
          }
        }
      } else {
        // ---- 增量合并模式 ----
        if (restorePoopers) {
          final existingPooperIds = (await (db.selectOnly(db.poopers)
                    ..addColumns([db.poopers.id]))
                  .map((r) => r.read(db.poopers.id)!)
                  .get())
              .toSet();

          var currentDefaultId = (await (db.select(db.poopers)
                    ..where((t) => t.isDefault.equals(true)))
                  .getSingleOrNull())
              ?.id;

          for (final p in data.poopers) {
            // 严格避免已有其他默认人时撞 ux_default_pooper 唯一索引
            final canBeDefault =
                p.isDefault &&
                p.archivedAt == null &&
                (currentDefaultId == null || currentDefaultId == p.id);
            if (canBeDefault) currentDefaultId = p.id;

            final comp = PoopersCompanion.insert(
              id: drift.Value(p.id),
              name: p.name,
              iconKey: drift.Value(p.iconKey),
              avatarBlob: drift.Value(p.avatarBlob),
              remark: drift.Value(p.remark),
              isDefault: drift.Value(canBeDefault),
              archivedAt: drift.Value(p.archivedAt),
              sortOrder: drift.Value(p.sortOrder),
              createdAt: drift.Value(p.createdAt),
              updatedAtMs: drift.Value(p.updatedAtMs),
              archiveUpdatedAtMs: drift.Value(p.archiveUpdatedAtMs),
            );
            if (existingPooperIds.contains(p.id)) {
              await (db.update(db.poopers)..where((t) => t.id.equals(p.id)))
                  .write(comp);
            } else {
              await db.into(db.poopers).insert(comp);
            }
            await db.markSyncOutbox(
              SyncEntityTypes.pooper,
              p.id,
              atMs: p.updatedAtMs,
            );
          }
        }

        if (restoreRecords) {
          final existingRecordIds = (await (db.selectOnly(db.poopRecords)
                    ..addColumns([db.poopRecords.id]))
                  .map((r) => r.read(db.poopRecords.id)!)
                  .get())
              .toSet();

          final livePooperSet = (await (db.selectOnly(db.poopRecords)
                    ..addColumns([db.poopRecords.pooperId])
                    ..where(db.poopRecords.endedAt.isNull() &
                        db.poopRecords.endUnknown.equals(false)))
                  .map((r) => r.read(db.poopRecords.pooperId)!)
                  .get())
              .toSet();

          final validPooperIds = (await (db.selectOnly(db.poopers)
                    ..addColumns([db.poopers.id]))
                  .map((r) => r.read(db.poopers.id)!)
                  .get())
              .toSet();

          for (final r in data.records) {
            if (!existingRecordIds.contains(r.id) &&
                validPooperIds.contains(r.pooperId)) {
              var endUnknown = r.endUnknown;
              final isLive = r.endedAt == null && !r.endUnknown;
              if (isLive) {
                if (livePooperSet.contains(r.pooperId)) {
                  endUnknown = true;
                } else {
                  livePooperSet.add(r.pooperId);
                }
              }

              await db.into(db.poopRecords).insert(
                    PoopRecordsCompanion.insert(
                      id: drift.Value(r.id),
                      pooperId: r.pooperId,
                      startedAt: r.startedAt,
                      endedAt: drift.Value(endUnknown ? null : r.endedAt),
                      endUnknown: drift.Value(endUnknown),
                      createdAt: drift.Value(r.createdAt),
                      updatedAtMs: drift.Value(r.updatedAtMs),
                    ),
                  );
              await db.markSyncOutbox(
                SyncEntityTypes.record,
                r.id,
                atMs: r.updatedAtMs,
              );
              existingRecordIds.add(r.id);
            }
          }

          final existingNoteIds = (await (db.selectOnly(db.poopNotes)
                    ..addColumns([db.poopNotes.id]))
                  .map((r) => r.read(db.poopNotes.id)!)
                  .get())
              .toSet();

          for (final n in data.notes) {
            if (!existingNoteIds.contains(n.id) &&
                existingRecordIds.contains(n.recordId)) {
              await db.into(db.poopNotes).insert(
                    PoopNotesCompanion.insert(
                      id: drift.Value(n.id),
                      recordId: n.recordId,
                      content: n.content,
                      notedAt: n.notedAt,
                      createdAt: drift.Value(n.createdAt),
                      updatedAtMs: drift.Value(n.updatedAtMs),
                    ),
                  );
              await db.markSyncOutbox(
                SyncEntityTypes.note,
                n.id,
                atMs: n.updatedAtMs,
              );
            }
          }
        }

        if (restoreTemplates) {
          final existingTplContents = (await (db.selectOnly(db.noteTemplates)
                    ..addColumns([db.noteTemplates.content]))
                  .map((r) => r.read(db.noteTemplates.content)!)
                  .get())
              .toSet();

          for (final t in data.templates) {
            if (!existingTplContents.contains(t.content)) {
              await db.into(db.noteTemplates).insert(
                    NoteTemplatesCompanion.insert(
                      id: drift.Value(t.id),
                      content: t.content,
                      useCount: drift.Value(t.useCount),
                      sortOrder: drift.Value(t.sortOrder),
                      createdAt: drift.Value(t.createdAt),
                      updatedAtMs: drift.Value(t.updatedAtMs),
                    ),
                  );
              await db.markSyncOutbox(
                SyncEntityTypes.template,
                t.id,
                atMs: t.updatedAtMs,
              );
              existingTplContents.add(t.content);
            }
          }
        }
      }

      // 确保至少有一个可用的默认屙屎人
      await db.ensureDefaultPooper();
    });

    // 还原应用设置（支持覆盖与增量模式按勾选恢复，并严格 await 落盘）
    if (restoreSettings && data.settings != null) {
      final s = data.settings!;
      if (s['weekStart'] is String) {
        await prefs.setString('settings.weekStart', s['weekStart'] as String);
      }
      if (s['showBadges'] is bool) {
        await prefs.setBool('settings.showBadges', s['showBadges'] as bool);
      }
      if (s['showHolidayTags'] is bool) {
        await prefs.setBool(
          'settings.showHolidayTags',
          s['showHolidayTags'] as bool,
        );
      }
      if (s['weekendBrandColor'] is bool) {
        await prefs.setBool(
          'settings.weekendBrandColor',
          s['weekendBrandColor'] as bool,
        );
      }
      if (s['hideArchivedPoopers'] is bool) {
        await prefs.setBool(
          'settings.hideArchivedPoopers',
          s['hideArchivedPoopers'] as bool,
        );
      }
      if (s['calendarTextSize'] is String) {
        await prefs.setString(
          'settings.calendarTextSize',
          s['calendarTextSize'] as String,
        );
      }
      if (s['themeMode'] is String) {
        await prefs.setString('settings.themeMode', s['themeMode'] as String);
      }
      if (s['themeColor'] is String) {
        await prefs.setString('settings.themeColor', s['themeColor'] as String);
      }
      if (s['webDav'] is Map<String, dynamic>) {
        final davMap = s['webDav'] as Map<String, dynamic>;
        final existing = WebDavConfig.load(prefs);
        final importedPass = davMap['password'] as String?;
        final cfg = WebDavConfig(
          serverUrl: davMap['serverUrl'] as String? ?? '',
          username: davMap['username'] as String? ?? '',
          // 备份文件不含明文密码时，不擦除本机已存密码
          password: (importedPass != null && importedPass.isNotEmpty)
              ? importedPass
              : existing.password,
          remotePath: davMap['remotePath'] as String? ?? kDefaultRemoteFolder,
          allowSelfSignedCert:
              davMap['allowSelfSignedCert'] as bool? ?? false,
          autoSync: existing.autoSync,
        );
        await cfg.save(prefs);
      }
    }

    // 还原完成后主动触发小组件最新快照同步
    unawaited(WidgetSyncManager.sync(db));
  }

  // ==========================================================================
  //  本地文件管理与目录
  // ==========================================================================

  /// 获取本地备份文件夹。
  Future<Directory> getBackupDirectory() async {
    final docs = await getApplicationDocumentsDirectory();
    final backupDir = Directory('${docs.path}/backups');
    if (!await backupDir.exists()) {
      await backupDir.create(recursive: true);
    }
    return backupDir;
  }

  /// 导出备份到本地 JSON 文件。
  Future<File> exportToFile(BackupData data, {String? customFileName}) async {
    final dir = await getBackupDirectory();
    final timestamp =
        DateFormat('yyyyMMdd_HHmmss').format(data.metadata.createdAt);
    final fileName = customFileName ?? 'pooped_yet_backup_$timestamp.json';
    final file = File('${dir.path}/$fileName');
    await file.writeAsString(data.toPrettyJson(), flush: true);
    return file;
  }

  /// 获取本地历史备份文件列表。
  Future<List<LocalBackupFileInfo>> listLocalBackups() async {
    final dir = await getBackupDirectory();
    if (!await dir.exists()) return [];

    final list = <LocalBackupFileInfo>[];
    final entities = await dir.list().toList();

    for (final entity in entities) {
      if (entity is File && entity.path.endsWith('.json')) {
        final stat = await entity.stat();
        final name = entity.path.split(Platform.pathSeparator).last;
        BackupMetadata? meta;

        try {
          final content = await entity.readAsString();
          final parsed = jsonDecode(content) as Map<String, dynamic>;
          if (parsed['metadata'] is Map<String, dynamic>) {
            meta = BackupMetadata.fromJson(
                parsed['metadata'] as Map<String, dynamic>);
          }
        } catch (_) {
          // 容错处理损坏的文件
        }

        list.add(
          LocalBackupFileInfo(
            file: entity,
            name: name,
            sizeBytes: stat.size,
            modifiedAt: stat.modified,
            metadata: meta,
          ),
        );
      }
    }

    list.sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
    return list;
  }

  /// 从指定文件读取备份数据。
  Future<BackupData> readBackupFromFile(File file) async {
    final str = await file.readAsString();
    return readBackupFromJsonString(str);
  }

  /// 从 JSON 字符串解析备份数据并校验。
  BackupData readBackupFromJsonString(String jsonStr) {
    final dynamic raw = jsonDecode(jsonStr);
    if (raw is! Map<String, dynamic>) {
      throw const FormatException('备份数据格式不正确（必须为有效 JSON 对象）');
    }
    return BackupData.fromJson(raw);
  }

  /// 删除单个本地备份文件。
  Future<void> deleteLocalBackup(File file) async {
    if (await file.exists()) {
      await file.delete();
    }
  }

  // ==========================================================================
  //  剪贴板与系统原生文件分享/导入互操作
  // ==========================================================================

  static const _backupChannel = MethodChannel('com.poopedyet.app/backup');

  /// 将备份 JSON 复制到系统剪贴板。
  Future<void> copyToClipboard(BackupData data) async {
    final jsonStr = data.toPrettyJson();
    await Clipboard.setData(ClipboardData(text: jsonStr));
  }

  /// 从系统剪贴板读取并解析备份数据。
  Future<BackupData?> readFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text == null || text.isEmpty) return null;
    return readBackupFromJsonString(text);
  }

  /// 调起系统分享菜单，安全共享备份文件至微信/QQ/网盘/文件管理等。
  Future<void> shareBackupFile(String filePath, {String? title}) async {
    try {
      await _backupChannel.invokeMethod('shareFile', {
        'filePath': filePath,
        'title': title ?? '分享屙了么备份文件',
      });
    } on MissingPluginException {
      // 桌面端或非安卓环境兼容回退
    }
  }

  /// 调起系统标准文件选择器，选取并直接读取备份 JSON 内容。
  Future<String?> pickBackupFileContent() async {
    try {
      final dynamic content =
          await _backupChannel.invokeMethod('pickFile');
      if (content is String && content.trim().isNotEmpty) {
        return content.trim();
      }
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}
