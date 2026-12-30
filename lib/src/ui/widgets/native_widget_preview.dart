import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../data/database.dart';
import '../../domain/time_entry_calculator.dart';
import '../../theme/tokens.dart';
import '../../widget/widget_binding.dart';
import '../../widget/widget_snapshot_service.dart';
import '../time_journal/time_card_preview.dart';

/// 计算用于缓存键的时间桶标识：普通模式精确到日（`YYYY-MM-DD`），
/// `dh`（天+小时）模式精确到小时（`YYYY-MM-DD-HH`），防止跨午夜或整点后误命中旧缓存。
String _currentTimeBucket({required bool hourly, DateTime? now}) {
  final dt = now ?? DateTime.now();
  final y = dt.year.toString().padLeft(4, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  if (!hourly) return '$y-$m-$d';
  final h = dt.hour.toString().padLeft(2, '0');
  return '$y-$m-$d-$h';
}

/// 原生小组件预览图有界 LRU 内存缓存。
///
/// 双重上限控制内存峰值，避免在装扮工坊频繁切皮肤或在管理页浏览多张大卡时 OOM：
/// - 最多缓存 `14` 张；
/// - 总字节上限 `10MB`。
class NativeWidgetPreviewCache {
  NativeWidgetPreviewCache._();

  static const int maxEntries = 14;
  static const int maxTotalBytes = 10 * 1024 * 1024;

  static final LinkedHashMap<String, Uint8List> _entries =
      LinkedHashMap<String, Uint8List>();
  static int _totalBytes = 0;

  @visibleForTesting
  static int get length => _entries.length;

  @visibleForTesting
  static int get totalBytes => _totalBytes;

  /// 读取缓存并刷新其为最近使用项。
  static Uint8List? get(String key) {
    final hit = _entries.remove(key);
    if (hit == null) return null;
    _entries[key] = hit;
    return hit;
  }

  /// 写入缓存并按最久未使用顺序淘汰超出数量或总字节上限的条目。
  static void put(String key, Uint8List bytes) {
    if (bytes.isEmpty || bytes.length > maxTotalBytes) return;
    final old = _entries.remove(key);
    if (old != null) _totalBytes -= old.length;
    _entries[key] = bytes;
    _totalBytes += bytes.length;

    while (_entries.length > maxEntries || _totalBytes > maxTotalBytes) {
      final oldestKey = _entries.keys.first;
      final removed = _entries.remove(oldestKey);
      if (removed != null) _totalBytes -= removed.length;
    }
  }

  /// 清理全部缓存（如单测重置或主动强制刷新）。
  static void clear() {
    _entries.clear();
    _totalBytes = 0;
  }

  /// 仅清理噗噗打卡组件预览缓存（保留时光手帐缓存，刷新打卡数据更轻量）。
  static void clearPoopPreviews() {
    final keysToRemove =
        _entries.keys.where((k) => k.startsWith('poop|')).toList();
    for (final k in keysToRemove) {
      final removed = _entries.remove(k);
      if (removed != null) _totalBytes -= removed.length;
    }
  }
}

/// 时光手帐原生预览加载器函数签名（支持单测注入模拟慢请求/乱序/异常）。
typedef TimePreviewLoader = Future<Uint8List?> Function(
  TimeWidgetPreviewRequest request,
);

/// 噗噗打卡原生预览加载器函数签名。
typedef PoopPreviewLoader = Future<Uint8List?> Function({
  required String type,
  String? pooperId,
  required String slotKey,
  required double scale,
});

/// 与 Android 真实桌面渲染引擎 1:1 同源的时光手帐小组件预览组件。
///
/// 核心保障：
/// 1. 在 Android 真机上通过 [WidgetBindingService.renderTimeWidgetPreview] 调用原生引擎纯内存出图；
/// 2. 请求防抖（[debounce]）+ 递增序号防乱序 + `gaplessPlayback` 保持上一帧防闪白；
/// 3. 非 Android 平台、测试环境或通道返回 `null` 时平滑回退到 [TimeCardPreview]；
/// 4. 通过 [readyNotifier] 向海报导出等调用方通知当前帧是否已就绪。
class NativeTimeWidgetPreview extends StatefulWidget {
  const NativeTimeWidgetPreview({
    super.key,
    required this.entry,
    required this.style,
    required this.linkedPoopers,
    required this.slotKey,
    this.isWide = true,
    this.isLarge = false,
    this.bgFile,
    this.width,
    this.height = 152,
    this.targetDaysOverride,
    this.showConfigButton = true,
    this.scale = 2.0,
    this.debounce = Duration.zero,
    this.readyNotifier,
    this.renderLoader,
    this.clock,
  });

  final TimeEntry entry;
  final TimeWidgetStyle style;
  final List<Pooper> linkedPoopers;
  final String slotKey;
  final bool isWide;
  final bool isLarge;
  final File? bgFile;
  final double? width;
  final double height;
  final int? targetDaysOverride;
  final bool showConfigButton;
  final double scale;
  final Duration debounce;
  final ValueNotifier<bool>? readyNotifier;
  final TimePreviewLoader? renderLoader;

  /// 可选时钟注入（默认 `DateTime.now`），便于单测验证跨午夜 / `dh` 整点缓存失效。
  final DateTime Function()? clock;

  @override
  State<NativeTimeWidgetPreview> createState() =>
      _NativeTimeWidgetPreviewState();
}

class _NativeTimeWidgetPreviewState extends State<NativeTimeWidgetPreview> {
  static const _binding = WidgetBindingService();

  Timer? _debounceTimer;
  int _requestSeq = 0;
  int _readySeq = 0;
  /// 当前 `_bytes` 实际已加载完成的缓存键。
  String? _loadedKey;
  /// 当前正在防抖等待或在途请求的目标缓存键。
  String? _pendingKey;
  Uint8List? _bytes;
  bool _nativeUnavailable = false;
  String _lastThemeKey = '';

  bool get _canUseNative {
    if (widget.renderLoader != null) return true;
    return !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  }

  String get _sizeMode =>
      widget.isLarge ? 'lg' : (widget.isWide ? 'wide' : 'sq');

  String _safeFileStamp(File? file) {
    if (file == null) return '';
    try {
      return '${file.path}@${file.lastModifiedSync().millisecondsSinceEpoch}';
    } catch (_) {
      return file.path;
    }
  }

  String _avatarFingerprint(List<Pooper> poopers) {
    final buf = StringBuffer();
    for (final p in poopers) {
      final blob = p.avatarBlob;
      final len = blob?.length ?? 0;
      final head = len > 0 ? blob!.first : 0;
      final tail = len > 0 ? blob!.last : 0;
      buf.write('${p.id}:${p.name}:${p.iconKey ?? ""}:$len:$head:$tail;');
    }
    return buf.toString();
  }

  String _buildThemeJson(PoopTokens t) {
    final hex =
        '#${(t.brand.toARGB32() & 0x00FFFFFF).toRadixString(16).padLeft(6, '0')}';
    return jsonEncode({
      'primaryHex': hex,
      'themeMode': t.isDark ? 'dark' : 'light',
    });
  }

  String _buildCacheKey({
    required TimeWidgetStyle effectiveStyle,
    required String themeKey,
  }) {
    final e = widget.entry;
    final bucket = _currentTimeBucket(
      hourly: e.displayFormat == 'dh',
      now: (widget.clock ?? DateTime.now)(),
    );
    return [
      'time',
      bucket,
      _sizeMode,
      widget.showConfigButton ? '1' : '0',
      widget.scale.toStringAsFixed(2),
      widget.targetDaysOverride ?? 0,
      themeKey,
      e.id,
      e.title,
      e.kind,
      e.calendarType,
      e.anchorDate,
      e.anchorTime ?? '',
      e.lunarMonth ?? '',
      e.lunarDay ?? '',
      e.lunarIsLeap ? '1' : '0',
      e.repeatRule,
      e.includeStartDay ? '1' : '0',
      e.targetDays ?? '',
      e.autoMilestonesJson,
      e.lastMetDate ?? '',
      e.nextMeetDate ?? '',
      e.locationNote ?? '',
      e.displayFormat,
      effectiveStyle.toJsonString(),
      _safeFileStamp(widget.bgFile),
      _avatarFingerprint(widget.linkedPoopers),
    ].join('|');
  }

  /// 安全更新外部 [readyNotifier]：构建阶段内改用 post-frame 派发，彻底杜绝
  /// `setState() or markNeedsBuild() called during build` 异常。
  void _setReady(bool value) {
    final notifier = widget.readyNotifier;
    if (notifier == null) return;
    final myReadySeq = ++_readySeq;
    final phase = SchedulerBinding.instance.schedulerPhase;
    final inBuildPhase = phase == SchedulerPhase.persistentCallbacks ||
        phase == SchedulerPhase.midFrameMicrotasks;
    if (inBuildPhase) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || myReadySeq != _readySeq) return;
        if (notifier.value != value) notifier.value = value;
      });
    } else {
      if (notifier.value != value) notifier.value = value;
    }
  }

  Future<void> _precacheIfNeeded(Uint8List bytes) async {
    if (!mounted) return;
    // 仅当调用方关心截图就绪时强制预解码进 ImageCache，避免海报截图截出未解码空白帧
    if (widget.readyNotifier == null) return;
    try {
      await precacheImage(MemoryImage(bytes), context);
    } catch (_) {}
  }

  void _scheduleLoad(BuildContext context, {bool forceImmediate = false}) {
    final t = context.tokens;
    final themeJson = _buildThemeJson(t);
    _lastThemeKey = themeJson;
    final effectiveStyle = normalizeTimeWidgetStyle(
      kind: widget.entry.kind,
      style: widget.style,
      memberCount: widget.linkedPoopers.length,
    );

    if (!_canUseNative) {
      _debounceTimer?.cancel();
      _loadedKey = null;
      _pendingKey = null;
      _setReady(true);
      return;
    }

    final key = _buildCacheKey(
      effectiveStyle: effectiveStyle,
      themeKey: themeJson,
    );
    if (key == _loadedKey && _bytes != null) {
      _debounceTimer?.cancel();
      _pendingKey = null;
      _setReady(true);
      return;
    }
    if (key == _pendingKey) {
      final debounceWaiting = _debounceTimer?.isActive ?? false;
      if (!forceImmediate || !debounceWaiting) {
        return;
      }
      // 滑块松手时若同一目标 key 仍在防抖等待，立即取消定时器并抢先发帧
    }

    // 命中 LRU 内存缓存：0ms 同步切换，零 IPC 开销
    final cached = NativeWidgetPreviewCache.get(key);
    if (cached != null) {
      _debounceTimer?.cancel();
      final mySeq = ++_requestSeq;
      _loadedKey = key;
      _pendingKey = null;
      _nativeUnavailable = false;
      _bytes = cached;
      if (widget.readyNotifier != null) {
        _setReady(false);
        _precacheIfNeeded(cached).then((_) {
          if (!mounted || mySeq != _requestSeq) return;
          _setReady(true);
        });
      }
      return;
    }

    _pendingKey = key;
    _nativeUnavailable = false;
    _setReady(false);
    _debounceTimer?.cancel();

    final delay = forceImmediate ? Duration.zero : widget.debounce;
    final mySeq = ++_requestSeq;

    void fire() {
      final entryMap = buildTimeEntryWidgetPayload(
        entry: widget.entry,
        style: effectiveStyle,
        bgLocalPath: widget.bgFile?.path,
      );
      final membersList = [
        for (final p in widget.linkedPoopers) buildPooperWidgetMemberPayload(p),
      ];
      final req = TimeWidgetPreviewRequest(
        slotKey: widget.slotKey,
        entryJson: jsonEncode(entryMap),
        styleJson: effectiveStyle.toJsonString(),
        sizeMode: _sizeMode,
        bgLocalPath: widget.bgFile?.path,
        targetDaysOverride: widget.targetDaysOverride ?? 0,
        showConfigButton: widget.showConfigButton,
        scale: widget.scale,
        familyMembersJson: jsonEncode(membersList),
        appThemeJson: themeJson,
      );
      final loader = widget.renderLoader ?? _binding.renderTimeWidgetPreview;
      loader(req).then((result) async {
        if (!mounted || mySeq != _requestSeq) return;
        if (result == null || result.isEmpty) {
          setState(() {
            _pendingKey = null;
            _nativeUnavailable = _bytes == null;
          });
          _setReady(true);
          return;
        }
        // 海报导出场景先完成 MemoryImage 像素解码再宣告就绪，杜绝截出空白卡片
        await _precacheIfNeeded(result);
        if (!mounted || mySeq != _requestSeq) return;
        NativeWidgetPreviewCache.put(key, result);
        setState(() {
          _bytes = result;
          _loadedKey = key;
          _pendingKey = null;
          _nativeUnavailable = false;
        });
        _setReady(true);
      }).catchError((Object _) {
        if (!mounted || mySeq != _requestSeq) return;
        setState(() {
          _pendingKey = null;
          _nativeUnavailable = _bytes == null;
        });
        _setReady(true);
      });
    }

    if (delay == Duration.zero) {
      fire();
    } else {
      _debounceTimer = Timer(delay, fire);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextTheme = _buildThemeJson(context.tokens);
    if (nextTheme != _lastThemeKey) {
      final isThemeSwitch = _lastThemeKey.isNotEmpty;
      _scheduleLoad(context, forceImmediate: isThemeSwitch);
    }
  }

  @override
  void didUpdateWidget(covariant NativeTimeWidgetPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 松手结束滑块拖动（debounce 从非零切回 zero）时立刻发精确帧
    final endedDrag =
        oldWidget.debounce > Duration.zero && widget.debounce == Duration.zero;
    _scheduleLoad(context, forceImmediate: endedDrag);
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _requestSeq++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final effectiveStyle = normalizeTimeWidgetStyle(
      kind: widget.entry.kind,
      style: widget.style,
      memberCount: widget.linkedPoopers.length,
    );
    final w = widget.width ??
        (widget.isLarge ? 300.0 : (widget.isWide ? 316.0 : 168.0));
    final h = widget.isLarge ? (widget.width ?? 300.0) : widget.height;

    final bytes = _bytes;
    if (_canUseNative && bytes != null && !_nativeUnavailable) {
      final isTicketOrSpecial = effectiveStyle.template == 'ticket' ||
          const {
            'love_letter',
            'love_vinyl',
            'journal_calendar',
            'milestone_odometer',
          }.contains(effectiveStyle.skinId);
      final img = Image.memory(
        bytes,
        width: w,
        height: h,
        fit: BoxFit.contain,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
      );
      if (isTicketOrSpecial) {
        return SizedBox(width: w, height: h, child: img);
      }
      return Container(
        width: w,
        height: h,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.14),
              blurRadius: 16,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: img,
      );
    }

    return TimeCardPreview(
      entry: widget.entry,
      style: widget.style,
      linkedPoopers: widget.linkedPoopers,
      isWide: widget.isWide,
      isLarge: widget.isLarge,
      bgFile: widget.bgFile,
      width: w,
      height: h,
      targetDaysOverride: widget.targetDaysOverride,
    );
  }
}

/// 与 Android 真实桌面渲染引擎 1:1 同源的噗噗打卡小组件预览组件（small / medium / large）。
///
/// 非 Android 平台、测试环境或通道不可用时自动平滑回退到静态资源 [fallbackAsset]。
class NativePoopWidgetPreview extends StatefulWidget {
  const NativePoopWidgetPreview({
    super.key,
    required this.type,
    required this.width,
    required this.height,
    required this.fallbackAsset,
    required this.slotKey,
    this.pooperId,
    this.scale = 2.0,
    this.refreshToken = 0,
    this.renderLoader,
    this.clock,
  });

  final String type;
  final double width;
  final double height;
  final String fallbackAsset;
  final String slotKey;
  final String? pooperId;
  final double scale;
  final int refreshToken;
  final PoopPreviewLoader? renderLoader;

  /// 可选时钟注入（默认 `DateTime.now`），便于单测验证跨午夜缓存失效。
  final DateTime Function()? clock;

  @override
  State<NativePoopWidgetPreview> createState() =>
      _NativePoopWidgetPreviewState();
}

class _NativePoopWidgetPreviewState extends State<NativePoopWidgetPreview> {
  static const _binding = WidgetBindingService();

  int _requestSeq = 0;
  /// 当前 `_bytes` 实际已加载完成的缓存键。
  String? _loadedKey;
  /// 当前正在途请求的目标缓存键。
  String? _pendingKey;
  Brightness? _lastBrightness;
  Uint8List? _bytes;

  bool get _canUseNative {
    if (widget.renderLoader != null) return true;
    return !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  }

  String _buildKey(Brightness brightness) {
    final bucket = _currentTimeBucket(
      hourly: false,
      now: (widget.clock ?? DateTime.now)(),
    );
    return [
      'poop',
      bucket,
      brightness.name,
      widget.type,
      widget.pooperId ?? '',
      widget.scale.toStringAsFixed(2),
      widget.refreshToken,
    ].join('|');
  }

  void _ensureLoaded(Brightness brightness) {
    _lastBrightness = brightness;
    if (!_canUseNative) return;
    final key = _buildKey(brightness);
    if (key == _loadedKey && _bytes != null) return;
    if (key == _pendingKey) return;

    final cached = NativeWidgetPreviewCache.get(key);
    if (cached != null) {
      _requestSeq++;
      _loadedKey = key;
      _pendingKey = null;
      _bytes = cached;
      return;
    }

    _pendingKey = key;
    final mySeq = ++_requestSeq;
    final loader = widget.renderLoader ?? _binding.renderPoopWidgetPreview;
    loader(
      type: widget.type,
      pooperId: widget.pooperId,
      slotKey: widget.slotKey,
      scale: widget.scale,
    ).then((result) {
      if (!mounted || mySeq != _requestSeq) return;
      if (result == null || result.isEmpty) {
        _pendingKey = null;
        return;
      }
      NativeWidgetPreviewCache.put(key, result);
      setState(() {
        _bytes = result;
        _loadedKey = key;
        _pendingKey = null;
      });
    }).catchError((Object _) {
      if (!mounted || mySeq != _requestSeq) return;
      _pendingKey = null;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final brightness = MediaQuery.platformBrightnessOf(context);
    if (brightness != _lastBrightness) {
      _ensureLoaded(brightness);
    }
  }

  @override
  void didUpdateWidget(covariant NativePoopWidgetPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    final brightness =
        _lastBrightness ?? MediaQuery.platformBrightnessOf(context);
    if (oldWidget.type != widget.type ||
        oldWidget.pooperId != widget.pooperId ||
        oldWidget.scale != widget.scale ||
        oldWidget.refreshToken != widget.refreshToken ||
        oldWidget.clock != widget.clock) {
      _ensureLoaded(brightness);
    }
  }

  @override
  void dispose() {
    _requestSeq++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (_canUseNative && bytes != null) {
      return Image.memory(
        bytes,
        width: widget.width,
        height: widget.height,
        fit: BoxFit.contain,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
      );
    }
    return Image.asset(
      widget.fallbackAsset,
      width: widget.width,
      height: widget.height,
      fit: BoxFit.contain,
    );
  }
}
