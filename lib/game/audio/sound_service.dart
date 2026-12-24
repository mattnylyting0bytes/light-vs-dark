import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

import '../model/day_phase.dart';
import 'wav_synthesizer.dart';

/// Abstraction for playing game sound effects so tests stay platform-free.
abstract interface class SoundService {
  bool get isMuted;
  void setMuted(bool muted);
  Future<void> play(GameSound sound);
  void dispose();
}

/// Safe no-op sound service used in headless unit and widget tests.
class NoopSoundService implements SoundService {
  bool _muted = false;
  final List<GameSound> playedSounds = <GameSound>[];

  @override
  bool get isMuted => _muted;

  @override
  void setMuted(bool muted) {
    _muted = muted;
  }

  @override
  Future<void> play(GameSound sound) async {
    if (_muted) {
      return;
    }
    playedSounds.add(sound);
  }

  @override
  void dispose() {}
}

/// Plays synthesized retro WAV sound effects via a small `audioplayers` pool.
class AudioPlayersSoundService implements SoundService {
  AudioPlayersSoundService() {
    for (final GameSound sound in GameSound.values) {
      _wavCache[sound] = WavSynthesizer.generate(sound);
    }
    for (int i = 0; i < _poolSize; i++) {
      _players.add(AudioPlayer());
    }
  }

  static const int _poolSize = 4;
  static const int _hitMinIntervalMs = 120;

  final Map<GameSound, Uint8List> _wavCache = <GameSound, Uint8List>{};
  final List<AudioPlayer> _players = <AudioPlayer>[];
  int _nextPlayerIndex = 0;
  int _lastHitTimeMs = 0;
  bool _muted = false;
  bool _disposed = false;

  @override
  bool get isMuted => _muted;

  @override
  void setMuted(bool muted) {
    _muted = muted;
  }

  @override
  Future<void> play(GameSound sound) async {
    if (_muted || _disposed || _players.isEmpty) {
      return;
    }

    if (sound == GameSound.hit) {
      final int nowMs = DateTime.now().millisecondsSinceEpoch;
      if (nowMs - _lastHitTimeMs < _hitMinIntervalMs) {
        return;
      }
      _lastHitTimeMs = nowMs;
    }

    final Uint8List? bytes = _wavCache[sound];
    if (bytes == null) {
      return;
    }

    final AudioPlayer player = _players[_nextPlayerIndex];
    _nextPlayerIndex = (_nextPlayerIndex + 1) % _players.length;
    try {
      await player.stop();
      await player.play(BytesSource(bytes, mimeType: 'audio/wav'));
    } catch (error) {
      debugPrint('Audio playback failed for $sound: $error');
    }
  }

  @override
  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    for (final AudioPlayer player in _players) {
      player.dispose();
    }
    _players.clear();
  }
}
