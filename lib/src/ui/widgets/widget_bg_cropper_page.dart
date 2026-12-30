import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../theme/tokens.dart';
import 'app_notice.dart';
import 'image_crop_viewport.dart';

/// 小组件原图双尺寸裁剪返回结果（同时保留 4×2 宽卡与 2×2 方卡归一化坐标）。
class WidgetBgCropResult {
  const WidgetBgCropResult({
    required this.wideCropRect,
    required this.squareCropRect,
    this.replacedBytes,
    this.replacedExt,
  });

  /// 4×2 宽卡归一化裁剪矩形 `[left, top, right, bottom]`（取值 `0.0 ~ 1.0`）。
  final List<double> wideCropRect;

  /// 2×2 方卡归一化裁剪矩形 `[left, top, right, bottom]`（取值 `0.0 ~ 1.0`）。
  final List<double> squareCropRect;

  /// 若用户在裁剪页内重新挑选了照片，则附带新照片原始字节。
  final Uint8List? replacedBytes;

  /// 新照片扩展名（如 `jpg` / `png`）。
  final String? replacedExt;
}

/// 桌面小组件原图双尺寸裁剪编辑器（复用 [CropImageRenderPainter] 与 [CropOverlayPainter]）。
///
/// 特点：
/// - 单页内通过分段胶囊无缝切换 **4×2 宽卡**（比例 `316:152`）与 **2×2 方卡**（比例 `1:1`）；
/// - 两套裁剪框独立保存归一化坐标 `[l, t, r, b]`，切换 Tab 零漂移、互不干扰；
/// - 保留 0 压缩原始字节，不破坏画质，供云端同步与 Android 原生按实际尺寸精准裁切。
class WidgetBgCropperPage extends StatefulWidget {
  const WidgetBgCropperPage({
    super.key,
    required this.initialImageBytes,
    this.initialWideCrop,
    this.initialSquareCrop,
    this.initialWide = true,
  });

  final Uint8List initialImageBytes;
  final List<double>? initialWideCrop;
  final List<double>? initialSquareCrop;
  final bool initialWide;

  @override
  State<WidgetBgCropperPage> createState() => _WidgetBgCropperPageState();
}

class _WidgetBgCropperPageState extends State<WidgetBgCropperPage> {
  static const double _wideAspect = 316.0 / 152.0;
  static const double _squareAspect = 1.0;
  static const double _cropRadius = 24.0;

  /// 4×2 与 2×2 各自的文字/控件避让参考区（归一化坐标，仅作视觉构图辅助）。
  static const List<(Rect, String)> _wideSafeAreas = [
    (Rect.fromLTRB(0.04, 0.07, 0.96, 0.24), '上方标题 / 日期胶囊'),
    (Rect.fromLTRB(0.04, 0.30, 0.44, 0.80), '大数字区'),
    (Rect.fromLTRB(0.60, 0.38, 0.96, 0.72), '右侧小卡'),
    (Rect.fromLTRB(0.04, 0.84, 0.96, 0.95), '底部进度 / 说明'),
  ];
  static const List<(Rect, String)> _squareSafeAreas = [
    (Rect.fromLTRB(0.08, 0.08, 0.92, 0.24), '标题 / 头像'),
    (Rect.fromLTRB(0.14, 0.34, 0.86, 0.72), '大数字区'),
    (Rect.fromLTRB(0.10, 0.78, 0.90, 0.92), '底部文案'),
  ];

  /// 独立维护 4×2 与 2×2 两套 `TransformationController`，切换时 0 帧闪烁、零跳动。
  final TransformationController _wideController = TransformationController();
  final TransformationController _squareController = TransformationController();

  TransformationController _controllerFor(bool isWide) =>
      isWide ? _wideController : _squareController;

  ui.Image? _decodedImage;
  String? _loadError;
  bool _loading = true;
  late bool _editingWide;

  Uint8List? _replacedBytes;
  String? _replacedExt;

  late List<double> _wideCropRect;
  late List<double> _squareCropRect;

  // 分别记录两套视口最近一次应用矩阵的尺寸，避免切 Tab 时错用另一尺寸矩阵
  Size? _appliedWideSize;
  Size? _appliedSquareSize;
  BoxConstraints? _lastConstraints;
  double _lastBottomInset = 0.0;

  @override
  void initState() {
    super.initState();
    _editingWide = widget.initialWide;
    _wideCropRect = _validRectOrNull(widget.initialWideCrop) ??
        const [0.0, 0.0, 1.0, 1.0];
    _squareCropRect = _validRectOrNull(widget.initialSquareCrop) ??
        const [0.0, 0.0, 1.0, 1.0];
    _loadImage(
      widget.initialImageBytes,
      resetCrops: widget.initialWideCrop == null &&
          widget.initialSquareCrop == null,
    );
  }

  @override
  void dispose() {
    _wideController.dispose();
    _squareController.dispose();
    _decodedImage?.dispose();
    super.dispose();
  }

  List<double>? _validRectOrNull(List<double>? raw) {
    if (raw == null || raw.length != 4) return null;
    final l = raw[0].clamp(0.0, 0.99);
    final t = raw[1].clamp(0.0, 0.99);
    final r = raw[2].clamp(l + 0.01, 1.0);
    final b = raw[3].clamp(t + 0.01, 1.0);
    return [l, t, r, b];
  }

  double get _imgAspect {
    final img = _decodedImage;
    if (img == null || img.height == 0) return 1.0;
    return img.width / img.height;
  }

  double _targetAspectFor(bool isWide) =>
      isWide ? _wideAspect : _squareAspect;

  /// 计算指定视口尺寸下「恰好铺满不留白边」的原图内容尺寸。
  Size _contentSizeFor(Size cropSize) {
    final cropAspect = cropSize.width / cropSize.height;
    if (_imgAspect >= cropAspect) {
      return Size(cropSize.height * _imgAspect, cropSize.height);
    }
    return Size(cropSize.width, cropSize.width / _imgAspect);
  }

  /// 按指定比例生成原图居中的最大内接归一化裁剪框。
  List<double> _defaultCenterCrop(bool isWide) {
    final targetAspect = _targetAspectFor(isWide);
    final imgAspect = _imgAspect;
    if (imgAspect >= targetAspect) {
      final w = (targetAspect / imgAspect).clamp(0.05, 1.0);
      final l = (1.0 - w) / 2.0;
      return [l, 0.0, l + w, 1.0];
    } else {
      final h = (imgAspect / targetAspect).clamp(0.05, 1.0);
      final t = (1.0 - h) / 2.0;
      return [0.0, t, 1.0, t + h];
    }
  }

  Future<void> _loadImage(
    Uint8List bytes, {
    required bool resetCrops,
  }) async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final image = await decodeImageFromList(bytes);
      if (!mounted) {
        image.dispose();
        return;
      }
      final prev = _decodedImage;
      setState(() {
        _decodedImage = image;
        _loading = false;
        _loadError = null;
        if (resetCrops) {
          _wideCropRect = _defaultCenterCrop(true);
          _squareCropRect = _defaultCenterCrop(false);
        } else {
          if (widget.initialWideCrop == null) {
            _wideCropRect = _defaultCenterCrop(true);
          }
          if (widget.initialSquareCrop == null) {
            _squareCropRect = _defaultCenterCrop(false);
          }
        }
        // 强制下一次布局按新图片尺寸重建两套矩阵
        _appliedWideSize = null;
        _appliedSquareSize = null;
      });
      prev?.dispose();
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = '无法解析该图片，请重新选择 JPG / PNG / WebP 格式照片';
        });
      }
    }
  }

  /// 将指定尺寸的 `TransformationController` 反算为归一化矩形 `[l, t, r, b]`。
  void _syncControllerToRect(bool isWide) {
    final cropSize = isWide ? _appliedWideSize : _appliedSquareSize;
    if (cropSize == null || _decodedImage == null) return;

    final content = _contentSizeFor(cropSize);
    final m = _controllerFor(isWide).value;
    final scale = m.getMaxScaleOnAxis().clamp(1.0, 5.0);
    final tx = m.storage[12];
    final ty = m.storage[13];

    final l = (-tx / (content.width * scale)).clamp(0.0, 0.99);
    final t = (-ty / (content.height * scale)).clamp(0.0, 0.99);
    final r = ((cropSize.width - tx) / (content.width * scale))
        .clamp(l + 0.01, 1.0);
    final b = ((cropSize.height - ty) / (content.height * scale))
        .clamp(t + 0.01, 1.0);

    final rect = [l, t, r, b];
    if (isWide) {
      _wideCropRect = rect;
    } else {
      _squareCropRect = rect;
    }
  }

  /// 根据归一化矩形 `[l, t, r, b]` 在给定视口尺寸下重建对应控制器矩阵。
  void _applyRectToController(
    bool isWide,
    List<double> rect,
    Size cropSize,
  ) {
    final content = _contentSizeFor(cropSize);
    final l = rect[0].clamp(0.0, 0.99);
    final t = rect[1].clamp(0.0, 0.99);
    final r = rect[2].clamp(l + 0.01, 1.0);
    final b = rect[3].clamp(t + 0.01, 1.0);

    final spanW = (r - l) * content.width;
    final spanH = (b - t) * content.height;
    final scale = math
        .max(cropSize.width / spanW, cropSize.height / spanH)
        .clamp(1.0, 5.0)
        .toDouble();
    final centerX = ((l + r) / 2.0) * content.width;
    final centerY = ((t + b) / 2.0) * content.height;

    final minTx = cropSize.width - content.width * scale;
    final minTy = cropSize.height - content.height * scale;
    final tx = (cropSize.width / 2.0 - centerX * scale)
        .clamp(math.min(0.0, minTx), 0.0)
        .toDouble();
    final ty = (cropSize.height / 2.0 - centerY * scale)
        .clamp(math.min(0.0, minTy), 0.0)
        .toDouble();

    _controllerFor(isWide).value = Matrix4.identity()
      ..translateByDouble(tx, ty, 0.0, 1.0)
      ..scaleByDouble(scale, scale, 1.0, 1.0);
    if (isWide) {
      _appliedWideSize = cropSize;
    } else {
      _appliedSquareSize = cropSize;
    }
  }

  void _switchMode(bool nextWide) {
    if (nextWide == _editingWide) return;
    HapticFeedback.selectionClick();
    // 切换前先保存当前模式坐标，并在 build 重建前同步预置目标控制器矩阵，实现 0 帧闪烁
    _syncControllerToRect(_editingWide);
    final lc = _lastConstraints;
    if (lc != null && _decodedImage != null) {
      final targetSize = _computeCropRect(lc, _lastBottomInset, nextWide).size;
      final appliedSize = nextWide ? _appliedWideSize : _appliedSquareSize;
      final needInit = appliedSize == null ||
          (appliedSize.width - targetSize.width).abs() > 0.5 ||
          (appliedSize.height - targetSize.height).abs() > 0.5;
      if (needInit) {
        _applyRectToController(
          nextWide,
          nextWide ? _wideCropRect : _squareCropRect,
          targetSize,
        );
      }
    }
    setState(() {
      _editingWide = nextWide;
    });
  }

  void _resetCurrentCrop() {
    HapticFeedback.lightImpact();
    final cropSize = _editingWide ? _appliedWideSize : _appliedSquareSize;
    final rect = _defaultCenterCrop(_editingWide);
    setState(() {
      if (_editingWide) {
        _wideCropRect = rect;
      } else {
        _squareCropRect = rect;
      }
      if (cropSize != null) {
        _applyRectToController(_editingWide, rect, cropSize);
      }
    });
  }

  Future<void> _pickAnotherPhoto() async {
    try {
      unawaited(HapticFeedback.selectionClick());
      final picker = ImagePicker();
      final xfile = await picker.pickImage(source: ImageSource.gallery);
      if (xfile == null || !mounted) return;
      final bytes = await xfile.readAsBytes();
      final ext = xfile.name.contains('.') ? xfile.name.split('.').last : 'jpg';
      if (!mounted) return;
      _replacedBytes = bytes;
      _replacedExt = ext;
      await _loadImage(bytes, resetCrops: true);
    } catch (e) {
      if (mounted) {
        showAppNotice(
          context,
          tone: AppNoticeTone.error,
          title: '挑选照片失败: $e',
        );
      }
    }
  }

  void _confirmAndPop() {
    if (_decodedImage == null) return;
    HapticFeedback.mediumImpact();
    _syncControllerToRect(_editingWide);
    Navigator.of(context).pop(
      WidgetBgCropResult(
        wideCropRect: List<double>.from(_wideCropRect),
        squareCropRect: List<double>.from(_squareCropRect),
        replacedBytes: _replacedBytes,
        replacedExt: _replacedExt,
      ),
    );
  }

  Rect _computeCropRect(
    BoxConstraints constraints,
    double bottomInset,
    bool isWide,
  ) {
    const topBarReserve = 62.0;
    final bottomReserve = math.min(126.0, constraints.maxHeight * 0.36) + bottomInset;
    final usableW = math.max(120.0, constraints.maxWidth - 40.0);
    final usableH = math.max(
      90.0,
      constraints.maxHeight - topBarReserve - bottomReserve - 16.0,
    );
    final aspect = _targetAspectFor(isWide);

    double cropW = usableW;
    double cropH = cropW / aspect;
    if (cropH > usableH) {
      cropH = usableH;
      cropW = cropH * aspect;
    }
    if (!isWide) {
      final side = math.min(cropW, 300.0);
      cropW = side;
      cropH = side;
    }

    final left = (constraints.maxWidth - cropW) / 2.0;
    final top = topBarReserve + (usableH - cropH) / 2.0;
    return Rect.fromLTWH(left, top, cropW, cropH);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(LucideIcons.x, color: Colors.white, size: 22),
          onPressed: () => Navigator.of(context).pop(null),
          tooltip: '取消',
        ),
        title: const Text(
          '调整原图裁剪区域',
          style: TextStyle(
            fontSize: 16.5,
            fontWeight: FontWeight.w800,
            color: Colors.white,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(LucideIcons.image, color: Colors.white, size: 20),
            onPressed: _loading ? null : _pickAnotherPhoto,
            tooltip: '换一张照片',
          ),
          IconButton(
            icon: const Icon(LucideIcons.refreshCw, color: Colors.white, size: 19),
            onPressed:
                (_loading || _decodedImage == null) ? null : _resetCurrentCrop,
            tooltip: '复位当前尺寸',
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: Colors.white,
              ),
            )
          : _decodedImage == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          LucideIcons.imageOff,
                          size: 40,
                          color: Colors.white.withValues(alpha: 0.72),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          _loadError ?? '图片加载失败，请重新选择',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 18),
                        FilledButton.icon(
                          onPressed: _pickAnotherPhoto,
                          icon: const Icon(LucideIcons.imagePlus, size: 16),
                          label: const Text('重选照片'),
                        ),
                      ],
                    ),
                  ),
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final bottomInset = MediaQuery.paddingOf(context).bottom;
                    _lastConstraints = constraints;
                    _lastBottomInset = bottomInset;
                    final cropRect = _computeCropRect(
                      constraints,
                      bottomInset,
                      _editingWide,
                    );
                    final cropSize = cropRect.size;
                    final activeRect =
                        _editingWide ? _wideCropRect : _squareCropRect;
                    final appliedSize =
                        _editingWide ? _appliedWideSize : _appliedSquareSize;

                    // 独立控制器：新 ValueKey 的 InteractiveViewer 尚未订阅，直接在构建前同步设好矩阵，做到 0 帧跳闪；
                    // 仅当同一模式发生窗口尺寸变更时延后至 postFrameCallback 重建矩阵。
                    final sizeChanged = appliedSize == null ||
                        (cropSize.width - appliedSize.width).abs() > 0.5 ||
                        (cropSize.height - appliedSize.height).abs() > 0.5;
                    if (appliedSize == null) {
                      _applyRectToController(_editingWide, activeRect, cropSize);
                    } else if (sizeChanged) {
                      final targetSize = cropSize;
                      final targetWide = _editingWide;
                      final targetRect = List<double>.from(activeRect);
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (!mounted) return;
                        _applyRectToController(targetWide, targetRect, targetSize);
                      });
                    }

                    final contentSize = _contentSizeFor(cropSize);

                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        // 1. 可缩放/拖动取景视口（4×2 与 2×2 独立控制器）
                        Positioned(
                          left: cropRect.left,
                          top: cropRect.top,
                          width: cropRect.width,
                          height: cropRect.height,
                          child: InteractiveViewer(
                            key: ValueKey('crop_viewer_${_editingWide}_${_decodedImage.hashCode}'),
                            transformationController: _controllerFor(_editingWide),
                            constrained: false,
                            clipBehavior: Clip.none,
                            boundaryMargin: EdgeInsets.zero,
                            minScale: 1.0,
                            maxScale: 5.0,
                            child: SizedBox(
                              width: contentSize.width,
                              height: contentSize.height,
                              child: CustomPaint(
                                size: contentSize,
                                painter: CropImageRenderPainter(
                                  image: _decodedImage!,
                                  quarterTurns: 0,
                                ),
                              ),
                            ),
                          ),
                        ),

                        // 2. 共用暗房遮罩 + 圆角九宫格取景框 + 极淡文字避让参考区
                        IgnorePointer(
                          child: CustomPaint(
                            size: Size.infinite,
                            painter: CropOverlayPainter(
                              cropRect: cropRect,
                              cropRadius: _cropRadius,
                              safeAreas: _editingWide
                                  ? _wideSafeAreas
                                  : _squareSafeAreas,
                            ),
                          ),
                        ),

                        // 3. 顶部双尺寸切换胶囊（分别调整 4×2 与 2×2）
                        Positioned(
                          top: 10,
                          left: 0,
                          right: 0,
                          child: Center(
                            child: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(99),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.18),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _modePill(
                                    label: '4×2 宽卡',
                                    active: _editingWide,
                                    onTap: () => _switchMode(true),
                                  ),
                                  const SizedBox(width: 4),
                                  _modePill(
                                    label: '2×2 方卡',
                                    active: !_editingWide,
                                    onTap: () => _switchMode(false),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),

                        // 4. 底部操作栏
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Container(
                            padding: EdgeInsets.fromLTRB(
                              24,
                              16,
                              24,
                              bottomInset > 0 ? bottomInset + 8.0 : 16.0,
                            ),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.transparent,
                                  Colors.black.withValues(alpha: 0.85),
                                  Colors.black,
                                ],
                              ),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _editingWide
                                      ? '正在调整 4×2 宽卡取景 · 切换上方可分别调整 2×2'
                                      : '正在调整 2×2 方卡取景 · 切换上方可分别调整 4×2',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white.withValues(alpha: 0.72),
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Row(
                                  children: [
                                    Expanded(
                                      flex: 4,
                                      child: OutlinedButton.icon(
                                        onPressed: _pickAnotherPhoto,
                                        icon: const Icon(
                                          LucideIcons.imagePlus,
                                          size: 16,
                                        ),
                                        label: const Text('重选照片'),
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: Colors.white,
                                          side: BorderSide(
                                            color: Colors.white
                                                .withValues(alpha: 0.4),
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 13,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              PoopRadii.pill,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      flex: 6,
                                      child: ElevatedButton.icon(
                                        onPressed: _confirmAndPop,
                                        icon: const Icon(
                                          LucideIcons.check,
                                          size: 17,
                                        ),
                                        label: const Text(
                                          '保存 4×2 & 2×2 裁剪',
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: t.brand,
                                          foregroundColor: Colors.white,
                                          elevation: 4,
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 13,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              PoopRadii.pill,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
    );
  }

  Widget _modePill({
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 7),
        decoration: BoxDecoration(
          color: active ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: active ? Colors.black : Colors.white.withValues(alpha: 0.8),
          ),
        ),
      ),
    );
  }
}
