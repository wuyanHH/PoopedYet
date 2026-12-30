import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../calendar/calendar_math.dart' show dayKey;
import '../../data/database.dart';
import '../../data/media/media_store.dart';
import '../../domain/time_entry_calculator.dart';
import '../../providers.dart';
import '../../state/calendar_data.dart';
import '../../state/calendar_view.dart';
import '../../state/settings.dart';
import '../../state/time_journal.dart';
import '../../theme/tokens.dart';
import '../../widget/widget_snapshot_service.dart';
import '../settings/widget_manager_page.dart';
import '../widgets/app_notice.dart';
import '../widgets/manual_sync_helper.dart';
import '../widgets/pooper_avatar.dart';
import '../widgets/settings_widgets.dart';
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

/// 预计算的时光手帐条目缓存，避免 `build()` / 排序比较器 / 卡片重复执行公农历换算与 JSON 解析。
class _PreparedTimeEntry {
  const _PreparedTimeEntry({
    required this.entry,
    required this.comp,
    required this.extras,
  });

  final TimeEntry entry;
  final TimeEntryComputation comp;
  final TimeEntryExtras extras;
}

class _TimeJournalPageState extends ConsumerState<TimeJournalPage>
    with SingleTickerProviderStateMixin {
  static const _tabs = <(String label, String kind)>[
    ('全部', 'all'),
    ('重要日子', 'event'),
    ('第N天', 'milestone'),
    ('见面', 'meeting'),
  ];

  late final TabController _tabController;
  bool _smartSort = true;
  bool _handledAutoConfirm = false;

  // 预计算缓存（按条目指纹 + 今日日期 Key 失效）
  String? _cacheFingerprint;
  Map<String, _PreparedTimeEntry> _preparedById = const {};
  Map<String, int> _kindCounts = const {};
  bool? _cachedListsSmartSort;
  Map<String, List<_PreparedTimeEntry>> _sortedListsByKind = const {};

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: _tabs.length, vsync: this);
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

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  /// 确保当前 `allEntries` 与 `today` 对应的预计算结果与分组排序列表已缓存。
  void _ensurePrepared(List<TimeEntry> allEntries, DateTime today) {
    final todayKeyStr = dayKey(today);
    final fingerprint = StringBuffer(todayKeyStr)
      ..write('|')
      ..write(allEntries.length);
    for (final e in allEntries) {
      fingerprint
        ..write('|')
        ..write(e.id)
        ..write(':')
        ..write(e.updatedAtMs);
    }
    final nextFp = fingerprint.toString();

    if (nextFp != _cacheFingerprint) {
      final prepared = <String, _PreparedTimeEntry>{};
      final counts = <String, int>{'all': allEntries.length};
      for (final e in allEntries) {
        prepared[e.id] = _PreparedTimeEntry(
          entry: e,
          comp: computeTimeEntry(e, now: today),
          extras: TimeWidgetStyle.parse(e.widgetStyleJson).extras,
        );
        counts[e.kind] = (counts[e.kind] ?? 0) + 1;
      }
      _cacheFingerprint = nextFp;
      _preparedById = prepared;
      _kindCounts = counts;
      _cachedListsSmartSort = null;
    }

    if (_cachedListsSmartSort != _smartSort) {
      final nextLists = <String, List<_PreparedTimeEntry>>{};
      for (final tab in _tabs) {
        final kind = tab.$2;
        final list = <_PreparedTimeEntry>[
          for (final e in allEntries)
            if (kind == 'all' || e.kind == kind) _preparedById[e.id]!,
        ];
        if (_smartSort) {
          list.sort((a, b) {
            if (a.entry.isPinned != b.entry.isPinned) {
              return a.entry.isPinned ? -1 : 1;
            }
            final ca = a.comp;
            final cb = b.comp;
            final fa = ca.direction == TimeDirection.today
                ? 0
                : (ca.direction == TimeDirection.future ? 1 : 2);
            final fb = cb.direction == TimeDirection.today
                ? 0
                : (cb.direction == TimeDirection.future ? 1 : 2);
            if (fa != fb) return fa.compareTo(fb);
            if (fa == 1) return ca.primaryDays.compareTo(cb.primaryDays);
            return cb.primaryDays.compareTo(ca.primaryDays);
          });
        }
        nextLists[kind] = list;
      }
      _sortedListsByKind = nextLists;
      _cachedListsSmartSort = _smartSort;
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
    final isInitialLoading = entriesAsync.isLoading && !entriesAsync.hasValue;
    final poopers = ref.watch(allPoopersProvider).value ?? const <Pooper>[];
    final pooperMap = {for (final p in poopers) p.id: p};
    final today = ref.watch(todayProvider);

    if (!isInitialLoading && allEntries.isNotEmpty) {
      _ensurePrepared(allEntries, today);
    }

    final hero = ref.watch(pinnedTimeEntryProvider);
    final heroPrepared = hero != null ? _preparedById[hero.id] : null;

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
              child: isInitialLoading
                  ? const SizedBox.shrink()
                  : allEntries.isEmpty
                  ? RefreshIndicator(
                      color: t.brandFill,
                      backgroundColor: t.surface,
                      onRefresh: () => triggerManualRefreshAndSync(context, ref),
                      child: ListView(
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
                      ),
                    )
                  : NestedScrollView(
                      headerSliverBuilder: (context, innerBoxIsScrolled) => [
                        if (hero != null && heroPrepared != null)
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
                              child: RepaintBoundary(
                                child: _HeroCard(
                                  entry: hero,
                                  comp: heroPrepared.comp,
                                  pooperMap: pooperMap,
                                  onTap: () => Navigator.of(context).push(
                                    smoothPageRoute(TimeEntryDetailPage(entryId: hero.id)),
                                  ),
                                  onOpenStudio: () => Navigator.of(context).push(
                                    smoothPageRoute(WidgetStudioPage(entry: hero)),
                                  ),
                                  onUnpin: () async {
                                    await ref.read(databaseProvider).setTimeEntryPinned(hero.id, false);
                                  },
                                ),
                              ),
                            ),
                          ),
                        SliverPersistentHeader(
                          pinned: true,
                          delegate: _TimeJournalTabHeaderDelegate(
                            bgColor: t.paper,
                            dividerColor: t.lineSoft,
                            // 统一采用全 App 一致的次级白玉分段滑块，告别孤立下横线 TabBar；
                            // 通过 TabController.animation 驱动 indicatorProgress，左右滑动 1:1 跟手。
                            child: AnimatedBuilder(
                              animation: _tabController.animation ?? _tabController,
                              builder: (context, _) {
                                final progress = _tabController.animation?.value ??
                                    _tabController.index.toDouble();
                                final activeIdx = _tabController.index;
                                return SettingsSegmented<int>(
                                  tone: SettingsSegmentedTone.surface,
                                  expanded: true,
                                  itemHeight: 30.0,
                                  indicatorProgress: progress,
                                  options: [
                                    for (var i = 0; i < _tabs.length; i++)
                                      (
                                        '${_tabs[i].$1} ${_kindCounts[_tabs[i].$2] ?? 0}',
                                        i,
                                      ),
                                  ],
                                  value: activeIdx,
                                  itemKeyBuilder: (i) =>
                                      ValueKey('tjTab:${_tabs[i].$2}'),
                                  onChanged: (idx) {
                                    if (idx == _tabController.index) return;
                                    HapticFeedback.selectionClick();
                                    _tabController.animateTo(idx);
                                  },
                                );
                              },
                            ),
                          ),
                        ),
                      ],
                      body: TabBarView(
                        controller: _tabController,
                        children: [
                          for (final tab in _tabs)
                            () {
                              final items = _sortedListsByKind[tab.$2] ??
                                  const <_PreparedTimeEntry>[];
                              return RefreshIndicator(
                                color: t.brandFill,
                                backgroundColor: t.surface,
                                onRefresh: () => triggerManualRefreshAndSync(context, ref),
                                child: items.isEmpty
                                    ? ListView(
                                        key: PageStorageKey('tj_empty_${tab.$2}'),
                                        physics: const AlwaysScrollableScrollPhysics(
                                          parent: BouncingScrollPhysics(),
                                        ),
                                        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
                                        children: [
                                          Icon(LucideIcons.calendarHeart, size: 32, color: t.ink4),
                                          const SizedBox(height: 10),
                                          Text(
                                            '当前「${tab.$1}」暂无记录',
                                            textAlign: TextAlign.center,
                                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: t.ink2),
                                          ),
                                          const SizedBox(height: 14),
                                          Center(
                                            child: OutlinedButton.icon(
                                              style: OutlinedButton.styleFrom(
                                                foregroundColor: t.brandInk,
                                                side: BorderSide(color: t.brand.withValues(alpha: 0.45)),
                                              ),
                                              icon: const Icon(LucideIcons.plus, size: 15),
                                              label: const Text('去记一条'),
                                              onPressed: () => showTimeEntryEditorSheet(context),
                                            ),
                                          ),
                                        ],
                                      )
                                    : ListView.separated(
                                        key: PageStorageKey('tj_list_${tab.$2}'),
                                        addRepaintBoundaries: false,
                                        physics: const AlwaysScrollableScrollPhysics(
                                          parent: BouncingScrollPhysics(),
                                        ),
                                        padding: EdgeInsets.fromLTRB(
                                          14,
                                          12,
                                          14,
                                          92 + MediaQuery.paddingOf(context).bottom,
                                        ),
                                        itemCount: items.length,
                                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                                        itemBuilder: (context, idx) {
                                          final prepared = items[idx];
                                          final entry = prepared.entry;
                                          return RepaintBoundary(
                                            child: _EntryCard(
                                              entry: entry,
                                              comp: prepared.comp,
                                              extras: prepared.extras,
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
                                          );
                                        },
                                      ),
                              );
                            }(),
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
          padding: EdgeInsets.fromLTRB(
            16,
            6,
            16,
            MediaQuery.paddingOf(context).bottom > 0 ? 4.0 : 12.0,
          ),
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

class _TimeJournalTabHeaderDelegate extends SliverPersistentHeaderDelegate {
  const _TimeJournalTabHeaderDelegate({
    required this.bgColor,
    required this.dividerColor,
    required this.child,
  });

  final Color bgColor;
  final Color dividerColor;
  final Widget child;

  @override
  double get minExtent => 49;

  @override
  double get maxExtent => 49;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
      decoration: BoxDecoration(
        color: bgColor,
        border: Border(bottom: BorderSide(color: dividerColor, width: 0.8)),
      ),
      child: child,
    );
  }

  @override
  bool shouldRebuild(covariant _TimeJournalTabHeaderDelegate oldDelegate) {
    return oldDelegate.bgColor != bgColor ||
        oldDelegate.dividerColor != dividerColor ||
        oldDelegate.child != child;
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.entry,
    required this.comp,
    required this.pooperMap,
    required this.onTap,
    required this.onOpenStudio,
    this.onUnpin,
  });

  final TimeEntry entry;
  final TimeEntryComputation comp;
  final Map<String, Pooper> pooperMap;
  final VoidCallback onTap;
  final VoidCallback onOpenStudio;
  final VoidCallback? onUnpin;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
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
                InkWell(
                  borderRadius: BorderRadius.circular(99),
                  onTap: onUnpin,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: t.brandFill,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '置顶主卡',
                          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white),
                        ),
                        SizedBox(width: 2),
                        Icon(LucideIcons.x, size: 10, color: Colors.white),
                      ],
                    ),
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
    required this.comp,
    required this.extras,
    required this.onTap,
    required this.onOpenStudio,
    this.onMeetingToday,
  });

  final TimeEntry entry;
  final TimeEntryComputation comp;
  final TimeEntryExtras extras;
  final VoidCallback onTap;
  final VoidCallback onOpenStudio;
  final VoidCallback? onMeetingToday;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final fmt = entry.displayFormat;
    final icon = switch (entry.kind) {
      'milestone' => LucideIcons.cake,
      'meeting' => LucideIcons.trainFront,
      _ => LucideIcons.calendarHeart,
    };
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
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              activeTrackColor: t.brandFill,
              title: Text('桌面组件默认显示角落编辑按钮', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: t.ink)),
              subtitle: Text('关闭后默认隐藏右上角三点，每个组件也可单独覆盖', style: TextStyle(fontSize: 11.5, color: t.ink3)),
              value: settings.showWidgetConfigButton,
              onChanged: (v) {
                notifier.setShowWidgetConfigButton(v);
                unawaited(WidgetSyncManager.sync(ref.read(databaseProvider)));
              },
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
