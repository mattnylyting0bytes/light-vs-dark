import 'dart:math' as math;
import 'dart:typed_data';

import '../model/day_phase.dart';

/// Pure-Dart synthesizer creating crisp 16-bit mono PCM WAV sound effects.
abstract final class WavSynthesizer {
  static const int _sampleRate = 22050;

  static Uint8List generate(GameSound sound) {
    switch (sound) {
      case GameSound.train:
        return _encodeWav(_notes(<_Note>[
          const _Note(frequency: 523.25, durationSeconds: 0.07, amplitude: 0.35),
          const _Note(frequency: 659.25, durationSeconds: 0.09, amplitude: 0.35),
        ]));
      case GameSound.hit:
        return _encodeWav(_generateHit());
      case GameSound.order:
        return _encodeWav(_notes(<_Note>[
          const _Note(frequency: 392.0, durationSeconds: 0.06, amplitude: 0.32),
          const _Note(frequency: 523.25, durationSeconds: 0.09, amplitude: 0.32),
        ], squareWave: true));
      case GameSound.phaseChange:
        return _encodeWav(_notes(<_Note>[
          const _Note(frequency: 329.63, durationSeconds: 0.10, amplitude: 0.30),
          const _Note(frequency: 440.0, durationSeconds: 0.10, amplitude: 0.30),
          const _Note(frequency: 587.33, durationSeconds: 0.14, amplitude: 0.32),
        ]));
      case GameSound.victory:
        return _encodeWav(_notes(<_Note>[
          const _Note(frequency: 523.25, durationSeconds: 0.11, amplitude: 0.36),
          const _Note(frequency: 659.25, durationSeconds: 0.11, amplitude: 0.36),
          const _Note(frequency: 783.99, durationSeconds: 0.11, amplitude: 0.36),
          const _Note(frequency: 1046.50, durationSeconds: 0.22, amplitude: 0.38),
        ]));
      case GameSound.defeat:
        return _encodeWav(_notes(<_Note>[
          const _Note(frequency: 440.0, durationSeconds: 0.15, amplitude: 0.34),
          const _Note(frequency: 349.23, durationSeconds: 0.15, amplitude: 0.34),
          const _Note(frequency: 293.66, durationSeconds: 0.24, amplitude: 0.36),
        ]));
    }
  }

  static List<int> _notes(List<_Note> sequence, {bool squareWave = false}) {
    final List<int> samples = <int>[];
    for (final _Note note in sequence) {
      final int count = (_sampleRate * note.durationSeconds).round();
      for (int i = 0; i < count; i++) {
        final double t = i / _sampleRate;
        final double env = _envelope(i, count);
        final double phase = 2.0 * math.pi * note.frequency * t;
        final double wave = squareWave ? (math.sin(phase) >= 0.0 ? 1.0 : -1.0) : math.sin(phase);
        samples.add((wave * note.amplitude * env * 32767.0).round().clamp(-32768, 32767));
      }
    }
    return samples;
  }

  static List<int> _generateHit() {
    final int count = (_sampleRate * 0.08).round();
    final List<int> samples = <int>[];
    final math.Random rng = math.Random(42);
    for (int i = 0; i < count; i++) {
      final double progress = i / count;
      final double freq = 180.0 - 110.0 * progress;
      final double thud = math.sin(2.0 * math.pi * freq * (i / _sampleRate));
      final double noise = (rng.nextDouble() * 2.0 - 1.0) * (1.0 - progress);
      final double env = 1.0 - progress;
      final double mixed = (thud * 0.65 + noise * 0.35) * env * 0.45;
      samples.add((mixed * 32767.0).round().clamp(-32768, 32767));
    }
    return samples;
  }

  static double _envelope(int index, int total) {
    final int attack = math.min(180, total ~/ 5);
    final int release = math.min(450, total ~/ 3);
    if (index < attack && attack > 0) {
      return index / attack;
    }
    final int fromEnd = total - 1 - index;
    if (fromEnd < release && release > 0) {
      return fromEnd / release;
    }
    return 1.0;
  }

  static Uint8List _encodeWav(List<int> pcmSamples) {
    final int dataLength = pcmSamples.length * 2;
    final int totalLength = 44 + dataLength;
    final ByteData buffer = ByteData(totalLength);

    void writeAscii(int offset, String value) {
      for (int i = 0; i < value.length; i++) {
        buffer.setUint8(offset + i, value.codeUnitAt(i));
      }
    }

    writeAscii(0, 'RIFF');
    buffer.setUint32(4, 36 + dataLength, Endian.little);
    writeAscii(8, 'WAVE');
    writeAscii(12, 'fmt ');
    buffer.setUint32(16, 16, Endian.little); // PCM chunk size
    buffer.setUint16(20, 1, Endian.little); // PCM format
    buffer.setUint16(22, 1, Endian.little); // mono
    buffer.setUint32(24, _sampleRate, Endian.little);
    buffer.setUint32(28, _sampleRate * 2, Endian.little); // byte rate
    buffer.setUint16(32, 2, Endian.little); // block align
    buffer.setUint16(34, 16, Endian.little); // bits per sample
    writeAscii(36, 'data');
    buffer.setUint32(40, dataLength, Endian.little);

    for (int i = 0; i < pcmSamples.length; i++) {
      buffer.setInt16(44 + i * 2, pcmSamples[i], Endian.little);
    }

    return buffer.buffer.asUint8List();
  }
}

class _Note {
  const _Note({
    required this.frequency,
    required this.durationSeconds,
    required this.amplitude,
  });

  final double frequency;
  final double durationSeconds;
  final double amplitude;
}
