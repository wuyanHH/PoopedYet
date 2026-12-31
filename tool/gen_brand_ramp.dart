import 'dart:math' as math;

/// 由种子色（`#RRGGBB`）自动派生浅色/深色 `brand / brandInk / brandFill / brandSoft` 色阶，
/// 并循环微调明度直至同时满足 WCAG 2.1 AA（白字 ≥ 4.5:1、文字对底 ≥ 4.5:1、装饰 ≥ 3.0:1）。
///
/// 用法：`dart run tool/gen_brand_ramp.dart #B85272`
void main(List<String> args) {
  final seeds = args.isEmpty
      ? ['#B84770', '#4E5866', '#4654A3', '#A84E2C']
      : args;
  for (final seed in seeds) {
    _printRamp(seed);
  }
}

double _lin(double v) {
  final s = v / 255.0;
  return s <= 0.03928 ? s / 12.92 : math.pow((s + 0.055) / 1.055, 2.4).toDouble();
}

double _lum(int hex) =>
    0.2126 * _lin(((hex >> 16) & 255).toDouble()) +
    0.7152 * _lin(((hex >> 8) & 255).toDouble()) +
    0.0722 * _lin((hex & 255).toDouble());

double _ratio(int a, int b) {
  final la = _lum(a);
  final lb = _lum(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

int _hslToHex(double h, double s, double l) {
  final c = (1 - (2 * l - 1).abs()) * s;
  final x = c * (1 - ((h / 60) % 2 - 1).abs());
  final m = l - c / 2;
  double r = 0, g = 0, b = 0;
  if (h < 60) {
    r = c; g = x;
  } else if (h < 120) {
    r = x; g = c;
  } else if (h < 180) {
    g = c; b = x;
  } else if (h < 240) {
    g = x; b = c;
  } else if (h < 300) {
    r = x; b = c;
  } else {
    r = c; b = x;
  }
  final ri = ((r + m) * 255).round().clamp(0, 255);
  final gi = ((g + m) * 255).round().clamp(0, 255);
  final bi = ((b + m) * 255).round().clamp(0, 255);
  return (ri << 16) | (gi << 8) | bi;
}

({double h, double s, double l}) _hexToHsl(int hex) {
  final r = ((hex >> 16) & 255) / 255.0;
  final g = ((hex >> 8) & 255) / 255.0;
  final b = (hex & 255) / 255.0;
  final maxC = math.max(r, math.max(g, b));
  final minC = math.min(r, math.min(g, b));
  final d = maxC - minC;
  final l = (maxC + minC) / 2;
  double h = 0;
  double s = 0;
  if (d > 0) {
    s = d / (1 - (2 * l - 1).abs());
    if (maxC == r) {
      h = 60 * (((g - b) / d) % 6);
    } else if (maxC == g) {
      h = 60 * (((b - r) / d) + 2);
    } else {
      h = 60 * (((r - g) / d) + 4);
    }
    if (h < 0) h += 360;
  }
  return (h: h, s: s, l: l);
}

String _fmt(int hex) =>
    '0xFF${hex.toRadixString(16).toUpperCase().padLeft(6, '0')}';

int _tuneLightness(double h, double s, double startL, bool Function(int) ok, double step) {
  var l = startL;
  for (var i = 0; i < 80; i++) {
    final hex = _hslToHex(h, s, l.clamp(0.05, 0.96));
    if (ok(hex)) return hex;
    l += step;
  }
  return _hslToHex(h, s, startL.clamp(0.05, 0.96));
}

void _printRamp(String seedRaw) {
  final seed = int.parse(seedRaw.replaceFirst('#', ''), radix: 16);
  final hsl = _hexToHsl(seed);
  const paperL = 0.96; // 参考浅底
  const paperD = 0.08;
  const lightPaper = 0xFFFAF5EC;
  const darkPaper = 0xFF191614;

  // 浅色
  final lFill = _tuneLightness(hsl.h, hsl.s, hsl.l, (c) => _ratio(0xFFFFFF, c) >= 4.9, -0.01);
  final lInk = _tuneLightness(hsl.h, (hsl.s * 1.05).clamp(0, 1), hsl.l - 0.06, (c) => _ratio(c, lightPaper) >= 5.2, -0.01);
  final lBrand = _tuneLightness(hsl.h, (hsl.s * 0.92).clamp(0, 1), hsl.l + 0.07, (c) => _ratio(c, lightPaper) >= 3.2 && _ratio(c, lightPaper) < 4.4, 0.01);
  final lSoft = _hslToHex(hsl.h, (hsl.s * 0.65).clamp(0, 0.48), 0.92);

  // 深色
  final dFill = _tuneLightness(hsl.h, (hsl.s * 0.95).clamp(0, 1), hsl.l - 0.02, (c) => _ratio(0xFFFFFF, c) >= 4.9, -0.01);
  final dInk = _tuneLightness(hsl.h, (hsl.s * 0.95).clamp(0, 1), 0.72, (c) => _ratio(c, darkPaper) >= 6.5, 0.01);
  final dBrand = _tuneLightness(hsl.h, (hsl.s * 0.90).clamp(0, 1), 0.62, (c) => _ratio(c, darkPaper) >= 4.8, 0.01);
  final dSoft = _hslToHex(hsl.h, (hsl.s * 0.55).clamp(0, 0.42), 0.16);

  // ignore: avoid_print
  print('=== Seed $seedRaw (h=${hsl.h.toStringAsFixed(0)} s=${hsl.s.toStringAsFixed(2)} l=${hsl.l.toStringAsFixed(2)}, ref=${paperL + paperD}) ===');
  // ignore: avoid_print
  print('  LIGHT: brand=${_fmt(lBrand)} (${_ratio(lBrand, lightPaper).toStringAsFixed(2)}) '
      'ink=${_fmt(lInk)} (${_ratio(lInk, lightPaper).toStringAsFixed(2)} / soft=${_ratio(lInk, lSoft).toStringAsFixed(2)}) '
      'fill=${_fmt(lFill)} (w=${_ratio(0xFFFFFF, lFill).toStringAsFixed(2)}) '
      'soft=${_fmt(lSoft)}');
  // ignore: avoid_print
  print('  DARK:  brand=${_fmt(dBrand)} (${_ratio(dBrand, darkPaper).toStringAsFixed(2)}) '
      'ink=${_fmt(dInk)} (${_ratio(dInk, darkPaper).toStringAsFixed(2)} / soft=${_ratio(dInk, dSoft).toStringAsFixed(2)}) '
      'fill=${_fmt(dFill)} (w=${_ratio(0xFFFFFF, dFill).toStringAsFixed(2)}) '
      'soft=${_fmt(dSoft)}');
}
