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
          skinId: 'photo',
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
            skinId: 'photo',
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
            skinId: 'photo',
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

  /// 将来源小组件实例的皮肤覆写清零（跟随条目默认装扮），并同步写入最新模板（A11）。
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

  Future<void> _saveStyle({bool pinAfter = false}) async {
    // 防止同帧双击重复写入
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final db = ref.read(databaseProvider);
      // 仅更新外观字段，事务内保留最新 extras（同时持久化 skinAutoDark/scrimAuto/seasonalAuto 三开关）
      await db.updateTimeEntryAppearance(widget.entry.id, _style);
      // 若用户是从桌面某小组件进入装扮台，保存后同步更新该实例的模板/皮肤覆盖，确保桌面立刻生效
      final srcWidgetId = widget.sourceWidgetId;
      var slotSynced = true;
      if (srcWidgetId != null) {
        slotSynced = await _syncSourceWidgetToFollowPhoto(srcWidgetId);
      }
      if (!mounted) return;
      if (pinAfter) {
        final raw = await _widgetChannel.invokeMethod<Object?>('requestPinWidget', {
          'type': _pinTypeForCurrentSize(),
          'entryId': widget.entry.id,
        });
        final pin = WidgetPinRequestResult.fromRaw(raw);
        final ok = pin.supported && pin.requested;
        if (!mounted) return;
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
    } catch (e) {
      if (mounted) {
        showAppNotice(context, tone: AppNoticeTone.error, title: '操作失败：$e');
      }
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

    return SettingsScaffold(
      title: '装扮桌面小组件',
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
              final latestExtras =
                  TimeWidgetStyle.parse(liveEntry.widgetStyleJson).extras;
              final mergedStyle = _style.copyWith(extras: latestExtras);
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
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
        children: [
          // 实时预览舞台
          Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: t.paperDeep,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: t.line),
            ),
            child: Stack(
              children: [
                if (_style.skinId == 'glass' || _style.template == 'ticket')
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: t.isDark
                              ? const [Color(0xFF1F2B38), Color(0xFF2D2433), Color(0xFF1B2E2B)]
                              : const [Color(0xFFCDE0F0), Color(0xFFEBD9D3), Color(0xFFD2E5DC)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Text(
                            '实时效果预览',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: (_style.skinId == 'glass' || _style.template == 'ticket') && !t.isDark
                                  ? const Color(0xFF2A3642)
                                  : t.ink2,
                            ),
                          ),
                          const Spacer(),
                          InkWell(
                            borderRadius: BorderRadius.circular(99),
                            onTap: () => setState(() => _showDesktopConfigIcon = !_showDesktopConfigIcon),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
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
                                    _showDesktopConfigIcon ? LucideIcons.eye : LucideIcons.eyeOff,
                                    size: 12,
                                    color: _showDesktopConfigIcon ? t.brandInk : t.ink3,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    '桌面三点',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: _showDesktopConfigIcon ? t.brandInk : t.ink3,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Center(
                        child: NativeTimeWidgetPreview(
                          slotKey: 'studio_stage',
                          entry: liveEntry,
                          style: _style,
                          linkedPoopers: linked,
                          bgFile: _bgFile,
                          isWide: _previewSize != 'square',
                          isLarge: _previewSize == 'large',
                          width: _previewSize == 'large'
                              ? 300
                              : (_previewSize == 'square' ? 168 : 316),
                          height: _previewSize == 'large'
                              ? 300
                              : (_previewSize == 'square' ? 168 : 152),
                          showConfigButton: _showDesktopConfigIcon,
                          readyToRender: _style.skinId != 'photo' ||
                              (_style.bgMediaHash == null ||
                                  _style.bgMediaHash!.isEmpty) ||
                              _bgResolved,
                          debounce: _draggingScrim
                              ? const Duration(milliseconds: 80)
                              : Duration.zero,
                        ),
                      ),
                      const SizedBox(height: 14),
                      SettingsSegmented<String>(
                        expanded: true,
                        itemHeight: 30.0,
                        options: const [
                          ('4×2 宽幅', 'wide'),
                          ('2×2 方卡', 'square'),
                          ('4×4 大卡', 'large'),
                        ],
                        value: _previewSize,
                        onChanged: (v) => setState(() => _previewSize = v),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _previewSize == 'large'
                            ? '4×4 仅用于预览大格效果，添加至桌面后拉大即可自动展开'
                            : '添加至桌面后可自由拖动调整大小，点右上角三个点随时切换风格',
                        style: TextStyle(
                          fontSize: 11,
                          color: (_style.skinId == 'glass' || _style.template == 'ticket') && !t.isDark
                              ? const Color(0xFF3E4D5C)
                              : t.ink3,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),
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
          Container(
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: t.line),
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

          if (_style.skinId == 'photo') ...[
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
          ],
        ],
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
