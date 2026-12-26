import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../state/calendar_data.dart';
import '../../theme/tokens.dart';
import '../home_page.dart';

/// 屙了么 (PoopedYet) 官方方案 A 定稿启动屏（Splash Screen）。
///
/// 视觉与性能特性：
///   - 与 Android 原生 SplashScreen 严格对齐物理全屏正中心，使用同一张高精透明 WebP 原图；
///   - 预解码命中同一 [AssetImage] 缓存（不套 ResizeImage），并错开首帧 GPU/IO 峰值后再丝滑上浮；
///   - 品牌文案与底部提示语全部采用纯 GPU 合成的 [FadeTransition] + [SlideTransition]，零逐帧重建。
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashTip {
  const _SplashTip({required this.icon, required this.text});
  final IconData icon;
  final String text;
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with TickerProviderStateMixin {
  /// 全局共享唯一 AssetImage 实例，确保 precacheImage 与 Image 100% 命中同一缓存键。
  static const AssetImage _logoAsset =
      AssetImage('assets/images/splash_logo_transparent.webp');

  static const List<_SplashTip> _randomTips = [
    _SplashTip(
      icon: LucideIcons.timer,
      text: '提示：蹲坑不要超过十分钟，谨防腿麻和痔疮...',
    ),
    _SplashTip(
      icon: LucideIcons.droplets,
      text: '提示：多喝温水多吃蔬菜，愿你每次都顺畅如风...',
    ),
    _SplashTip(
      icon: LucideIcons.sparkles,
      text: 'Poop Happens. Log It. 每一坨都值得被记录...',
    ),
    _SplashTip(
      icon: LucideIcons.clock,
      text: '提示：带薪拉屎虽好，注意不要刷手机忘记时间...',
    ),
  ];

  late final _SplashTip _currentTip;
  late final AnimationController _introController;
  late final AnimationController _floatController;
  late final Animation<double> _logoLiftProgress;
  late final Animation<double> _brandFade;
  late final Animation<Offset> _brandSlide;
  late final Animation<double> _tipFade;
  late final Animation<Offset> _tipSlide;
  late final Animation<double> _floatAnimation;

  bool _navigated = false;
  bool _introStarted = false;

  @override
  void initState() {
    super.initState();
    _currentTip = _randomTips[Random().nextInt(_randomTips.length)];

    // 接力入场控制器 (560ms)：Curves.easeOutQuart 起步绵密顺滑，消除硬切感
    _introController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 560),
    );
    _logoLiftProgress = CurvedAnimation(
      parent: _introController,
      curve: Curves.easeOutQuart,
    );
    _brandFade = CurvedAnimation(
      parent: _introController,
      curve: const Interval(0.18, 0.92, curve: Curves.easeOutCubic),
    );
    _brandSlide = Tween<Offset>(
      begin: const Offset(0, 0.12),
      end: Offset.zero,
    ).animate(_brandFade);
    _tipFade = CurvedAnimation(
      parent: _introController,
      curve: const Interval(0.32, 1.0, curve: Curves.easeOutCubic),
    );
    _tipSlide = Tween<Offset>(
      begin: const Offset(0, 0.35),
      end: Offset.zero,
    ).animate(_tipFade);

    // 轻盈微浮呼吸控制器 (2400ms 循环)，待接力上移完成后启动
    _floatController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );
    _floatAnimation = Tween<double>(begin: -3.5, end: 3.5).animate(
      CurvedAnimation(
        parent: _floatController,
        curve: Curves.easeInOutSine,
      ),
    );

    _checkBootstrapAndNavigate();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_introStarted) {
      _introStarted = true;
      unawaited(_precacheAndStartIntro());
    }
  }

  /// 先确保原图完成 GPU 解码，再短暂错开首帧着色器编译与建库峰值后丝滑启动上浮动画。
  Future<void> _precacheAndStartIntro() async {
    try {
      await precacheImage(_logoAsset, context);
    } catch (_) {
      // 解码失败不阻断启动动画与页面进入
    }
    await Future<void>.delayed(const Duration(milliseconds: 120));
    if (!mounted || _navigated) return;
    unawaited(
      _introController.forward().whenComplete(() {
        if (mounted && !_navigated) {
          _floatController.repeat(reverse: true);
        }
      }),
    );
  }

  @override
  void dispose() {
    _introController.dispose();
    _floatController.dispose();
    super.dispose();
  }

  Future<void> _checkBootstrapAndNavigate() async {
    // 停留 1050ms：覆盖 120ms 稳定接管 + 560ms 丝滑上浮淡入 + 370ms 舒适展示；
    // 保留 4 秒超时与异常兜底，确保无论初始化异常还是阻塞都不会永久卡死在启动画面。
    await Future.wait([
      Future.delayed(const Duration(milliseconds: 1050)),
      ref
          .read(bootstrapProvider.future)
          .timeout(const Duration(seconds: 4))
          .catchError((Object e) {
        if (kDebugMode) debugPrint('[SPLASH] 启动初始化异常或超时，降级进入主页: $e');
      }),
    ]);

    if (!mounted || _navigated) return;
    _navigated = true;

    unawaited(
      Navigator.of(context).pushReplacement(
        PageRouteBuilder<void>(
          transitionDuration: const Duration(milliseconds: 380),
          pageBuilder: (_, _, _) => const HomePage(),
          transitionsBuilder: (_, animation, _, child) {
            final fade = CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            );
            final slide = Tween<Offset>(
              begin: const Offset(0, 0.02),
              end: Offset.zero,
            ).animate(
              CurvedAnimation(
                parent: animation,
                curve: Curves.easeOutCubic,
              ),
            );
            return SlideTransition(
              position: slide,
              child: FadeTransition(
                opacity: fade,
                child: child,
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final isDark = t.isDark;

    final effectiveBg = t.paper; // 严格对齐 Android 原生 WindowBackground，零色差无缝衔接
    final effectivePrimary = isDark ? t.ink : const Color(0xFF5C4033);
    final textSecondary = isDark ? t.ink3 : const Color(0xFF756552);
    final textDisabled = isDark ? t.ink3 : const Color(0xFF756552);

    final overlayStyle = SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: effectiveBg,
      systemNavigationBarIconBrightness:
          isDark ? Brightness.light : Brightness.dark,
      systemNavigationBarDividerColor: Colors.transparent,
    );

    const logoSize = 220.0;
    // 不传 cacheWidth，确保与 precacheImage(_logoAsset, context) 100% 命中同一条缓存
    const logoWidget = RepaintBoundary(
      child: Image(
        image: _logoAsset,
        width: logoSize,
        height: logoSize,
        gaplessPlayback: true,
        fit: BoxFit.contain,
      ),
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: Scaffold(
        backgroundColor: effectiveBg,
        // 不在外层包裹 SafeArea，确保全屏物理正中心 Alignment.center 与 Android 原生
        // SplashScreen 图标中心 100% 像素级重合（MainActivity 已开启 edgeToEdge）。
        body: LayoutBuilder(
          builder: (context, constraints) {
            final finalOffsetY =
                -(constraints.maxHeight * 0.135).clamp(68.0, 115.0);
            final brandTop =
                constraints.maxHeight * 0.5 + finalOffsetY + logoSize * 0.5 + 10;

            return Stack(
              fit: StackFit.expand,
              children: [
                // 1. 核心主角插画：首帧精确位于全屏正中心，随后无缝上移并衔接柔和呼吸微浮
                Center(
                  child: AnimatedBuilder(
                    animation: Listenable.merge([
                      _introController,
                      _floatController,
                    ]),
                    builder: (context, child) {
                      final liftY = finalOffsetY * _logoLiftProgress.value;
                      final floatY = _floatController.isAnimating
                          ? _floatAnimation.value
                          : 0.0;
                      return Transform.translate(
                        offset: Offset(0, liftY + floatY),
                        child: child,
                      );
                    },
                    child: logoWidget,
                  ),
                ),

                // 2. 品牌大标题与正式标语：纯合成 FadeTransition + SlideTransition（零逐帧 saveLayer）
                Positioned(
                  left: 24,
                  right: 24,
                  top: brandTop,
                  child: FadeTransition(
                    opacity: _brandFade,
                    child: SlideTransition(
                      position: _brandSlide,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '屙了么',
                            style: displayStyle(
                              size: 42,
                              letterSpacing: 3.0,
                              color: effectivePrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'PoopedYet',
                            style: displayStyle(
                              size: 22,
                              letterSpacing: 0.8,
                              color: effectivePrimary,
                            ),
                          ),
                          const SizedBox(height: 22),
                          Text(
                            '“日理万机，屙了有记”',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 1.2,
                              color: effectivePrimary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Every Poop, Accounted For.',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              letterSpacing: 0.4,
                              color: textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // 3. 底部单行随机幽默提示语轮播（纯合成过渡，单独避让底部系统导航条）
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 18),
                      child: FadeTransition(
                        opacity: _tipFade,
                        child: SlideTransition(
                          position: _tipSlide,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                _currentTip.icon,
                                size: 13.5,
                                color: textDisabled,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  _currentTip.text,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: textDisabled,
                                    letterSpacing: 0.2,
                                  ),
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
