import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'transport.dart';

/// A data-plane leg that carries the same Noise transport session after a
/// live Relay -> direct upgrade. Frames include the Noise counter because the
/// old Relay and the new DataChannel can arrive out of order during switchover.
abstract interface class SequencedOutboundTransport {
  RemoteTransportMode get mode;

  Future<void> sendSequenced(int counter, Uint8List ciphertext);

  void onSequencedMessage(void Function(int counter, Uint8List ciphertext) callback);

  void onClosed(void Function(RemoteTransportClosed reason) callback);

  Future<void> close();
}

/// The secure-channel operations needed to activate a live upgraded leg.
abstract interface class UpgradeableSecureChannel {
  bool get isClosed;

  RemoteTransportMode get mode;

  void attachIncomingLeg(SequencedOutboundTransport leg);

  void detachIncomingLeg(SequencedOutboundTransport leg);

  Future<int> switchOutboundLeg(SequencedOutboundTransport leg);
}

const int upgradedFrameHeaderBytes = 12;
const int maxReorderBufferedFrames = 256;
const int maxReorderBufferedBytes = 4 * 1024 * 1024;
const Duration defaultReorderGapTimeout = Duration(seconds: 5);
const List<int> _magic = [0x44, 0x53, 0x48, 0x55]; // DSHU

Uint8List wrapUpgradedTransportFrame(int counter, Uint8List ciphertext) {
  if (counter < 0) throw ArgumentError.value(counter, 'counter');
  final out = Uint8List(upgradedFrameHeaderBytes + ciphertext.length);
  out.setRange(0, _magic.length, _magic);
  ByteData.sublistView(out, 4, upgradedFrameHeaderBytes).setUint64(0, counter, Endian.big);
  out.setRange(upgradedFrameHeaderBytes, out.length, ciphertext);
  return out;
}

({int counter, Uint8List ciphertext}) unwrapUpgradedTransportFrame(Uint8List frame) {
  if (frame.length < upgradedFrameHeaderBytes ||
      frame[0] != _magic[0] ||
      frame[1] != _magic[1] ||
      frame[2] != _magic[2] ||
      frame[3] != _magic[3]) {
    throw const FormatException('Invalid upgraded transport frame header.');
  }
  final counter = ByteData.sublistView(frame, 4, upgradedFrameHeaderBytes).getUint64(0, Endian.big);
  return (counter: counter, ciphertext: Uint8List.sublistView(frame, upgradedFrameHeaderBytes));
}

/// Bounded out-of-order ciphertext buffer used while frames are draining from
/// the previous leg and the new DataChannel.
class SequencedCiphertextReorderBuffer {
  SequencedCiphertextReorderBuffer({
    this.maxFrames = maxReorderBufferedFrames,
    this.maxBytes = maxReorderBufferedBytes,
    this.gapTimeout = defaultReorderGapTimeout,
    required this.onGapTimeout,
  });

  final int maxFrames;
  final int maxBytes;
  final Duration gapTimeout;
  final void Function(int missingCounter) onGapTimeout;
  final SplayTreeMap<int, Uint8List> _pending = SplayTreeMap();
  int _bufferedBytes = 0;
  Timer? _gapTimer;
  int? _gapCounter;

  int get size => _pending.length;
  int get bytes => _bufferedBytes;

  void push(int counter, int expectedCounter, Uint8List ciphertext) {
    if (counter <= expectedCounter) {
      throw const FormatException('Ciphertext counter is duplicated or out of order.');
    }
    if (_pending.containsKey(counter)) {
      throw const FormatException('Duplicate buffered ciphertext counter.');
    }
    if (_pending.length >= maxFrames || _bufferedBytes + ciphertext.length > maxBytes) {
      throw const FormatException('Cross-transport reorder buffer exceeded its limit.');
    }
    final copy = Uint8List.fromList(ciphertext);
    _pending[counter] = copy;
    _bufferedBytes += copy.length;
    _armGapTimer(expectedCounter);
  }

  Uint8List? takeNext(int expectedCounter) {
    final hit = _pending.remove(expectedCounter);
    if (hit == null) {
      if (_pending.isEmpty) {
        _clearGapTimer();
      } else {
        _armGapTimer(expectedCounter);
      }
      return null;
    }
    _bufferedBytes -= hit.length;
    if (_pending.isEmpty) {
      _clearGapTimer();
    } else {
      _armGapTimer(expectedCounter + 1);
    }
    return hit;
  }

  void onExpectedAdvanced(int nextExpectedCounter) {
    if (_pending.isEmpty) {
      _clearGapTimer();
    } else {
      _armGapTimer(nextExpectedCounter);
    }
  }

  void clear() {
    _clearGapTimer();
    _pending.clear();
    _bufferedBytes = 0;
  }

  void _armGapTimer(int expectedCounter) {
    if (_gapCounter == expectedCounter && _gapTimer != null) return;
    _clearGapTimer();
    _gapCounter = expectedCounter;
    _gapTimer = Timer(gapTimeout, () {
      _gapTimer = null;
      if (_pending.isNotEmpty) onGapTimeout(expectedCounter);
    });
  }

  void _clearGapTimer() {
    _gapTimer?.cancel();
    _gapTimer = null;
    _gapCounter = null;
  }
}
