import 'dart:typed_data';

import 'package:dsh_app/speech/voice_cloud.dart';
import 'package:dsh_app/voice/streaming_asr.dart';
import 'package:dsh_app/ui/chat/voice/voice_bridge.dart';
import 'package:flutter_test/flutter_test.dart';

class _FileBridge implements VoiceBridge {
  Uint8List? seen;
  String? language;

  @override
  Future<String?> transcribeRecording(Uint8List wav, {String? language}) async {
    seen = wav;
    this.language = language;
    return ' 你好 ';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}


class _Decoder implements StreamingAsrDecoder {
  var _text = '';
  @override
  void feed(Float32List samples) {
    if (samples.isNotEmpty) _text = '本地语音';
  }
  @override
  String get text => _text;
  @override
  bool get isEndpoint => false;
  @override
  void reset() => _text = '';
  @override
  void finish() {}
  @override
  void close() {}
}

Uint8List _wav(int samples) {
  final pcm = Uint8List(samples * 2);
  final out = BytesBuilder()
    ..add('RIFF'.codeUnits)
    ..add((36 + pcm.length).toBytes())
    ..add('WAVEfmt '.codeUnits)
    ..add([16, 0, 0, 0, 1, 0, 1, 0, 0x80, 0x3e, 0, 0, 0, 0x7d, 0, 0, 2, 0, 16, 0])
    ..add('data'.codeUnits)
    ..add(pcm.length.toBytes())
    ..add(pcm);
  return out.takeBytes();
}

extension on int {
  List<int> toBytes() => [this & 255, (this >> 8) & 255, (this >> 16) & 255, (this >> 24) & 255];
}

void main() {

  test('downloaded streaming ASR transcribes a whole WAV without cloud credentials', () async {
    final asr = StreamingAsrVoiceCloud(
      const StreamingAsrModel(encoder: 'e', decoder: 'd', joiner: 'j', tokens: 't'),
      create: () => StreamingAsr(createDecoder: (_) => _Decoder()),
    );
    expect(await asr.transcribe(_wav(320)), '本地语音');
    asr.close();
  });

  test('system file recognition carries the whole call recording', () async {
    final bridge = _FileBridge();
    final cloud = SystemVoiceCloud(bridge);
    final wav = Uint8List.fromList([1, 2, 3, 4]);
    expect(await cloud.transcribe(wav), '你好');
    expect(bridge.seen, wav);
    expect(cloud.maxSeconds, 300);
  });
}
