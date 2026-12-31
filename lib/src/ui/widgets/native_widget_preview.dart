import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../core/format.dart';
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
  final ymd = formatYmd(dt);
  if (!hourly) return ymd;
  return '$ymd-${pad2(dt.hour)}';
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

  /// 淘汰时顺带驱逐 ImageCache 中对应的 MemoryImage 解码纹理，避免旧位图残留显存。
  static void _evictBytes(Uint8List bytes) {
    try {
      MemoryImage(bytes).evict();
    } catch (_) {
      // 纯 Dart 单测环境无 WidgetsBinding 时静默忽略
    }
  }

  /// 写入缓存并按最久未使用顺序淘汰超出数量或总字节上限的条目。
  static void put(String key, Uint8List bytes) {
    if (bytes.isEmpty || bytes.length > maxTotalBytes) return;
    final old = _entries.remove(key);
    if (old != null) {
      _totalBytes -= old.length;
      if (!identical(old, bytes)) _evictBytes(old);
    }
    _entries[key] = bytes;
    _totalBytes += bytes.length;

    while (_entries.length > maxEntries || _totalBytes > maxTotalBytes) {
      final oldestKey = _entries.keys.first;
      final removed = _entries.remove(oldestKey);
      if (removed != null) {
        _totalBytes -= removed.length;
        _evictBytes(removed);
      }
    }
  }

  /// 清理全部缓存（如单测重置或主动强制刷新）。
  static void clear() {
    for (final bytes in _entries.values) {
      _evictBytes(bytes);
    }
    _entries.clear();
    _totalBytes = 0;
  }

  /// 仅清理噗噗打卡组件预览缓存（保留时光手帐缓存，刷新打卡数据更轻量）。
  static void clearPoopPreviews() {
    final keysToRemove =
        _entries.keys.where((k) => k.startsWith('poop|')).toList();
    for (final k in keysToRemove) {
      final removed = _entries.remove(k);
      if (removed != null) {
        _totalBytes -= removed.length;
        _evictBytes(removed);
      }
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
    this.deferDuringRouteTransition = true,
    this.readyToRender = true,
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

  /// 路由推入动画进行中且未命中 LRU 缓存时，暂缓发起原生渲染以避免与转场动画抢占主线程。
  final bool deferDuringRouteTransition;

  /// 前置异步依赖（如原图本地路径、覆盖配置）是否已就绪；为 `false` 时暂不发起原生请求。
  final bool readyToRender;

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
  /// 最近一次原生返回 null 或抛错的键：同一键不再反复发起无效 IPC，直接回退 Dart 兜底卡。
  String? _failedKey;
  Uint8List? _bytes;
  bool _nativeUnavailable = false;
  String _lastThemeKey = '';
  /// 按文件路径缓存最近一次读取的修改时间，避免每次 didChangeDependencies 都阻塞磁盘 stat。
  String? _cachedStampPath;
  String _cachedStampValue = '';

  // 路由推入动画门控：未命中缓存时等 260ms 进页动画落稳后再发起原生渲染
  Animation<double>? _routeAnim;
  bool _waitingRouteComplete = false;
  bool _deferredForceImmediate = false;
  bool _routeCheckScheduled = false;
  int _routeRecheckCount = 0;
  static const int _maxRouteRecheckFrames = 120;

  bool get _canUseNative {
    if (widget.renderLoader != null) return true;
    return !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  }

  String get _sizeMode =>
      widget.isLarge ? 'lg' : (widget.isWide ? 'wide' : 'sq');

  String _safeFileStamp(File? file) {
    if (file == null) {
      _cachedStampPath = null;
      _cachedStampValue = '';
      return '';
    }
    if (_cachedStampPath == file.path) return _cachedStampValue;
    _cachedStampPath = file.path;
    _cachedStampValue = file.path;
    // 异步刷新文件修改时间，避免在 build/didChangeDependencies 里同步阻塞主线程
    file.lastModified().then((mt) {
      if (!mounted || _cachedStampPath != file.path) return;
      final next = '${file.path}@${mt.millisecondsSinceEpoch}';
      if (next != _cachedStampValue) {
        _cachedStampValue = next;
        _scheduleLoad(context, forceImmediate: true);
      }
    }).catchError((Object _) {});
    return _cachedStampValue;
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
    String hex(Color c) =>
        '#${(c.toARGB32() & 0x00FFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
    final tokMap = {
      'isDark': t.isDark,
      'paper': hex(t.paper),
      'paperDeep': hex(t.paperDeep),
      'surface': hex(t.surface),
      'surface2': hex(t.surface2),
      'ink': hex(t.ink),
      'ink2': hex(t.ink2),
      'ink3': hex(t.ink3),
      'line': hex(t.line),
      'brand': hex(t.brand),
      'brandFill': hex(t.brandFill),
      'brandInk': hex(t.brandInk),
      'brandSoft': hex(t.brandSoft),
      'live': hex(t.live),
      'liveSoft': hex(t.liveSoft),
    };
    return jsonEncode({
      'primaryHex': hex(t.brand),
      'themeMode': t.isDark ? 'dark' : 'light',
      'tokens': tokMap,
      if (t.isDark) 'tokensDark': tokMap else 'tokensLight': tokMap,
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

  bool get _isRouteEntering {
    // push 第 1 帧 Flutter 会将新路由置于 offstage=true，此时 animation 被代理为 kAlwaysCompleteAnimation
    final route = ModalRoute.of(context);
    if (route != null && route.offstage) return true;
    final anim = _routeAnim;
    if (anim == null) return false;
    final status = anim.status;
    return status == AnimationStatus.forward ||
        (status == AnimationStatus.dismissed && anim.value == 0.0);
  }

  /// 若首帧因 route.offstage 挂起，则下一帧重新核查真实动画状态，防止动画未触发或已 completed 时永久等待。
  void _scheduleRouteRecheck() {
    if (_routeCheckScheduled) return;
    _routeCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _routeCheckScheduled = false;
      if (!mounted || !_waitingRouteComplete) return;
      final route = ModalRoute.of(context);
      final status = _routeAnim?.status;
      if (route != null && route.offstage) {
        if (++_routeRecheckCount <= _maxRouteRecheckFrames) {
          _scheduleRouteRecheck();
        } else {
          // 防止后台长期 offstage 路由无限每帧空转
          _waitingRouteComplete = false;
          _routeRecheckCount = 0;
        }
        return;
      }
      _routeRecheckCount = 0;
      if (status == AnimationStatus.completed) {
        final force = _deferredForceImmediate;
        _waitingRouteComplete = false;
        _deferredForceImmediate = false;
        if (widget.readyToRender) {
          _scheduleLoad(
            context,
            forceImmediate: force,
            fromAsyncCallback: true,
          );
        }
      }
    });
  }

  void _bindRouteAnimation(BuildContext context) {
    final nextAnim = ModalRoute.of(context)?.animation;
    if (nextAnim == _routeAnim) return;
    _routeAnim?.removeStatusListener(_onRouteAnimStatus);
    _routeAnim = nextAnim;
    _routeAnim?.addStatusListener(_onRouteAnimStatus);
  }

  void _onRouteAnimStatus(AnimationStatus status) {
    if (!_waitingRouteComplete || !mounted) return;
    if (status == AnimationStatus.reverse ||
        status == AnimationStatus.dismissed) {
      // 用户已发起返回，直接丢弃尚未发出的原生渲染请求
      _waitingRouteComplete = false;
      _deferredForceImmediate = false;
      return;
    }
    if (status == AnimationStatus.completed) {
      final force = _deferredForceImmediate;
      _waitingRouteComplete = false;
      _deferredForceImmediate = false;
      if (widget.readyToRender) {
        _scheduleLoad(
          context,
          forceImmediate: force,
          fromAsyncCallback: true,
        );
      }
    }
  }

  void _scheduleLoad(
    BuildContext context, {
    bool forceImmediate = false,
    bool fromAsyncCallback = false,
  }) {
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
      _waitingRouteComplete = false;
      _loadedKey = null;
      _pendingKey = null;
      _setReady(true);
      return;
    }

    // 前置依赖（如本地原图或小组件覆写配置）尚未就绪时暂不发请求，且不提前标记就绪
    if (!widget.readyToRender) {
      _debounceTimer?.cancel();
      _waitingRouteComplete = false;
      _pendingKey = null;
      _setReady(false);
      return;
    }

    final key = _buildCacheKey(
      effectiveStyle: effectiveStyle,
      themeKey: themeJson,
    );
    if (key == _failedKey) {
      _debounceTimer?.cancel();
      _waitingRouteComplete = false;
      _pendingKey = null;
      _nativeUnavailable = true;
      _setReady(true);
      return;
    }
    if (key == _loadedKey && _bytes != null) {
      _debounceTimer?.cancel();
      _waitingRouteComplete = false;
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

    // 命中 LRU 内存缓存：0ms 同步切换，零 IPC 开销（即使路由仍在推入也直接展示）
    final cached = NativeWidgetPreviewCache.get(key);
    if (cached != null) {
      _debounceTimer?.cancel();
      _waitingRouteComplete = false;
      final mySeq = ++_requestSeq;
      if (fromAsyncCallback) {
        // 异步回调（如路由动画完成）命中缓存时必须触发重建，否则界面会停留在兜底卡
        setState(() {
          _loadedKey = key;
          _pendingKey = null;
          _nativeUnavailable = false;
          _bytes = cached;
        });
      } else {
        _loadedKey = key;
        _pendingKey = null;
        _nativeUnavailable = false;
        _bytes = cached;
      }
      if (widget.readyNotifier != null) {
        _setReady(false);
        _precacheIfNeeded(cached).then((_) {
          if (!mounted || mySeq != _requestSeq) return;
          _setReady(true);
        });
      }
      return;
    }

    // 未命中缓存且当前路由正在推入中（含 push 首帧 offstage / dismissed 态）：先挂起请求
    if (widget.deferDuringRouteTransition && _isRouteEntering) {
      _debounceTimer?.cancel();
      _pendingKey = null;
      _waitingRouteComplete = true;
      _deferredForceImmediate = forceImmediate;
      _setReady(false);
      _scheduleRouteRecheck();
      return;
    }
    _waitingRouteComplete = false;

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
          // 失败时清除旧图引用，切回 Dart 兜底卡展示当前新参数，并记录 _failedKey 避免重复无效 IPC
          setState(() {
            _pendingKey = null;
            _failedKey = key;
            _loadedKey = null;
            _bytes = null;
            _nativeUnavailable = true;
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
          _failedKey = null;
          _nativeUnavailable = false;
        });
        _setReady(true);
      }).catchError((Object _) {
        if (!mounted || mySeq != _requestSeq) return;
        setState(() {
          _pendingKey = null;
          _failedKey = key;
          _loadedKey = null;
          _bytes = null;
          _nativeUnavailable = true;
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
    _bindRouteAnimation(context);
    final nextTheme = _buildThemeJson(context.tokens);
    if (nextTheme != _lastThemeKey) {
      final isThemeSwitch = _lastThemeKey.isNotEmpty;
      _scheduleLoad(context, forceImmediate: isThemeSwitch);
    }
  }

  @override
  void didUpdateWidget(covariant NativeTimeWidgetPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 松手结束滑块拖动（debounce 从非零切回 zero）或前置依赖刚就绪时立刻发精确帧
    final endedDrag =
        oldWidget.debounce > Duration.zero && widget.debounce == Duration.zero;
    final becameReady = !oldWidget.readyToRender && widget.readyToRender;
    _scheduleLoad(context, forceImmediate: endedDrag || becameReady);
  }

  @override
  void dispose() {
    _routeAnim?.removeStatusListener(_onRouteAnimStatus);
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
          isSpecialArtTimeSkin(effectiveStyle.skinId);
      final img = Image.memory(
        bytes,
        width: w,
        height: h,
        fit: BoxFit.contain,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
      );
      if (isTicketOrSpecial) {
        return RepaintBoundary(
          child: SizedBox(width: w, height: h, child: img),
        );
      }
      // 收轻卡片外阴影以降低 Impeller 滚动与退场时的光栅化开销
      return RepaintBoundary(
        child: Container(
          width: w,
          height: h,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: Colors.black.withValues(alpha: 0.06),
              width: 0.5,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.10),
                blurRadius: 8,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: img,
        ),
      );
    }

    return RepaintBoundary(
      child: TimeCardPreview(
        entry: widget.entry,
        style: widget.style,
        linkedPoopers: widget.linkedPoopers,
        isWide: widget.isWide,
        isLarge: widget.isLarge,
        bgFile: widget.bgFile,
        width: w,
        height: h,
        targetDaysOverride: widget.targetDaysOverride,
      ),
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
    this.skinId,
    this.scale = 2.0,
    this.refreshToken = 0,
    this.renderLoader,
    this.clock,
    this.deferDuringRouteTransition = true,
  });

  final String type;
  final double width;
  final double height;
  final String fallbackAsset;
  final String slotKey;
  final String? pooperId;
  /// 可选皮肤 ID（传入后会纳入缓存键并透传原生 `renderPoopWidgetPreview`）。
  final String? skinId;
  final double scale;
  final int refreshToken;
  final PoopPreviewLoader? renderLoader;

  /// 可选时钟注入（默认 `DateTime.now`），便于单测验证跨午夜缓存失效。
  final DateTime Function()? clock;

  /// 路由推入动画进行中且未命中 LRU 缓存时，暂缓发起原生渲染以避免与转场抢帧。
  final bool deferDuringRouteTransition;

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
  /// 最近一次失败的目标键，防止同键反复发起注定失败的原生渲染。
  String? _failedKey;
  Brightness? _lastBrightness;
  int _lastThemeSig = 0;
  Uint8List? _bytes;

  // 路由推入动画门控
  Animation<double>? _routeAnim;
  bool _waitingRouteComplete = false;
  bool _routeCheckScheduled = false;
  int _routeRecheckCount = 0;
  static const int _maxRouteRecheckFrames = 120;

  bool get _isRouteEntering {
    final route = ModalRoute.of(context);
    if (route != null && route.offstage) return true;
    final anim = _routeAnim;
    if (anim == null) return false;
    final status = anim.status;
    return status == AnimationStatus.forward ||
        (status == AnimationStatus.dismissed && anim.value == 0.0);
  }

  void _scheduleRouteRecheck() {
    if (_routeCheckScheduled) return;
    _routeCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _routeCheckScheduled = false;
      if (!mounted || !_waitingRouteComplete) return;
      final route = ModalRoute.of(context);
      final status = _routeAnim?.status;
      if (route != null && route.offstage) {
        if (++_routeRecheckCount <= _maxRouteRecheckFrames) {
          _scheduleRouteRecheck();
        } else {
          _waitingRouteComplete = false;
          _routeRecheckCount = 0;
        }
        return;
      }
      _routeRecheckCount = 0;
      if (status == AnimationStatus.completed) {
        _waitingRouteComplete = false;
        final brightness =
            _lastBrightness ?? MediaQuery.platformBrightnessOf(context);
        _ensureLoaded(brightness, _lastThemeSig, fromAsyncCallback: true);
      }
    });
  }

  void _bindRouteAnimation(BuildContext context) {
    final nextAnim = ModalRoute.of(context)?.animation;
    if (nextAnim == _routeAnim) return;
    _routeAnim?.removeStatusListener(_onRouteAnimStatus);
    _routeAnim = nextAnim;
    _routeAnim?.addStatusListener(_onRouteAnimStatus);
  }

  void _onRouteAnimStatus(AnimationStatus status) {
    if (!_waitingRouteComplete || !mounted) return;
    if (status == AnimationStatus.reverse ||
        status == AnimationStatus.dismissed) {
      _waitingRouteComplete = false;
      return;
    }
    if (status == AnimationStatus.completed) {
      _waitingRouteComplete = false;
      final brightness =
          _lastBrightness ?? MediaQuery.platformBrightnessOf(context);
      _ensureLoaded(brightness, _lastThemeSig, fromAsyncCallback: true);
    }
  }

  bool get _canUseNative {
    if (widget.renderLoader != null) return true;
    return !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  }

  int _themeSignature(PoopTokens t) => Object.hash(
        t.isDark,
        t.brandFill,
        t.paper,
        t.paperDeep,
        t.surface,
      );

  String _buildKey(Brightness brightness, int themeSig) {
    final bucket = _currentTimeBucket(
      hourly: false,
      now: (widget.clock ?? DateTime.now)(),
    );
    return [
      'poop',
      bucket,
      brightness.name,
      themeSig.toRadixString(16),
      widget.type,
      widget.pooperId ?? '',
      widget.skinId ?? '',
      widget.scale.toStringAsFixed(2),
      widget.refreshToken,
    ].join('|');
  }

  void _ensureLoaded(
    Brightness brightness,
    int themeSig, {
    bool fromAsyncCallback = false,
  }) {
    _lastBrightness = brightness;
    _lastThemeSig = themeSig;
    if (!_canUseNative) return;
    final key = _buildKey(brightness, themeSig);
    if (key == _failedKey) return;
    if (key == _loadedKey && _bytes != null) return;
    if (key == _pendingKey) return;

    final cached = NativeWidgetPreviewCache.get(key);
    if (cached != null) {
      _requestSeq++;
      _waitingRouteComplete = false;
      if (fromAsyncCallback) {
        setState(() {
          _loadedKey = key;
          _pendingKey = null;
          _failedKey = null;
          _bytes = cached;
        });
      } else {
        _loadedKey = key;
        _pendingKey = null;
        _failedKey = null;
        _bytes = cached;
      }
      return;
    }

    // 未命中缓存且路由正在推入中（含 push 首帧 offstage / dismissed 态）：先挂起
    if (widget.deferDuringRouteTransition && _isRouteEntering) {
      _pendingKey = null;
      _waitingRouteComplete = true;
      _scheduleRouteRecheck();
      return;
    }
    _waitingRouteComplete = false;

    _pendingKey = key;
    final mySeq = ++_requestSeq;
    final future = widget.renderLoader != null
        ? widget.renderLoader!(
            type: widget.type,
            pooperId: widget.pooperId,
            slotKey: widget.slotKey,
            scale: widget.scale,
          )
        : _binding.renderPoopWidgetPreview(
            type: widget.type,
            pooperId: widget.pooperId,
            skinId: widget.skinId,
            slotKey: widget.slotKey,
            scale: widget.scale,
          );
    future.then((result) {
      if (!mounted || mySeq != _requestSeq) return;
      if (result == null || result.isEmpty) {
        setState(() {
          _pendingKey = null;
          _failedKey = key;
          _loadedKey = null;
          _bytes = null;
        });
        return;
      }
      NativeWidgetPreviewCache.put(key, result);
      setState(() {
        _bytes = result;
        _loadedKey = key;
        _pendingKey = null;
        _failedKey = null;
      });
    }).catchError((Object _) {
      if (!mounted || mySeq != _requestSeq) return;
      setState(() {
        _pendingKey = null;
        _failedKey = key;
        _loadedKey = null;
        _bytes = null;
      });
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bindRouteAnimation(context);
    final brightness = MediaQuery.platformBrightnessOf(context);
    final themeSig = _themeSignature(context.tokens);
    if (brightness != _lastBrightness || themeSig != _lastThemeSig) {
      _ensureLoaded(brightness, themeSig);
    }
  }

  @override
  void didUpdateWidget(covariant NativePoopWidgetPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    final brightness =
        _lastBrightness ?? MediaQuery.platformBrightnessOf(context);
    final themeSig = _lastThemeSig;
    if (oldWidget.type != widget.type ||
        oldWidget.pooperId != widget.pooperId ||
        oldWidget.skinId != widget.skinId ||
        oldWidget.scale != widget.scale ||
        oldWidget.refreshToken != widget.refreshToken ||
        oldWidget.clock != widget.clock) {
      _ensureLoaded(brightness, themeSig);
    }
  }

  @override
  void dispose() {
    _routeAnim?.removeStatusListener(_onRouteAnimStatus);
    _requestSeq++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (_canUseNative && bytes != null) {
      return RepaintBoundary(
        child: Image.memory(
          bytes,
          width: widget.width,
          height: widget.height,
          fit: BoxFit.contain,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
        ),
      );
    }
    return RepaintBoundary(
      child: Image.asset(
        widget.fallbackAsset,
        width: widget.width,
        height: widget.height,
        fit: BoxFit.contain,
      ),
    );
  }
}
