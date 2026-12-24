import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lightvsdark/game/audio/wav_synthesizer.dart';
import 'package:lightvsdark/game/model/day_phase.dart';

void main() {
  group('WavSynthesizer', () {
    test('generates valid non-silent RIFF/WAVE bytes for all 6 sounds', () {
      final List<Uint8List> allBuffers = <Uint8List>[];

      for (final GameSound sound in GameSound.values) {
        final Uint8List bytes = WavSynthesizer.generate(sound);
        expect(bytes.length, greaterThan(100), reason: '$sound WAV too short');

        expect(String.fromCharCodes(bytes.sublist(0, 4)), 'RIFF');
        expect(String.fromCharCodes(bytes.sublist(8, 12)), 'WAVE');
        expect(String.fromCharCodes(bytes.sublist(12, 16)), 'fmt ');
        expect(String.fromCharCodes(bytes.sublist(36, 40)), 'data');

        bool hasNonZeroSample = false;
        for (int i = 44; i < bytes.length; i++) {
          if (bytes[i] != 0) {
            hasNonZeroSample = true;
            break;
          }
        }
        expect(hasNonZeroSample, isTrue, reason: '$sound PCM payload is silent');
        allBuffers.add(bytes);
      }

      // Every sound should be distinct.
      for (int i = 0; i < allBuffers.length; i++) {
        for (int j = i + 1; j < allBuffers.length; j++) {
          expect(allBuffers[i], isNot(equals(allBuffers[j])));
        }
      }
    });
  });
}
