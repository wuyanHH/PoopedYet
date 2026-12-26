import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/database.dart';
import '../../data/queries.dart';
import '../../data/record_actions.dart';
import '../../domain/record_state.dart';
import '../../state/data_refresh.dart';
import '../../state/sync_state.dart';
import '../widgets/app_notice.dart';

/// 记录卡片「左滑快捷结束打卡」共用动作（含立即同步、刷新与撤销恢复）。
///
/// 统一供日历页 `DaySection` 与历史时间线 `HistoryPage` 复用，消除两处重复逻辑与行为漂移。
Future<void> quickEndRecordWithUndo({
  required BuildContext context,
  required WidgetRef ref,
  required AppDatabase db,
  required RecordDetail detail,
  bool haptic = false,
}) async {
  if (haptic) unawaited(HapticFeedback.mediumImpact());
  final r = detail.record;
  final endedAt = DateTime.now();
  final container = ProviderScope.containerOf(context, listen: false);
  await db.endPoop(r.id, at: endedAt);
  container.read(autoSyncCoordinatorProvider).requestImmediatePush('完成打卡');
  if (context.mounted) {
    invalidateAllRecordProviders(ref);
    final mins = minutesBetween(r.startedAt, endedAt);
    final durStr = formatDuration(Duration(minutes: mins));
    showUndoSnackBar(
      context,
      tone: AppNoticeTone.success,
      icon: LucideIcons.check,
      title: '${detail.pooper.name} 已结束打卡（结束时间 ${hhmm(endedAt)}）',
      subtitle: '本次打卡历时约 $durStr · 如需恢复可点击撤销',
      onUndo: () async {
        if (haptic) unawaited(HapticFeedback.lightImpact());
        await db.restoreRecord(detail);
        invalidateAllRecordProviders(container, recordId: r.id);
      },
    );
  }
}

/// 记录卡片「左滑删除记录」共用动作（含刷新与撤销恢复）。
///
/// 统一供日历页 `DaySection` 与历史时间线 `HistoryPage` 复用，确保提示文案与状态恢复 100% 一致。
Future<void> deleteRecordWithUndo({
  required BuildContext context,
  required WidgetRef ref,
  required AppDatabase db,
  required RecordDetail detail,
  bool haptic = false,
}) async {
  if (haptic) unawaited(HapticFeedback.heavyImpact());
  final r = detail.record;
  final container = ProviderScope.containerOf(context, listen: false);
  await db.deleteRecord(r.id);
  if (context.mounted) {
    invalidateAllRecordProviders(ref);
    showUndoSnackBar(
      context,
      title: '已删除 ${detail.pooper.name} 的打卡记录',
      subtitle: detail.notes.isNotEmpty
          ? '含 ${detail.notes.length} 条备注 · 点击右侧可撤销'
          : '若为误触，可立即恢复此记录',
      onUndo: () async {
        if (haptic) unawaited(HapticFeedback.lightImpact());
        await db.restoreRecord(detail);
        invalidateAllRecordProviders(container, recordId: r.id);
      },
    );
  }
}
