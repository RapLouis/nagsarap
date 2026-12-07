import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../auth/auth_gate.dart';

class AppSplashScreen extends StatefulWidget {
  const AppSplashScreen({super.key});

  @override
  State<AppSplashScreen> createState() => _AppSplashScreenState();
}

class _AppSplashScreenState extends State<AppSplashScreen>
    with TickerProviderStateMixin {
  /// Place your logo image at this path (and declare it in pubspec.yaml) to
  /// render the exact raster file with automatic transparent background keying.
  /// If the asset is not yet added, the pixel-matched vector mark renders
  /// automatically with zero errors.
  static const String logoAssetPath = 'assets/images/logo.png';

  // Monochrome studio black-and-white palette
  static const Color _bgWhite = Color(0xFFFFFFFF);
  static const Color _bgSoftGray = Color(0xFFF3F4F6);
  static const Color _inkBlack = Color(0xFF0A0A0A);
  static const Color _charcoalAccent = Color(0xFF27272A);
  static const Color _neutralGray = Color(0xFF71717A);

  late final AnimationController _controller;
  late final AnimationController _ambientController;
  late final AnimationController _exitController;

  late final Animation<double> _ringSweep;
  late final Animation<double> _logoFade;
  late final Animation<double> _logoScale;
  late final Animation<double> _logoLift;
  late final Animation<double> _sheenProgress;
  late final Animation<double> _pinPulse;
  late final Animation<double> _wordmarkReveal;
  late final Animation<double> _dividerExpand;
  late final Animation<double> _subtitleFade;
  late final Animation<double> _splashOpacity;

  bool _isFadingOut = false;
  bool _removeSplash = false;

  @override
  void initState() {
    super.initState();

    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        systemNavigationBarColor: _bgWhite,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
    );

    // 3.4-second primary entrance choreography
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3400),
    );

    // Continuous subtle orbital progress ring during the hold phase
    _ambientController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat();

    // Smooth dissolve revealing the already-loaded home page underneath
    _exitController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    );

    _splashOpacity = Tween<double>(begin: 1.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _exitController,
        curve: Curves.easeInOutCubic,
      ),
    );

    // 1. Hairline framing arc draws clockwise (0% -> 36%)
    _ringSweep = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.0, 0.36, curve: Curves.easeInOutCubic),
    );

    // 2. Hero logo mark emerges with subtle lift & scale settle (6% -> 42%)
    _logoFade = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.06, 0.32, curve: Curves.easeOut),
    );

    _logoScale = Tween<double>(begin: 0.88, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.06, 0.42, curve: Curves.easeOutQuart),
      ),
    );

    _logoLift = Tween<double>(begin: 18.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.06, 0.42, curve: Curves.easeOutQuart),
      ),
    );

    // 3. Diagonal silver-white light sheen across the black mark (32% -> 62%)
    _sheenProgress = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.32, 0.62, curve: Curves.easeInOutSine),
    );

    // 4. Concentric monochrome ripple from the location pin tip (44% -> 82%)
    _pinPulse = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.44, 0.82, curve: Curves.easeOutCubic),
    );

    // 5. Masked baseline rise for "4ttnd" wordmark (48% -> 78%)
    _wordmarkReveal = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.48, 0.78, curve: Curves.easeOutQuart),
    );

    // 6. Center-out obsidian rule & subtitle settle (64% -> 96%)
    _dividerExpand = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.64, 0.88, curve: Curves.easeOutCubic),
    );

    _subtitleFade = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.70, 0.96, curve: Curves.easeOut),
    );

    _runSequence();
  }

  Future<void> _runSequence() async {
    await Future.delayed(const Duration(milliseconds: 160));
    if (!mounted) return;

    await _controller.forward();

    // Hold on the completed brand composition while AuthGate finishes loading
    await Future.delayed(const Duration(milliseconds: 1500));
    if (!mounted) return;

    setState(() {
      _isFadingOut = true;
    });

    await _exitController.forward();
    if (!mounted) return;

    _ambientController.stop();
    setState(() {
      _removeSplash = true;
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _ambientController.dispose();
    _exitController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // Pre-loaded AuthGate (resolves session & builds Home Page while the
        // splash animation plays so it is ready immediately upon reveal).
        IgnorePointer(
          ignoring: !_isFadingOut && !_removeSplash,
          child: const AuthGate(),
        ),

        // Foreground Monochrome Splash Overlay
        if (!_removeSplash)
          IgnorePointer(
            ignoring: _isFadingOut,
            child: AnimatedBuilder(
              animation: Listenable.merge([
                _controller,
                _ambientController,
                _exitController,
              ]),
              builder: (context, _) {
                return Opacity(
                  opacity: _splashOpacity.value,
                  child: Scaffold(
                    backgroundColor: _bgWhite,
                    body: Container(
                      width: double.infinity,
                      height: double.infinity,
                      decoration: const BoxDecoration(
                        gradient: RadialGradient(
                          center: Alignment(0.0, -0.14),
                          radius: 1.15,
                          colors: [
                            _bgWhite,
                            _bgWhite,
                            _bgSoftGray,
                          ],
                          stops: [0.0, 0.58, 1.0],
                        ),
                      ),
                      child: SafeArea(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            const Spacer(flex: 5),

                            // ==================================================
                            // CENTERPIECE MONOCHROME LOGO STAGE
                            // ==================================================
                            SizedBox(
                              width: 224,
                              height: 224,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  CustomPaint(
                                    size: const Size(224, 224),
                                    painter: _StageAtmospherePainter(
                                      ringSweep: _ringSweep.value,
                                      orbitProgress: _ambientController.value,
                                      pinPulse: _pinPulse.value,
                                      primaryColor: _inkBlack,
                                      accentColor: _charcoalAccent,
                                    ),
                                  ),
                                  Opacity(
                                    opacity: _logoFade.value,
                                    child: Transform.translate(
                                      offset: Offset(0, _logoLift.value),
                                      child: Transform.scale(
                                        scale: _logoScale.value,
                                        child: _SheenOverlay(
                                          progress: _sheenProgress.value,
                                          child: SizedBox(
                                            width: 156,
                                            height: 156,
                                            child: _HeroLogoArtwork(
                                              assetPath: logoAssetPath,
                                              brandColor: _inkBlack,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            const SizedBox(height: 12),

                            // ==================================================
                            // MASKED WORDMARK & EDITORIAL SUBTITLE
                            // ==================================================
                            ClipRect(
                              child: Opacity(
                                opacity: _wordmarkReveal.value,
                                child: Transform.translate(
                                  offset: Offset(
                                    0,
                                    (1.0 - _wordmarkReveal.value) * 26,
                                  ),
                                  child: const Text(
                                    '4ttnd',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: _inkBlack,
                                      fontSize: 36,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: -0.7,
                                      height: 1.05,
                                    ),
                                  ),
                                ),
                              ),
                            ),

                            const SizedBox(height: 12),

                            // Center-expanding obsidian accent bar
                            Container(
                              width: 34 * _dividerExpand.value,
                              height: 2.5,
                              decoration: BoxDecoration(
                                color: _inkBlack,
                                borderRadius: BorderRadius.circular(99),
                              ),
                            ),

                            const SizedBox(height: 12),

                            Opacity(
                              opacity: _subtitleFade.value,
                              child: const Text(
                                'IDENTITY & ATTENDANCE VERIFICATION',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: _neutralGray,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 2.0,
                                ),
                              ),
                            ),

                            const Spacer(flex: 6),

                            // ==================================================
                            // INSTITUTIONAL FOOTER
                            // ==================================================
                            Opacity(
                              opacity: _subtitleFade.value,
                              child: Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(32, 0, 32, 24),
                                child: Text(
                                  '@2026 Mariano Marcos State University\nCollege of Computing and Information Sciences',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: _neutralGray.withValues(alpha: 0.78),
                                    fontSize: 11,
                                    height: 1.45,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

// ============================================================================
// HERO LOGO ARTWORK (LUMINANCE-KEYED ASSET WITH EXACT VECTOR FALLBACK)
// ============================================================================

class _HeroLogoArtwork extends StatelessWidget {
  final String assetPath;
  final Color brandColor;

  const _HeroLogoArtwork({
    required this.assetPath,
    required this.brandColor,
  });

  @override
  Widget build(BuildContext context) {
    final double r = (brandColor.r * 255.0).roundToDouble();
    final double g = (brandColor.g * 255.0).roundToDouble();
    final double b = (brandColor.b * 255.0).roundToDouble();

    final luminanceKeyFilter = ColorFilter.matrix(<double>[
      0, 0, 0, 0, r,
      0, 0, 0, 0, g,
      0, 0, 0, 0, b,
      -0.3333, -0.3333, -0.3333, 0, 255,
    ]);

    return Image.asset(
      assetPath,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      color: null,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        return ColorFiltered(
          colorFilter: luminanceKeyFilter,
          child: child,
        );
      },
      errorBuilder: (context, error, stackTrace) {
        return CustomPaint(
          painter: _ExactLogoVectorPainter(color: brandColor),
        );
      },
    );
  }
}

// ============================================================================
// DIAGONAL SPECULAR SILVER SHEEN OVERLAY
// ============================================================================

class _SheenOverlay extends StatelessWidget {
  final double progress;
  final Widget child;

  const _SheenOverlay({
    required this.progress,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (progress <= 0.0 || progress >= 1.0) {
      return child;
    }

    final slide = -1.4 + (progress * 2.8);

    return ShaderMask(
      blendMode: BlendMode.srcATop,
      shaderCallback: (Rect bounds) {
        return LinearGradient(
          begin: Alignment(slide - 0.45, -1.0),
          end: Alignment(slide + 0.45, 1.0),
          colors: [
            Colors.white.withValues(alpha: 0.0),
            Colors.white.withValues(alpha: 0.36),
            const Color(0xFFE4E4E7).withValues(alpha: 0.22),
            Colors.white.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.45, 0.55, 1.0],
        ).createShader(bounds);
      },
      child: child,
    );
  }
}

// ============================================================================
// FRAMING COMPASS ARC, ORBITAL LOADING ACCENT & PIN SONAR PULSE PAINTER
// ============================================================================

class _StageAtmospherePainter extends CustomPainter {
  final double ringSweep;
  final double orbitProgress;
  final double pinPulse;
  final Color primaryColor;
  final Color accentColor;

  _StageAtmospherePainter({
    required this.ringSweep,
    required this.orbitProgress,
    required this.pinPulse,
    required this.primaryColor,
    required this.accentColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);

    if (ringSweep > 0.0) {
      const radius = 98.0;
      final rect = Rect.fromCircle(center: center, radius: radius);

      final trackPaint = Paint()
        ..color = primaryColor.withValues(alpha: 0.06 * ringSweep)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2;
      canvas.drawCircle(center, radius, trackPaint);

      final arcPaint = Paint()
        ..color = primaryColor.withValues(alpha: 0.16)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round;

      canvas.drawArc(
        rect,
        -math.pi / 2,
        2 * math.pi * ringSweep,
        false,
        arcPaint,
      );

      if (ringSweep > 0.85) {
        final orbitOpacity = ((ringSweep - 0.85) / 0.15).clamp(0.0, 1.0);
        final startAngle = (-math.pi / 2) + (orbitProgress * 2 * math.pi);
        final orbitPaint = Paint()
          ..color = accentColor.withValues(alpha: 0.72 * orbitOpacity)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.round;

        canvas.drawArc(
          rect,
          startAngle,
          math.pi * 0.32,
          false,
          orbitPaint,
        );
      }
    }

    if (pinPulse > 0.0 && pinPulse < 1.0) {
      final pinTip = Offset(
        center.dx + (156.0 * 0.125),
        center.dy + (156.0 * 0.228),
      );

      final r1 = 6.0 + (pinPulse * 34.0);
      final a1 = (1.0 - pinPulse) * 0.36;
      canvas.drawCircle(
        pinTip,
        r1,
        Paint()
          ..color = primaryColor.withValues(alpha: a1)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8 * (1.0 - pinPulse * 0.4),
      );

      final delayed = ((pinPulse - 0.18) / 0.82).clamp(0.0, 1.0);
      if (delayed > 0.0) {
        final r2 = 4.0 + (delayed * 26.0);
        final a2 = (1.0 - delayed) * 0.20;
        canvas.drawCircle(
          pinTip,
          r2,
          Paint()
            ..color = accentColor.withValues(alpha: a2)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.3,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StageAtmospherePainter oldDelegate) {
    return oldDelegate.ringSweep != ringSweep ||
        oldDelegate.orbitProgress != orbitProgress ||
        oldDelegate.pinPulse != pinPulse;
  }
}

// ============================================================================
// EXACT VECTOR FALLBACK OF THE 4TTND LOGO (4 + PROFILE + LOCATION PIN)
// ============================================================================

class _ExactLogoVectorPainter extends CustomPainter {
  final Color color;

  _ExactLogoVectorPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    final leftBody = Path()
      ..moveTo(w * 0.610, h * 0.250)
      ..lineTo(w * 0.520, h * 0.250)
      ..quadraticBezierTo(w * 0.486, h * 0.250, w * 0.466, h * 0.278)
      ..lineTo(w * 0.326, h * 0.478)
      ..quadraticBezierTo(w * 0.312, h * 0.498, w * 0.312, h * 0.524)
      ..lineTo(w * 0.312, h * 0.592)
      ..lineTo(w * 0.533, h * 0.592)
      ..lineTo(w * 0.533, h * 0.518)
      ..lineTo(w * 0.416, h * 0.518)
      ..lineTo(w * 0.444, h * 0.488)
      ..quadraticBezierTo(w * 0.466, h * 0.494, w * 0.472, h * 0.477)
      ..quadraticBezierTo(w * 0.486, h * 0.474, w * 0.484, h * 0.461)
      ..quadraticBezierTo(w * 0.493, h * 0.456, w * 0.488, h * 0.443)
      ..lineTo(w * 0.506, h * 0.433)
      ..quadraticBezierTo(w * 0.511, h * 0.427, w * 0.505, h * 0.417)
      ..lineTo(w * 0.501, h * 0.394)
      ..quadraticBezierTo(w * 0.505, h * 0.376, w * 0.516, h * 0.362)
      ..close();

    canvas.drawPath(leftBody, paint);

    final stemPath = Path()
      ..moveTo(w * 0.635, h * 0.250)
      ..lineTo(w * 0.533, h * 0.372)
      ..lineTo(w * 0.533, h * 0.728)
      ..lineTo(w * 0.635, h * 0.728)
      ..close();

    final pinCenter = Offset(w * 0.625, h * 0.566);
    final pinTipY = h * 0.728;
    final outerPinR = w * 0.092;
    final innerHoleR = w * 0.038;

    final pinKnockout = _buildPinPath(
      center: pinCenter,
      tipY: pinTipY + (h * 0.016),
      radius: outerPinR + (w * 0.018),
    );

    final carvedStem = Path.combine(
      PathOperation.difference,
      stemPath,
      pinKnockout,
    );
    canvas.drawPath(carvedStem, paint);

    final pinOuter = _buildPinPath(
      center: pinCenter,
      tipY: pinTipY,
      radius: outerPinR,
    );
    final pinHole = Path()
      ..addOval(Rect.fromCircle(center: pinCenter, radius: innerHoleR));

    final pinWithHole = Path.combine(
      PathOperation.difference,
      pinOuter,
      pinHole,
    );
    canvas.drawPath(pinWithHole, paint);
  }

  Path _buildPinPath({
    required Offset center,
    required double tipY,
    required double radius,
  }) {
    final rect = Rect.fromCircle(center: center, radius: radius);
    const startAngle = 2.45;
    const sweepAngle = 4.52;

    return Path()
      ..arcTo(rect, startAngle, sweepAngle, true)
      ..quadraticBezierTo(
        center.dx + radius * 0.60,
        center.dy + (tipY - center.dy) * 0.62,
        center.dx,
        tipY,
      )
      ..quadraticBezierTo(
        center.dx - radius * 0.60,
        center.dy + (tipY - center.dy) * 0.62,
        center.dx - radius * 0.766,
        center.dy + radius * 0.638,
      )
      ..close();
  }

  @override
  bool shouldRepaint(covariant _ExactLogoVectorPainter oldDelegate) {
    return oldDelegate.color != color;
  }
}