import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/format.dart';
import '../../data/database.dart';
import '../../data/media/media_store.dart';
import '../../domain/time_entry_calculator.dart';
import '../../providers.dart';
import '../../state/calendar_data.dart';
import '../../state/time_journal.dart';
import '../../theme/tokens.dart';
import '../../widget/widget_binding.dart';
import '../widgets/app_notice.dart';
import '../widgets/native_widget_preview.dart';
import '../widgets/pooper_avatar.dart';
import '../widgets/settings_widgets.dart';
import '../widgets/sheet_shell.dart';
import '../widgets/smooth_page_route.dart';
import 'meeting_checkin_sheet.dart';
import 'time_entry_editor_sheet.dart';
import 'time_poster_share_sheet.dart';
import 'widget_studio_page.dart';

/// 时光手帐移除置顶主卡统一确认弹窗（详情页与手帐主页共用单一来源）。
Future<bool> confirmAndUnpinTimeEntry(
  BuildContext context,
  WidgetRef ref,
  TimeEntry entry, {
  String noticeTitle = '已取消置顶主卡',
}) async {
  final ok = await showPoopConfirmDialog(
    context,
    title: '移除置顶主卡？',
    content: '将「${entry.title}」从「时光手帐」顶部主卡移出（不会删除记录本身，随时可在详情页右上角再次固定）。',
    confirmLabel: '确认移除',
  );
  if (ok != true || !context.mounted) return false;
  await ref.read(databaseProvider).setTimeEntryPinned(entry.id, false);
  if (context.mounted) {
    showAppNotice(
      context,
      tone: AppNoticeTone.info,
      title: noticeTitle,
    );
  }
  return true;
}

/// 时光手帐详情页（实时响应数据库变更）：
/// 展示高清预览大卡、备注心愿、独立提醒计划、见面票根墙与快捷操作（海报分享 / 装扮 / 编辑 / 打卡）。
class TimeEntryDetailPage extends ConsumerStatefulWidget {
  const TimeEntryDetailPage({
    super.key,
    required this.entryId,
    this.autoOpenMeetingCheckIn = false,
    this.sourceWidgetId,
  });

  final String entryId;
  final bool autoOpenMeetingCheckIn;

  /// 由桌面小组件点击传入的实例 ID：详情页预览舞台据此 100% 同步该桌面组件的当前外观与规格。
  final int? sourceWidgetId;

  @override
  ConsumerState<TimeEntryDetailPage> createState() =>
      _TimeEntryDetailPageState();
}

class _TimeEntryDetailPageState extends ConsumerState<TimeEntryDetailPage> {
  final _mediaStore = MediaStore();
  String? _loadedHash;
  File? _bgFile;
  bool _bgResolved = true;
  bool _handledAutoCheckIn = false;
  bool _hadEntry = false;
  bool _autoPopped = false;
  Map<String, dynamic>? _widgetOverride;
  bool _overrideResolved = true;

  @override
  void initState() {
    super.initState();
    final srcId = widget.sourceWidgetId;
    if (srcId != null && srcId > 0) {
      _overrideResolved = false;
      const WidgetBindingService().getTimeWidgetConfig(srcId).then((cfg) {
        if (mounted && cfg != null) {
          setState(() => _widgetOverride = cfg);
        }
      }).whenComplete(() {
        if (mounted && !_overrideResolved) {
          setState(() => _overrideResolved = true);
        }
      });
    }
  }

  void _ensureBgLoaded(String? hash) {
    if (hash == _loadedHash) return;
    _loadedHash = hash;
    // 切换新 hash 时立刻清空旧图引用，防止新图读盘完成前兜底卡闪出上一张原图
    _bgFile = null;
    if (hash == null || hash.isEmpty) {
      _bgResolved = true;
      return;
    }
    _bgResolved = false;
    _mediaStore.findFileByHash(hash).then((f) {
      if (mounted && _loadedHash == hash) {
        setState(() {
          _bgFile = f;
          _bgResolved = true;
        });
      }
    }).catchError((Object _) {
      if (mounted && _loadedHash == hash) {
        setState(() => _bgResolved = true);
      }
    });
  }

  Future<void> _deleteTicket(
    TimeEntry entry,
    TimeEntryExtras extras,
    MeetingTicketRecord rec,
  ) async {
    final ok = await showPoopConfirmDialog(
      context,
      title: '移除这张票根记录？',
      content: '将删除 ${rec.dateIso} 的重逢票根，不影响其他票根。',
      confirmLabel: '确认删除',
      destructive: true,
    );
    if (ok != true || !mounted) return;
    final nextHist = extras.meetingHistory.where((e) => e.id != rec.id).toList();
    await ref.read(databaseProvider).updateTimeEntryExtras(
          entry.id,
          extras.copyWith(meetingHistory: nextHist),
        );
    if (mounted) {
      showAppNotice(context, tone: AppNoticeTone.success, title: '已删除该票根');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final entries = ref.watch(timeEntriesProvider).value ?? const <TimeEntry>[];
    final entry = entries.where((e) => e.id == widget.entryId).firstOrNull;
    final poopers = ref.watch(allPoopersProvider).value ?? const <Pooper>[];
    final pooperMap = {for (final p in poopers) p.id: p};

    if (entry == null) {
      // 当记录在详情页中被删除时，自动顺滑退回上一页，避免停留在空页面
      if (_hadEntry && !_autoPopped) {
        _autoPopped = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) Navigator.of(context).maybePop();
        });
      }
      return SettingsScaffold(
        title: '时光详情',
        child: Center(
          child: Text('这条记录已不存在', style: TextStyle(color: t.ink3)),
        ),
      );
    }
    _hadEntry = true;

    if (widget.autoOpenMeetingCheckIn &&
        !_handledAutoCheckIn &&
        entry.kind == 'meeting') {
      _handledAutoCheckIn = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showMeetingCheckInSheet(context, entry);
      });
    }

    final linked = decodeMemberIds(entry.memberIdsJson)
        .map((id) => pooperMap[id])
        .whereType<Pooper>()
        .toList();
    final baseStyle = normalizeTimeWidgetStyle(
      kind: entry.kind,
      style: TimeWidgetStyle.parse(
        entry.widgetStyleJson,
        defaultTemplate: defaultTemplateForKind(
          entry.kind,
          memberCount: linked.length,
        ),
      ),
      memberCount: linked.length,
    );

    // 若是从桌面小组件点进详情页，且实例绑定的是当前记录，则按实例生效配置 100% 同步预览舞台
    final ov = _widgetOverride;
    final ovMatches = ov != null &&
        ((ov['entryId'] as String? ?? '').isEmpty ||
            ov['entryId'] == entry.id);
    final ovTemplate = ovMatches ? (ov['template'] as String?) : null;
    final ovSkinId = ovMatches ? (ov['skinId'] as String?) : null;
    final ovFormat = ovMatches ? (ov['displayFormat'] as String?) : null;
    final ovTargetDays = ovMatches
        ? ((ov['targetDays'] as num?)?.toInt() ?? 0)
        : 0;
    final ovSizeMode = ovMatches ? (ov['sizeMode'] as String?) : null;
    final ovShowConfigBtn = ovMatches ? (ov['showConfigButton'] as bool?) : null;

    final effectiveTemplate = (ovTemplate != null &&
            const {'love', 'journal', 'milestone', 'ticket'}.contains(ovTemplate))
        ? ovTemplate
        : baseStyle.template;
    final effectiveStyle = normalizeTimeWidgetStyle(
      kind: entry.kind,
      style: baseStyle.copyWith(
        template: effectiveTemplate,
        skinId: (ovSkinId != null && ovSkinId.isNotEmpty)
            ? ovSkinId
            : baseStyle.skinId,
      ),
      memberCount: linked.length,
    );
    final previewEntry = (ovFormat != null && ovFormat.isNotEmpty)
        ? entry.copyWith(displayFormat: ovFormat)
        : entry;
    final previewSizeMode = ovSizeMode ??
        (effectiveStyle.template != 'journal' ? 'wide' : 'sq');
    final previewIsLarge = previewSizeMode == 'lg';
    final previewIsWide = previewSizeMode == 'wide';
    final previewShowConfigBtn = ovShowConfigBtn ?? false;

    _ensureBgLoaded(effectiveStyle.bgMediaHash);

    final extras = baseStyle.extras;

    return SettingsScaffold(
      title: entry.title,
      actions: [
        // 右上角固定图钉按钮：统一标准 IconButton 触控热区，与右侧编辑按钮严格对齐
        if (entry.isPinned)
          IconButton(
            tooltip: '取消置顶主卡',
            style: IconButton.styleFrom(
              backgroundColor: t.brandSoft,
              side: BorderSide(color: t.brand.withValues(alpha: 0.35)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              minimumSize: const Size(36, 36),
              padding: const EdgeInsets.all(6),
            ),
            icon: Icon(LucideIcons.pin, size: 17, color: t.brandInk),
            onPressed: () => confirmAndUnpinTimeEntry(context, ref, entry),
          )
        else
          IconButton(
            tooltip: '置顶为主卡',
            icon: Icon(LucideIcons.pin, size: 18, color: t.ink2),
            onPressed: () async {
              unawaited(HapticFeedback.selectionClick());
              await ref
                  .read(databaseProvider)
                  .setTimeEntryPinned(entry.id, true);
              if (context.mounted) {
                showAppNotice(
                  context,
                  tone: AppNoticeTone.success,
                  title: '已固定为「时光手帐」主卡',
                );
              }
            },
          ),
        IconButton(
          tooltip: '编辑',
          icon: Icon(LucideIcons.pencil, size: 18, color: t.ink2),
          onPressed: () => showTimeEntryEditorSheet(context, existing: entry),
        ),
      ],
      bottomBar: entry.kind == 'meeting'
          ? () {
              final comp = computeTimeEntry(entry);
              final label = switch (comp.direction) {
                TimeDirection.today => '今天见面啦（第 ${extras.totalMeetingCount + 1} 次重逢）',
                TimeDirection.future when comp.targetDate != null =>
                  '见面打卡 / 改期（第 ${extras.totalMeetingCount + 1} 次）',
                _ => '约下次见面 / 见面打卡',
              };
              final icon = comp.direction == TimeDirection.past
                  ? LucideIcons.calendarHeart
                  : LucideIcons.ticketCheck;
              return FilledButton.icon(
                style: FilledButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  backgroundColor: t.brandFill,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(46),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                icon: Icon(icon, size: 18),
                label: Text(
                  label,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                onPressed: () => showMeetingCheckInSheet(context, entry),
              );
            }()
          : null,
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          entry.kind == 'meeting' ? 20 : 20 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          // ── 预览舞台（从桌面小组件进入时 100% 还原当前实例的外观、规格与三点按钮） ──
          Container(
            clipBehavior: Clip.antiAlias,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: t.line),
              gradient: LinearGradient(
                colors: t.isDark
                    ? const [Color(0xFF1F2B38), Color(0xFF2D2433), Color(0xFF1B2E2B)]
                    : const [Color(0xFFE7EDF5), Color(0xFFF3E6DF), Color(0xFFE4EFE9)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (ovMatches) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: BoxDecoration(
                      color: t.surface.withValues(alpha: 0.78),
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(color: t.line.withValues(alpha: 0.7)),
                    ),
                    child: Text(
                      '当前桌面组件效果',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: t.ink2,
                      ),
                    ),
                  ),
                ],
                Center(
                  child: NativeTimeWidgetPreview(
                    slotKey: 'detail_stage',
                    entry: previewEntry,
                    style: effectiveStyle,
                    linkedPoopers: linked,
                    bgFile: _bgFile,
                    isLarge: previewIsLarge,
                    isWide: previewIsWide,
                    width: previewIsLarge ? 260 : (previewIsWide ? 316 : 168),
                    height: previewIsLarge ? 260 : (previewIsWide ? 152 : 168),
                    targetDaysOverride: ovTargetDays > 0 ? ovTargetDays : null,
                    showConfigButton: previewShowConfigBtn,
                    readyToRender: _overrideResolved &&
                        ((effectiveStyle.skinId != 'photo' &&
                                effectiveStyle.skinId != 'journal_polaroid') ||
                            (effectiveStyle.bgMediaHash == null ||
                                effectiveStyle.bgMediaHash!.isEmpty) ||
                            _bgResolved),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // ── 快捷操作行 ──
          Row(
            children: [
              Expanded(
                child: _QuickActionBtn(
                  icon: LucideIcons.imageDown,
                  label: '生成海报',
                  onTap: () => showTimePosterShareSheet(
                    context,
                    entry: entry,
                    linkedPoopers: linked,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _QuickActionBtn(
                  icon: LucideIcons.layoutGrid,
                  label: '装扮小组件',
                  onTap: () => Navigator.of(context).push(
                    smoothPageRoute(
                      WidgetStudioPage(
                        entry: entry,
                        sourceWidgetId: widget.sourceWidgetId,
                        initialStyleOverride: ovMatches ? effectiveStyle : null,
                        initialSizeMode: ovMatches
                            ? (previewSizeMode == 'lg'
                                ? 'large'
                                : (previewSizeMode == 'sq' ? 'square' : 'wide'))
                            : null,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _QuickActionBtn(
                  icon: LucideIcons.pencilLine,
                  label: '编辑详情',
                  onTap: () => showTimeEntryEditorSheet(context, existing: entry),
                ),
              ),
            ],
          ),

          // ── 重要日子同步追踪的第 N 天里程碑卡（一日多视联动） ──
          if (entry.kind == 'event' && (entry.targetDays ?? 0) > 0) ...[
            const SizedBox(height: 12),
            () {
              final ms = computeMilestoneView(entry);
              final targetDays = ms.nextMilestoneTarget ?? entry.targetDays!;
              final ratio = (ms.progressRatio ?? 0.0).clamp(0.0, 1.0);
              final pct = (ratio * 100).toStringAsFixed(1);
              return _DetailCard(
                title: '第 $targetDays 天里程碑',
                icon: LucideIcons.cake,
                trailing: TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: t.brandInk,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const Icon(LucideIcons.plus, size: 13),
                  label: const Text('添里程碑卡', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                  onPressed: () async {
                    final pin = await const WidgetBindingService()
                        .requestPin('time_milestone', entryId: entry.id);
                    if (!context.mounted) return;
                    showAppNotice(
                      context,
                      tone: pin.supported && pin.requested
                          ? AppNoticeTone.success
                          : AppNoticeTone.info,
                      title: pin.supported && pin.requested
                          ? '已发起添加里程碑进度卡'
                          : '请在桌面小组件列表添加「里程碑进度」',
                      subtitle: pin.brand == 'vivo'
                          ? '若未弹出确认框，请在桌面「原子组件」中手动拖出并绑定本条记录'
                          : null,
                    );
                  },
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '已完成 $pct% · ${ms.directionLabel} ${ms.primaryDays} 天',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: t.brandInk,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        Text(
                          '第 ${ms.elapsedDays ?? 0} / $targetDays 天',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: t.ink3,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: ratio,
                        minHeight: 7,
                        backgroundColor: t.lineSoft,
                        valueColor: AlwaysStoppedAnimation(t.brandFill),
                      ),
                    ),
                    const SizedBox(height: 7),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${entry.anchorDate} 起',
                          style: TextStyle(fontSize: 11.5, color: t.ink3),
                        ),
                        Text(
                          ms.targetDate != null
                              ? '达成日 ${formatIsoDate(ms.targetDate!)}'
                              : '',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: t.ink2,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }(),
          ],

          // ── 备注心愿卡 ──
          if (extras.note.trim().isNotEmpty) ...[
            const SizedBox(height: 16),
            _DetailCard(
              title: '备注与心愿',
              icon: LucideIcons.messageSquareHeart,
              child: Text(
                extras.note.trim(),
                style: TextStyle(fontSize: 13.5, color: t.ink, height: 1.55),
              ),
            ),
          ],

          // ── 本地提醒概览卡 ──
          const SizedBox(height: 12),
          _DetailCard(
            title: '本地提醒计划',
            icon: LucideIcons.bellRing,
            trailing: Text(
              extras.reminderEnabled ? '已开启' : '未开启',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: extras.reminderEnabled ? t.live : t.ink3,
              ),
            ),
            child: extras.reminderEnabled
                ? () {
                    final upcoming = buildUpcomingTimeReminders([entry]);
                    final nextFireText = upcoming.isNotEmpty
                        ? () {
                            final dt = DateTime.fromMillisecondsSinceEpoch(upcoming.first.triggerAtMs);
                            return '${formatIsoDate(dt)} ${formatHm(dt)}';
                          }()
                        : null;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${extras.reminderDays.map((d) => d == 0 ? '当天' : '提前$d天').join('、')} · 每日 ${extras.reminderTime}',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: t.ink),
                        ),
                        if (nextFireText != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            '下次提醒：$nextFireText',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: t.brandInk),
                          ),
                        ],
                        if (extras.reminderMessage.trim().isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            '提醒文案：${extras.reminderMessage.trim()}',
                            style: TextStyle(fontSize: 12, color: t.ink3),
                          ),
                        ],
                      ],
                    );
                  }()
                : Text(
                    '点击右上角「编辑」可独立开启提前天数与提醒时间',
                    style: TextStyle(fontSize: 12.5, color: t.ink3),
                  ),
          ),

          // ── 关联成员 ──
          if (linked.isNotEmpty) ...[
            const SizedBox(height: 12),
            _DetailCard(
              title: '关联成员',
              icon: LucideIcons.users,
              child: Wrap(
                spacing: 8,
                children: [
                  for (final p in linked)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: t.brandSoft,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          PooperAvatar(pooper: p, size: 18),
                          const SizedBox(width: 6),
                          Text(p.name, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: t.brandInk)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],

          // ── 见面票根墙（meeting 模式专属） ──
          if (entry.kind == 'meeting') ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Icon(LucideIcons.ticket, size: 16, color: t.brandInk),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '两人的票根墙（累计 ${extras.totalMeetingCount} 次重逢）',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: t.ink),
                  ),
                ),
                const SizedBox(width: 6),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    minimumSize: Size.zero,
                  ),
                  onPressed: () => showMeetingCheckInSheet(context, entry, backfillMode: true),
                  icon: const Icon(LucideIcons.plus, size: 14),
                  label: const Text('补录过往', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (extras.meetingHistory.isEmpty)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
                decoration: BoxDecoration(
                  color: t.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: t.line),
                ),
                child: Text(
                  extras.meetingBaseCount > 0
                      ? '已记录历史起点 ${extras.meetingBaseCount} 次，下次点「今天见面啦」就会自动珍藏一张票根。'
                      : '还没有归档票根，点击下方「今天见面啦」珍藏你们的重逢瞬间吧。',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: t.ink3, height: 1.5),
                ),
              )
            else
              for (var i = 0; i < extras.meetingHistory.length; i++) ...[
                _MiniHistoryTicketCard(
                  indexLabel: '第 ${extras.totalMeetingCount - i} 次',
                  record: extras.meetingHistory[i],
                  skinId: effectiveStyle.skinId,
                  onDelete: () => _deleteTicket(entry, extras, extras.meetingHistory[i]),
                ),
                const SizedBox(height: 8),
              ],
          ],
        ],
      ),
    );
  }
}

class _QuickActionBtn extends StatelessWidget {
  const _QuickActionBtn({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Material(
      color: t.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: t.line),
          ),
          child: Column(
            children: [
              Icon(icon, size: 17, color: t.brandInk),
              const SizedBox(height: 4),
              Text(label, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: t.ink)),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailCard extends StatelessWidget {
  const _DetailCard({
    required this.title,
    required this.icon,
    required this.child,
    this.trailing,
  });

  final String title;
  final IconData icon;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: t.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: t.brandInk),
              const SizedBox(width: 6),
              Text(title, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: t.ink2)),
              const Spacer(),
              ?trailing,
            ],
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

class _MiniHistoryTicketCard extends StatelessWidget {
  const _MiniHistoryTicketCard({
    required this.indexLabel,
    required this.record,
    required this.skinId,
    required this.onDelete,
  });

  final String indexLabel;
  final MeetingTicketRecord record;
  final String skinId;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final isModern = skinId == 'ticket_modern';
    final isBoarding = skinId == 'ticket_boarding';
    final bg = isBoarding
        ? const Color(0xFFF2F7FC)
        : (isModern ? const Color(0xFFE6F5FD) : const Color(0xFFFDECEB));
    final border = isBoarding
        ? const Color(0xFFC8D9EB)
        : (isModern ? const Color(0xFF8AC4E0) : const Color(0xFFDFACA6));
    final ink = isBoarding
        ? const Color(0xFF0D2238)
        : (isModern ? const Color(0xFF10283B) : const Color(0xFF3B1815));
    final accent = isBoarding
        ? const Color(0xFF134B84)
        : (isModern ? const Color(0xFF125C94) : const Color(0xFFA82820));
    final route = record.toCity.isNotEmpty
        ? '${record.fromCity} → ${record.toCity}'
        : (record.fromCity.isNotEmpty ? record.fromCity : '重逢打卡');

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 11, 8, 11),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(indexLabel, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: accent)),
                    ),
                    const SizedBox(width: 8),
                    Text(record.dateIso, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: ink.withValues(alpha: 0.78))),
                    if (record.trainNo.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Text(record.trainNo, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: accent)),
                    ],
                  ],
                ),
                const SizedBox(height: 5),
                Text(route, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900, color: ink)),
                if (record.memo.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(record.memo, style: TextStyle(fontSize: 11.5, color: ink.withValues(alpha: 0.75))),
                ],
              ],
            ),
          ),
          IconButton(
            tooltip: '删除票根',
            icon: Icon(LucideIcons.trash2, size: 15, color: ink.withValues(alpha: 0.45)),
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}
