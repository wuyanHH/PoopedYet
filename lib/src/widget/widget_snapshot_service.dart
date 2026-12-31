import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../calendar/calendar_math.dart';
import '../calendar/lunar_calendar.dart';
import '../core/format.dart';
import '../data/database.dart';
import '../data/media/media_store.dart';
import '../data/queries.dart';
import '../domain/record_state.dart';
import '../domain/time_entry_calculator.dart';
import '../theme/tokens.dart';
import 'widget_snapshot.dart';

/// 桌面小组件数据快照聚合与跨进程同步服务
class WidgetSnapshotService {
  WidgetSnapshotService(this._db);

  final AppDatabase _db;
  static const _channel = MethodChannel('com.poopedyet.app/widget');
  static const _keyIncognito = 'pref_incognito_mode';

  /// 聚合并生成最新快照
  Future<WidgetSnapshot> buildSnapshot({DateTime? nowOverride}) async {
    final now = nowOverride ?? DateTime.now();
    final todayStart = startOfDay(now);
    final tomorrowStart = addDays(todayStart, 1); // addDays 免疫夏令时 23h/25h 偏移

    // 1. 获取成员：一次取全表，活跃的在前、归档的在后。
    //
    // 为什么连归档的也要带上：小组件是按 pooperId 绑定的，绑的人被归档之后
    // 那个组件仍然要把 TA 的头像和名字画对。只给活跃成员的话，原生侧查不到
    // 就会静默回退成默认成员 —— 用户看到的就是「头像莫名变成了另一个人」。
    final defaultPooper = await _db.ensureDefaultPooper();
    final allPoopers = await (_db.select(_db.poopers)
          ..orderBy([
            (t) => OrderingTerm(expression: t.sortOrder),
            (t) => OrderingTerm(expression: t.createdAt),
          ]))
        .get();
    final pooperMap = {for (final p in allPoopers) p.id: p};

    // 1. 读取基础配置与开关（暗号模式、实时灵动胶囊开关）
    final prefs = await SharedPreferences.getInstance();
    final isIncognito = prefs.getBool(_keyIncognito) ?? false;
    final isLiveIslandEnabled = prefs.getBool('settings.liveIslandEnabled') ?? true;

    // 2. 检查进行中的记录 —— **按人分开**。
    //
    // 每个人同时最多挂一条（由 ux_active_record 唯一索引保证），
    // 而每个小组件只该看自己绑定那位的状态：家里有人开屙就把所有组件的
    // 按钮都变成「完成」，点下去会结束别人的计时。
    // 同时过滤超过 24 小时仍未结束的陈旧记录，避免伴侣端离线/未同步时
    // 桌面小组件与灵动胶囊长期卡死在「正在如厕」（但不篡改对方数据库行）。
    final activeCutoff = now.subtract(kAutoConvergeAfter);
    final activeRecords = await (_db.select(_db.poopRecords)
          ..where(
            (t) =>
                t.endedAt.isNull() &
                t.endUnknown.equals(false) &
                t.startedAt.isBiggerThanValue(activeCutoff),
          )
          ..orderBy([(t) => OrderingTerm.desc(t.startedAt)]))
        .get();

    final liveByPooper = <String, PoopRecord>{};
    for (final record in activeRecords) {
      // 已按 started_at 倒序，首次出现的即该成员最新的那条
      liveByPooper.putIfAbsent(record.pooperId, () => record);
    }

    // 顶层 liveSession 仍然保留「全家最新的一条」，供锁屏胶囊 / 前台服务使用；
    // 如果用户在设置中关闭了灵动岛/实时胶囊，直接置为 isLive: false，
    // 彻底阻断原生前台服务的启动，并让已运行的服务立刻停止！
    final anyLive = (activeRecords.isNotEmpty && isLiveIslandEnabled) ? activeRecords.first : null;
    final liveSession = anyLive != null
        ? WidgetLiveSession(
            isLive: true,
            recordId: anyLive.id,
            startedAtMillis: anyLive.startedAt.millisecondsSinceEpoch,
            elapsedMinutes: minutesBetween(anyLive.startedAt, now),
            pooperId: anyLive.pooperId,
            pooperName: pooperMap[anyLive.pooperId]?.name,
          )
        : const WidgetLiveSession(isLive: false);

    // 3. 获取今日记录统计
    final todayRecords = await (_db.select(_db.poopRecords)
          ..where(
            (t) =>
                t.startedAt.isBiggerOrEqualValue(todayStart) &
                t.startedAt.isSmallerThanValue(tomorrowStart),
          )
          ..orderBy([(t) => OrderingTerm.desc(t.startedAt)]))
        .get();

    // 最新一条记录与最近备注
    String? lastTimeStr;
    int? hoursSinceLast;
    String? lastRemark;

    // 先从今日记录找最近一条，如果今天没有就从历史中找最后一条
    PoopRecord? mostRecent = todayRecords.isNotEmpty ? todayRecords.first : null;
    if (mostRecent == null) {
      final lastAny = await (_db.select(_db.poopRecords)
            ..orderBy([(t) => OrderingTerm.desc(t.startedAt)])
            ..limit(1))
          .get();
      if (lastAny.isNotEmpty) {
        mostRecent = lastAny.first;
      }
    }

    if (mostRecent != null) {
      lastTimeStr = DateFormat('HH:mm').format(mostRecent.startedAt);
      hoursSinceLast = now.difference(mostRecent.startedAt).inHours;

      // 查备注
      final notes = await (_db.select(_db.poopNotes)
            ..where((t) => t.recordId.equals(mostRecent!.id))
            ..orderBy([(t) => OrderingTerm.asc(t.notedAt)]))
          .get();
      if (notes.isNotEmpty) {
        lastRemark = notes.first.content;
      }
    }

    final weekdayNames = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    final weekdayName = weekdayNames[(now.weekday - 1) % 7];

    final todaySummary = WidgetTodaySummary(
      dateStr: DateFormat('yyyy-MM-dd').format(now),
      dayNum: now.day,
      weekdayName: weekdayName,
      totalCount: todayRecords.length,
      lastTimeStr: lastTimeStr,
      hoursSinceLast: hoursSinceLast,
      lastRemark: lastRemark,
    );

    // 4. 计算本周 7 天排班（跟随用户配置的每周起始日：周一或周日）
    final rawWeekStart = prefs.getString('settings.weekStart');
    final weekStart = rawWeekStart == WeekStart.sunday.name
        ? WeekStart.sunday
        : WeekStart.monday;
    final weekDaysList = weekDaysOf(now, weekStart);
    final weekFrom = startOfDay(weekDaysList.first);
    final weekTo = addDays(startOfDay(weekDaysList.last), 1);
    final weekCountsMap = await _db.countsInRange(weekFrom, weekTo);

    // 查本周的节假日情况
    final holidayRows = await (_db.select(_db.holidays)
          ..where(
            (t) =>
                t.date.isBiggerOrEqualValue(DateFormat('yyyy-MM-dd').format(weekFrom)) &
                t.date.isSmallerOrEqualValue(DateFormat('yyyy-MM-dd').format(weekDaysList.last)),
          ))
        .get();
    final holidayMap = {for (final h in holidayRows) h.date: h.isOffDay};

    const weekdayShortLabels = ['一', '二', '三', '四', '五', '六', '日'];
    final widgetWeekDays = <WidgetWeekDay>[];

    for (var i = 0; i < weekDaysList.length; i++) {
      final day = weekDaysList[i];
      final key = dayKey(day);
      final dayCounts = weekCountsMap[key] ?? {};
      final totalDayCount = dayCounts.values.fold<int>(0, (a, b) => a + b);
      final iconKeys = <String>[];
      for (final pid in dayCounts.keys) {
        final p = pooperMap[pid];
        if (p != null) {
          iconKeys.add(p.iconKey ?? 'dog');
        }
      }

      final dateIso = DateFormat('yyyy-MM-dd').format(day);
      final isOffDay = holidayMap[dateIso];
      final isHoliday = isOffDay == true;
      final isWorkday = isOffDay == false;

      widgetWeekDays.add(
        WidgetWeekDay(
          dateStr: dateIso,
          dayNum: day.day,
          weekday: day.weekday,
          weekdayLabel: weekdayShortLabels[(day.weekday - 1) % 7],
          isToday: isSameDay(day, now),
          isHoliday: isHoliday,
          isWorkday: isWorkday,
          count: totalDayCount,
          iconKeys: iconKeys,
          pooperCounts: dayCounts,
        ),
      );
    }

    // 4.5 本周小结。
    //
    // 直接复用上面算好的 widgetWeekDays，不再多查一次库。
    // 4×4 底部原来那块「最新便签速记」拿了 weight=1、占近四成高度，
    // 却常年显示空白；换成这份小结之后，同样的位置有了真实信息量。
    final weeklyTotal = widgetWeekDays.fold<int>(0, (sum, d) => sum + d.count);
    final weeklyActiveDays = widgetWeekDays.where((d) => d.count > 0).length;

    final weeklyCountByPooper = <String, int>{};
    for (final day in widgetWeekDays) {
      day.pooperCounts.forEach((pooperId, count) {
        weeklyCountByPooper[pooperId] =
            (weeklyCountByPooper[pooperId] ?? 0) + count;
      });
    }
    String? weeklyTopName;
    var weeklyTopCount = 0;
    weeklyCountByPooper.forEach((pooperId, count) {
      if (count > weeklyTopCount) {
        weeklyTopCount = count;
        weeklyTopName = pooperMap[pooperId]?.name;
      }
    });
    final weeklySummary = WidgetWeeklySummary(
      totalCount: weeklyTotal,
      activeDays: weeklyActiveDays,
      mostActiveName: weeklyTopName,
      mostActiveCount: weeklyTopCount,
    );

    // 5. 连续顺畅天数（Streak）：一次批量查询 + 内存 Set 比对，杜绝 N+1 循环查库。
    //
    // 这里同时算出「全家」与「每位成员各自」两套打卡日期集合：单人卡片上的
    // 「连续顺畅 N 天」必须是 TA 自己的，用全家口径会虚高 —— 一个人天天记、
    // 另一个人从没记过，两个人的组件却显示同一个数字。
    final streakYearAgo = addDays(todayStart, -366);
    final distinctDatesQuery = _db.selectOnly(_db.poopRecords, distinct: true)
      ..addColumns([_db.poopRecords.startedAt, _db.poopRecords.pooperId])
      ..where(_db.poopRecords.startedAt.isBiggerOrEqualValue(streakYearAgo));
    final dateRows = await distinctDatesQuery.get();

    final allActiveDateKeys = <String>{};
    final activeDateKeysByPooper = <String, Set<String>>{};
    for (final row in dateRows) {
      final startedAt = row.read(_db.poopRecords.startedAt);
      final pooperId = row.read(_db.poopRecords.pooperId);
      if (startedAt == null || pooperId == null) continue;
      final key = dayKey(startedAt);
      allActiveDateKeys.add(key);
      activeDateKeysByPooper.putIfAbsent(pooperId, () => <String>{}).add(key);
    }

    final streakDays = computeStreak(
      allActiveDateKeys,
      todayHasRecord: todayRecords.isNotEmpty,
      todayStart: todayStart,
    );

    // 6. 聚合所有家庭成员状态（含已归档）：按成员精确查询最新 1 条记录，避免全表拉取入内存
    final latestRecordByPooper = <String, PoopRecord>{};
    final latestList = await Future.wait(
      allPoopers.map(
        (p) => (_db.select(_db.poopRecords)
              ..where((t) => t.pooperId.equals(p.id))
              ..orderBy([(t) => OrderingTerm.desc(t.startedAt)])
              ..limit(1))
            .getSingleOrNull(),
      ),
    );
    for (final rec in latestList) {
      if (rec != null) {
        latestRecordByPooper[rec.pooperId] = rec;
      }
    }

    final latestRecordIds =
        latestRecordByPooper.values.map((r) => r.id).toList();
    final firstNoteByRecordId = <String, String>{};
    if (latestRecordIds.isNotEmpty) {
      final notesRows = await (_db.select(_db.poopNotes)
            ..where((t) => t.recordId.isIn(latestRecordIds))
            ..orderBy([(t) => OrderingTerm.asc(t.notedAt)]))
          .get();
      for (final n in notesRows) {
        firstNoteByRecordId.putIfAbsent(n.recordId, () => n.content);
      }
    }

    final familyMembers = <WidgetFamilyMember>[];
    for (final pooper in allPoopers) {
      final memberTodayRecords =
          todayRecords.where((r) => r.pooperId == pooper.id).toList();
      String lastDesc = '尚未排便';
      String? memberLastTimeStr;
      int? memberHoursSinceLast;
      String? memberLastRemark;

      final PoopRecord? memberMostRecent = memberTodayRecords.isNotEmpty
          ? memberTodayRecords.first
          : latestRecordByPooper[pooper.id];

      if (memberTodayRecords.isNotEmpty && memberMostRecent != null) {
        lastDesc =
            '今日 ${memberTodayRecords.length} 次 · ${DateFormat('HH:mm').format(memberMostRecent.startedAt)}';
      } else if (memberMostRecent != null) {
        // 用纯日期天数差代替 difference().inDays，避免夏令时切换日把「昨天」误判为「今天」
        final diffDays =
            civilDaysBetween(memberMostRecent.startedAt, todayStart);
        lastDesc = switch (diffDays) {
          <= 0 => '今天',
          1 => '昨天',
          _ => '$diffDays天前',
        };
      }

      if (memberMostRecent != null) {
        memberLastTimeStr =
            DateFormat('HH:mm').format(memberMostRecent.startedAt);
        memberHoursSinceLast =
            now.difference(memberMostRecent.startedAt).inHours;
        memberLastRemark = firstNoteByRecordId[memberMostRecent.id];
      }

      final scheme = avatarColorFor(pooper.id);
      final bgHex = '#${(scheme.bg.toARGB32() & 0x00FFFFFF).toRadixString(16).padLeft(6, '0')}';
      final fgHex = '#${(scheme.fg.toARGB32() & 0x00FFFFFF).toRadixString(16).padLeft(6, '0')}';
      final memberLive = liveByPooper[pooper.id];

      familyMembers.add(
        WidgetFamilyMember(
          id: pooper.id,
          name: pooper.name,
          iconKey: pooper.iconKey,
          avatarBase64: encodeAvatarBase64(pooper.id, pooper.avatarBlob),
          initial: initialOf(pooper.name),
          colorBg: bgHex,
          colorFg: fgHex,
          todayCount: memberTodayRecords.length,
          lastTimeDesc: lastDesc,
          lastTimeStr: memberLastTimeStr,
          hoursSinceLast: memberHoursSinceLast,
          lastStartedAtMillis: memberMostRecent?.startedAt.millisecondsSinceEpoch,
          lastRemark: memberLastRemark,
          isArchived: pooper.archivedAt != null,
          isLive: memberLive != null,
          liveRecordId: memberLive?.id,
          liveStartedAtMillis: memberLive?.startedAt.millisecondsSinceEpoch,
          streakDays: computeStreak(
            activeDateKeysByPooper[pooper.id] ?? const <String>{},
            todayHasRecord: memberTodayRecords.isNotEmpty,
            todayStart: todayStart,
          ),
          lastBristolType: memberMostRecent?.bristolType,
          weekCounts: [
            for (final d in widgetWeekDays) d.pooperCounts[pooper.id] ?? 0,
          ],
        ),
      );
    }

    // 6b. 获取全家最近一条便签速记流水
    WidgetRecentNote? recentNote;
    final latestNotes = await (_db.select(_db.poopNotes)
          ..orderBy([(t) => OrderingTerm.desc(t.notedAt)])
          ..limit(1))
        .get();
    if (latestNotes.isNotEmpty) {
      final note = latestNotes.first;
      final rec = await (_db.select(_db.poopRecords)
            ..where((t) => t.id.equals(note.recordId)))
          .getSingleOrNull();
      if (rec != null) {
        final pooper = pooperMap[rec.pooperId];
        final dur = rec.endedAt != null
            ? rec.endedAt!.difference(rec.startedAt).inMinutes
            : 0;
        recentNote = WidgetRecentNote(
          pooperName: pooper?.name ?? '我',
          iconKey: pooper?.iconKey ?? 'dog',
          timeStr: DateFormat('HH:mm').format(rec.startedAt),
          durationMinutes: dur,
          text: note.content,
        );
      }
    }

    final defaultScheme = avatarColorFor(defaultPooper.id);
    final defaultBgHex = '#${(defaultScheme.bg.toARGB32() & 0x00FFFFFF).toRadixString(16).padLeft(6, '0')}';
    final defaultFgHex = '#${(defaultScheme.fg.toARGB32() & 0x00FFFFFF).toRadixString(16).padLeft(6, '0')}';

    return WidgetSnapshot(
      updatedAt: now.toIso8601String(),
      isIncognito: isIncognito,
      defaultPooper: WidgetPooperInfo(
        id: defaultPooper.id,
        name: defaultPooper.name,
        iconKey: defaultPooper.iconKey,
        avatarBase64: encodeAvatarBase64(defaultPooper.id, defaultPooper.avatarBlob),
        initial: initialOf(defaultPooper.name),
        colorBg: defaultBgHex,
        colorFg: defaultFgHex,
      ),
      liveSession: liveSession,
      todaySummary: todaySummary,
      weekStreakDays: streakDays,
      weekDays: widgetWeekDays,
      familyMembers: familyMembers,
      recentNote: recentNote,
      weeklySummary: weeklySummary,
    );
  }

  /// 同步快照到系统小组件。
  ///
  /// [deferStopLiveService] 为 `true` 时，原生侧在更新完桌面快照后暂不停止
  /// `PoopLiveService`，供后台「完成打卡」引擎在云同步完成前保持前台保活。
  Future<void> sync({bool deferStopLiveService = false}) async {
    try {
      final snapshot = await buildSnapshot();
      final map = snapshot.toJson();
      final prefs = await SharedPreferences.getInstance();
      final themeColorName = prefs.getString('settings.themeColor') ?? AppThemeColor.caramel.name;
      final themeModeName = prefs.getString('settings.themeMode') ?? AppThemeMode.system.name;
      final paperMaterialName =
          prefs.getString('settings.paperMaterial') ?? AppPaperMaterial.warm.name;
      final themeColor = AppThemeColor.values.firstWhere(
        (c) => c.name == themeColorName,
        orElse: () => AppThemeColor.caramel,
      );
      final paperMaterial = AppPaperMaterial.values.firstWhere(
        (m) => m.name == paperMaterialName,
        orElse: () => AppPaperMaterial.warm,
      );
      Map<String, Object> encodeTokens(PoopTokens tok) {
        String hex(Color c) =>
            '#${(c.toARGB32() & 0x00FFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
        return {
          'isDark': tok.isDark,
          'paper': hex(tok.paper),
          'paperDeep': hex(tok.paperDeep),
          'surface': hex(tok.surface),
          'surface2': hex(tok.surface2),
          'ink': hex(tok.ink),
          'ink2': hex(tok.ink2),
          'ink3': hex(tok.ink3),
          'line': hex(tok.line),
          'brand': hex(tok.brand),
          'brandFill': hex(tok.brandFill),
          'brandInk': hex(tok.brandInk),
          'brandSoft': hex(tok.brandSoft),
          'live': hex(tok.live),
          'liveSoft': hex(tok.liveSoft),
        };
      }
      final tokensLight = PoopTokens.create(
        color: themeColor,
        isDark: false,
        material: paperMaterial,
      );
      final tokensDark = PoopTokens.create(
        color: themeColor,
        isDark: true,
        material: paperMaterial,
      );
      final effectiveDark = themeModeName == AppThemeMode.dark.name;
      map['appTheme'] = {
        'colorName': themeColor.name,
        'primaryHex': '#${(themeColor.primaryColor.toARGB32() & 0x00FFFFFF).toRadixString(16).padLeft(6, '0')}',
        'themeMode': themeModeName,
        'material': paperMaterial.name,
        // 下发双套完整令牌，确保 themeMode=system 时原生端可按实时夜间模式精确选用
        'tokens': encodeTokens(effectiveDark ? tokensDark : tokensLight),
        'tokensLight': encodeTokens(tokensLight),
        'tokensDark': encodeTokens(tokensDark),
      };
      map['weekStartsOnSunday'] =
          prefs.getString('settings.weekStart') == WeekStart.sunday.name;
      // 同步全局桌面角落编辑按钮（三点）默认显隐，供各时光小组件在 follow 模式下读取
      map['showWidgetConfigButton'] =
          prefs.getBool('settings.showWidgetConfigButton') ?? true;
      // 预计算未来 400 天节日/季节限定自动换肤窗口（供原生 SeasonResolver 零依赖直读）
      // 所有基于「现在」的计算统一使用快照生成时刻，避免跨午夜时同一份 JSON 内时间基准撕裂；
      // 时光手帐列表只查一次库，同时供「快照载荷」与「本地提醒调度」复用。
      final snapshotNow = DateTime.tryParse(snapshot.updatedAt) ?? DateTime.now();
      map['seasonCalendar'] = buildSeasonCalendar(now: snapshotNow);
      final timeRows = await _db.getAllTimeEntries();
      map['timeEntries'] =
          await _buildTimeEntriesPayload(rows: timeRows, now: snapshotNow);
      final jsonStr = jsonEncode(map);
      await _channel.invokeMethod('updateSnapshot', {
        'snapshotJson': jsonStr,
        'deferStopLiveService': deferStopLiveService,
      });
      // 同步调度未来 30 天内的时光手帐本地精准提醒（非 Android 平台静默忽略）
      try {
        final reminders = buildUpcomingTimeReminders(timeRows);
        await _channel.invokeMethod('scheduleTimeReminders', {
          'remindersJson': jsonEncode(reminders.map((e) => e.toJson()).toList()),
        });
      } catch (_) {}
      if (kDebugMode) {
        debugPrint('[WIDGET-SYNC] 快照同步成功, updatedAt=${snapshot.updatedAt}');
      }
    } catch (e) {
      // 在不支持小组件的平台或模拟器不中断主流程
      if (kDebugMode) debugPrint('[WIDGET-SYNC] 同步异常 (可忽略): $e');
    }
  }

  Future<List<Map<String, dynamic>>> _buildTimeEntriesPayload({
    required List<TimeEntry> rows,
    required DateTime now,
  }) async {
    if (rows.isEmpty) return const [];
    final mediaStore = MediaStore();
    final localFiles = await mediaStore.listLocalFiles();

    return [
      for (final row in rows)
        () {
          final memberIds = decodeMemberIds(row.memberIdsJson);
          final rawStyle = TimeWidgetStyle.parse(
            row.widgetStyleJson,
            defaultTemplate: defaultTemplateForKind(
              row.kind,
              memberCount: memberIds.length,
            ),
          );
          final style = normalizeTimeWidgetStyle(
            kind: row.kind,
            style: rawStyle,
            memberCount: memberIds.length,
          );
          final bgPath = (style.bgMediaHash != null &&
                  localFiles.containsKey(style.bgMediaHash))
              ? localFiles[style.bgMediaHash]!.path
              : null;
          return buildTimeEntryWidgetPayload(
            entry: row,
            style: style,
            bgLocalPath: bgPath,
            now: now,
          );
        }(),
    ];
  }
}

/// 基于公历与农历换算预计算未来 400 天内的节日/季节限定皮肤窗口列表。
///
/// 涵盖：
/// - `season_spring_festival`：正月初一前 3 天 ~ 后 14 天；
/// - `season_mid_autumn`：八月十五前 2 天 ~ 后 2 天；
/// - `season_christmas`：公历 12-20 ~ 12-26；
/// - `season_sakura`：公历 03-20 ~ 04-15。
List<Map<String, String>> buildSeasonCalendar({DateTime? now}) {
  final today = startOfDay(now ?? DateTime.now());
  // 使用 addDays 而非 Duration(days:)，避免跨夏令时日产生 ±1 小时偏移（INV-CAL-2）
  final horizon = addDays(today, 400);
  final windows = <Map<String, String>>[];

  void addIfOverlaps(
    String skinId,
    String label,
    DateTime start,
    DateTime end,
  ) {
    if (end.isBefore(today) || start.isAfter(horizon)) return;
    windows.add({
      'skinId': skinId,
      'label': label,
      'start': formatYmd(start),
      'end': formatYmd(end),
    });
  }

  // 1) 公历窗口（覆盖今年与明年）
  for (var y = today.year; y <= horizon.year; y++) {
    addIfOverlaps(
      'season_sakura',
      '樱花季',
      DateTime(y, 3, 20),
      DateTime(y, 4, 15),
    );
    addIfOverlaps(
      'season_christmas',
      '圣诞松红',
      DateTime(y, 12, 20),
      DateTime(y, 12, 26),
    );
  }

  // 2) 农历窗口（从 today - 15 天起检索，防止正处春节或中秋期间遗漏当前窗口）
  final lookback = addDays(today, -15);

  /// 【A8】预测窗口为 400 天（> 13 个月），同一农历节日可能在窗口内出现两次
  /// （例如 9 月初起算会同时覆盖当年与次年中秋），因此循环取「下一次出现」，
  /// 直到该次出现的窗口起点已超过预测终点为止。
  void addLunarFestival({
    required int lunarMonth,
    required int lunarDay,
    required String skinId,
    required String label,
    required int daysBefore,
    required int daysAfter,
  }) {
    var from = lookback;
    // 400 天最多覆盖 2 次，留出余量到 4 次防止死循环
    for (var i = 0; i < 4; i++) {
      final occ = nextLunarOccurrence(
        lunarMonth: lunarMonth,
        lunarDay: lunarDay,
        fromDate: from,
      );
      if (occ == null) break;
      final start = addDays(occ, -daysBefore);
      if (start.isAfter(horizon)) break;
      addIfOverlaps(skinId, label, start, addDays(occ, daysAfter));
      // 从本次出现的次日继续找下一次
      from = addDays(occ, 1);
    }
  }

  addLunarFestival(
    lunarMonth: 1,
    lunarDay: 1,
    skinId: 'season_spring_festival',
    label: '春节红金',
    daysBefore: 3,
    daysAfter: 14,
  );
  addLunarFestival(
    lunarMonth: 8,
    lunarDay: 15,
    skinId: 'season_mid_autumn',
    label: '中秋月夜',
    daysBefore: 2,
    daysAfter: 2,
  );
  windows.sort((a, b) => a['start']!.compareTo(b['start']!));
  return windows;
}

/// 将单条时光手帐记录序列化为与 Android 原生 `TimeWidgetRenderer` 完全对齐的 JSON 契约。
///
/// 桌面快照同步与 App 内实时原生预览共用本函数，彻底杜绝字段漂移。
Map<String, dynamic> buildTimeEntryWidgetPayload({
  required TimeEntry entry,
  required TimeWidgetStyle style,
  String? bgLocalPath,
  DateTime? now,
}) {
  final memberIds = decodeMemberIds(entry.memberIdsJson);
  final effectiveStyle = normalizeTimeWidgetStyle(
    kind: entry.kind,
    style: style,
    memberCount: memberIds.length,
  );
  final comp = computeTimeEntry(entry, now: now);
  return {
    'id': entry.id,
    'title': entry.title,
    'kind': entry.kind,
    'calendarType': entry.calendarType,
    'anchorDate': entry.anchorDate,
    'anchorTime': entry.anchorTime,
    'lunarMonth': entry.lunarMonth,
    'lunarDay': entry.lunarDay,
    'lunarIsLeap': entry.lunarIsLeap,
    'repeatRule': entry.repeatRule,
    'includeStartDay': entry.includeStartDay,
    'targetDays': entry.targetDays,
    'autoMilestonesJson': entry.autoMilestonesJson,
    'lastMetDate': entry.lastMetDate,
    'nextMeetDate': entry.nextMeetDate,
    'locationNote': entry.locationNote,
    'memberIds': memberIds,
    'displayFormat': entry.displayFormat,
    'isPinned': entry.isPinned,
    'widgetStyle': effectiveStyle.toJson(),
    'bgLocalPath': bgLocalPath,
    'computed': {
      'direction': comp.direction.name,
      'primaryDays': comp.primaryDays,
      'directionLabel': comp.directionLabel,
      'ymdText': formatYmdText(comp),
      'targetDate':
          comp.targetDate != null ? formatIsoDate(comp.targetDate!) : null,
      'progressRatio': comp.progressRatio,
      'elapsedDays': comp.elapsedDays,
      'nextMilestoneLabel': comp.nextMilestoneLabel,
      'lastMetDaysAgo': comp.lastMetDaysAgo,
      'upcomingTargetIsoDates': comp.upcomingTargetIsoDates,
    },
  };
}

/// 将单名成员序列化为 Android 原生头像渲染所需的最简 JSON 对象（复用 `encodeAvatarBase64` 缓存）。
Map<String, dynamic> buildPooperWidgetMemberPayload(Pooper pooper) {
  final scheme = avatarColorFor(pooper.id);
  final bgHex =
      '#${(scheme.bg.toARGB32() & 0x00FFFFFF).toRadixString(16).padLeft(6, '0')}';
  final fgHex =
      '#${(scheme.fg.toARGB32() & 0x00FFFFFF).toRadixString(16).padLeft(6, '0')}';
  return {
    'id': pooper.id,
    'name': pooper.name,
    'iconKey': pooper.iconKey,
    'avatarBase64': encodeAvatarBase64(pooper.id, pooper.avatarBlob),
    'initial': initialOf(pooper.name),
    'colorBg': bgHex,
    'colorFg': fgHex,
    'isArchived': pooper.archivedAt != null,
  };
}

/// 全局快照同步门面，按调用方传入的 [AppDatabase] 绑定，并带有串行合并锁防止并发旧快照覆盖新快照。
class WidgetSyncManager {
  static WidgetSnapshotService? _service;
  static AppDatabase? _boundDb;
  static Future<void>? _inFlight;
  static bool _pendingAgain = false;
  static bool _pendingDeferStop = true;

  static void initialize(AppDatabase db) {
    if (!db.enableWidgetSync) return;
    _boundDb = db;
    _service = WidgetSnapshotService(db);
  }

  static Future<void> sync(
    AppDatabase db, {
    bool deferStopLiveService = false,
  }) async {
    if (!db.enableWidgetSync) return;
    if (!identical(_boundDb, db) || _service == null) {
      _boundDb = db;
      _service = WidgetSnapshotService(db);
    }

    // 用 while 循环取代递归：并发等待者醒来后只要仍有在途同步或待补跑请求，就继续等待最新一轮完成；
    // 合并时只要任一请求要求立即收敛停止前台服务（deferStopLiveService == false），即以 false 为准。
    while (true) {
      if (_inFlight != null) {
        _pendingAgain = true;
        if (!deferStopLiveService) _pendingDeferStop = false;
        await _inFlight;
        if (_inFlight != null || (_pendingAgain && identical(_boundDb, db))) {
          continue;
        }
        return;
      }

      _pendingDeferStop = deferStopLiveService;
      final activeDb = _boundDb ?? db;
      Future<void> runLoop() async {
        do {
          _pendingAgain = false;
          final currentDefer = _pendingDeferStop;
          _pendingDeferStop = true;
          await _service?.sync(deferStopLiveService: currentDefer);
        } while (_pendingAgain && identical(_boundDb, activeDb));
      }

      _inFlight = runLoop();
      try {
        await _inFlight;
      } finally {
        _inFlight = null;
      }
      if (!(_pendingAgain && identical(_boundDb, db))) {
        return;
      }
    }
  }
}

/// 头像 base64 的内存缓存。
///
/// 每次开屙、结束、补录都会重建一次快照，而头像 blob 动辄十几 KB ——
/// 每次都重新 `base64Encode` 一遍纯属浪费 CPU（一晚上能白编几百次），
/// 还会让快照 JSON 频繁产生无意义的新字符串。
///
/// 这里用「长度 + 首中尾字节」做指纹，内容没变就复用上一次的结果。
/// 指纹口径与 `pooper_avatar.dart` 里的图片缓存保持一致。
final Map<String, _AvatarBase64Entry> _avatarBase64Cache = {};

/// 从「有记录的日期集合」倒推连续天数。
///
/// [todayHasRecord] 为 false 时从**昨天**开始数：今天还没记并不代表断签，
/// 一天都没过完就判人归零，用户一打开 App 会以为自己断了。
int computeStreak(
  Set<String> activeDateKeys, {
  required bool todayHasRecord,
  required DateTime todayStart,
}) {
  if (activeDateKeys.isEmpty) return 0;

  var days = 0;
  var cursor = todayHasRecord ? todayStart : addDays(todayStart, -1);
  while (days < 365) {
    if (!activeDateKeys.contains(dayKey(cursor))) break;
    days++;
    cursor = addDays(cursor, -1);
  }
  return days;
}

class _AvatarBase64Entry {
  const _AvatarBase64Entry(this.fingerprint, this.encoded);

  final int fingerprint;
  final String encoded;
}

/// 把头像 blob 编码成 base64；没有头像时返回 null。
String? encodeAvatarBase64(String pooperId, List<int>? blob) {
  if (blob == null || blob.isEmpty) return null;

  final len = blob.length;
  final fingerprint = Object.hashAll([
    len,
    for (var i = 0; i < 8; i++) blob[(len - 1) * i ~/ 7],
  ]);
  final cached = _avatarBase64Cache[pooperId];
  if (cached != null && cached.fingerprint == fingerprint) {
    return cached.encoded;
  }

  if (_avatarBase64Cache.length >= 64 &&
      !_avatarBase64Cache.containsKey(pooperId)) {
    _avatarBase64Cache.remove(_avatarBase64Cache.keys.first);
  }
  final encoded = base64Encode(blob);
  _avatarBase64Cache[pooperId] = _AvatarBase64Entry(fingerprint, encoded);
  return encoded;
}
