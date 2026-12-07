// The built-in 花小呆 companion. The room uses the approved high-resolution
// plush body, then draws a detailed animated face over it. This keeps her
// soft, furry detail intact instead of magnifying a small pixel sprite.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import 'companion_chrome.dart';
import 'companion_stage.dart';

const companionBuddyBodyAsset = 'assets/companion/windbuddy/body.png';

enum _BuddyExpression { calm, happy, shy, curious, worried, surprised, sleepy, excited, sad }

String _emoji(_BuddyExpression expression) => switch (expression) {
  _BuddyExpression.calm => '🙂',
  _BuddyExpression.happy => '😊',
  _BuddyExpression.shy => '🥹',
  _BuddyExpression.curious => '🤔',
  _BuddyExpression.worried => '😟',
  _BuddyExpression.surprised => '😮',
  _BuddyExpression.sleepy => '😴',
  _BuddyExpression.excited => '🤩',
  _BuddyExpression.sad => '😢',
};

class CompanionSpriteStage extends ConsumerStatefulWidget {
  const CompanionSpriteStage({super.key, required this.controller, required this.events});

  final CompanionStageController controller;
  final CompanionStageEvents events;

  @override
  ConsumerState<CompanionSpriteStage> createState() => _CompanionSpriteStageState();
}

class _CompanionSpriteStageState extends ConsumerState<CompanionSpriteStage> with TickerProviderStateMixin {
  late final AnimationController _idle;
  late final AnimationController _motion;
  Timer? _idleTimer;
  Timer? _blinkTimer;
  Timer? _expressionTimer;
  bool _ready = false;
  bool _paused = false;
  bool _blink = false;
  String _mood = 'idle';
  String _action = 'idle';
  _BuddyExpression _expression = _BuddyExpression.calm;
  double _energy = 0.75;

  static const _idleActions = ['peek', 'stretch', 'yawn', 'dance', 'cheer', 'wave'];

  @override
  void initState() {
    super.initState();
    _idle = AnimationController(vsync: this, duration: const Duration(milliseconds: 3200))..repeat();
    _motion = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted && _action != 'rest') {
          setState(() {
            _action = 'idle';
            _expression = _expressionForMood();
          });
        }
      });
    widget.controller.attachLive(_command);
    _scheduleIdle();
    _scheduleBlink();
  }

  void _markReady() {
    if (!mounted || _ready) return;
    _ready = true;
    widget.events.onReady();
  }

  @override
  void dispose() {
    widget.controller.detachLive(_command);
    _idleTimer?.cancel();
    _blinkTimer?.cancel();
    _expressionTimer?.cancel();
    _idle.dispose();
    _motion.dispose();
    super.dispose();
  }

  void _scheduleIdle() {
    _idleTimer?.cancel();
    if (_paused) return;
    final delay = Duration(milliseconds: 6500 + math.Random().nextInt(8000));
    _idleTimer = Timer(delay, () {
      if (!mounted || _paused || _action != 'idle') return;
      final action = _idleActions[math.Random().nextInt(_idleActions.length)];
      _play(action, fromIdle: true);
      _scheduleIdle();
    });
  }

  void _scheduleBlink() {
    _blinkTimer?.cancel();
    if (_paused) return;
    final delay = Duration(milliseconds: 2100 + math.Random().nextInt(3000));
    _blinkTimer = Timer(delay, () async {
      if (!mounted || _paused) return;
      setState(() => _blink = true);
      await Future<void>.delayed(const Duration(milliseconds: 105));
      if (mounted && !_paused) setState(() => _blink = false);
      _scheduleBlink();
    });
  }

  _BuddyExpression _expressionForMood() {
    if (_energy < 0.18) return _BuddyExpression.sleepy;
    return switch (_mood) {
      'thinking' => _BuddyExpression.curious,
      'speaking' => _BuddyExpression.happy,
      'listening' => _BuddyExpression.calm,
      'error' => _BuddyExpression.worried,
      _ => _BuddyExpression.calm,
    };
  }

  _BuddyExpression _expressionForAction(String action) => switch (action) {
    'wave' || 'cheer' || 'hop' => _BuddyExpression.excited,
    'dance' || 'spin' => _BuddyExpression.happy,
    'shy' || 'hug' => _BuddyExpression.shy,
    'stretch' || 'yawn' || 'rest' || 'sleep' => _BuddyExpression.sleepy,
    'peek' || 'listen' => _BuddyExpression.curious,
    'sneeze' => _BuddyExpression.surprised,
    'sad' => _BuddyExpression.sad,
    _ => _expressionForMood(),
  };

  void _setExpression(_BuddyExpression expression, {Duration? hold}) {
    _expressionTimer?.cancel();
    setState(() => _expression = expression);
    if (hold != null) {
      _expressionTimer = Timer(hold, () {
        if (mounted && _action == 'idle') setState(() => _expression = _expressionForMood());
      });
    }
  }

  void _play(String action, {bool fromIdle = false}) {
    if (!mounted || _paused) return;
    setState(() {
      _action = action;
      _expression = _expressionForAction(action);
    });
    _motion
      ..duration = Duration(
        milliseconds: switch (action) {
          'dance' => 1250,
          'spin' => 950,
          'cheer' || 'hop' => 780,
          'stretch' || 'yawn' => 1200,
          'rest' || 'sleep' => 1800,
          'sneeze' => 700,
          _ => 860,
        },
      )
      ..forward(from: 0);
    if (!fromIdle) _scheduleIdle();
  }

  void _react({required String kind, Offset? position}) {
    final size = context.size ?? const Size(1, 1);
    final point = position ?? Offset(size.width / 2, size.height * 0.56);
    final zone = point.dy < size.height * 0.52 ? 'face' : 'body';
    final left = point.dx < size.width / 2;
    widget.events.onTouch(zone, kind);
    final action = switch ((zone, kind, left)) {
      ('face', _, _) => 'shy',
      ('body', 'tease', _) => 'dance',
      ('body', 'hug', _) => 'shy',
      ('body', 'pat', true) => 'wave',
      ('body', 'pat', false) => 'peek',
      _ => 'cheer',
    };
    _play(action);
  }

  void _command(String type, Map<String, Object?> args) {
    if (!mounted) return;
    switch (type) {
      case 'pause':
        setState(() => _paused = true);
        _idleTimer?.cancel();
        _blinkTimer?.cancel();
        _idle.stop();
        _motion.stop();
      case 'resume':
        setState(() => _paused = false);
        _idle.repeat();
        _scheduleIdle();
        _scheduleBlink();
      case 'mood':
        _mood = args['mood']?.toString() ?? 'idle';
        setState(() {
          if (_action == 'idle') _expression = _expressionForMood();
        });
      case 'emotion':
        final name = args['name']?.toString() ?? '';
        _setExpression(switch (name) {
          'happy' || 'excited' => _BuddyExpression.happy,
          'shy' => _BuddyExpression.shy,
          'surprised' => _BuddyExpression.surprised,
          'worried' || 'sad' => _BuddyExpression.worried,
          'sleepy' || 'tired' => _BuddyExpression.sleepy,
          'thinking' => _BuddyExpression.curious,
          _ => _BuddyExpression.calm,
        }, hold: const Duration(milliseconds: 2600));
      case 'action':
        final name = args['name']?.toString() ?? '';
        _play(switch (name) {
          'hop' => 'hop',
          'wave' => 'wave',
          'spin' => 'spin',
          'dance' => 'dance',
          'stretch' => 'stretch',
          'yawn' => 'yawn',
          'shy' => 'shy',
          'peek' => 'peek',
          'cheer' => 'cheer',
          'sit' => 'rest',
          'sneeze' => 'sneeze',
          'nodSmall' || 'tilt' => 'peek',
          'shake' => 'sneeze',
          _ => 'peek',
        });
      case 'activity':
        final name = args['name']?.toString() ?? '';
        switch (name) {
          case 'snack':
            _setExpression(_BuddyExpression.happy, hold: const Duration(seconds: 2));
          case 'play':
            _play('dance');
          case 'rest' || 'sleep':
            _play('rest');
        }
      case 'say':
        _mood = 'speaking';
        setState(() => _expression = _BuddyExpression.happy);
      case 'beat':
        _play('cheer');
      case 'quiet':
        _mood = 'idle';
        _motion.stop();
        setState(() {
          _action = 'idle';
          _expression = _expressionForMood();
        });
      case 'wake':
        widget.events.onWake();
        _play('stretch');
      case 'vitals':
        final energy = args['energy'];
        if (energy is num) {
          _energy = energy.toDouble().clamp(0, 1);
          if (_energy < 0.18 && _action == 'idle') {
            setState(() => _expression = _BuddyExpression.sleepy);
          }
        }
      case 'prop' || 'glance' || 'beckon' || 'place' || 'adapter' || 'mouth' || 'level' || 'activity-level':
        break;
    }
  }

  void _object(String id) {
    widget.events.onObject(id);
    widget.events.onActivity(id);
    switch (id) {
      case 'snack':
        _setExpression(_BuddyExpression.happy, hold: const Duration(seconds: 2));
        _play('cheer');
      case 'play':
        _play('dance');
      default:
        _play('rest');
    }
  }

  @override
  Widget build(BuildContext context) {
    final artistHeight = (MediaQuery.sizeOf(context).height * 0.39).clamp(245.0, 390.0);
    final artistWidth = artistHeight * 740 / 911;
    final l10n = context.l10n;
    return CompanionWater(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0, 0.18),
                    radius: 0.74,
                    colors: [Theme.of(context).colorScheme.primary.withValues(alpha: 0.16), Colors.transparent],
                  ),
                ),
              ),
            ),
          ),
          Align(
            alignment: const Alignment(0, -0.08),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: artistWidth + 44,
                  height: artistHeight + 28,
                  child: Stack(
                    alignment: Alignment.bottomCenter,
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        bottom: 8,
                        child: AnimatedBuilder(
                          animation: Listenable.merge([_idle, _motion]),
                          builder: (context, _) {
                            final motion = _motionFor(artistWidth, artistHeight);
                            return Align(
                              alignment: Alignment.bottomCenter,
                              child: GestureDetector(
                                key: const ValueKey('companion-buddy-hit'),
                                behavior: HitTestBehavior.opaque,
                                onTapUp: (detail) => _react(kind: 'pat', position: detail.localPosition),
                                onDoubleTap: () => _react(kind: 'tease'),
                                onLongPress: () => _react(kind: 'hug'),
                                child: Transform.translate(
                                  offset: Offset(motion.dx, motion.dy),
                                  child: Transform.rotate(
                                    angle: motion.rotation,
                                    alignment: Alignment.bottomCenter,
                                    child: Transform.scale(
                                      scaleX: motion.scaleX,
                                      scaleY: motion.scaleY,
                                      alignment: Alignment.bottomCenter,
                                      child: SizedBox(
                                        key: ValueKey('companion-buddy-art-${_action.isEmpty ? 'idle' : _action}'),
                                        width: artistWidth,
                                        height: artistHeight,
                                        child: Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            _BuddyShadow(idle: _idle, action: _action, motion: _motion),
                                            Image.asset(
                                              companionBuddyBodyAsset,
                                              fit: BoxFit.contain,
                                              filterQuality: FilterQuality.high,
                                              frameBuilder: (context, child, frame, sync) {
                                                if (frame != null || sync) scheduleMicrotask(_markReady);
                                                return child;
                                              },
                                              errorBuilder: (context, error, stack) {
                                                scheduleMicrotask(_markReady);
                                                return const Center(
                                                  child: Icon(Icons.sentiment_satisfied_alt_rounded, size: 128),
                                                );
                                              },
                                            ),
                                            CustomPaint(
                                              painter: _BuddyFacePainter(
                                                expression: _expression,
                                                blink: _blink,
                                                speaking: _mood == 'speaking',
                                                clock: _idle,
                                                motion: _motion,
                                                action: _action,
                                              ),
                                            ),
                                            CustomPaint(
                                              painter: _BuddyEffectsPainter(
                                                action: _action,
                                                motion: _motion,
                                                clock: _idle,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      Positioned(
                        right: 4,
                        top: 18,
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 220),
                          transitionBuilder: (child, animation) => ScaleTransition(
                            scale: CurvedAnimation(parent: animation, curve: Curves.easeOutBack),
                            child: FadeTransition(opacity: animation, child: child),
                          ),
                          child: _ExpressionBadge(key: ValueKey(_expression), emoji: _emoji(_expression)),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _SpriteProp(
                      icon: Icons.restaurant_rounded,
                      label: l10n.companionObjectSnack,
                      onTap: () => _object('snack'),
                    ),
                    const SizedBox(width: 12),
                    _SpriteProp(
                      icon: Icons.sports_esports_rounded,
                      label: l10n.companionObjectPlay,
                      onTap: () => _object('play'),
                    ),
                    const SizedBox(width: 12),
                    _SpriteProp(
                      icon: Icons.bedtime_rounded,
                      label: l10n.companionObjectRest,
                      onTap: () => _object('rest'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  _BuddyMotion _motionFor(double width, double height) {
    final idle = _idle.value * math.pi * 2;
    var dx = math.sin(idle) * 1.8;
    var dy = math.sin(idle * 2) * 1.6;
    var rotation = math.sin(idle) * 0.012;
    var scaleX = 1 + math.sin(idle) * 0.006;
    var scaleY = 1 + math.sin(idle * 2) * 0.009;
    if (_action == 'idle' || _action == 'rest') return _BuddyMotion(dx, dy, rotation, scaleX, scaleY);

    final t = _motion.value;
    switch (_action) {
      case 'hop':
        dy -= math.sin(math.pi * t) * height * 0.11;
        scaleY += math.sin(math.pi * t) * 0.035;
        scaleX -= math.sin(math.pi * t) * 0.018;
      case 'wave':
        rotation += math.sin(t * math.pi * 4) * 0.07 - 0.025;
        dx += math.sin(t * math.pi * 2) * 5;
      case 'spin':
        scaleX *= math.cos(t * math.pi * 2).abs().clamp(0.22, 1.0);
        rotation += math.sin(t * math.pi * 2) * 0.12;
        dy -= math.sin(math.pi * t) * 18;
      case 'dance':
        dx += math.sin(t * math.pi * 6) * 13;
        rotation += math.sin(t * math.pi * 6) * 0.11;
        scaleX *= 1 - math.sin(t * math.pi * 6).abs() * 0.035;
        scaleY *= 1 + math.sin(t * math.pi * 6).abs() * 0.055;
        dy -= math.sin(t * math.pi * 4).abs() * 5;
      case 'stretch':
        scaleY *= 1 + math.sin(math.pi * t) * 0.105;
        scaleX *= 1 - math.sin(math.pi * t) * 0.045;
        dy -= math.sin(math.pi * t) * 12;
      case 'yawn':
        rotation -= math.sin(math.pi * t) * 0.04;
        scaleY *= 1 + math.sin(math.pi * t) * 0.03;
      case 'shy':
        rotation -= 0.055 * math.sin(math.pi * t);
        dx -= 5 * math.sin(math.pi * t);
        scaleX *= 1 - 0.028 * math.sin(math.pi * t);
        scaleY *= 1 - 0.018 * math.sin(math.pi * t);
      case 'peek':
        dx += math.sin(t * math.pi * 2) * 16;
        rotation += math.sin(t * math.pi * 2) * 0.06;
      case 'cheer':
        dy -= math.sin(math.pi * t) * height * 0.08;
        scaleX *= 1 + math.sin(math.pi * t) * 0.025;
        scaleY *= 1 + math.sin(math.pi * t) * 0.045;
      case 'sneeze':
        dx += math.sin(t * math.pi * 8) * 8;
        rotation += math.sin(t * math.pi * 8) * 0.04;
      case 'rest':
        dy += math.sin(idle) * 1.0;
        scaleY *= 1 + math.sin(idle) * 0.004;
      case 'sleep':
        dy += math.sin(idle) * 0.7;
        scaleY *= 1 + math.sin(idle) * 0.003;
    }
    return _BuddyMotion(dx, dy, rotation, scaleX, scaleY);
  }
}

class _BuddyMotion {
  const _BuddyMotion(this.dx, this.dy, this.rotation, this.scaleX, this.scaleY);
  final double dx;
  final double dy;
  final double rotation;
  final double scaleX;
  final double scaleY;
}

class _ExpressionBadge extends StatelessWidget {
  const _ExpressionBadge({super.key, required this.emoji});
  final String emoji;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.2),
      shape: BoxShape.circle,
      border: Border.all(color: Colors.white.withValues(alpha: 0.28)),
      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 14, offset: const Offset(0, 5))],
    ),
    child: Padding(
      padding: const EdgeInsets.all(7),
      child: Text(emoji, style: const TextStyle(fontSize: 24, height: 1)),
    ),
  );
}

class _BuddyShadow extends StatelessWidget {
  const _BuddyShadow({required this.idle, required this.action, required this.motion});
  final Animation<double> idle;
  final String action;
  final Animation<double> motion;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([idle, motion]),
    builder: (context, _) {
      final t = action == 'idle' ? idle.value * math.pi * 2 : motion.value * math.pi;
      final lift = action == 'hop' || action == 'cheer' ? math.sin(t).abs() : 0.0;
      return Align(
        alignment: Alignment.bottomCenter,
        child: FractionallySizedBox(
          widthFactor: 0.58 - lift * 0.12,
          child: Container(
            height: 18,
            margin: const EdgeInsets.only(bottom: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(50),
              gradient: RadialGradient(
                colors: [
                  Colors.black.withValues(alpha: 0.20 - lift * 0.08),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _BuddyFacePainter extends CustomPainter {
  _BuddyFacePainter({
    required this.expression,
    required this.blink,
    required this.speaking,
    required this.clock,
    required this.motion,
    required this.action,
  }) : super(repaint: Listenable.merge([clock, motion]));

  final _BuddyExpression expression;
  final bool blink;
  final bool speaking;
  final Animation<double> clock;
  final Animation<double> motion;
  final String action;

  static const _ink = Color(0xFF6B3A2C);
  static const _blush = Color(0xFFFF8FA5);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final left = Offset(w * 0.395, h * 0.414);
    final right = Offset(w * 0.605, h * 0.414);
    final eyeWidth = w * 0.041;
    final eyeHeight = h * (blink ? 0.0025 : 0.022);
    final line = Paint()
      ..color = _ink
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = math.max(2.0, w * 0.009);

    // Warm, feathered blush and a small nose bridge keep the drawn face in the
    // same plush material as the body.
    for (final x in [w * 0.292, w * 0.708]) {
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x, h * 0.476), width: w * 0.098, height: h * 0.033),
        Paint()
          ..color = _blush.withValues(alpha: 0.34)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
    }

    switch (expression) {
      case _BuddyExpression.happy || _BuddyExpression.excited:
        _happyEye(canvas, left, eyeWidth, line, flip: false);
        _happyEye(canvas, right, eyeWidth, line, flip: true);
      case _BuddyExpression.sleepy:
        _sleepyEye(canvas, left, eyeWidth, line, flip: false);
        _sleepyEye(canvas, right, eyeWidth, line, flip: true);
      case _BuddyExpression.shy:
        _openEye(canvas, left, eyeWidth, eyeHeight * 0.78, line, lookDown: true);
        _openEye(canvas, right, eyeWidth, eyeHeight * 0.78, line, lookDown: true);
      case _BuddyExpression.surprised:
        _roundEye(canvas, left, eyeWidth * 1.15, line);
        _roundEye(canvas, right, eyeWidth * 1.15, line);
      default:
        _openEye(canvas, left, eyeWidth, eyeHeight, line);
        _openEye(canvas, right, eyeWidth, eyeHeight, line);
    }

    _brows(canvas, size, line);
    _mouth(canvas, size, line, eyeWidth);
  }

  void _openEye(Canvas canvas, Offset c, double width, double height, Paint line, {bool lookDown = false}) {
    final rect = Rect.fromCenter(center: c, width: width * 1.45, height: math.max(3.5, height));
    canvas.drawOval(rect, Paint()..color = _ink.withValues(alpha: 0.88));
    canvas.drawCircle(
      Offset(c.dx - width * 0.24, c.dy - height * 0.27 + (lookDown ? height * 0.1 : 0)),
      math.max(1.4, width * 0.12),
      Paint()..color = Colors.white.withValues(alpha: 0.92),
    );
    final lid = Path()
      ..moveTo(c.dx - width * 0.78, c.dy - height * 0.55)
      ..quadraticBezierTo(c.dx, c.dy - height * 1.08, c.dx + width * 0.78, c.dy - height * 0.52);
    canvas.drawPath(lid, line..strokeWidth = math.max(1.6, line.strokeWidth * 0.72));
  }

  void _roundEye(Canvas canvas, Offset c, double width, Paint line) {
    canvas.drawOval(
      Rect.fromCenter(center: c, width: width * 1.35, height: width * 1.55),
      Paint()..color = _ink.withValues(alpha: 0.92),
    );
    canvas.drawCircle(
      Offset(c.dx - width * 0.22, c.dy - width * 0.3),
      math.max(1.8, width * 0.13),
      Paint()..color = Colors.white.withValues(alpha: 0.96),
    );
  }

  void _happyEye(Canvas canvas, Offset c, double width, Paint line, {required bool flip}) {
    final path = Path()
      ..moveTo(c.dx - width * 0.78, c.dy + width * 0.12)
      ..quadraticBezierTo(c.dx, c.dy - width * 0.72, c.dx + width * 0.78, c.dy + width * 0.12);
    canvas.drawPath(path, line..strokeWidth = math.max(2.4, line.strokeWidth * 0.9));
    if (flip) {
      // A tiny lash on the outer corner keeps the two eyes from looking stamped.
      canvas.drawLine(
        Offset(c.dx + width * 0.76, c.dy + width * 0.05),
        Offset(c.dx + width * 1.05, c.dy + width * 0.19),
        line..strokeWidth *= 0.68,
      );
    }
  }

  void _sleepyEye(Canvas canvas, Offset c, double width, Paint line, {required bool flip}) {
    final path = Path()
      ..moveTo(c.dx - width * 0.8, c.dy - width * 0.04)
      ..quadraticBezierTo(c.dx, c.dy + width * 0.42, c.dx + width * 0.8, c.dy - width * 0.04);
    canvas.drawPath(path, line);
  }

  void _brows(Canvas canvas, Size size, Paint line) {
    final left = Offset(size.width * 0.395, size.height * 0.356);
    final right = Offset(size.width * 0.605, size.height * 0.356);
    final d = size.width * 0.026;
    double tilt = switch (expression) {
      _BuddyExpression.worried || _BuddyExpression.sad => 0.016,
      _BuddyExpression.surprised => -0.012,
      _BuddyExpression.curious => 0.006,
      _ => 0.0,
    };
    final path = Path()
      ..moveTo(left.dx - d, left.dy + tilt * size.height)
      ..quadraticBezierTo(left.dx, left.dy - 2, left.dx + d, left.dy)
      ..moveTo(right.dx - d, right.dy)
      ..quadraticBezierTo(right.dx, right.dy - 2, right.dx + d, right.dy + tilt * size.height);
    canvas.drawPath(path, line..strokeWidth = math.max(1.6, line.strokeWidth * 0.58));
  }

  void _mouth(Canvas canvas, Size size, Paint line, double eyeWidth) {
    final c = Offset(size.width * 0.5, size.height * 0.487);
    final open = speaking ? (0.45 + 0.55 * math.sin(clock.value * math.pi * 10).abs()) : 0.0;
    if (open > 0) {
      final mouth = Rect.fromCenter(
        center: c,
        width: eyeWidth * (1.3 + open * 0.35),
        height: size.height * (0.012 + open * 0.017),
      );
      canvas.drawOval(mouth, Paint()..color = const Color(0xFF7E3D3C));
      canvas.drawOval(
        Rect.fromCenter(
          center: c.translate(0, mouth.height * 0.18),
          width: mouth.width * 0.52,
          height: mouth.height * 0.4,
        ),
        Paint()..color = const Color(0xFFFFA7A0),
      );
      return;
    }
    final path = switch (expression) {
      _BuddyExpression.happy || _BuddyExpression.excited || _BuddyExpression.shy =>
        Path()
          ..moveTo(c.dx - eyeWidth * 0.75, c.dy - 1)
          ..cubicTo(
            c.dx - eyeWidth * 0.3,
            c.dy + size.height * 0.022,
            c.dx + eyeWidth * 0.3,
            c.dy + size.height * 0.022,
            c.dx + eyeWidth * 0.75,
            c.dy - 1,
          ),
      _BuddyExpression.worried || _BuddyExpression.sad =>
        Path()
          ..moveTo(c.dx - eyeWidth * 0.66, c.dy + size.height * 0.012)
          ..quadraticBezierTo(c.dx, c.dy - size.height * 0.009, c.dx + eyeWidth * 0.66, c.dy + size.height * 0.012),
      _BuddyExpression.surprised =>
        Path()..addOval(Rect.fromCenter(center: c, width: eyeWidth * 0.72, height: size.height * 0.022)),
      _BuddyExpression.curious =>
        Path()
          ..moveTo(c.dx - eyeWidth * 0.34, c.dy)
          ..quadraticBezierTo(c.dx, c.dy + size.height * 0.008, c.dx + eyeWidth * 0.46, c.dy - 2),
      _BuddyExpression.sleepy =>
        Path()
          ..moveTo(c.dx - eyeWidth * 0.52, c.dy)
          ..quadraticBezierTo(c.dx, c.dy + size.height * 0.012, c.dx + eyeWidth * 0.52, c.dy),
      _ =>
        Path()
          ..moveTo(c.dx - eyeWidth * 0.54, c.dy)
          ..quadraticBezierTo(c.dx, c.dy + size.height * 0.009, c.dx + eyeWidth * 0.54, c.dy),
    };
    canvas.drawPath(path, line..strokeWidth = math.max(1.8, line.strokeWidth * 0.72));
  }

  @override
  bool shouldRepaint(_BuddyFacePainter old) =>
      old.expression != expression || old.blink != blink || old.speaking != speaking || old.action != action;
}

class _BuddyEffectsPainter extends CustomPainter {
  _BuddyEffectsPainter({required this.action, required this.motion, required this.clock})
    : super(repaint: Listenable.merge([motion, clock]));
  final String action;
  final Animation<double> motion;
  final Animation<double> clock;

  @override
  void paint(Canvas canvas, Size size) {
    final t = action == 'idle' ? clock.value : motion.value;
    final items = switch (action) {
      'wave' => [('👋', 0.84, 0.29, 28.0)],
      'dance' => [('🎵', 0.18, 0.24, 24.0), ('✨', 0.82, 0.20, 20.0)],
      'spin' => [('💫', 0.80, 0.22, 27.0)],
      'cheer' || 'hop' => [('✨', 0.18, 0.20, 23.0), ('⭐', 0.84, 0.31, 20.0)],
      'shy' || 'hug' => [('💗', 0.18, 0.28, 21.0), ('💗', 0.83, 0.22, 18.0)],
      'peek' => [('👀', 0.17, 0.26, 20.0)],
      'rest' || 'sleep' => [('💤', 0.80, 0.22, 24.0)],
      'stretch' => [('✨', 0.82, 0.24, 22.0)],
      'sneeze' => [('💨', 0.17, 0.40, 24.0)],
      _ => const [],
    };
    for (var i = 0; i < items.length; i++) {
      final (emoji, x, y, fontSize) = items[i];
      final phase = (t + i * 0.28) % 1;
      final opacity = math.sin(math.pi * phase).clamp(0.0, 1.0);
      final painter = TextPainter(
        text: TextSpan(
          text: emoji,
          style: TextStyle(
            fontSize: fontSize,
            color: Colors.white.withValues(alpha: opacity),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final dx = size.width * x + math.sin(phase * math.pi * 2) * 5;
      final dy = size.height * y - phase * 24;
      canvas.save();
      canvas.translate(dx, dy);
      painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_BuddyEffectsPainter old) => old.action != action;
}

class _SpriteProp extends StatelessWidget {
  const _SpriteProp({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white.withValues(alpha: 0.16),
          border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
        ),
        child: Icon(icon, color: Colors.white, size: 20),
      ),
    ),
  );
}
