// 有风 Buddy's cold-start motion.
//
// The system's launcher picture is already the final icon, so the hand-off is a
// continuation rather than a jump: the blurred Huace seal wakes up, HuaxiaoDai
// settles into place, the agent ribbon draws a breath of light, and the wordmark
// arrives underneath. The whole sequence is deliberately shorter than the old
// mascot launch so a commuter can get back to work quickly.
//
//   0–420      the studio gradient rises over the system splash
//   120–1050   the Huace seal blooms as a soft red watermark
//   180–980    the icon takes a light breath and settles
//   420–1450   petal-light and the teal/gold agent orbit travel outward
//   1050–1850  the wordmark and the three-word promise rise into place
//   1550–2250  a light sweep passes over the lockup
//   2350       end

import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The launch's timing in one place, shared by the painter and its tests.
abstract final class BrandMotion {
  static const total = Duration(milliseconds: 2350);

  static const backdrop = (0.0, 420.0);
  static const watermark = (120.0, 1050.0);
  static const icon = (180.0, 980.0);
  static const orbit = (420.0, 1450.0);
  static const wordmark = (1050.0, 1850.0);
  static const sweep = (1550.0, 2250.0);

  static const colors = <Color>[
    Color(0xFFF04443),
    Color(0xFFF08A2B),
    Color(0xFF58A3D9),
    Color(0xFF75B66D),
    Color(0xFFA27ACA),
  ];

  /// Local 0…1 progress inside [span], clamped outside it.
  static double at(double milliseconds, (double, double) span) =>
      ((milliseconds - span.$1) / (span.$2 - span.$1)).clamp(0.0, 1.0);

  static double easeOut(double value) => 1 - math.pow(1 - value, 3).toDouble();

  static double easeInOut(double value) =>
      value < 0.5 ? 4 * value * value * value : 1 - math.pow(-2 * value + 2, 3).toDouble() / 2;

  /// A breath that starts and ends exactly on the native icon's scale.
  static double iconScale(double milliseconds) {
    final p = at(milliseconds, icon);
    return 1 - 0.055 * math.sin(math.pi * p) + 0.018 * math.sin(math.pi * 2 * p) * (1 - p);
  }

  /// The seal starts slightly smaller than its resting scale and keeps drifting
  /// outward, as if the red seal were being pressed into the film stock.
  static double sealScale(double milliseconds) {
    final p = easeOut(at(milliseconds, watermark));
    return 0.82 + 0.18 * p + 0.012 * math.sin(milliseconds / 170);
  }

  static double orbitOpacity(double milliseconds) {
    final p = at(milliseconds, orbit);
    return (math.sin(math.pi * p) * 0.82).clamp(0.0, 0.82);
  }

  static double wordmarkOpacity(double milliseconds) {
    final p = at(milliseconds, wordmark);
    return easeOut(p) * (1 - 0.12 * at(milliseconds, sweep));
  }

  static double wordmarkLift(double milliseconds) => 14 * (1 - easeOut(at(milliseconds, wordmark)));
}
