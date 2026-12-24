import 'dart:async';
import 'dart:ui' as ui;

import '../model/day_phase.dart';
import '../model/kingdom_side.dart';
import 'pixel_art_generator.dart';

/// Decodes and caches all procedural pixel-art sprite frames as [ui.Image]s.
class SpriteCache {
  final Map<String, ui.Image> _images = <String, ui.Image>{};
  bool _isLoaded = false;
  bool _isLoading = false;
  bool _disposed = false;

  bool get isLoaded => _isLoaded;

  String _key(
    KingdomSide side,
    SpriteUnitKind kind,
    UnitAnimationState animation,
    int frameIndex,
  ) =>
      '${side.name}_${kind.name}_${animation.name}_$frameIndex';

  Future<void> loadAll() async {
    if (_isLoaded || _isLoading || _disposed) {
      return;
    }
    _isLoading = true;

    final List<Future<void>> tasks = <Future<void>>[];
    for (final KingdomSide side in KingdomSide.values) {
      for (final SpriteUnitKind kind in SpriteUnitKind.values) {
        for (final UnitAnimationState anim in UnitAnimationState.values) {
          final int frames = PixelArtGenerator.frameCountFor(anim);
          for (int f = 0; f < frames; f++) {
            final PixelSpriteData data = PixelArtGenerator.generate(
              side: side,
              kind: kind,
              animation: anim,
              frameIndex: f,
            );
            final String cacheKey = _key(side, kind, anim, f);
            tasks.add(_decodeAndStore(cacheKey, data));
          }
        }
      }
    }

    await Future.wait(tasks);
    _isLoading = false;
    if (!_disposed) {
      _isLoaded = true;
    }
  }

  Future<void> _decodeAndStore(String cacheKey, PixelSpriteData data) {
    final Completer<void> completer = Completer<void>();
    ui.decodeImageFromPixels(
      data.rgba,
      data.width,
      data.height,
      ui.PixelFormat.rgba8888,
      (ui.Image image) {
        if (_disposed) {
          image.dispose();
        } else {
          _images[cacheKey] = image;
        }
        completer.complete();
      },
    );
    return completer.future;
  }

  ui.Image? getFrame({
    required KingdomSide side,
    required SpriteUnitKind kind,
    required UnitAnimationState animation,
    required int frameIndex,
  }) {
    if (_disposed) {
      return null;
    }
    final int safeFrame = frameIndex.abs() % PixelArtGenerator.frameCountFor(animation);
    return _images[_key(side, kind, animation, safeFrame)];
  }

  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    for (final ui.Image image in _images.values) {
      image.dispose();
    }
    _images.clear();
    _isLoaded = false;
  }
}
