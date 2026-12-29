import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// 共用无损原图绘制器（支持 90° 整数倍旋转，100% 保持原始长宽比，严禁拉伸变形）。
///
/// 由 [AvatarCropperPage]（头像 1:1 裁剪）与 [WidgetBgCropperPage]（小组件 4×2 / 2×2 双尺寸裁剪）共用。
class CropImageRenderPainter extends CustomPainter {
  const CropImageRenderPainter({
    required this.image,
    required this.quarterTurns,
  });

  final ui.Image image;
  final int quarterTurns;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    if (quarterTurns != 0) {
      canvas.rotate(quarterTurns * (math.pi / 2));
    }
    final rawW = image.width.toDouble();
    final rawH = image.height.toDouble();
    final isOdd = quarterTurns % 2 == 1;
    final drawW = isOdd ? size.height : size.width;
    final drawH = isOdd ? size.width : size.height;

    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, rawW, rawH),
      Rect.fromCenter(center: Offset.zero, width: drawW, height: drawH),
      Paint()..filterQuality = FilterQuality.high,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CropImageRenderPainter oldDelegate) =>
      oldDelegate.image != image || oldDelegate.quarterTurns != quarterTurns;
}

/// 共用暗房遮罩与圆角取景参考框（支持 1:1 正方形与 4×2 / 2:1 等任意矩形比例）。
class CropOverlayPainter extends CustomPainter {
  const CropOverlayPainter({
    required this.cropRect,
    required this.cropRadius,
    this.safeAreas = const [],
  });

  final Rect cropRect;
  final double cropRadius;

  /// 相对于 `cropRect` 归一化 `[l, t, r, b]` 的极淡避让区域列表（仅作视觉辅助，不影响导出）。
  final List<(Rect normRect, String label)> safeAreas;

  @override
  void paint(Canvas canvas, Size size) {
    // 1. 全屏深色遮罩（72% 暗房遮光）
    final backgroundPath = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height));

    // 2. 挖空中间取景视口
    final cutoutPath = Path()
      ..addRRect(
        RRect.fromRectAndRadius(cropRect, Radius.circular(cropRadius)),
      );

    final overlayPath = Path.combine(
      PathOperation.difference,
      backgroundPath,
      cutoutPath,
    );

    final darkPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.72)
      ..style = PaintingStyle.fill;

    canvas.drawPath(overlayPath, darkPaint);

    // 3. 高光白色圆角参考边框
    final borderPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;

    canvas.drawRRect(
      RRect.fromRectAndRadius(cropRect, Radius.circular(cropRadius)),
      borderPaint,
    );

    // 4. 三分九宫格构图辅助线
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.22)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;

    final left = cropRect.left;
    final top = cropRect.top;
    final cellW = cropRect.width / 3;
    final cellH = cropRect.height / 3;
    // 纵向两条
    canvas.drawLine(
      Offset(left + cellW, top),
      Offset(left + cellW, cropRect.bottom),
      gridPaint,
    );
    canvas.drawLine(
      Offset(left + cellW * 2, top),
      Offset(left + cellW * 2, cropRect.bottom),
      gridPaint,
    );
    // 横向两条
    canvas.drawLine(
      Offset(left, top + cellH),
      Offset(cropRect.right, top + cellH),
      gridPaint,
    );
    canvas.drawLine(
      Offset(left, top + cellH * 2),
      Offset(cropRect.right, top + cellH * 2),
      gridPaint,
    );

    // 5. 极淡文字避让参考区（虚线框 + 微小水印文字，零遮挡主体画面）
    if (safeAreas.isNotEmpty) {
      final zoneFill = Paint()
        ..color = Colors.white.withValues(alpha: 0.08)
        ..style = PaintingStyle.fill;
      final zoneBorder = Paint()
        ..color = Colors.white.withValues(alpha: 0.34)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8;
      for (final (norm, label) in safeAreas) {
        final r = Rect.fromLTRB(
          cropRect.left + norm.left * cropRect.width,
          cropRect.top + norm.top * cropRect.height,
          cropRect.left + norm.right * cropRect.width,
          cropRect.top + norm.bottom * cropRect.height,
        );
        final rr = RRect.fromRectAndRadius(r, const Radius.circular(6));
        canvas.drawRRect(rr, zoneFill);
        canvas.drawRRect(rr, zoneBorder);
        if (label.isNotEmpty) {
          final tp = TextPainter(
            text: TextSpan(
              text: label,
              style: TextStyle(
                fontSize: 9.0,
                fontWeight: FontWeight.w600,
                color: Colors.white.withValues(alpha: 0.56),
                letterSpacing: 0.2,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: math.max(24.0, r.width - 6));
          tp.paint(
            canvas,
            Offset(
              r.left + (r.width - tp.width) / 2,
              r.top + (r.height - tp.height) / 2,
            ),
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant CropOverlayPainter oldDelegate) =>
      oldDelegate.cropRect != cropRect ||
      oldDelegate.cropRadius != cropRadius ||
      oldDelegate.safeAreas != safeAreas;
}
