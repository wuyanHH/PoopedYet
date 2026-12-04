import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../calendar/calendar_math.dart';
import '../../data/database.dart';
import '../../data/holiday_loader.dart';
import '../../data/queries.dart';
import '../../providers.dart';
import '../../state/calendar_data.dart';
import '../../state/calendar_view.dart';
import '../../state/settings.dart';
import '../../theme/tokens.dart';
import '../calendar/calendar_grid.dart';
import '../widgets/settings_widgets.dart';

/// 日历与打卡视图设置页。
///
/// 包含视图模式、起始日、排序规则、字号缩放、格内角标与节假日管理，
/// 顶部置顶固定展示与主页 100% 同源的 7 天实时动态预览。
class CalendarSettingsPage extends ConsumerWidget {
  const CalendarSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final settings = ref.watch(settingsProvider);
    final s = ref.read(settingsProvider.notifier);
    final poopers = ref.watch(activePoopersProvider).value ?? const <Pooper>[];
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return SettingsScaffold(
      title: '日历与打卡视图',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 顶部置顶固定：与主页 100% 同源的 7 天实时预览卡（调任何参数实时所见即所得）
          Container(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            decoration: BoxDecoration(
              color: t.paper,
              border: Border(
                bottom: BorderSide(
                  color: t.lineSoft.withValues(alpha: 0.75),
                  width: 1.0,
                ),
              ),
            ),
            child: _CalendarLivePreview(
              settings: settings,
              previewPooper: poopers.isNotEmpty ? poopers.first : null,
            ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(0, 4, 0, 32 + bottomInset),
              children: [

          // ---------------- 视图与布局 ----------------
          const SettingsSectionLabel('视图与布局'),
          SettingsCard(
            children: [
              SettingsRow(
                title: '默认展示视图',
                subtitle: '打开应用时默认以月历或周历呈现',
                trailing: SettingsSegmented<CalendarMode>(
                  options: const [
                    ('月历', CalendarMode.month),
                    ('周历', CalendarMode.week),
                  ],
                  value: settings.defaultCalendarMode,
                  onChanged: (mode) {
                    HapticFeedback.selectionClick();
                    s.setDefaultCalendarMode(mode);
                  },
                ),
              ),
              SettingsRow(
                title: '每周起始日',
                subtitle: '决定日历网格以周一或周日为第一列',
                trailing: SettingsSegmented<WeekStart>(
                  options: const [
                    ('周一', WeekStart.monday),
                    ('周日', WeekStart.sunday),
                  ],
                  value: settings.weekStart,
                  onChanged: (ws) {
                    HapticFeedback.selectionClick();
                    s.setWeekStart(ws);
                  },
                ),
              ),
              SettingsRow(
                title: '记录排列顺序',
                subtitle: '当日打卡记录按时间倒序或正序排列',
                trailing: SettingsSegmented<RecordSortOrder>(
                  options: const [
                    ('倒序', RecordSortOrder.desc),
                    ('正序', RecordSortOrder.asc),
                  ],
                  value: settings.recordSortOrder,
                  onChanged: (order) {
                    HapticFeedback.selectionClick();
                    s.setRecordSortOrder(order);
                  },
                ),
              ),
              SettingsRow(
                title: '日历格内字号',
                subtitle: '系统字号放大时，日历格内最多跟到 1.3× 避免挤压',
                trailing: SettingsSegmented<CalendarTextSize>(
                  options: const [
                    ('小', CalendarTextSize.small),
                    ('中', CalendarTextSize.medium),
                    ('大', CalendarTextSize.large),
                  ],
                  value: settings.calendarTextSize,
                  onChanged: (size) {
                    HapticFeedback.selectionClick();
                    s.setCalendarTextSize(size);
                  },
                ),
              ),
            ],
          ),

          // ---------------- 信息与角标 ----------------
          const SettingsSectionLabel('信息与角标'),
          SettingsCard(
            children: [
              SettingsRow(
                title: '格内显示头像与次数',
                subtitle: '关闭后日期格仅保留基本日期，更为简洁清爽',
                trailing: SettingsSwitch(
                  value: settings.showBadges,
                  onChanged: s.setShowBadges,
                ),
              ),
              SettingsRow(
                title: '显示休 / 班角标',
                subtitle: '标记国家法定节假日与调休上班日',
                trailing: SettingsSwitch(
                  value: settings.showHolidayTags,
                  onChanged: s.setShowHolidayTags,
                ),
              ),
              SettingsRow(
                title: '周末日期强调色',
                subtitle: '周六与周日日期采用主题暖色高亮',
                trailing: SettingsSwitch(
                  value: settings.weekendBrandColor,
                  onChanged: s.setWeekendBrandColor,
                ),
              ),
            ],
          ),

          // ---------------- 数据与高级 ----------------
          const SettingsSectionLabel('数据与高级'),
          SettingsCard(
            children: [
              const _HolidaySyncRow(),
              SettingsRow(
                title: '隐藏已归档的屙屎人',
                subtitle: '默认关闭 · 归档人员历史记录仍在，隐藏会让日历统计看起来减少',
                trailing: SettingsSwitch(
                  value: settings.hideArchivedPoopers,
                  onChanged: s.setHideArchivedPoopers,
                ),
              ),
            ],
          ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 与主页日历 100% 同源的 7 天实时预览卡（直接复用 [WeekdayHeader] 与 [CalendarGrid]）。
class _CalendarLivePreview extends StatefulWidget {
  const _CalendarLivePreview({
    required this.settings,
    this.previewPooper,
  });

  final Settings settings;
  final Pooper? previewPooper;

  @override
  State<_CalendarLivePreview> createState() => _CalendarLivePreviewState();
}

class _CalendarLivePreviewState extends State<_CalendarLivePreview> {
  DateTime _selectedDate = DateTime(2026, 11, 19);

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final settings = widget.settings;
    final anchorToday = DateTime(2026, 11, 18);
    final days = weekDaysOf(_selectedDate, settings.weekStart);

    final pooper = widget.previewPooper ??
        Pooper(
          id: 'preview_pooper',
          name: '我',
          isDefault: true,
          sortOrder: 0,
          createdAt: DateTime(2026, 1, 1),
          updatedAtMs: 0,
          archiveUpdatedAtMs: 0,
        );

    final badges = <String, List<PooperCount>>{
      dayKey(DateTime(2026, 11, 17)): [PooperCount(pooper: pooper, count: 1)],
      dayKey(DateTime(2026, 11, 19)): [PooperCount(pooper: pooper, count: 2)],
      dayKey(DateTime(2026, 11, 21)): [PooperCount(pooper: pooper, count: 1)],
    };

    final holidays = <String, Holiday>{
      dayKey(DateTime(2026, 11, 21)): const Holiday(
        date: '2026-11-21',
        name: '周末',
        isOffDay: true,
      ),
      dayKey(DateTime(2026, 11, 22)): const Holiday(
        date: '2026-11-22',
        name: '周末',
        isOffDay: true,
      ),
    };

    final previewView = CalendarViewState(
      selectedDate: _selectedDate,
      visibleMonth: DateTime(2026, 11),
      mode: settings.defaultCalendarMode,
    );

    return RepaintBoundary(
      child: Container(
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(PoopRadii.card),
          border: Border.all(color: t.line, width: 1.1),
          boxShadow: [
            BoxShadow(
              color: t.isDark
                  ? Colors.black.withValues(alpha: 0.25)
                  : const Color(0x0E2D1B0D),
              blurRadius: 12,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        padding: const EdgeInsets.fromLTRB(6, 10, 6, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  Icon(LucideIcons.sparkles, size: 13.5, color: t.brandInk),
                  const SizedBox(width: 6),
                  Text(
                    '日历实时预览（可点击切换选中）',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: t.ink,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: t.brandSoft,
                      borderRadius: BorderRadius.circular(PoopRadii.pill),
                    ),
                    child: Text(
                      settings.defaultCalendarMode == CalendarMode.month
                          ? '月历模式'
                          : '周历模式',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: t.brandInk,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            WeekdayHeader(
              weekStart: settings.weekStart,
              weekendBrandColor: settings.weekendBrandColor,
            ),
            CalendarGrid(
              days: days,
              monthAnchor: settings.defaultCalendarMode == CalendarMode.month
                  ? DateTime(2026, 11)
                  : null,
              view: previewView,
              settings: settings,
              badges: badges,
              holidays: holidays,
              today: anchorToday,
              weekMode: settings.defaultCalendarMode == CalendarMode.week,
              onSelectDay: (d) => setState(() => _selectedDate = d),
            ),
          ],
        ),
      ),
    );
  }
}

/// 法定节假日数据管理与在线 API 同步行
class _HolidaySyncRow extends ConsumerStatefulWidget {
  const _HolidaySyncRow();

  @override
  ConsumerState<_HolidaySyncRow> createState() => _HolidaySyncRowState();
}

class _HolidaySyncRowState extends ConsumerState<_HolidaySyncRow> {
  bool _syncing = false;

  Future<void> _doSync() async {
    if (_syncing) return;
    setState(() => _syncing = true);

    try {
      final db = ref.read(databaseProvider);
      final res = await syncHolidaysFromApi(db);
      if (!mounted) return;

      if (res.success) {
        ref.invalidate(holidaysProvider);
        ref.invalidate(holidayStatsProvider);

        final yearsText = res.syncedYears.isEmpty
            ? ''
            : '（覆盖 ${res.syncedYears.join('、')} 年）';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('法定节假日同步成功$yearsText · 更新 ${res.insertedCount} 天数据'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res.errorMessage ?? '同步失败，已保留离线内置数据'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('同步异常: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final statsAsync = ref.watch(holidayStatsProvider);

    final String subtitle;
    if (statsAsync.isLoading) {
      subtitle = '正在读取本地节假日数据...';
    } else if (statsAsync.hasValue) {
      final data = statsAsync.value!;
      if (data.years.isEmpty) {
        subtitle = '暂无本地数据 · 支持从开源 API 在线获取';
      } else {
        final start = data.years.first;
        final end = data.years.last;
        final rangeStr = start == end ? '$start 年' : '$start–$end 年';
        subtitle = '已收录 $rangeStr（共 ${data.totalCount} 天）· 来源国务院公告';
      }
    } else {
      subtitle = '内置 2018–2026 年数据 · 支持在线同步';
    }

    return SettingsRow(
      title: '法定节假日数据',
      subtitle: subtitle,
      trailing: _syncing
          ? SizedBox(
              width: 32,
              height: 32,
              child: Center(
                child: SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: t.brandFill,
                  ),
                ),
              ),
            )
          : Tooltip(
              message: '从 API 更新',
              preferBelow: false,
              triggerMode: TooltipTriggerMode.longPress,
              decoration: BoxDecoration(
                color: t.ink,
                borderRadius: BorderRadius.circular(8),
              ),
              textStyle: TextStyle(
                color: t.paper,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: _doSync,
                  borderRadius: BorderRadius.circular(PoopRadii.pill),
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: t.brandSoft,
                      borderRadius: BorderRadius.circular(PoopRadii.pill),
                      border: Border.all(
                        color: t.brandInk.withValues(alpha: 0.3),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      LucideIcons.cloudDownload,
                      size: 16,
                      color: t.brandInk,
                    ),
                  ),
                ),
              ),
            ),
      onTap: _syncing ? null : _doSync,
    );
  }
}
