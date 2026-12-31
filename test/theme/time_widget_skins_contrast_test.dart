import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/domain/time_skins.g.dart';
import 'package:pooped_yet/src/theme/tokens.dart';

/// 把前景/半透明底色与不透明壁纸色执行 Porter-Duff SrcOver 合成。
Color _alphaBlend(Color top, Color bottom) {
  final a = top.a;
  final r = top.r * a + bottom.r * (1 - a);
  final g = top.g * a + bottom.g * (1 - a);
  final b = top.b * a + bottom.b * (1 - a);
  return Color.from(alpha: 1.0, red: r, green: g, blue: b);
}

void main() {
  group('时光小组件皮肤全量对比度守卫（单一源 assets/skins/skins.json）', () {
    test('所有静态非照片皮肤：主文 / 次文 / 强调色对渐变两端满足 WCAG AA', () {
      for (final skin in kAllTimeSkins) {
        if (skin.isDynamic || skin.photo) continue;

        final variants = <(String, TimeSkinPalette)>[
          if (skin.lightPalette != null) ('light', skin.lightPalette!),
          if (skin.darkPalette != null) ('dark', skin.darkPalette!),
        ];
        expect(variants, isNotEmpty, reason: '${skin.id} 缺少可用色板');

        for (final (mode, p) in variants) {
          if (skin.translucent) {
            // M2 WP2.4 已提升 glass 不透明度并补齐深色模式色板：
            // 同时校验 bgStart 与 bgEnd 在白/中/黑壁纸合成下 ink / ink2 / accent 的可读性。
            for (final (edge, rawBg) in [('bgStart', p.bgStart), ('bgEnd', p.bgEnd)]) {
              final whiteBg = _alphaBlend(rawBg, Colors.white);
              final midBg = _alphaBlend(rawBg, const Color(0xFF808080));
              final darkBg = _alphaBlend(rawBg, Colors.black);
              for (final (wallName, wall) in [
                ('白壁纸', whiteBg),
                ('中灰壁纸', midBg),
                ('黑壁纸', darkBg),
              ]) {
                final rInk = Wcag.ratio(p.ink, wall);
                expect(
                  rInk,
                  greaterThanOrEqualTo(Wcag.aaText),
                  reason: '${skin.id}($mode) $edge 在$wallName 上 ink 只有 ${rInk.toStringAsFixed(2)}:1',
                );
                final rInk2 = Wcag.ratio(p.ink2, wall);
                expect(
                  rInk2,
                  greaterThanOrEqualTo(3.0),
                  reason: '${skin.id}($mode) $edge 在$wallName 上 ink2 只有 ${rInk2.toStringAsFixed(2)}:1',
                );
                final rAccent = Wcag.ratio(p.accent, wall);
                expect(
                  rAccent,
                  greaterThanOrEqualTo(3.0),
                  reason: '${skin.id}($mode) $edge 在$wallName 上 accent 只有 ${rAccent.toStringAsFixed(2)}:1',
                );
              }
            }
            continue;
          }

          for (final (edge, bg) in [('bgStart', p.bgStart), ('bgEnd', p.bgEnd)]) {
            final rInk = Wcag.ratio(p.ink, bg);
            final rInk2 = Wcag.ratio(p.ink2, bg);
            final rAccent = Wcag.ratio(p.accent, bg);
            expect(
              rInk,
              greaterThanOrEqualTo(Wcag.aaText),
              reason: '${skin.id}($mode) ink 对 $edge 只有 ${rInk.toStringAsFixed(2)}:1',
            );
            expect(
              rInk2,
              greaterThanOrEqualTo(Wcag.aaText),
              reason: '${skin.id}($mode) ink2 对 $edge 只有 ${rInk2.toStringAsFixed(2)}:1',
            );
            expect(
              rAccent,
              greaterThanOrEqualTo(Wcag.aaText),
              reason: '${skin.id}($mode) accent 对 $edge 只有 ${rAccent.toStringAsFixed(2)}:1',
            );
          }
        }
      }
    });

    test('照片皮肤：在默认遮罩(0.45)叠加纯白最差背景时，白字主标题仍具备清晰可读性', () {
      final photo = kTimeSkinById['photo']!;
      final p = photo.lightPalette!;
      final worstBg = _alphaBlend(
        Colors.black.withValues(alpha: 0.45),
        Colors.white,
      );
      // M1 保持现有 default scrimOpacity=0.45（实测 3.36:1）；M2 WP2.4 引入自动遮罩后收紧至 4.5:1。
      expect(
        Wcag.ratio(p.ink, worstBg),
        greaterThanOrEqualTo(3.3),
        reason: '照片皮肤在纯白底 + 45% 遮罩下白字对比度低于基线',
      );
    });

    test('所有艺术直绘皮肤均登记了完整元信息且按模板严格隔离', () {
      final arts = kAllTimeSkins.where((s) => s.art).toList();
      expect(arts.length, greaterThanOrEqualTo(4));
      for (final s in arts) {
        expect(s.scope, 'exclusive');
        expect(s.templates, isNotEmpty);
        expect(s.label, isNotEmpty);
      }
    });
  });
}
