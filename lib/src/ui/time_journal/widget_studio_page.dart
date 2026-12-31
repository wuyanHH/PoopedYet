import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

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
import '../widgets/settings_widgets.dart';
import '../widgets/sheet_shell.dart';
import '../widgets/smooth_page_route.dart';
import '../widgets/widget_bg_cropper_page.dart';
import 'time_poster_share_sheet.dart';

/// 时光主题小组件装扮台（所见即所得 4 模板预览 + 氛围皮肤 + 老式/新式火车票专属主题 + 无损原图背景 + 海报分享）。
class WidgetStudioPage extends ConsumerStatefulWidget {
  const WidgetStudioPage({
    super.key,
    required this.entry,
    this.autoPickPhoto = false,
    this.sourceWidgetId,
    this.initialStyleOverride,
    this.initialSizeMode,
  });

  final TimeEntry entry;

  /// 是否在进入装扮台后立即拉起相册选择原图并进入双尺寸裁剪器。
  final bool autoPickPhoto;

  /// 若是从桌面某个已放置小组件的配置抽屉或详情页跳转进来，保存后自动同步该实例外观。
  final int? sourceWidgetId;

  /// 从桌面小组件实例进入时预填的当前生效样式覆写。
  final TimeWidgetStyle? initialStyleOverride;

  /// 从桌面小组件实例进入时预填的当前尺寸档位（`wide` / `square` / `large`）。
  final String? initialSizeMode;

  @override
  ConsumerState<WidgetStudioPage> createState() => _WidgetStudioPageState();
}

class _WidgetStudioPageState extends ConsumerState<WidgetStudioPage> {
  static const _widgetChannel = MethodChannel('com.poopedyet.app/widget');
  final _mediaStore = MediaStore();

  late TimeWidgetStyle _style;
  /// 进入装扮台或最近一次保存完成后的基线样式，用于判断是否存在未保存改动。
  late TimeWidgetStyle _savedStyle;
  /// 确认保存或放弃后允许放行 PopScope 退出页面。
  bool _allowingPop = false;
  /// 实时预览尺寸档位：`wide` (4×2) | `square` (2×2) | `large` (4×4)
  String _previewSize = 'wide';
  /// 是否在预览舞台右上角叠加真桌面「三点配置按钮」，默认开启以便对齐真实避让空间。
  bool _showDesktopConfigIcon = true;
  /// 连续拖动文字遮罩滑块时开启 80ms 防抖，松手立即发精确帧。
  bool _draggingScrim = false;
  bool _saving = false;
  bool _bgResolved = false;
  File? _bgFile;
  /// 设备 Android API 级别（用于按 `minSdk` 隐藏低版本不支持的动态取色皮肤）。
  int _deviceSdkInt = 0;

  /// 下方配置区的独立滚动控制器（用于在吸顶预览底边平滑挂起滚动阴影）。
  final ScrollController _scrollCtrl = ScrollController();

  /// 下方配置区是否已向下滚动，决定吸顶预览舞台底边是否显现微阴影。
  bool _stageElevated = false;

  bool get _previewWide => _previewSize != 'square';

  static const _templates = <(String id, String name, IconData icon)>[
    ('love', '相恋时光', LucideIcons.heart),
    ('journal', '手帐倒数', LucideIcons.stickyNote),
    ('milestone', '里程碑进度', LucideIcons.cake),
    ('ticket', '见面票根', LucideIcons.trainFront),
  ];

  List<(String id, String name, String desc, List<Color> preview)>
      _specialThemesFor(String template) => [
            for (final s in kAllTimeSkins)
              if (s.scope == 'exclusive' &&
                  s.templates.contains(template) &&
                  (s.minSdk <= 21 || s.minSdk <= _deviceSdkInt))
                (s.id, s.shortLabel, s.desc, [s.previewStart, s.previewEnd]),
          ];

  List<(String id, String name, List<Color> preview)> _skinsByScope(String scope) => [
        for (final s in kAllTimeSkins)
          if (s.scope == scope && (s.minSdk <= 21 || s.minSdk <= _deviceSdkInt))
            (s.id, s.label, [s.previewStart, s.previewEnd]),
      ];

  @override
  void initState() {
    super.initState();
    // 监听下方配置区滚动偏移，仅在跨越阈值时刷新阴影状态，避免每帧触发 setState
    _scrollCtrl.addListener(_handleConfigScroll);
    final memberCount = decodeMemberIds(widget.entry.memberIdsJson).length;
    final rawStyle = widget.initialStyleOverride ??
        TimeWidgetStyle.parse(
          widget.entry.widgetStyleJson,
          defaultTemplate: defaultTemplateForKind(
            widget.entry.kind,
            memberCount: memberCount,
          ),
        );
    _style = normalizeTimeWidgetStyle(
      kind: widget.entry.kind,
      style: rawStyle,
      memberCount: memberCount,
    );
    _savedStyle = _style;
    _previewSize = widget.initialSizeMode ??
        (_style.template == 'journal' ? 'square' : 'wide');
    _loadBgFile();
    _loadDeviceCaps();
    if (widget.autoPickPhoto) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _pickOriginalPhoto();
      });
    }
  }

  void _handleConfigScroll() {
    final next = _scrollCtrl.hasClients && _scrollCtrl.offset > 2.0;
    if (next != _stageElevated && mounted) {
      setState(() => _stageElevated = next);
    }
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_handleConfigScroll);
    _scrollCtrl.dispose();
    super.dispose();
  }

  /// 清除拍立得自定义照片，恢复默认暖霞胶片风景。
  void _clearPolaroidPhoto() {
    HapticFeedback.selectionClick();
    setState(() {
      _style = _style.copyWith(
        clearBgMedia: true,
        clearBgCropRect: true,
        clearBgCropRectSquare: true,
      );
      _bgFile = null;
      _bgResolved = true;
    });
    showAppNotice(
      context,
      tone: AppNoticeTone.info,
      title: '已恢复默认暖霞风景',
      subtitle: '保存装扮后桌面小组件将同步切换',
    );
  }

  Future<void> _loadDeviceCaps() async {
    final caps = await const WidgetBindingService().getDeviceCaps();
    if (!mounted) return;
    setState(() => _deviceSdkInt = caps.sdkInt);
  }

  Future<void> _loadBgFile() async {
    final hash = _style.bgMediaHash;
    if (hash == null || hash.isEmpty) {
      if (mounted) {
        setState(() {
          _bgFile = null;
          _bgResolved = true;
        });
      }
      return;
    }
    try {
      final f = await _mediaStore.findFileByHash(hash);
      if (mounted) {
        setState(() {
          _bgFile = f;
          _bgResolved = true;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _bgResolved = true);
    }
  }

  Future<void> _pickOriginalPhoto() async {
    final picker = ImagePicker();
    XFile? xfile;
    try {
      xfile = await picker.pickImage(source: ImageSource.gallery);
    } catch (e) {
      if (!mounted) return;
      showAppNotice(
        context,
        tone: AppNoticeTone.warning,
        title: '无法打开相册，请检查相册权限',
        subtitle: '$e',
      );
      return;
    }
    if (xfile == null || !mounted) return;
    try {
      final rawBytes = await xfile.readAsBytes();
      final rawExt =
          xfile.name.contains('.') ? xfile.name.split('.').last : 'jpg';
      if (!mounted) return;

      final cropResult = await Navigator.of(context).push<WidgetBgCropResult>(
        smoothPageRoute(
          WidgetBgCropperPage(
            initialImageBytes: rawBytes,
            initialWide: _previewWide,
          ),
          allowSwipeBack: false,
        ),
      );
      if (cropResult == null || !mounted) return;

      final finalBytes = cropResult.replacedBytes ?? rawBytes;
      final finalExt = cropResult.replacedExt ?? rawExt;
      final saved = await _mediaStore.saveOriginalBytes(
        finalBytes,
        ext: finalExt,
      );
      if (!mounted) return;
      setState(() {
        _style = _style.copyWith(
          skinId: _style.skinId == 'journal_polaroid'
              ? 'journal_polaroid'
              : 'photo',
          bgMediaHash: saved.hash,
          bgCropRect: cropResult.wideCropRect,
          bgCropRectSquare: cropResult.squareCropRect,
        );
        _bgFile = saved.file;
        _bgResolved = true;
      });
      showAppNotice(
        context,
        tone: AppNoticeTone.success,
        title: '已载入无损原图并完成双尺寸裁剪',
        subtitle: '保存后将自动同步原图与 4×2 / 2×2 构图给伴侣',
      );
    } catch (e) {
      if (!mounted) return;
      showAppNotice(context, tone: AppNoticeTone.error, title: '$e');
    }
  }

  Future<void> _adjustExistingCrop() async {
    final file = _bgFile;
    if (file == null || !file.existsSync()) {
      await _pickOriginalPhoto();
      return;
    }
    try {
      final rawBytes = await file.readAsBytes();
      if (!mounted) return;
      final cropResult = await Navigator.of(context).push<WidgetBgCropResult>(
        smoothPageRoute(
          WidgetBgCropperPage(
            initialImageBytes: rawBytes,
            initialWideCrop: _style.bgCropRect,
            initialSquareCrop: _style.bgCropRectSquare,
            initialWide: _previewWide,
          ),
          allowSwipeBack: false,
        ),
      );
      if (cropResult == null || !mounted) return;

      if (cropResult.replacedBytes != null) {
        final saved = await _mediaStore.saveOriginalBytes(
          cropResult.replacedBytes!,
          ext: cropResult.replacedExt ?? 'jpg',
        );
        if (!mounted) return;
        setState(() {
          _style = _style.copyWith(
            skinId: _style.skinId == 'journal_polaroid'
                ? 'journal_polaroid'
                : 'photo',
            bgMediaHash: saved.hash,
            bgCropRect: cropResult.wideCropRect,
            bgCropRectSquare: cropResult.squareCropRect,
          );
          _bgFile = saved.file;
          _bgResolved = true;
        });
      } else {
        setState(() {
          _style = _style.copyWith(
            skinId: _style.skinId == 'journal_polaroid'
                ? 'journal_polaroid'
                : 'photo',
            bgCropRect: cropResult.wideCropRect,
            bgCropRectSquare: cropResult.squareCropRect,
          );
        });
      }
    } catch (e) {
      if (!mounted) return;
      showAppNotice(context, tone: AppNoticeTone.error, title: '打开裁剪器失败：$e');
    }
  }

  /// 将来源小组件实例的皮肤覆写清零（跟随条目默认装扮），并同步写入最新模板。
  ///
  /// 返回 `true` 表示同步成功或无需同步，`false` 表示 IPC 失败需提示用户。
  Future<bool> _syncSourceWidgetToFollowPhoto(int widgetId) async {
    try {
      final raw = await _widgetChannel.invokeMethod<String>('listTimeWidgetBindings');
      if (raw == null || raw.isEmpty) return true;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return true;
      for (final item in decoded.whereType<Map>()) {
        if ((item['widgetId'] as num?)?.toInt() != widgetId) continue;
        // 必须回写装扮台当前选中的模板，否则用户换了模板后原生 sanitizeSkin 会判定不兼容并回落
        final slotTemplate = _style.template;
        final displayFormat = (item['displayFormat'] as String?) ?? '';
        final targetDays = (item['targetDays'] as num?)?.toInt() ?? 0;
        final ok = await _widgetChannel.invokeMethod<bool>('setTimeWidgetConfig', {
          'widgetId': widgetId,
          'template': slotTemplate,
          'entryId': widget.entry.id,
          'skinId': '',
          'displayFormat': displayFormat,
          'targetDays': targetDays,
          'configBtnMode': (item['configBtnMode'] as String?) ?? 'follow',
        });
        return ok ?? true;
      }
      return true;
    } catch (e) {
      debugPrint('[WIDGET-STUDIO] 同步来源小组件实例失败: $e');
      return false;
    }
  }

  /// 根据当前预览尺寸将模板映射为精准固定规格的桌面小组件类型（仅 4×2 或 2×2）。
  String _pinTypeForCurrentSize() => switch (_style.template) {
        'love' => _previewWide ? 'time_love' : 'time_love_sq',
        'journal' => _previewWide ? 'time_journal_wide' : 'time_journal',
        'milestone' => _previewWide ? 'time_milestone' : 'time_milestone_sq',
        'ticket' => _previewWide ? 'time_ticket' : 'time_ticket_sq',
        _ => _previewWide ? 'time_journal_wide' : 'time_journal',
      };

  bool get _hasUnsavedChanges => _style.toJsonString() != _savedStyle.toJsonString();

  /// 存在未保存的装扮改动时弹出底部确认抽屉，防止侧滑返回误丢弃配置。
  Future<void> _confirmDiscardOrSave() async {
    final action = await showPoopSheet<String>(
      context,
      builder: (ctx) => SheetShell(
        title: '有未保存的装扮修改',
        subtitle: '离开前是否保存当前调整？',
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              FilledButton(
                style: FilledButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  backgroundColor: ctx.tokens.brandFill,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () => Navigator.of(ctx).pop('save'),
                child: const Text('保存并离开', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  foregroundColor: ctx.tokens.ink2,
                  side: BorderSide(color: ctx.tokens.line),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () => Navigator.of(ctx).pop('discard'),
                child: const Text('放弃修改', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
              const SizedBox(height: 4),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop('stay'),
                child: Text('继续编辑', style: TextStyle(color: ctx.tokens.ink3, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'discard') {
      setState(() => _allowingPop = true);
      Navigator.of(context).pop();
    } else if (action == 'save') {
      final ok = await _saveStyle(pinAfter: false);
      if (ok && mounted) {
        setState(() => _allowingPop = true);
        Navigator.of(context).pop();
      }
    }
  }

  Future<bool> _saveStyle({bool pinAfter = false}) async {
    // 防止同帧双击重复写入
    if (_saving) return false;
    setState(() => _saving = true);
    try {
      final db = ref.read(databaseProvider);
      // 仅更新外观字段，事务内保留最新 extras（同时持久化 skinAutoDark/scrimAuto/seasonalAuto 三开关）
      await db.updateTimeEntryAppearance(widget.entry.id, _style);
      // 写入成功后同步基线样式，退出时不再误弹未保存提示
      if (mounted) _savedStyle = _style;
      // 若用户是从桌面某小组件进入装扮台，保存后同步更新该实例的模板/皮肤覆盖，确保桌面立刻生效
      final srcWidgetId = widget.sourceWidgetId;
      var slotSynced = true;
      if (srcWidgetId != null) {
        slotSynced = await _syncSourceWidgetToFollowPhoto(srcWidgetId);
      }
      if (!mounted) return true;
      if (pinAfter) {
        final raw = await _widgetChannel.invokeMethod<Object?>('requestPinWidget', {
          'type': _pinTypeForCurrentSize(),
          'entryId': widget.entry.id,
        });
        final pin = WidgetPinRequestResult.fromRaw(raw);
        final ok = pin.supported && pin.requested;
        if (!mounted) return true;
        showAppNotice(
          context,
          tone: ok ? AppNoticeTone.success : AppNoticeTone.info,
          title: ok ? '已向桌面发起添加请求' : '装扮已保存，请从桌面小组件列表添加',
          subtitle: ok
              ? (pin.brand == 'vivo'
                  ? '若未弹出确认框，请在桌面「原子组件」里手动拖出「屙了么」'
                  : '若未弹出确认框，请长按桌面空白处从「小组件」选择对应 4×2 或 2×2 规格添加')
              : (pin.brand == 'vivo'
                  ? 'iQOO / vivo 请在桌面「原子组件」里拖出「屙了么 · 时光」'
                  : null),
        );
      } else {
        showAppNotice(
          context,
          tone: slotSynced ? AppNoticeTone.success : AppNoticeTone.warning,
          title: slotSynced ? '装扮已保存' : '装扮已保存，桌面暂未同步',
          subtitle: slotSynced
              ? '已刷新桌面组件，同步后伴侣可见同样效果'
              : '可稍后在桌面小组件管理页手动刷新',
        );
      }
      return true;
    } catch (e) {
      if (mounted) {
        showAppNotice(context, tone: AppNoticeTone.error, title: '操作失败：$e');
      }
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final liveEntry = (ref.watch(timeEntriesProvider).value ?? const <TimeEntry>[])
            .where((e) => e.id == widget.entry.id)
            .firstOrNull ??
        widget.entry;
    final poopers = ref.watch(allPoopersProvider).value ?? const <Pooper>[];
    final pooperMap = {for (final p in poopers) p.id: p};
    final linked = decodeMemberIds(liveEntry.memberIdsJson)
        .map((id) => pooperMap[id])
        .whereType<Pooper>()
        .toList();

    return PopScope(
      canPop: _allowingPop || !_hasUnsavedChanges,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmDiscardOrSave();
      },
      child: SettingsScaffold(
        title: '装扮桌面小组件',
      actions: [
        Tooltip(
          message: _showDesktopConfigIcon
              ? '隐藏桌面右上角三点按钮预览'
              : '显示桌面右上角三点按钮预览',
          child: InkWell(
            key: const Key('studio_config_btn_toggle'),
            borderRadius: BorderRadius.circular(99),
            onTap: () {
              HapticFeedback.selectionClick();
              setState(
                () => _showDesktopConfigIcon = !_showDesktopConfigIcon,
              );
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: _showDesktopConfigIcon
                    ? t.brandSoft
                    : t.surface.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(99),
                border: Border.all(
                  color: _showDesktopConfigIcon ? t.brand : t.line,
                  width: 1,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _showDesktopConfigIcon
                        ? LucideIcons.eye
                        : LucideIcons.eyeOff,
                    size: 12,
                    color: _showDesktopConfigIcon ? t.brandInk : t.ink3,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '桌面三点',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: _showDesktopConfigIcon ? t.brandInk : t.ink3,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
      bottomBar: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                side: BorderSide(color: t.brand),
                foregroundColor: t.brandInk,
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: _saving ? null : () => _saveStyle(pinAfter: false),
              child: const Text('仅保存装扮', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: '分享手帐海报',
            style: IconButton.styleFrom(
              backgroundColor: t.surface,
              side: BorderSide(color: t.line),
              padding: const EdgeInsets.all(12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            icon: Icon(LucideIcons.imageDown, size: 18, color: t.brandInk),
            onPressed: () {
              // 保留库中最新业务字段，同时覆盖当前装扮台未保存的三项外观开关
              final latestExtras =
                  TimeWidgetStyle.parse(liveEntry.widgetStyleJson).extras;
              final mergedStyle = _style.copyWith(
                extras: latestExtras.copyWith(
                  skinAutoDark: _style.extras.skinAutoDark,
                  scrimAuto: _style.extras.scrimAuto,
                  seasonalAuto: _style.extras.seasonalAuto,
                ),
              );
              showTimePosterShareSheet(
                context,
                entry: liveEntry.copyWith(
                  widgetStyleJson: Value(mergedStyle.toJsonString()),
                ),
                linkedPoopers: linked,
              );
            },
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton(
              style: FilledButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                backgroundColor: t.brandFill,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: _saving ? null : () => _saveStyle(pinAfter: true),
              child: const Text('一键添到桌面', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final availH = constraints.maxHeight;
          // 依据当前可用视口高度动态限幅预览区，杜绝小屏/大字号下挤压配置区或发生溢出
          final double stageH = switch (_previewSize) {
            'large' => (availH * 0.34).clamp(112.0, 210.0),
            'square' => (availH * 0.28).clamp(104.0, 144.0),
            _ => (availH * 0.27).clamp(100.0, 138.0),
          };
          final double refW =
              _previewSize == 'large' ? 300 : (_previewSize == 'square' ? 168 : 316);
          final double refH =
              _previewSize == 'large' ? 300 : (_previewSize == 'square' ? 168 : 152);
          final useWallpaperBackdrop =
              _style.skinId == 'glass' || _style.template == 'ticket';

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 一体化通栏固定吸顶预览舞台：向下滚动选皮肤时始终可见，实时反馈变化
              Container(
                key: const Key('studio_sticky_stage'),
                decoration: BoxDecoration(
                  color: t.paperDeep,
                  border: Border(
                    bottom: BorderSide(color: t.line, width: 1),
                  ),
                  boxShadow: _stageElevated
                      ? [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: t.isDark ? 0.28 : 0.08,
                            ),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ]
                      : null,
                ),
                child: Stack(
                  children: [
                    if (useWallpaperBackdrop)
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: t.isDark
                                  ? const [
                                      Color(0xFF1F2B38),
                                      Color(0xFF2D2433),
                                      Color(0xFF1B2E2B),
                                    ]
                                  : const [
                                      Color(0xFFCDE0F0),
                                      Color(0xFFEBD9D3),
                                      Color(0xFFD2E5DC),
                                    ],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            height: stageH,
                            width: double.infinity,
                            child: Center(
                              child: FittedBox(
                                fit: BoxFit.contain,
                                child: NativeTimeWidgetPreview(
                                  slotKey: 'studio_stage',
                                  entry: liveEntry,
                                  style: _style,
                                  linkedPoopers: linked,
                                  bgFile: _bgFile,
                                  isWide: _previewSize != 'square',
                                  isLarge: _previewSize == 'large',
                                  width: refW,
                                  height: refH,
                                  showConfigButton: _showDesktopConfigIcon,
                                  readyToRender: (_style.skinId != 'photo' &&
                                          _style.skinId != 'journal_polaroid') ||
                                      (_style.bgMediaHash == null ||
                                          _style.bgMediaHash!.isEmpty) ||
                                      _bgResolved,
                                  debounce: _draggingScrim
                                      ? const Duration(milliseconds: 80)
                                      : Duration.zero,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          // 单行紧凑控制栏：规格切换胶囊 + 轻量提示图标（收拢原常驻长说明文案）
                          Row(
                            children: [
                              Expanded(
                                child: SettingsSegmented<String>(
                                  expanded: true,
                                  itemHeight: 28.0,
                                  options: const [
                                    ('4×2', 'wide'),
                                    ('2×2', 'square'),
                                    ('4×4', 'large'),
                                  ],
                                  value: _previewSize,
                                  onChanged: (v) =>
                                      setState(() => _previewSize = v),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Tooltip(
                                message: '预览与桌面排版说明',
                                child: InkWell(
                                  key: const Key('studio_preview_info_btn'),
                                  borderRadius: BorderRadius.circular(99),
                                  onTap: () => showAppNotice(
                                    context,
                                    tone: AppNoticeTone.info,
                                    title: _previewSize == 'large'
                                        ? '4×4 大格预览说明'
                                        : '桌面排版说明',
                                    subtitle: _previewSize == 'large'
                                        ? '4×4 仅用于预览大格效果，添加至桌面后拉大即可自动展开'
                                        : '添加至桌面后可自由拖动调整大小，点右上角三个点随时切换风格',
                                  ),
                                  child: Container(
                                    width: 28,
                                    height: 28,
                                    decoration: BoxDecoration(
                                      color: useWallpaperBackdrop && !t.isDark
                                          ? Colors.white.withValues(alpha: 0.65)
                                          : t.surface,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: useWallpaperBackdrop && !t.isDark
                                            ? Colors.black12
                                            : t.line,
                                      ),
                                    ),
                                    child: Icon(
                                      LucideIcons.info,
                                      size: 14,
                                      color: useWallpaperBackdrop && !t.isDark
                                          ? const Color(0xFF3E4D5C)
                                          : t.ink2,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              // 下方独立滚动配置区
              Expanded(
                child: ListView(
                  key: const Key('studio_config_list'),
                  controller: _scrollCtrl,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                  children: [
          Builder(
            builder: (context) {
              final allowedIds = allowedTemplatesForKind(widget.entry.kind);
              final allowedTemplates = _templates
                  .where((tpl) => allowedIds.contains(tpl.$1))
                  .toList();
              if (allowedTemplates.length <= 1) {
                final only = allowedTemplates.first;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('1. 专属主题模板', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: t.ink)),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: t.brandSoft,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: t.brand, width: 1.4),
                      ),
                      child: Row(
                        children: [
                          Icon(only.$3, size: 17, color: t.brandInk),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '当前专属模板：${only.$2}（支持红票 / 蓝票 / 登机牌与通用皮肤）',
                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: t.brandInk),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('1. 选择主题模板', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: t.ink)),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      for (var i = 0; i < allowedTemplates.length; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              final nextTpl = allowedTemplates[i].$1;
                              final nextAllowedSkins = allowedSkinsForTemplate(nextTpl);
                              final nextSkin = nextAllowedSkins.contains(_style.skinId)
                                  ? _style.skinId
                                  : defaultSkinForTemplate(nextTpl);
                              setState(() {
                                _style = _style.copyWith(template: nextTpl, skinId: nextSkin);
                                if (_previewSize != 'large') {
                                  _previewSize = nextTpl == 'journal' ? 'square' : 'wide';
                                }
                              });
                            },
                            child: Container(
                              height: 48,
                              decoration: BoxDecoration(
                                color: _style.template == allowedTemplates[i].$1 ? t.brandSoft : t.surface,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: _style.template == allowedTemplates[i].$1 ? t.brand : t.line,
                                  width: _style.template == allowedTemplates[i].$1 ? 1.5 : 1,
                                ),
                              ),
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      allowedTemplates[i].$3,
                                      size: 15,
                                      color: _style.template == allowedTemplates[i].$1 ? t.brandInk : t.ink2,
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      allowedTemplates[i].$2,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: _style.template == allowedTemplates[i].$1 ? t.brandInk : t.ink,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              );
            },
          ),

          if (_specialThemesFor(_style.template).isNotEmpty) ...[
            const SizedBox(height: 18),
            Text(
              switch (_style.template) {
                'love' => '2. 相恋时光专属主题（兼容 2×2 / 4×2 / 4×4）',
                'journal' => '2. 手帐倒数专属主题（兼容 2×2 / 4×2 / 4×4）',
                'milestone' => '2. 里程碑专属主题（兼容 2×2 / 4×2 / 4×4）',
                'ticket' => '2. 交通票根专属主题（推荐）',
                _ => '2. 专属主题（推荐）',
              },
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: t.ink),
            ),
            const SizedBox(height: 8),
            Builder(
              builder: (_) {
                final specials = _specialThemesFor(_style.template);
                return LayoutBuilder(
                  builder: (_, constraints) {
                    const spacing = 8.0;
                    final cols = constraints.maxWidth >= 460 ? 3 : 2;
                    final itemWidth =
                        (constraints.maxWidth - spacing * (cols - 1)) / cols;
                    return Wrap(
                      spacing: spacing,
                      runSpacing: spacing,
                      children: [
                        for (final sp in specials)
                          SizedBox(
                            width: itemWidth,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setState(
                                  () => _style = _style.copyWith(skinId: sp.$1),
                                );
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: _style.skinId == sp.$1
                                      ? t.brandSoft
                                      : t.surface,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: _style.skinId == sp.$1
                                        ? t.brand
                                        : t.line,
                                    width: _style.skinId == sp.$1 ? 1.5 : 1,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          width: 14,
                                          height: 14,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            gradient:
                                                LinearGradient(colors: sp.$4),
                                            border: Border.all(
                                              color: Colors.black12,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            sp.$2,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w800,
                                              color: _style.skinId == sp.$1
                                                  ? t.brandInk
                                                  : t.ink,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      sp.$3,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        color: t.ink3,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                );
              },
            ),
          ],

          const SizedBox(height: 20),
          Text(
            _specialThemesFor(_style.template).isNotEmpty
                ? '3. 或切换通用氛围皮肤 / 无损原图'
                : '2. 选择氛围皮肤 / 无损原图',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: t.ink),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final skin in _skinsByScope('general'))
                _skinChip(t, skin.$1, skin.$2, skin.$3),
            ],
          ),
          if (_skinsByScope('dynamic').isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              '系统动态取色（Android 12+）',
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: t.ink3),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final skin in _skinsByScope('dynamic'))
                  _skinChip(t, skin.$1, skin.$2, skin.$3),
              ],
            ),
          ],
          if (_skinsByScope('seasonal').isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              '节日与季节限定',
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: t.ink3),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final skin in _skinsByScope('seasonal'))
                  _skinChip(t, skin.$1, skin.$2, skin.$3),
              ],
            ),
          ],
          const SizedBox(height: 16),
          Material(
            color: t.surface,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: t.line),
            ),
            child: Column(
              children: [
                SwitchListTile.adaptive(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                  title: Text(
                    '随深浅模式自动切暗',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: t.ink),
                  ),
                  subtitle: Text(
                    '暗夜下自动切换暖纸 / 玫瑰 / 抹茶 / 磨砂的深色护眼色阶',
                    style: TextStyle(fontSize: 11, color: t.ink3),
                  ),
                  value: _style.extras.skinAutoDark,
                  activeTrackColor: t.brandFill,
                  onChanged: (v) {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _style = _style.copyWith(
                        extras: _style.extras.copyWith(skinAutoDark: v),
                      );
                    });
                  },
                ),
                Divider(height: 1, indent: 14, endIndent: 14, color: t.lineSoft),
                SwitchListTile.adaptive(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                  title: Text(
                    '节日限定自动换肤',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: t.ink),
                  ),
                  subtitle: Text(
                    '春节、中秋、圣诞与樱花季自动叠加限定装扮，过节后恢复原皮肤',
                    style: TextStyle(fontSize: 11, color: t.ink3),
                  ),
                  value: _style.extras.seasonalAuto,
                  activeTrackColor: t.brandFill,
                  onChanged: (v) {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _style = _style.copyWith(
                        extras: _style.extras.copyWith(seasonalAuto: v),
                      );
                    });
                  },
                ),
              ],
            ),
          ),

          if (_style.skinId == 'journal_polaroid') ...[
            const SizedBox(height: 16),
            Container(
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
                      Icon(LucideIcons.camera, size: 15, color: t.brandInk),
                      const SizedBox(width: 6),
                      Text(
                        '拍立得相片',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: t.ink,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (_style.bgMediaHash == null ||
                      _style.bgMediaHash!.isEmpty) ...[
                    Text(
                      '当前使用默认暖霞胶片风景，可选载入自定义照片裁入拍立得相框',
                      style: TextStyle(fontSize: 11.5, color: t.ink3),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _pickOriginalPhoto,
                        icon: const Icon(LucideIcons.imagePlus, size: 15),
                        label: const Text(
                          '载入自定义照片（可选）',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: t.brandInk,
                          side: BorderSide(color: t.brand),
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                  ] else ...[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _adjustExistingCrop,
                          icon: const Icon(LucideIcons.crop, size: 14),
                          label: const Text(
                            '调整裁剪',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: t.brandInk,
                            side: BorderSide(color: t.brand),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _pickOriginalPhoto,
                          icon: const Icon(LucideIcons.image, size: 14),
                          label: const Text(
                            '更换照片',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _clearPolaroidPhoto,
                          icon: const Icon(LucideIcons.rotateCcw, size: 14),
                          label: const Text(
                            '恢复默认风景',
                            style: TextStyle(fontSize: 12),
                          ),
                          style: TextButton.styleFrom(foregroundColor: t.ink2),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '已启用 0 压缩原图云同步',
                      style: TextStyle(fontSize: 11, color: t.live),
                    ),
                  ],
                ],
              ),
            ),
          ] else if (_style.skinId == 'photo') ...[
            const SizedBox(height: 16),
            Material(
              color: t.surface,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: t.line),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('文字可读性暗角', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: t.ink)),
                      Text(
                        _style.extras.scrimAuto
                            ? '自动适配'
                            : '${(_style.scrimOpacity * 100).round()}%',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: t.brandInk,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  SwitchListTile.adaptive(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '按图片亮度自动调节',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: t.ink2),
                    ),
                    value: _style.extras.scrimAuto,
                    activeTrackColor: t.brandFill,
                    onChanged: (v) {
                      HapticFeedback.selectionClick();
                      setState(() {
                        _style = _style.copyWith(
                          extras: _style.extras.copyWith(scrimAuto: v),
                        );
                      });
                    },
                  ),
                  Slider(
                    value: _style.scrimOpacity,
                    min: 0.15,
                    max: 0.80,
                    activeColor: t.brandFill,
                    onChangeStart: (_) => setState(() => _draggingScrim = true),
                    onChanged: (v) => setState(() {
                      _style = _style.copyWith(
                        scrimOpacity: v,
                        extras: _style.extras.scrimAuto
                            ? _style.extras.copyWith(scrimAuto: false)
                            : _style.extras,
                      );
                    }),
                    onChangeEnd: (_) => setState(() => _draggingScrim = false),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _adjustExistingCrop,
                          icon: const Icon(LucideIcons.crop, size: 15),
                          label: const Text(
                            '调整 4×2 / 2×2 裁剪',
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: t.brandInk,
                            side: BorderSide(color: t.brand),
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      TextButton.icon(
                        onPressed: _pickOriginalPhoto,
                        icon: const Icon(LucideIcons.image, size: 14),
                        label: const Text('更换原图', style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text('已启用 0 压缩原图云同步', style: TextStyle(fontSize: 11, color: t.live)),
                ],
              ),
              ),
            ),
          ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
      ),
    );
  }

  Widget _skinChip(PoopTokens t, String id, String name, List<Color> preview) {
    final active = _style.skinId == id;
    return InkWell(
      borderRadius: BorderRadius.circular(99),
      onTap: () {
        if (id == 'photo') {
          if (_bgFile == null || !_bgFile!.existsSync()) {
            _pickOriginalPhoto();
          } else {
            setState(() => _style = _style.copyWith(skinId: 'photo'));
          }
        } else {
          setState(() => _style = _style.copyWith(skinId: id));
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: active ? t.brandSoft : t.surface,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: active ? t.brand : t.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(colors: preview),
                border: Border.all(color: Colors.black12),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              name,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: active ? t.brandInk : t.ink2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
