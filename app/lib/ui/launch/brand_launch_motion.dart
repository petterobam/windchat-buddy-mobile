import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../launch/brand_motion.dart';
import '../../launch/custom_launch.dart';
import '../../state/app_info.dart';
import '../theme/theme.dart';

/// The animated default launch screen for 有风 Buddy.
///
/// [icon] is the system launch icon square. Drawing the branded icon in exactly
/// that square keeps the transition from the native splash continuous.
class BrandLaunchMotion extends StatelessWidget {
  const BrandLaunchMotion({super.key, required this.progress, required this.icon});

  final Animation<double> progress;
  final Rect icon;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: progress,
      builder: (context, _) {
        final ms = progress.value * BrandMotion.total.inMilliseconds;
        final backdrop = BrandMotion.easeOut(BrandMotion.at(ms, BrandMotion.backdrop));
        final wordmark = BrandMotion.wordmarkOpacity(ms);
        final iconScale = BrandMotion.iconScale(ms);
        final iconSize = icon.width;
        final sweep = BrandMotion.easeInOut(BrandMotion.at(ms, BrandMotion.sweep));

        return Stack(
          fit: StackFit.expand,
          children: [
            Opacity(
              opacity: 0.98 * backdrop,
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment(-0.36, -0.42),
                    radius: 1.15,
                    colors: [Color(0xFF0E3A45), Color(0xFF082431), Color(0xFF06131F)],
                    stops: [0, 0.56, 1],
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _OrbitPainter(ms: ms, center: icon.center, unit: iconSize / 160),
                ),
              ),
            ),
            Positioned.fromRect(
              rect: icon,
              child: Transform.scale(
                scale: iconScale,
                child: Transform.rotate(
                  angle: math.sin(BrandMotion.at(ms, BrandMotion.icon) * math.pi) * 0.012,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(iconSize * 0.235),
                    child: Image.asset('assets/brand/windbuddy-icon.png', fit: BoxFit.cover),
                  ),
                ),
              ),
            ),
            Positioned(
              top: icon.bottom + iconSize * 0.21,
              left: 0,
              right: 0,
              child: Opacity(
                opacity: wordmark,
                child: Transform.translate(
                  offset: Offset(0, BrandMotion.wordmarkLift(ms)),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${AppInfo.wordmark} Buddy',
                        textAlign: TextAlign.center,
                        style: AppType.wordmark(size: math.max(23, iconSize * 0.17), color: LaunchColors.paper),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '办公 · 制片 · 协作',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: LaunchColors.paper.withValues(alpha: 0.66),
                          fontSize: math.max(10, iconSize * 0.071),
                          letterSpacing: 2.4,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _SweepPainter(sweep: sweep, center: icon.center, unit: iconSize / 160),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _OrbitPainter extends CustomPainter {
  const _OrbitPainter({required this.ms, required this.center, required this.unit});

  final double ms;
  final Offset center;
  final double unit;

  @override
  void paint(Canvas canvas, Size size) {
    final arc = BrandMotion.easeInOut(BrandMotion.at(ms, BrandMotion.orbit));
    if (arc <= 0) return;
    final rect = Rect.fromCenter(center: center, width: 232 * unit, height: 232 * unit);
    final start = -math.pi * 0.92;
    final sweep = math.pi * 1.15 * arc;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.1 * unit
      ..shader = ui.Gradient.sweep(
        center,
        const [Color(0x0052DCCF), Color(0xB352DCCF), Color(0xCCF2C566), Color(0x0052DCCF)],
        const [0, 0.3, 0.68, 1],
        TileMode.clamp,
        start,
        start + sweep,
      );
    canvas.drawArc(rect, start, sweep, false, paint);

    final inner = Rect.fromCenter(center: center, width: 194 * unit, height: 194 * unit);
    canvas.drawArc(
      inner,
      math.pi * 0.2,
      math.pi * 0.62 * arc,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.25 * unit
        ..color = const Color(0xFFF2C566).withValues(alpha: 0.35 * arc),
    );

    for (var i = 0; i < 13; i++) {
      final delay = 80.0 + i * 42;
      final p = BrandMotion.easeOut(BrandMotion.at(ms, (delay, 1120 + i * 17)));
      if (p <= 0 || p >= 1) continue;
      final angle = -2.5 + i * 0.51;
      final distance = (70 + (i % 5) * 20) * unit * p;
      final at = center + Offset(math.cos(angle), math.sin(angle)) * distance;
      final colour = BrandMotion.colors[i % BrandMotion.colors.length];
      final opacity = math.sin(math.pi * p) * 0.72;
      canvas.drawCircle(at, (2.3 + (i % 3) * 0.9) * unit, Paint()..color = colour.withValues(alpha: opacity));
    }
  }

  @override
  bool shouldRepaint(_OrbitPainter old) => old.ms != ms || old.center != center || old.unit != unit;
}

class _SweepPainter extends CustomPainter {
  const _SweepPainter({required this.sweep, required this.center, required this.unit});

  final double sweep;
  final Offset center;
  final double unit;

  @override
  void paint(Canvas canvas, Size size) {
    if (sweep <= 0) return;
    final band = Rect.fromCenter(center: center, width: 260 * unit, height: 260 * unit);
    canvas.save();
    canvas.clipRect(band);
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-0.72);
    canvas.translate(-center.dx, -center.dy);
    final x = band.left - 30 * unit + band.width * 1.3 * sweep;
    final line = Rect.fromLTWH(x, band.top, 18 * unit, band.height);
    canvas.drawRect(
      line,
      Paint()
        ..shader = ui.Gradient.linear(
          line.topLeft,
          line.topRight,
          const [Color(0x00FFFFFF), Color(0x55FFFFFF), Color(0x00FFFFFF)],
          const [0, 0.5, 1],
        ),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SweepPainter old) => old.sweep != sweep || old.center != center || old.unit != unit;
}
