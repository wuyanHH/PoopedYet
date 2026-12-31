import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path_provider/path_provider.dart';

import '../../data/database.dart';
import '../../data/media/media_store.dart';
import '../../domain/time_entry_calculator.dart';
import '../../theme/tokens.dart';
import '../widgets/app_notice.dart';
import '../widgets/native_widget_preview.dart';
import '../widgets/sheet_shell.dart';

/// 弹出「卡片手帐风高清海报分享」底部抽屉。
Future<void> showTimePosterShareSheet(
  BuildContext context, {
  required TimeEntry entry,
  required List<Pooper> linkedPoopers,
}) {
  return showPoopSheet<void>(
    context,
    builder: (_) => _TimePosterShareSheet(
      entry: entry,
      linkedPoopers: linkedPoopers,
    ),
  );
}

class _TimePosterShareSheet extends StatefulWidget {
  const _TimePosterShareSheet({
    required this.entry,
    required this.linkedPoopers,
  });

  final TimeEntry entry;
  final List<Pooper> linkedPoopers;

  @override
  State<_TimePosterShareSheet> createState() => _TimePosterShareSheetState();
}

class _TimePosterShareSheetState extends State<_TimePosterShareSheet> {
  static const _backupChannel = MethodChannel('com.poopedyet.app/backup');
  final _boundaryKey = GlobalKey();
  final _mediaStore = MediaStore();
  final _cardReady = ValueNotifier<bool>(false);

  File? _bgFile;
  /// 原图文件解析是否已完成：避免原图尚未读盘完成就抢跑导出丢背景的海报。
  bool _bgResolved = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final style = TimeWidgetStyle.parse(widget.entry.widgetStyleJson);
    final hash = style.bgMediaHash;
    if (hash == null || hash.isEmpty) {
      _bgResolved = true;
    } else {
      _loadBg(hash);
    }
  }

  @override
  void dispose() {
    _cardReady.dispose();
    super.dispose();
  }

  Future<void> _waitForNativeCardReady() async {
    if (_bgResolved && _cardReady.value) return;
    final completer = Completer<void>();
    void onChange() {
      if (_bgResolved && _cardReady.value && !completer.isCompleted) {
        completer.complete();
      }
    }
    _cardReady.addListener(onChange);
    try {
      await completer.future.timeout(const Duration(milliseconds: 2000));
    } catch (_) {
    } finally {
      _cardReady.removeListener(onChange);
    }
  }

  Future<void> _loadBg(String hash) async {
    File? f;
    try {
      f = await _mediaStore.findFileByHash(hash);
    } catch (_) {
    } finally {
      if (mounted) {
        setState(() {
          _bgFile = f;
          _bgResolved = true;
        });
      }
    }
  }

  Future<File?> _renderPosterPng() async {
    // 截图前先等待原生高清卡片就绪并完成当帧绘制，避免秒点保存截出过渡帧
    await _waitForNativeCardReady();
    final bg = _bgFile;
    if (bg != null && mounted) {
      try {
        await precacheImage(
          ResizeImage.resizeIfNeeded(1600, null, FileImage(bg)),
          context,
        );
      } catch (_) {}
    }
    if (mounted) {
      await WidgetsBinding.instance.endOfFrame;
    }
    if (!mounted) return null;
    final boundary = _boundaryKey.currentContext?.findRenderObject()
        as RenderRepaintBoundary?;
    if (boundary == null) return null;
    final image = await boundary.toImage(pixelRatio: 3.0);
    final ByteData? byteData;
    try {
      byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    } finally {
      // 及时释放 3x 离屏 GPU 纹理，避免连续分享或保存到相册时显存堆积
      image.dispose();
    }
    if (byteData == null) return null;
    final dir = await getTemporaryDirectory();
    // 严格按文件名 basename 前缀清理历史临时海报 PNG，防止误删含同子串的其它目录文件
    try {
      await for (final entity in dir.list()) {
        if (entity is File) {
          final name = entity.uri.pathSegments.last;
          if (name.startsWith('time_poster_') && name.endsWith('.png')) {
            await entity.delete();
          }
        }
      }
    } catch (_) {}
    final out = File(
      '${dir.path}/time_poster_${DateTime.now().millisecondsSinceEpoch}.png',
    );
    await out.writeAsBytes(byteData.buffer.asUint8List());
    return out;
  }

  Future<void> _saveToGallery() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final png = await _renderPosterPng();
      if (png == null) throw Exception('海报生成失败');
      final ok = await _backupChannel.invokeMethod<bool>('saveImageToGallery', {
            'path': png.path,
            'displayName': 'time_journal_${DateTime.now().millisecondsSinceEpoch}.png',
          }) ??
          false;
      if (!mounted) return;
      showAppNotice(
        context,
        tone: ok ? AppNoticeTone.success : AppNoticeTone.error,
        title: ok ? '已保存到相册' : '保存相册失败',
      );
    } catch (e) {
      if (mounted) {
        showAppNotice(context, tone: AppNoticeTone.error, title: '保存失败：$e');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sharePoster() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final png = await _renderPosterPng();
      if (png == null) throw Exception('海报生成失败');
      await _backupChannel.invokeMethod('shareFile', {
        'filePath': png.path,
        'title': '分享「${widget.entry.title}」',
        'mimeType': 'image/png',
      });
    } catch (e) {
      if (mounted) {
        showAppNotice(context, tone: AppNoticeTone.error, title: '分享失败：$e');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final rawStyle = TimeWidgetStyle.parse(
      widget.entry.widgetStyleJson,
      defaultTemplate: defaultTemplateForKind(
        widget.entry.kind,
        memberCount: widget.linkedPoopers.length,
      ),
    );
    final style = normalizeTimeWidgetStyle(
      kind: widget.entry.kind,
      style: rawStyle,
      memberCount: widget.linkedPoopers.length,
    );
    final extras = style.extras;
    final comp = computeTimeEntry(widget.entry);
    final todayIso = formatIsoDate(DateTime.now());
    final badgeText = switch (style.template) {
      'ticket' when extras.totalMeetingCount > 0 =>
        '第 ${extras.totalMeetingCount} 次重逢',
      'milestone' when comp.progressRatio != null =>
        '已完成 ${(comp.progressRatio!.clamp(0.0, 1.0) * 100).round()}%',
      'love' => '相恋纪念',
      _ => '时光珍藏',
    };
    // 根据当前模板自动生成贴题的轻落款，让分享海报更像完整的纪念卡
    final footerText = switch (style.template) {
      'love' => widget.linkedPoopers.length >= 2
          ? '${widget.linkedPoopers[0].name} & ${widget.linkedPoopers[1].name} · 始于 ${widget.entry.anchorDate}'
          : '始于 ${widget.entry.anchorDate} · 时光珍藏',
      'ticket' => (widget.entry.locationNote?.trim().isNotEmpty ?? false)
          ? '${widget.entry.locationNote!.trim()} · 时光珍藏'
          : '时光票根 · 期待重逢',
      'milestone' => comp.targetDate != null
          ? '目标日 ${formatIsoDate(comp.targetDate!)} · 步步成章'
          : '时光手帐 · 步步成章',
      _ => widget.entry.anchorDate.isNotEmpty
          ? '记录于 ${widget.entry.anchorDate} · 时光手帐'
          : '时光手帐 · TIME JOURNAL',
    };

    return SheetShell(
      title: '分享手帐海报',
      scrollable: true,
      bottomBar: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                side: BorderSide(color: t.brand),
                foregroundColor: t.brandInk,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              icon: const Icon(LucideIcons.download, size: 16),
              label: const Text('保存到相册', style: TextStyle(fontWeight: FontWeight.w700)),
              onPressed: _busy ? null : _saveToGallery,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                backgroundColor: t.brandFill,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              icon: const Icon(LucideIcons.share2, size: 16),
              label: Text(_busy ? '生成中…' : '分享给 TA', style: const TextStyle(fontWeight: FontWeight.w700)),
              onPressed: _busy ? null : _sharePoster,
            ),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
        child: Center(
          child: RepaintBoundary(
            key: _boundaryKey,
            child: Container(
              width: 344,
              padding: const EdgeInsets.fromLTRB(18, 22, 18, 18),
              decoration: BoxDecoration(
                color: const Color(0xFFFAF5EC),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFFE6D8C3)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        todayIso,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF8C7A68),
                          letterSpacing: 0.6,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3E2CF),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          badgeText,
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF9A5219),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (!_bgResolved)
                    SizedBox(
                      width: style.template != 'journal' ? 306 : 186,
                      height: style.template != 'journal' ? 147 : 186,
                    )
                  else if (style.skinId == 'glass')
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(28),
                        gradient: const LinearGradient(
                          colors: [Color(0xFFCDE0F0), Color(0xFFEBD9D3), Color(0xFFD2E5DC)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      ),
                      // 海报底纸固定为浅色暖米，因此强制用浅色令牌出图，防止深色模式 + skinAutoDark 配黑底卡片
                      child: Theme(
                        data: ThemeData.light().copyWith(
                          extensions: const [PoopTokens.light],
                        ),
                        child: NativeTimeWidgetPreview(
                          slotKey: 'poster_stage',
                          entry: widget.entry,
                          style: style,
                          linkedPoopers: widget.linkedPoopers,
                          bgFile: _bgFile,
                          isWide: style.template != 'journal',
                          // 宽卡严格对齐原生 316:152 比例，消除 ~1px 阴影细缝
                          width: style.template != 'journal' ? 286 : 176,
                          height: style.template != 'journal' ? 138 : 176,
                          showConfigButton: false,
                          scale: 3.0,
                          deferDuringRouteTransition: false,
                          readyNotifier: _cardReady,
                        ),
                      ),
                    )
                  else
                    Theme(
                      data: ThemeData.light().copyWith(
                        extensions: const [PoopTokens.light],
                      ),
                      child: NativeTimeWidgetPreview(
                        slotKey: 'poster_stage',
                        entry: widget.entry,
                        style: style,
                        linkedPoopers: widget.linkedPoopers,
                        bgFile: _bgFile,
                        isWide: style.template != 'journal',
                        width: style.template != 'journal' ? 306 : 186,
                        height: style.template != 'journal' ? 147 : 186,
                        showConfigButton: false,
                        scale: 3.0,
                        deferDuringRouteTransition: false,
                        readyNotifier: _cardReady,
                      ),
                    ),
                  if (extras.note.trim().isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFEADCC8)),
                      ),
                      child: Text(
                        extras.note.trim(),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF4A3D34),
                          height: 1.5,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  const Divider(height: 1, color: Color(0xFFE6D8C3)),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(LucideIcons.heart, size: 11, color: Color(0xFFA85F29)),
                      const SizedBox(width: 6),
                      Text(
                        footerText,
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF8C7A68),
                          letterSpacing: 1.0,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
