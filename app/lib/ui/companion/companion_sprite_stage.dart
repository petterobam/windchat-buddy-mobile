// The built-in 花小呆 companion. It deliberately uses the shipped pixel pet
// pack rather than pretending PNG sheets are a Live2D model: no network, no
// proprietary runtime and no extra asset download on first launch.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../pets/pet_pack.dart';
import '../../pets/pet_signals.dart';
import '../../pets/pet_state.dart';
import '../pets/pet_sprite.dart';
import 'companion_chrome.dart';
import 'companion_stage.dart';

class CompanionSpriteStage extends ConsumerStatefulWidget {
  const CompanionSpriteStage({super.key, required this.controller, required this.events});

  final CompanionStageController controller;
  final CompanionStageEvents events;

  @override
  ConsumerState<CompanionSpriteStage> createState() => _CompanionSpriteStageState();
}

class _CompanionSpriteStageState extends ConsumerState<CompanionSpriteStage> {
  PetAnimation? _anim;
  Timer? _returnToIdle;
  bool _ready = false;
  bool _paused = false;
  String _mood = 'idle';
  double _energy = 0.75;

  @override
  void initState() {
    super.initState();
    widget.controller.attachLive(_command);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _markReady();
    });
  }

  void _markReady() {
    if (_ready) return;
    _ready = true;
    widget.events.onReady();
  }

  @override
  void dispose() {
    widget.controller.detachLive(_command);
    _returnToIdle?.cancel();
    super.dispose();
  }

  void _touch(TapUpDetails detail, {required String kind}) {
    final size = context.size ?? const Size(1, 1);
    final zone = detail.localPosition.dy < size.height * 0.52 ? 'face' : 'body';
    final left = detail.localPosition.dx < size.width / 2;
    _react(zone, kind, left: left);
  }

  void _react(String zone, String kind, {bool left = false}) {
    widget.events.onTouch(zone, kind);
    final animation = switch ((zone, kind)) {
      ('face', _) => 'shy',
      ('body', 'tease') => 'dance',
      ('body', 'hug') => 'shy',
      ('body', 'pat') when left => 'wave',
      ('body', 'pat') => 'peek',
      _ => 'peek',
    };
    _play(animation, thenIdle: true);
  }

  void _play(String name, {bool thenIdle = false}) {
    final pack = ref.read(petPackProvider('windbuddy')).value;
    final anim = pack?.animations[name];
    if (anim == null) return;
    setState(() => _anim = anim);
    _returnToIdle?.cancel();
    if (thenIdle && (pack?.playOf(anim) ?? 0) > 0) {
      _returnToIdle = Timer(Duration(milliseconds: pack!.playOf(anim)), () {
        if (mounted) setState(() => _anim = null);
      });
    }
  }

  void _command(String type, Map<String, Object?> args) {
    if (!mounted) return;
    final pack = ref.read(petPackProvider('windbuddy')).value;
    switch (type) {
      case 'pause':
        setState(() => _paused = true);
      case 'resume':
        setState(() => _paused = false);
      case 'mood':
        final mood = args['mood']?.toString() ?? 'idle';
        _mood = mood;
        setState(() {
          _anim = switch (mood) {
            'thinking' => pack?.animations['thinking'],
            'speaking' => pack?.animations['conducting'],
            'listening' => pack?.animations['idle-look'],
            _ => null,
          };
        });
      case 'emotion':
        final name = args['name']?.toString() ?? '';
        _play(switch (name) {
          'happy' => 'cheer',
          'surprised' => 'peek',
          'shy' || 'worried' || 'calm' => 'shy',
          _ => 'idle-look',
        }, thenIdle: true);
      case 'action':
        final name = args['name']?.toString() ?? '';
        _play(switch (name) {
          'hop' => 'roam-hop',
          'wave' => 'wave',
          'spin' => 'spin',
          'dance' => 'dance',
          'stretch' => 'stretch',
          'yawn' => 'yawn',
          'shy' => 'shy',
          'peek' => 'peek',
          'cheer' => 'cheer',
          'sit' => 'sit',
          'sneeze' => 'sneeze',
          'nodSmall' || 'tilt' => 'idle-look',
          'shake' => 'sneeze',
          _ => 'idle-look',
        }, thenIdle: true);
      case 'activity':
        final name = args['name']?.toString() ?? '';
        _play(switch (name) {
          'snack' => 'happy',
          'play' => 'dance',
          'rest' || 'sleep' => 'sleeping',
          _ => 'idle',
        });
      case 'say':
        _play('conducting');
      case 'beat':
        _play('happy', thenIdle: true);
      case 'quiet':
        setState(() => _anim = null);
      case 'wake':
        widget.events.onWake();
        _play('waking', thenIdle: true);
      case 'vitals':
        final energy = args['energy'];
        if (energy is num) {
          _energy = energy.toDouble().clamp(0, 1);
          if (_energy < 0.2 && _mood == 'idle') {
            setState(() => _anim = pack?.animations['sleeping']);
          }
        }
      case 'prop' || 'glance' || 'beckon' || 'place' || 'adapter' || 'mouth' || 'level' || 'activity-level':
        // The pixel stage owns its presentation; these Live2D-facing commands
        // have no direct sheet equivalent.
        break;
    }
  }

  void _object(String id) {
    widget.events.onObject(id);
    widget.events.onActivity(id);
    _play(switch (id) {
      'snack' => 'happy',
      'play' => 'dance',
      _ => 'sleeping',
    });
  }

  @override
  Widget build(BuildContext context) {
    final pack = ref.watch(petPackProvider('windbuddy')).value;
    if (pack != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _markReady();
      });
    }
    final anim = _anim ?? pack?.animFor(PetStateName.idle);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final height = MediaQuery.sizeOf(context).height;
    final bodyHeight = (height * 0.34).clamp(160.0, 320.0);
    final scale = pack == null ? 1.0 : (bodyHeight * dpr / pack.contentBox.height).round().clamp(1, 1000) / dpr;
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
                    center: const Alignment(0, 0.12),
                    radius: 0.72,
                    colors: [Theme.of(context).colorScheme.primary.withValues(alpha: 0.13), Colors.transparent],
                  ),
                ),
              ),
            ),
          ),
          if (pack == null || anim == null)
            const Center(child: CircularProgressIndicator(strokeWidth: 2))
          else
            Center(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (detail) => _touch(detail, kind: 'pat'),
                onDoubleTap: () => _react('body', 'tease'),
                onLongPress: () => _react('body', 'hug'),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PetSprite(
                      pack: pack,
                      anim: anim,
                      scale: scale,
                      paused: _paused,
                      onEnd: () {
                        if (mounted && _anim != null && !_anim!.loop) {
                          setState(() => _anim = null);
                        }
                      },
                    ),
                    const SizedBox(height: 20),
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
            ),
        ],
      ),
    );
  }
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
