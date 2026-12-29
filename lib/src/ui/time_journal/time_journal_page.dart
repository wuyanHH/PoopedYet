import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/database.dart';
import '../../data/media/media_store.dart';
import '../../domain/time_entry_calculator.dart';
import '../../providers.dart';
import '../../state/calendar_data.dart';
import '../../state/settings.dart';
import '../../state/time_journal.dart';
import '../../theme/tokens.dart';
import '../settings/widget_manager_page.dart';
import '../widgets/app_notice.dart';
import '../widgets/manual_sync_helper.dart';
import '../widgets/pooper_avatar.dart';
import '../widgets/sheet_shell.dart';
import '../widgets/smooth_page_route.dart';
import 'meeting_checkin_sheet.dart';
import 'time_entry_detail_page.dart';
import 'time_entry_editor_sheet.dart';
import 'widget_studio_page.dart';

/// 时光手帐独立主页。
class TimeJournalPage extends ConsumerStatefulWidget {
  const TimeJournalPage({super.key, this.autoConfirmMeetingEntryId});

  /// 由桌面见面票根 Deep Link 传入：打开页面后自动拉起防误触「今天见面啦」确认续约弹层。
  final String? autoConfirmMeetingEntryId;

  @override
  ConsumerState<TimeJournalPage> createState() => _TimeJournalPageState();
}

class _TimeJournalPageState extends ConsumerState<TimeJournalPage> {
  String _filterKind = 'all';
  bool _smartSort = true;
  bool _handledAutoConfirm = false;

  @override
  void initState() {
    super.initState();
    final autoId = widget.autoConfirmMeetingEntryId;
    if (autoId != null && autoId.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (_handledAutoConfirm || !mounted) return;
        _handledAutoConfirm = true;
        final entry = await ref.read(databaseProvider).getTimeEntryById(autoId);
        if (entry != null && entry.kind == 'meeting' && mounted) {
          await showMeetingCheckInSheet(context, entry);
        }
      });
    }
  }

  Future<void> _openPreferences() async {
    await showPoopSheet<void>(
      context,
      builder: (ctx) => const _TimeJournalPreferencesSheet(),
    );
  }

  Future<void> _handleMeetingToday(TimeEntry entry) async {
    await showMeetingCheckInSheet(context, entry);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final entriesAsync = ref.watch(timeEntriesProvider);
    final allEntries = entriesAsync.value ?? const <TimeEntry>[];
    final poopers = ref.watch(allPoopersProvider).value ?? const <Pooper>[];
    final pooperMap = {for (final p in poopers) p.id: p};

    final hero = ref.watch(pinnedTimeEntryProvider);
    final filtered = allEntries.where((e) {
      if (_filterKind == 'all') return true;
      return e.kind == _filterKind;
    }).toList();
    if (_smartSort) {
      filtered.sort((a, b) {
        if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
        final ca = computeTimeEntry(a);
        final cb = computeTimeEntry(b);
        final fa = ca.direction == TimeDirection.today ? 0 : (ca.direction == TimeDirection.future ? 1 : 2);
        final fb = cb.direction == TimeDirection.today ? 0 : (cb.direction == TimeDirection.future ? 1 : 2);
        if (fa != fb) return fa.compareTo(fb);
        if (fa == 1) return ca.primaryDays.compareTo(cb.primaryDays);
        return cb.primaryDays.compareTo(ca.primaryDays);
      });
    }

    return Scaffold(
      backgroundColor: t.paper,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // 顶栏
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 8, 12, 6),
              child: Row(
                children: [
                  InkWell(
                    onTap: () => Navigator.of(context).maybePop(),
                    borderRadius: BorderRadius.circular(11),
                    child: SizedBox(
                      width: 40,
                      height: 40,
                      child: Icon(LucideIcons.chevronLeft, size: 20, color: t.ink2),
                    ),
                  ),
                  Text('时光手帐', style: displayStyle(size: 20, color: t.ink)),
                  const Spacer(),
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => setState(() => _smartSort = !_smartSort),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: t.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: t.line),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(LucideIcons.arrowUpDown, size: 12, color: t.brandInk),
                          const SizedBox(width: 4),
                          Text(
                            _smartSort ? '智能优先' : '按创建',
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: t.brandInk),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: _openPreferences,
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: t.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: t.line),
                      ),
                      child: Icon(LucideIcons.slidersHorizontal, size: 16, color: t.ink2),
                    ),
                  ),
                ],
              ),
            ),

            Expanded(
              child: RefreshIndicator(
                color: t.brandFill,
                backgroundColor: t.surface,
                onRefresh: () => triggerManualRefreshAndSync(context, ref),
                child: allEntries.isEmpty
                    ? ListView(
                        physics: const AlwaysScrollableScrollPhysics(
                          parent: BouncingScrollPhysics(),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 64),
                        children: [
                          Icon(LucideIcons.heart, size: 40, color: t.ink4),
                          const SizedBox(height: 12),
                          Text(
                            '还没有记下重要的日子',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: t.ink),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '试试记下在一起的日子、出生满 10,000 天或下次见面，还能装扮成超好看的桌面小组件。',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12.5, color: t.ink3, height: 1.5),
                          ),
                          const SizedBox(height: 20),
                          Center(
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: t.brandFill,
                                foregroundColor: Colors.white,
                              ),
                              icon: const Icon(LucideIcons.plus, size: 16),
                              label: const Text('记下第一个日子'),
                              onPressed: () => showTimeEntryEditorSheet(context),
                            ),
                          ),
                        ],
                      )
                    : ListView(
                        physics: const AlwaysScrollableScrollPhysics(
                          parent: BouncingScrollPhysics(),
                        ),
                        padding: EdgeInsets.fromLTRB(
                          14,
                          4,
                          14,
                          92 + MediaQuery.paddingOf(context).bottom,
                        ),
                        children: [
                          if (hero != null) ...[
                            _HeroCard(
                              entry: hero,
                              pooperMap: pooperMap,
                              onTap: () => Navigator.of(context).push(
                                smoothPageRoute(TimeEntryDetailPage(entryId: hero.id)),
                              ),
                              onOpenStudio: () => Navigator.of(context).push(
                                smoothPageRoute(WidgetStudioPage(entry: hero)),
                              ),
                            ),
                            const SizedBox(height: 14),
                          ],
                          // 分类胶囊
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (final f in [
                                  ('全部 (${allEntries.length})', 'all'),
                                  ('重要日子', 'event'),
                                  ('第N天目标', 'milestone'),
                                  ('见面记录', 'meeting'),
                                ]) ...[
                                  Padding(
                                    padding: const EdgeInsets.only(right: 7),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(99),
                                      onTap: () => setState(() => _filterKind = f.$2),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                        decoration: BoxDecoration(
                                          color: _filterKind == f.$2 ? t.brandFill : t.surface,
                                          borderRadius: BorderRadius.circular(99),
                                          border: Border.all(
                                            color: _filterKind == f.$2 ? t.brandFill : t.line,
                                          ),
                                        ),
                                        child: Text(
                                          f.$1,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: _filterKind == f.$2 ? Colors.white : t.ink2,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          for (final entry in filtered) ...[
                            _EntryCard(
                              entry: entry,
                              onTap: () => Navigator.of(context).push(
                                smoothPageRoute(TimeEntryDetailPage(entryId: entry.id)),
                              ),
                              onOpenStudio: () => Navigator.of(context).push(
                                smoothPageRoute(WidgetStudioPage(entry: entry)),
                              ),
                              onMeetingToday: entry.kind == 'meeting'
                                  ? () => _handleMeetingToday(entry)
                                  : null,
                            ),
                            const SizedBox(height: 10),
                          ],
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
          child: Row(
            children: [
              // 桌面小组件快捷入口（直达「时光主题组件」页签）
              Expanded(
                flex: 4,
                child: Material(
                  color: t.surface,
                  borderRadius: BorderRadius.circular(18),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => Navigator.of(context).push(
                      smoothPageRoute(const WidgetManagerPage(initialTab: 1)),
                    ),
                    child: Container(
                      height: 48,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: t.line),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(LucideIcons.layoutGrid, size: 17, color: t.brandInk),
                          const SizedBox(width: 6),
                          Text(
                            '桌面小组件',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: t.ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              // 主操作：记一个日子
              Expanded(
                flex: 5,
                child: Material(
                  color: t.brandFill,
                  borderRadius: BorderRadius.circular(18),
                  elevation: 2,
                  shadowColor: t.brandFill.withValues(alpha: 0.35),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => showTimeEntryEditorSheet(context),
                    child: SizedBox(
                      height: 48,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(LucideIcons.plus, size: 18, color: Colors.white),
                          const SizedBox(width: 6),
                          Text(
                            '记一个日子',
                            style: displayStyle(size: 16, color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.entry,
    required this.pooperMap,
    required this.onTap,
    required this.onOpenStudio,
  });

  final TimeEntry entry;
  final Map<String, Pooper> pooperMap;
  final VoidCallback onTap;
  final VoidCallback onOpenStudio;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final comp = computeTimeEntry(entry);
    final fmt = entry.displayFormat;
    final linked = decodeMemberIds(entry.memberIdsJson)
        .map((id) => pooperMap[id])
        .whereType<Pooper>()
        .toList();

    final subText = switch (fmt) {
      'ymd' => '${formatYmdText(comp)} · 始于 ${entry.anchorDate}',
      'dh' => comp.hours != null
          ? '${comp.dhDays ?? comp.primaryDays} 天 ${comp.hours} 小时'
          : '${formatYmdText(comp)} · ${entry.anchorDate}',
      _ => '${formatYmdText(comp)} · ${entry.anchorDate}',
    };

    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: t.isDark
                ? [const Color(0xFF2E211D), const Color(0xFF241A18)]
                : [const Color(0xFFFFF8F3), const Color(0xFFFBEAE1)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: t.brand.withValues(alpha: 0.6)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (linked.isNotEmpty) ...[
                  for (var i = 0; i < linked.length; i++) ...[
                    if (i > 0)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Icon(LucideIcons.heart, size: 12, color: t.brandInk),
                      ),
                    PooperAvatar(pooper: linked[i], size: 24),
                  ],
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    entry.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: t.ink),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: t.brandFill,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: const Text(
                    '置顶主卡',
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text('${comp.primaryDays}', style: displayStyle(size: 40, color: t.ink)),
                          const SizedBox(width: 4),
                          Text('天', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: t.brandInk)),
                        ],
                      ),
                      Text(
                        subText,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: t.ink2,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: onOpenStudio,
                  icon: Icon(LucideIcons.layoutGrid, size: 14, color: t.brandInk),
                  label: Text('装扮组件', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: t.brandInk)),
                ),
              ],
            ),
            if (comp.nextMilestoneLabel != null) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: t.surface.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  comp.nextMilestoneLabel!,
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: t.brandInk),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EntryCard extends StatelessWidget {
  const _EntryCard({
    required this.entry,
    required this.onTap,
    required this.onOpenStudio,
    this.onMeetingToday,
  });

  final TimeEntry entry;
  final VoidCallback onTap;
  final VoidCallback onOpenStudio;
  final VoidCallback? onMeetingToday;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final comp = computeTimeEntry(entry);
    final fmt = entry.displayFormat;
    final icon = switch (entry.kind) {
      'milestone' => LucideIcons.cake,
      'meeting' => LucideIcons.trainFront,
      _ => LucideIcons.calendarHeart,
    };

    final extras = TimeWidgetStyle.parse(entry.widgetStyleJson).extras;
    final subLine = switch (entry.kind) {
      'milestone' => '${entry.anchorDate} 起 → ${comp.targetDate != null ? formatIsoDate(comp.targetDate!) : '-'} 达成',
      'meeting' => () {
          final prefix = extras.totalMeetingCount > 0 ? '第${extras.totalMeetingCount}次重逢 · ' : '';
          if (comp.lastMetDaysAgo != null) {
            final isCountingFuture = comp.direction == TimeDirection.future && comp.targetDate != null;
            final ago = comp.lastMetDaysAgo! > 0
                ? '上次 ${comp.lastMetDaysAgo} 天前'
                : (isCountingFuture ? '' : '上次见面：今天');
            final base = '$prefix${entry.locationNote ?? '见面约定'}';
            return ago.isNotEmpty ? '$base · $ago' : base;
          }
          return '$prefix${entry.locationNote ?? '点下方按钮记下见面'}';
        }(),
      _ => entry.calendarType == 'lunar' && entry.lunarMonth != null
          ? '农历 ${entry.lunarMonth}月${entry.lunarDay}日 · ${comp.targetDate != null ? formatIsoDate(comp.targetDate!) : entry.anchorDate}'
          : (fmt == 'ymd'
              ? formatYmdText(comp)
              : (fmt == 'dh' && comp.hours != null
                  ? '${comp.dhDays ?? comp.primaryDays} 天 ${comp.hours} 小时'
                  : entry.anchorDate)),
    };

    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: t.line),
        ),
        child: Column(
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: t.brandSoft,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(icon, size: 17, color: t.brandInk),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: t.ink),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subLine,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: t.ink3,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          comp.directionLabel,
                          style: TextStyle(fontSize: 10.5, color: t.ink3),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${comp.primaryDays}',
                          style: displayStyle(size: 24, color: t.brandInk),
                        ),
                        const SizedBox(width: 2),
                        Text('天', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: t.brandInk)),
                      ],
                    ),
                  ],
                ),
              ],
            ),
            if (comp.progressRatio != null) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: comp.progressRatio,
                  minHeight: 5,
                  backgroundColor: t.paperDeep,
                  valueColor: AlwaysStoppedAnimation(t.brandFill),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                InkWell(
                  onTap: onOpenStudio,
                  borderRadius: BorderRadius.circular(99),
                  child: Text(
                    '装扮桌面小组件 ›',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: t.ink3),
                  ),
                ),
                if (onMeetingToday != null)
                  InkWell(
                    onTap: onMeetingToday,
                    borderRadius: BorderRadius.circular(99),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: t.liveSoft,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(LucideIcons.check, size: 12, color: t.live),
                          const SizedBox(width: 4),
                          Text(
                            meetingActionLabel(comp),
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: t.live),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TimeJournalPreferencesSheet extends ConsumerWidget {
  const _TimeJournalPreferencesSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);

    return SheetShell(
      title: '时光手帐偏好',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              activeTrackColor: t.brandFill,
              title: Text('首页顶栏显示「时光」入口', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: t.ink)),
              subtitle: Text('关闭后仍可从设置页进入时光手帐', style: TextStyle(fontSize: 11.5, color: t.ink3)),
              value: settings.showTimeJournalInHomeBar,
              onChanged: notifier.setShowTimeJournalInHomeBar,
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              activeTrackColor: t.brandFill,
              title: Text('日历格显示纪念日微标', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: t.ink)),
              subtitle: Text('零高度占用，并在日期栏展示纪念日胶囊', style: TextStyle(fontSize: 11.5, color: t.ink3)),
              value: settings.showTimeJournalOnCalendar,
              onChanged: notifier.setShowTimeJournalOnCalendar,
            ),
            const Divider(height: 20),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(LucideIcons.trash2, size: 18, color: t.ink2),
              title: Text('清理未引用原图缓存', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: t.ink)),
              subtitle: Text('仅删除未被任何时光手帐引用的本地旧图', style: TextStyle(fontSize: 11.5, color: t.ink3)),
              onTap: () async {
                final refs = await ref.read(databaseProvider).collectReferencedMediaHashes();
                final res = await MediaStore().pruneOrphanMedia(refs);
                if (!context.mounted) return;
                Navigator.of(context).pop();
                showAppNotice(
                  context,
                  tone: AppNoticeTone.success,
                  title: res.removedCount == 0
                      ? '没有需要清理的缓存'
                      : '已清理 ${res.removedCount} 张旧图（释放 ${(res.freedBytes / 1024 / 1024).toStringAsFixed(1)} MB）',
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
