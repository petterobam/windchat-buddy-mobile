// The 有风 Buddy launch timeline: every beat is ordered, arrives within the total,
// and starts/ends on stable values so the native icon can hand over without a jump.

import 'package:dsh_app/launch/brand_motion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final total = BrandMotion.total.inMilliseconds;

  test('the timeline is ordered and complete', () {
    final spans = [
      BrandMotion.backdrop,
      BrandMotion.watermark,
      BrandMotion.icon,
      BrandMotion.orbit,
      BrandMotion.wordmark,
      BrandMotion.sweep,
    ];
    for (final span in spans) {
      expect(span.$1, greaterThanOrEqualTo(0));
      expect(span.$2, greaterThan(span.$1));
      expect(span.$2, lessThanOrEqualTo(total.toDouble()));
    }
    expect(BrandMotion.backdrop.$2, lessThan(BrandMotion.watermark.$2));
    expect(BrandMotion.icon.$1, lessThan(BrandMotion.orbit.$1));
    expect(BrandMotion.orbit.$1, lessThan(BrandMotion.wordmark.$1));
    expect(BrandMotion.wordmark.$1, lessThan(BrandMotion.sweep.$1));
  });

  test('the icon starts and lands at the native scale', () {
    expect(BrandMotion.iconScale(0), closeTo(1, 1e-12));
    expect(BrandMotion.iconScale(total.toDouble()), closeTo(1, 1e-12));
    expect(BrandMotion.iconScale(580), lessThan(1));
  });

  test('the watermark opens monotonically after its delay', () {
    expect(BrandMotion.sealScale(0), lessThan(1));
    var previous = BrandMotion.sealScale(BrandMotion.watermark.$1);
    for (var t = BrandMotion.watermark.$1 + 20; t <= BrandMotion.watermark.$2; t += 20) {
      final value = BrandMotion.sealScale(t);
      expect(value, greaterThanOrEqualTo(previous - 0.03));
      previous = value;
    }
  });

  test('the wordmark rises once and is present at rest', () {
    expect(BrandMotion.wordmarkOpacity(0), 0);
    expect(BrandMotion.wordmarkOpacity(total.toDouble()), greaterThan(0.8));
    expect(BrandMotion.wordmarkLift(BrandMotion.wordmark.$1), closeTo(14, 1e-9));
    expect(BrandMotion.wordmarkLift(BrandMotion.wordmark.$2), closeTo(0, 1e-9));
  });

  test('the orbit dissolves before the lockup settles', () {
    expect(BrandMotion.orbitOpacity(BrandMotion.orbit.$1), closeTo(0, 1e-9));
    expect(BrandMotion.orbitOpacity((BrandMotion.orbit.$1 + BrandMotion.orbit.$2) / 2), greaterThan(0.7));
    expect(BrandMotion.orbitOpacity(BrandMotion.orbit.$2), closeTo(0, 1e-9));
  });

  test('the palette carries the mascot flower and the gold agent note', () {
    expect(BrandMotion.colors, hasLength(5));
    expect(BrandMotion.colors.first, const Color(0xFFF04443));
    expect(BrandMotion.colors.last, const Color(0xFFA27ACA));
  });
}
