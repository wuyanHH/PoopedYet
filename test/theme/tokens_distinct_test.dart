import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/theme/tokens.dart';

/// 标准 CIEDE2000 色差计算，用于防止主题主色与功能状态色肉眼撞色。
double _deltaE2000(Color c1, Color c2) {
  List<double> toLab(Color c) {
    double lin(double ch) => ch <= 0.03928
        ? ch / 12.92
        : math.pow((ch + 0.055) / 1.055, 2.4).toDouble();
    final r = lin(c.r);
    final g = lin(c.g);
    final b = lin(c.b);
    final x = (r * 0.4124564 + g * 0.3575761 + b * 0.1804375) / 0.95047;
    final y = (r * 0.2126729 + g * 0.7151522 + b * 0.0721750) / 1.00000;
    final z = (r * 0.0193339 + g * 0.1191920 + b * 0.9503041) / 1.08883;
    double f(double t) =>
        t > 0.008856 ? math.pow(t, 1 / 3).toDouble() : (7.787 * t + 16 / 116);
    return [116 * f(y) - 16, 500 * (f(x) - f(y)), 200 * (f(y) - f(z))];
  }

  final l1 = toLab(c1);
  final l2 = toLab(c2);
  final lum1 = l1[0], a1 = l1[1], b1 = l1[2];
  final lum2 = l2[0], a2 = l2[1], b2 = l2[2];
  final avgL = (lum1 + lum2) / 2.0;
  final c1Val = math.sqrt(a1 * a1 + b1 * b1);
  final c2Val = math.sqrt(a2 * a2 + b2 * b2);
  final avgC = (c1Val + c2Val) / 2.0;
  final gFactor = 0.5 *
      (1 - math.sqrt(math.pow(avgC, 7) / (math.pow(avgC, 7) + math.pow(25, 7))));
  final a1p = a1 * (1 + gFactor);
  final a2p = a2 * (1 + gFactor);
  final c1p = math.sqrt(a1p * a1p + b1 * b1);
  final c2p = math.sqrt(a2p * a2p + b2 * b2);
  final avgCp = (c1p + c2p) / 2.0;

  double hp(double b, double ap) {
    if (b == 0 && ap == 0) return 0;
    final h = math.atan2(b, ap) * 180 / math.pi;
    return h >= 0 ? h : h + 360;
  }

  final h1p = hp(b1, a1p);
  final h2p = hp(b2, a2p);
  double dhp;
  if (c1p * c2p == 0) {
    dhp = 0;
  } else if ((h2p - h1p).abs() <= 180) {
    dhp = h2p - h1p;
  } else if (h2p - h1p > 180) {
    dhp = h2p - h1p - 360;
  } else {
    dhp = h2p - h1p + 360;
  }
  final dLp = lum2 - lum1;
  final dCp = c2p - c1p;
  final dHp = 2 * math.sqrt(c1p * c2p) * math.sin(dhp * math.pi / 360);
  double avgHp;
  if (c1p * c2p == 0) {
    avgHp = h1p + h2p;
  } else if ((h1p - h2p).abs() <= 180) {
    avgHp = (h1p + h2p) / 2;
  } else if (h1p + h2p < 360) {
    avgHp = (h1p + h2p + 360) / 2;
  } else {
    avgHp = (h1p + h2p - 360) / 2;
  }
  final tFactor = 1 -
      0.17 * math.cos((avgHp - 30) * math.pi / 180) +
      0.24 * math.cos((2 * avgHp) * math.pi / 180) +
      0.32 * math.cos((3 * avgHp + 6) * math.pi / 180) -
      0.20 * math.cos((4 * avgHp - 63) * math.pi / 180);
  final dTheta = 30 * math.exp(-math.pow((avgHp - 275) / 25, 2));
  final rc = 2 *
      math.sqrt(math.pow(avgCp, 7) / (math.pow(avgCp, 7) + math.pow(25, 7)));
  final sl = 1 +
      (0.015 * math.pow(avgL - 50, 2)) / math.sqrt(20 + math.pow(avgL - 50, 2));
  final sc = 1 + 0.045 * avgCp;
  final sh = 1 + 0.015 * avgCp * tFactor;
  final rt = -math.sin(2 * dTheta * math.pi / 180) * rc;
  return math.sqrt(
    math.pow(dLp / sl, 2) +
        math.pow(dCp / sc, 2) +
        math.pow(dHp / sh, 2) +
        rt * (dCp / sc) * (dHp / sh),
  );
}

void main() {
  group('主题色与状态色辨识度守卫', () {
    // 已知浅色深海(0x386D8F)与班角标(0x4A7C8C)色差约为 9.0，设定最低门限 8.8
    const minDeltaE = 8.8;

    test('所有主题色 × 全部材质 × 浅/深模式：brandFill 与 live/danger/off/work 不撞色', () {
      for (final color in AppThemeColor.values) {
        for (final material in AppPaperMaterial.values) {
          for (final isDark in [false, true]) {
            if (!isDark && material == AppPaperMaterial.oled) continue;
            final tokens = PoopTokens.create(
              color: color,
              isDark: isDark,
              material: material,
            );
            final modeLabel = '${material.name}/${isDark ? '深色' : '浅色'}';
            final statusMap = <String, Color>{
              'live': tokens.live,
              'danger': tokens.danger,
              'off': tokens.off,
              'work': tokens.work,
            };
            for (final entry in statusMap.entries) {
              final dE = _deltaE2000(tokens.brandFill, entry.value);
              expect(
                dE,
                greaterThanOrEqualTo(minDeltaE),
                reason: '${color.name}($modeLabel) brandFill 与 ${entry.key} '
                    '色差过小 (ΔE2000=${dE.toStringAsFixed(2)} < $minDeltaE)',
              );
            }
          }
        }
      }
    });

    test('所有主题色 × 浅/深模式：白字在 brandFill 上满足 WCAG 4.5:1 且 ink 达标', () {
      for (final color in AppThemeColor.values) {
        for (final isDark in [false, true]) {
          final tokens = PoopTokens.create(color: color, isDark: isDark);
          final modeLabel = isDark ? '深色' : '浅色';
          final whiteOnFill = Wcag.ratio(Colors.white, tokens.brandFill);
          expect(
            whiteOnFill,
            greaterThanOrEqualTo(Wcag.aaText),
            reason: '${color.name}($modeLabel) 白字对 brandFill 只有 '
                '${whiteOnFill.toStringAsFixed(2)}:1',
          );
          final inkOnPaper = Wcag.ratio(tokens.ink, tokens.paper);
          expect(inkOnPaper, greaterThanOrEqualTo(Wcag.aaText));
          final brandInkOnPaper = Wcag.ratio(tokens.brandInk, tokens.paper);
          expect(
            brandInkOnPaper,
            greaterThanOrEqualTo(Wcag.aaText),
            reason: '${color.name}($modeLabel) brandInk 对 paper 只有 '
                '${brandInkOnPaper.toStringAsFixed(2)}:1',
          );
        }
      }
    });
  });
}
