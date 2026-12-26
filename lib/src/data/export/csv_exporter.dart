import 'dart:io';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';

import '../../calendar/calendar_math.dart';
import '../../domain/bristol_scale.dart';
import '../../domain/record_state.dart';
import '../queries.dart';

const _backupChannel = MethodChannel('com.poopedyet.app/backup');

/// 将一组记录导出为标准 UTF-8 BOM CSV 文本。
///
/// 安全与兼容性细节：
/// 1. 头部写入 `\uFEFF` UTF-8 BOM，确保 Excel 直接双击打开中文不乱码；
/// 2. 遵循 RFC 4180 对含逗号、双引号、换行的字段进行双引号转义；
/// 3. 防御 CSV 公式注入：若自由文本以 `=`、`+`、`-`、`@`、`\t`、`\r` 开头，自动前置单引号。
String buildRecordsCsv(List<RecordDetail> records, {DateTime? now}) {
  final effectiveNow = now ?? DateTime.now();
  final dateFmt = DateFormat('yyyy-MM-dd');
  final timeFmt = DateFormat('HH:mm');
  final dateTimeFmt = DateFormat('yyyy-MM-dd HH:mm');

  final buf = StringBuffer()
    ..write('\uFEFF')
    ..writeln('日期,开始时间,结束时间,时长(分),成员,状态,布里斯托分型,备注');

  final sorted = [...records]
    ..sort((a, b) => b.record.startedAt.compareTo(a.record.startedAt));

  for (final detail in sorted) {
    final r = detail.record;
    final state = recordStateOf(r, now: effectiveNow);
    final stateLabel = switch (state) {
      RecordState.done => '已完成',
      RecordState.active => '正在屙',
      RecordState.pending => '待确认',
      RecordState.endUnknown => '未记结束',
    };

    final durStr = (r.endedAt != null &&
            !r.endUnknown &&
            !r.endedAt!.isBefore(r.startedAt))
        ? r.endedAt!.difference(r.startedAt).inMinutes.toString()
        : '';

    final info = bristolInfoOf(r.bristolType);
    final bristolLabel =
        info == null ? '' : '${info.type}型·${info.name}(${info.shortTag})';

    final noteText = detail.notes
        .map((n) => n.content.trim())
        .where((s) => s.isNotEmpty)
        .join(' ; ');

    final endText = r.endedAt == null
        ? ''
        : (isSameDay(r.startedAt, r.endedAt!)
            ? timeFmt.format(r.endedAt!)
            : dateTimeFmt.format(r.endedAt!));

    final cells = <String>[
      dateFmt.format(r.startedAt),
      timeFmt.format(r.startedAt),
      endText,
      durStr,
      detail.pooper.name,
      stateLabel,
      bristolLabel,
      noteText,
    ];

    buf.writeln(cells.map(_escapeCsvCell).join(','));
  }

  return buf.toString();
}

String _escapeCsvCell(String raw) {
  var safe = raw;
  if (safe.isNotEmpty) {
    final first = safe[0];
    if (first == '=' ||
        first == '+' ||
        first == '-' ||
        first == '@' ||
        first == '\t' ||
        first == '\r') {
      safe = "'$safe";
    }
  }
  final needsQuote = safe.contains(',') ||
      safe.contains('"') ||
      safe.contains('\n') ||
      safe.contains('\r');
  if (!needsQuote) return safe;
  return '"${safe.replaceAll('"', '""')}"';
}

/// 将 CSV 写入临时导出目录并调用 Android 原生分享菜单。
Future<File> exportAndShareCsv(
  List<RecordDetail> records, {
  String? scopeLabel,
  DateTime? now,
}) async {
  final csv = buildRecordsCsv(records, now: now);
  final tmpDir = await getTemporaryDirectory();
  final exportDir = Directory('${tmpDir.path}/exports');
  if (!await exportDir.exists()) {
    await exportDir.create(recursive: true);
  } else {
    // 写入前清理超过 1 小时的历史导出临时 CSV，防止缓存目录持续膨胀
    final expireBefore = DateTime.now().subtract(const Duration(hours: 1));
    try {
      await for (final entity in exportDir.list()) {
        if (entity is File && entity.path.endsWith('.csv')) {
          final stat = await entity.stat();
          if (stat.modified.isBefore(expireBefore)) {
            await entity.delete();
          }
        }
      }
    } catch (_) {
      // 忽略清理异常，不影响当前导出流程
    }
  }

  final ts = DateFormat('yyyyMMdd_HHmmss').format(now ?? DateTime.now());
  final file = File('${exportDir.path}/pooped_yet_records_$ts.csv');
  await file.writeAsString(csv, flush: true);

  try {
    await _backupChannel.invokeMethod('shareFile', {
      'filePath': file.path,
      'title': scopeLabel == null || scopeLabel.isEmpty
          ? '导出屙了么记录 (CSV)'
          : '导出$scopeLabel记录 (CSV)',
      'mimeType': 'text/csv',
    });
  } on MissingPluginException {
    // 非 Android 或单测环境下仅保留导出文件，不中断流程
  }

  return file;
}
