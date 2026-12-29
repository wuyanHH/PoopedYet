import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double _relativeLuminance(Color c) {
  double lin(double ch) =>
      ch <= 0.03928 ? ch / 12.92 : math.pow((ch + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b);
}

double _contrastRatio(Color a, Color b) {
  final la = _relativeLuminance(a);
  final lb = _relativeLuminance(b);
  final hi = math.max(la, lb);
  final lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  test('时光小组件 5 套内置非照片皮肤主文字与强调色满足 WCAG 2.1 AA', () {
    const skins = <String, ({Color bg, Color ink, Color ink2, Color accent})>{
      'paper': (
        bg: Color(0xFFF3E8D8),
        ink: Color(0xFF2E2622),
        ink2: Color(0xFF635447),
        accent: Color(0xFF9A5219),
      ),
      'rose': (
        bg: Color(0xFFF8C9C9),
        ink: Color(0xFF451C24),
        ink2: Color(0xFF733A46),
        accent: Color(0xFF942537),
      ),
      'matcha': (
        bg: Color(0xFFD4E7DA),
        ink: Color(0xFF1E3527),
        ink2: Color(0xFF3E5E49),
        accent: Color(0xFF2E6645),
      ),
      'starry': (
        bg: Color(0xFF2B3B5E),
        ink: Color(0xFFF5F7FC),
        ink2: Color(0xFFC4D1EA),
        accent: Color(0xFFF4BE78),
      ),
      'glass': (
        bg: Color(0xFFF2F5F9),
        ink: Color(0xFF1E242D),
        ink2: Color(0xFF475161),
        accent: Color(0xFF2B5C7B),
      ),
      'ticket_vintage': (
        bg: Color(0xFFF5D5D6),
        ink: Color(0xFF3B1815),
        ink2: Color(0xFF6E332C),
        accent: Color(0xFFA82820),
      ),
      'ticket_modern': (
        bg: Color(0xFFCBE9F8),
        ink: Color(0xFF10283B),
        ink2: Color(0xFF2B4F6B),
        accent: Color(0xFF125C94),
      ),
      'ticket_boarding': (
        bg: Color(0xFFF2F7FC),
        ink: Color(0xFF0D2238),
        ink2: Color(0xFF3D5A78),
        accent: Color(0xFF134B84),
      ),
    };

    for (final entry in skins.entries) {
      final s = entry.value;
      final rInk = _contrastRatio(s.bg, s.ink);
      final rInk2 = _contrastRatio(s.bg, s.ink2);
      final rAccent = _contrastRatio(s.bg, s.accent);
      expect(rInk, greaterThanOrEqualTo(4.5), reason: '${entry.key} ink 对比度不足 ($rInk)');
      expect(rInk2, greaterThanOrEqualTo(4.5), reason: '${entry.key} ink2 对比度不足 ($rInk2)');
      expect(rAccent, greaterThanOrEqualTo(4.5), reason: '${entry.key} accent 对比度不足 ($rAccent)');
    }
  });
}
