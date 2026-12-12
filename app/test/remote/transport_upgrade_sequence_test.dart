import 'dart:typed_data';

import 'package:dsh_remote/src/transport/upgrade_sequence.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('upgraded transport frame preserves counter and ciphertext', () {
    final ciphertext = Uint8List.fromList([1, 2, 3, 4, 5]);
    final frame = wrapUpgradedTransportFrame(42, ciphertext);
    final parsed = unwrapUpgradedTransportFrame(frame);

    expect(parsed.counter, 42);
    expect(parsed.ciphertext, ciphertext);
  });

  test('reorder buffer drains a fast upgraded leg after the Relay gap arrives', () {
    final reorder = SequencedCiphertextReorderBuffer(onGapTimeout: (missing) => fail('unexpected gap $missing'));
    reorder.push(3, 1, Uint8List.fromList([3]));
    reorder.push(2, 1, Uint8List.fromList([2]));

    expect(reorder.takeNext(1), isNull);
    expect(reorder.takeNext(2), [2]);
    expect(reorder.takeNext(3), [3]);
    reorder.clear();
  });

  test('reorder buffer enforces duplicate and ordering failures', () {
    final reorder = SequencedCiphertextReorderBuffer(onGapTimeout: (_) {});
    expect(() => reorder.push(1, 1, Uint8List.fromList([1])), throwsA(isA<FormatException>()));
    reorder.push(3, 1, Uint8List.fromList([3]));
    expect(() => reorder.push(3, 1, Uint8List.fromList([3])), throwsA(isA<FormatException>()));
  });
}
