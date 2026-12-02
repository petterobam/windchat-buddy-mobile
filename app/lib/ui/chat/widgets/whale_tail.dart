// 花小呆's activity pulse. The name of this widget is kept for the chat
// layout's compatibility; nothing here draws a whale. The mark is a compact
// petal ring with a heart, tinted with the chat accent, and it rotates/beats at
// a speed derived from the current turn level.

import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// DeepSeek 官方蓝。浅色玻璃上约 3.9–4.3:1(图形的 3:1 线以上)。
const deepSeekBlue = Color(0xFF4D6BFE);

/// 深色模式的提亮版。
const deepSeekBlueDark = Color(0xFF7A98FB);

/// 按亮度取活动脉冲的默认颜色。
Color whaleColorFor(Brightness brightness) => brightness == Brightness.dark ? deepSeekBlueDark : deepSeekBlue;

/// Compatibility shim for tests and older callers. The flower pulse is drawn
/// directly, so there are no sprite sheets to load.
abstract final class WhaleSprites {
  static Future<void> load() async {}

  @visibleForTesting
  static void reset() {}
}

/// 花小呆活动脉冲。
///
/// | [level] | 什么时候 | 节奏 |
/// |---|---|---|
/// | 0 | 等你确认 / 回答 | 0.3× |
/// | 1 | 在跑工具、等首字 | 0.5× |
/// | 2 | 慢慢吐字 | 1× |
/// | 3 | 正常速度 | 1×，转得更快 |
/// | 4 | 飞快 | 1×，最快 |
///
/// [still] 时停在一帧，系统关闭动画时也一样。
class WhaleTail extends StatefulWidget {
  const WhaleTail({super.key, this.level = 1, required this.color, this.height = 20, this.still = false});

  final int level;
  final Color color;

  /// The square's side.
  final double height;

  /// 不动:静止的一帧,没有计时器。
  final bool still;

  @override
  State<WhaleTail> createState() => WhaleTailState();
}

class WhaleTailState extends State<WhaleTail> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onTick);
  final _repaint = ValueNotifier<int>(0);
  bool _reduced = false;
  double _phase = 0;
  double _rate = 0.5;
  Duration _last = Duration.zero;

  /// 兼容旧的测试与调用点:2 慢速,3 正常,4 快速。
  static int formOf(int level) => switch (level.clamp(0, 4)) {
    <= 2 => 2,
    3 => 3,
    _ => 4,
  };

  /// 兼容旧 API。
  static double rateOf(int level) => switch (level) {
    <= 0 => 0.3,
    1 => 0.5,
    _ => 1.0,
  };

  @override
  void initState() {
    super.initState();
    _rate = rateOf(widget.level);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _sync();
  }

  @override
  void didUpdateWidget(WhaleTail oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  bool get _moving => !widget.still && !_reduced;

  @visibleForTesting
  int get shownForm => _moving ? formOf(widget.level) : 1;

  @visibleForTesting
  double get rate => _rate;

  @visibleForTesting
  int get frame => (_phase / 12 * 16).floor() % 16;

  void _sync() {
    if (_moving && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    } else if (!_moving && _ticker.isActive) {
      _ticker.stop();
      _repaint.value++;
    }
  }

  void _onTick(Duration elapsed) {
    final dt = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    if (dt <= 0) return;
    final target = rateOf(widget.level);
    _rate += (target - _rate) * (1 - math.exp(-dt / 0.35));
    final tempo = 0.65 + promotedForm * 0.18;
    _phase = (_phase + dt * _rate * tempo) % 12;
    _repaint.value++;
  }

  int get promotedForm => formOf(widget.level);

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: widget.height,
      child: CustomPaint(
        painter: _PulsePainter(state: this, repaint: _repaint, color: widget.color),
      ),
    ),
  );
}

class _PulsePainter extends CustomPainter {
  _PulsePainter({required this.state, required Listenable repaint, required this.color}) : super(repaint: repaint);

  final WhaleTailState state;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final centre = size.center(Offset.zero);
    final moving = state._moving;
    final phase = moving ? state._phase : 0.0;
    final beat = 1.0 + (moving ? 0.055 * math.sin(phase * math.pi) : 0.0);
    final angle = moving ? phase / 12 * math.pi * 2 : 0.0;
    canvas
      ..save()
      ..translate(centre.dx, centre.dy)
      ..rotate(angle)
      ..scale(beat)
      ..translate(-centre.dx, -centre.dy);

    final petal = Paint()..color = color.withValues(alpha: 0.82);
    final petalRadius = s * 0.105;
    final orbit = s * 0.245;
    for (var i = 0; i < 8; i++) {
      final a = i / 8 * math.pi * 2 - math.pi / 2;
      final p = centre + Offset(math.cos(a), math.sin(a)) * orbit;
      canvas.drawCircle(p, petalRadius, petal);
    }
    canvas.drawCircle(centre, s * 0.255, Paint()..color = color.withValues(alpha: 0.20));
    final heart = Path()
      ..moveTo(centre.dx, centre.dy + s * 0.13)
      ..cubicTo(
        centre.dx - s * 0.22,
        centre.dy - s * 0.02,
        centre.dx - s * 0.19,
        centre.dy - s * 0.20,
        centre.dx,
        centre.dy - s * 0.08,
      )
      ..cubicTo(
        centre.dx + s * 0.19,
        centre.dy - s * 0.20,
        centre.dx + s * 0.22,
        centre.dy - s * 0.02,
        centre.dx,
        centre.dy + s * 0.13,
      )
      ..close();
    canvas.drawPath(heart, Paint()..color = color);
    if (moving) {
      canvas.drawCircle(
        centre,
        s * 0.36,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1, s * 0.035)
          ..color = color.withValues(alpha: 0.18 + 0.18 * (0.5 + 0.5 * math.sin(phase * math.pi))),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PulsePainter old) => old.state != state || old.color != color;
}
