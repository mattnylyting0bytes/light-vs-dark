import 'package:flutter_test/flutter_test.dart';
import 'package:lightvsdark/game/art/pixel_art_generator.dart';
import 'package:lightvsdark/game/model/day_phase.dart';
import 'package:lightvsdark/game/model/kingdom_side.dart';

void main() {
  group('PixelArtGenerator', () {
    test('generates 32x32 characters and 64x64 giants with visible pixels', () {
      for (final KingdomSide side in KingdomSide.values) {
        for (final SpriteUnitKind kind in SpriteUnitKind.values) {
          final int expectedSize = kind == SpriteUnitKind.giant ? 64 : 32;
          for (final UnitAnimationState anim in UnitAnimationState.values) {
            final int frames = PixelArtGenerator.frameCountFor(anim);
            expect(frames, greaterThanOrEqualTo(2));

            for (int f = 0; f < frames; f++) {
              final PixelSpriteData sprite = PixelArtGenerator.generate(
                side: side,
                kind: kind,
                animation: anim,
                frameIndex: f,
              );
              expect(sprite.width, expectedSize);
              expect(sprite.height, expectedSize);
              expect(sprite.rgba.length, expectedSize * expectedSize * 4);

              bool hasVisiblePixel = false;
              for (int i = 3; i < sprite.rgba.length; i += 4) {
                if (sprite.rgba[i] > 0) {
                  hasVisiblePixel = true;
                  break;
                }
              }
              expect(hasVisiblePixel, isTrue,
                  reason: '$side $kind $anim frame $f should not be blank');
            }
          }
        }
      }
    });

    test('produces distinct buffers for Light and Dark sides', () {
      final PixelSpriteData lightSword = PixelArtGenerator.generate(
        side: KingdomSide.light,
        kind: SpriteUnitKind.swordsman,
        animation: UnitAnimationState.idle,
        frameIndex: 0,
      );
      final PixelSpriteData darkSword = PixelArtGenerator.generate(
        side: KingdomSide.dark,
        kind: SpriteUnitKind.swordsman,
        animation: UnitAnimationState.idle,
        frameIndex: 0,
      );

      expect(lightSword.rgba, isNot(equals(darkSword.rgba)));
    });
  });
}
