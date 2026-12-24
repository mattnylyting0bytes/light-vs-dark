import 'dart:typed_data';

import '../model/day_phase.dart';
import '../model/kingdom_side.dart';

/// Raw RGBA8888 pixel buffer generated for a unit animation frame.
class PixelSpriteData {
  const PixelSpriteData({
    required this.width,
    required this.height,
    required this.rgba,
  });

  final int width;
  final int height;
  final Uint8List rgba;
}

/// Sprite categories covering workers and soldiers.
enum SpriteUnitKind { miner, farmer, baker, swordsman, archer, giant }

/// Pure-Dart procedural pixel-art generator for Light vs Dark units.
///
/// Produces crisp 32x32 characters and 64x64 Giants with idle, walk, attack,
/// and fall animation frames using the Light (white, gold, sky blue) and
/// Dark (purple, black, red) palettes.
abstract final class PixelArtGenerator {
  static int frameCountFor(UnitAnimationState animation) {
    switch (animation) {
      case UnitAnimationState.idle:
        return 2;
      case UnitAnimationState.walk:
        return 4;
      case UnitAnimationState.attack:
        return 3;
      case UnitAnimationState.fall:
        return 3;
    }
  }

  static PixelSpriteData generate({
    required KingdomSide side,
    required SpriteUnitKind kind,
    required UnitAnimationState animation,
    required int frameIndex,
  }) {
    final int safeFrame = frameIndex.abs() % frameCountFor(animation);
    final int size = kind == SpriteUnitKind.giant ? 64 : 32;
    final _PixelCanvas canvas = _PixelCanvas(size: size);
    final _FactionPalette palette = _FactionPalette.forSide(side);

    if (kind == SpriteUnitKind.giant) {
      _drawGiant(canvas, palette, animation, safeFrame);
    } else {
      _drawCharacter(canvas, kind, palette, animation, safeFrame);
    }

    // Dark side faces left by flipping horizontally.
    final Uint8List pixels = side == KingdomSide.dark ? canvas.toFlippedRgba() : canvas.rgba;
    return PixelSpriteData(width: size, height: size, rgba: pixels);
  }

  static void _drawCharacter(
    _PixelCanvas c,
    SpriteUnitKind kind,
    _FactionPalette p,
    UnitAnimationState anim,
    int frame,
  ) {
    if (anim == UnitAnimationState.fall) {
      _drawCharacterFall(c, kind, p, frame);
      return;
    }

    final int bobY = anim == UnitAnimationState.idle
        ? (frame == 1 ? 1 : 0)
        : (anim == UnitAnimationState.walk ? (frame.isOdd ? -1 : 0) : 0);
    final int stride = anim == UnitAnimationState.walk
        ? (frame == 0 ? 3 : (frame == 2 ? -3 : 0))
        : 0;
    final int lungeX = anim == UnitAnimationState.attack
        ? (frame == 0 ? -1 : (frame == 1 ? 2 : 1))
        : 0;

    final int baseX = 11 + lungeX;
    final int baseY = 2 + bobY;

    // Legs & boots.
    c.fillRect(baseX + 2 + stride, baseY + 23, 3, 5, p.trim);
    c.fillRect(baseX + 2 + stride, baseY + 26, 4, 2, p.outline);
    c.fillRect(baseX + 6 - stride, baseY + 23, 3, 5, p.trim);
    c.fillRect(baseX + 6 - stride, baseY + 26, 4, 2, p.outline);

    // Torso / tunic with crisp outline.
    final int torsoColor = kind == SpriteUnitKind.archer ? p.accent : p.primary;
    c.fillRect(baseX + 1, baseY + 14, 9, 10, p.outline);
    c.fillRect(baseX + 2, baseY + 15, 7, 8, torsoColor);
    // Belt accent.
    c.fillRect(baseX + 2, baseY + 20, 7, 2, p.goldOrTrim);

    // Cute chibi head.
    c.fillRect(baseX, baseY + 5, 11, 10, p.outline);
    c.fillRect(baseX + 1, baseY + 6, 9, 8, p.skin);
    // Eyes & blush.
    c.setPixel(baseX + 6, baseY + 10, p.eye);
    c.setPixel(baseX + 8, baseY + 10, p.eye);
    c.setPixel(baseX + 5, baseY + 11, p.blush);
    c.setPixel(baseX + 9, baseY + 11, p.blush);

    // Role-specific headgear and held tool/weapon.
    switch (kind) {
      case SpriteUnitKind.miner:
        // Gold mining helmet + lamp + pickaxe.
        c.fillRect(baseX, baseY + 3, 11, 4, p.outline);
        c.fillRect(baseX + 1, baseY + 4, 9, 2, _Colors.gold);
        c.fillRect(baseX + 8, baseY + 3, 2, 2, _Colors.white);
        _drawPickaxe(c, baseX + 10, baseY + 16, anim == UnitAnimationState.attack && frame == 1);
      case SpriteUnitKind.farmer:
        // Wide straw hat + pitchfork.
        c.fillRect(baseX - 2, baseY + 5, 15, 2, _Colors.strawDark);
        c.fillRect(baseX + 1, baseY + 2, 9, 3, _Colors.straw);
        c.fillRect(baseX + 2, baseY + 4, 7, 1, p.accent);
        _drawPitchfork(c, baseX + 10, baseY + 15, anim == UnitAnimationState.attack && frame == 1);
      case SpriteUnitKind.baker:
        // Puffy white chef hat + rolling pin.
        c.fillRect(baseX + 1, baseY, 9, 5, p.outline);
        c.fillRect(baseX + 2, baseY + 1, 7, 4, _Colors.white);
        c.fillRect(baseX + 1, baseY + 4, 9, 2, _Colors.softGray);
        _drawRollingPin(c, baseX + 10, baseY + 17, anim == UnitAnimationState.attack && frame == 1);
      case SpriteUnitKind.swordsman:
        // Knight helmet with plume + shield + sword.
        c.fillRect(baseX, baseY + 3, 11, 4, p.outline);
        c.fillRect(baseX + 1, baseY + 4, 9, 3, p.accent);
        c.fillRect(baseX + 3, baseY + 1, 4, 3, p.goldOrTrim);
        // Cute shield on front arm.
        c.fillRect(baseX - 1, baseY + 16, 4, 6, p.outline);
        c.fillRect(baseX, baseY + 17, 2, 4, p.accent);
        _drawSword(c, baseX + 10, baseY + 16, p, anim, frame);
      case SpriteUnitKind.archer:
        // Hood / feathered cap + bow + arrow.
        c.fillRect(baseX - 1, baseY + 3, 12, 4, p.outline);
        c.fillRect(baseX, baseY + 4, 10, 2, p.accent);
        c.fillRect(baseX + 1, baseY + 2, 2, 2, p.goldOrTrim);
        _drawBow(c, baseX + 10, baseY + 13, p, anim, frame);
      case SpriteUnitKind.giant:
        break;
    }
  }

  static void _drawCharacterFall(
    _PixelCanvas c,
    SpriteUnitKind kind,
    _FactionPalette p,
    int frame,
  ) {
    final int bodyColor = kind == SpriteUnitKind.archer ? p.accent : p.primary;
    if (frame == 0) {
      // Stagger backward slightly.
      c.fillRect(8, 17, 9, 10, p.outline);
      c.fillRect(9, 18, 7, 8, bodyColor);
      c.fillRect(7, 8, 11, 10, p.outline);
      c.fillRect(8, 9, 9, 8, p.skin);
      // X eyes.
      c.setPixel(13, 13, p.eye);
      c.setPixel(15, 13, p.eye);
      c.fillRect(9, 27, 4, 3, p.trim);
      c.fillRect(14, 27, 4, 3, p.trim);
    } else if (frame == 1) {
      // Tipping diagonally.
      c.fillRect(7, 19, 12, 8, p.outline);
      c.fillRect(8, 20, 10, 6, bodyColor);
      c.fillRect(4, 15, 9, 9, p.outline);
      c.fillRect(5, 16, 7, 7, p.skin);
      c.setPixel(8, 19, p.eye);
      c.setPixel(10, 19, p.eye);
      c.fillRect(18, 24, 5, 4, p.trim);
    } else {
      // Lying flat on the ground.
      c.fillRect(5, 23, 21, 7, p.outline);
      c.fillRect(12, 24, 9, 5, bodyColor);
      c.fillRect(6, 24, 6, 5, p.skin);
      c.setPixel(8, 26, p.eye);
      c.setPixel(10, 26, p.eye);
      c.fillRect(21, 24, 4, 5, p.trim);
    }
  }

  static void _drawGiant(
    _PixelCanvas c,
    _FactionPalette p,
    UnitAnimationState anim,
    int frame,
  ) {
    if (anim == UnitAnimationState.fall) {
      if (frame == 0) {
        c.fillRect(18, 22, 26, 28, p.outline);
        c.fillRect(20, 24, 22, 24, p.primary);
        c.fillRect(16, 10, 22, 16, p.outline);
        c.fillRect(18, 12, 18, 12, p.skin);
        c.fillRect(20, 50, 8, 10, p.trim);
        c.fillRect(34, 50, 8, 10, p.trim);
      } else if (frame == 1) {
        c.fillRect(12, 34, 34, 20, p.outline);
        c.fillRect(14, 36, 30, 16, p.primary);
        c.fillRect(8, 26, 18, 18, p.outline);
        c.fillRect(10, 28, 14, 14, p.skin);
        c.fillRect(42, 46, 10, 8, p.trim);
      } else {
        c.fillRect(6, 46, 50, 14, p.outline);
        c.fillRect(22, 48, 22, 10, p.primary);
        c.fillRect(8, 48, 14, 10, p.skin);
        c.fillRect(12, 52, 3, 2, p.eye);
        c.fillRect(17, 52, 3, 2, p.eye);
        c.fillRect(44, 49, 10, 8, p.trim);
      }
      return;
    }

    final int bobY = anim == UnitAnimationState.idle
        ? (frame == 1 ? 2 : 0)
        : (anim == UnitAnimationState.walk ? (frame.isOdd ? -2 : 0) : 0);
    final int stride = anim == UnitAnimationState.walk
        ? (frame == 0 ? 4 : (frame == 2 ? -4 : 0))
        : 0;
    final int lungeX = anim == UnitAnimationState.attack
        ? (frame == 0 ? -2 : (frame == 1 ? 4 : 2))
        : 0;

    final int bx = 16 + lungeX;
    final int by = 4 + bobY;

    // Legs.
    c.fillRect(bx + 4 + stride, by + 46, 9, 12, p.outline);
    c.fillRect(bx + 6 + stride, by + 48, 5, 8, p.trim);
    c.fillRect(bx + 19 - stride, by + 46, 9, 12, p.outline);
    c.fillRect(bx + 21 - stride, by + 48, 5, 8, p.trim);

    // Massive armored body.
    c.fillRect(bx, by + 20, 32, 28, p.outline);
    c.fillRect(bx + 2, by + 22, 28, 24, p.primary);
    // Shoulder plates & belt.
    c.fillRect(bx - 3, by + 20, 38, 9, p.outline);
    c.fillRect(bx - 1, by + 22, 34, 5, p.accent);
    c.fillRect(bx + 2, by + 40, 28, 4, p.goldOrTrim);

    // Head.
    c.fillRect(bx + 6, by + 4, 20, 17, p.outline);
    c.fillRect(bx + 8, by + 6, 16, 13, p.skin);
    // Cute brows & eyes.
    c.fillRect(bx + 15, by + 11, 3, 3, p.eye);
    c.fillRect(bx + 20, by + 11, 3, 3, p.eye);
    // Crown/helmet band.
    c.fillRect(bx + 6, by + 2, 20, 5, p.goldOrTrim);

    // Heavy wooden club.
    final int clubX = anim == UnitAnimationState.attack && frame == 1 ? bx + 36 : bx + 32;
    final int clubY = anim == UnitAnimationState.attack && frame == 1
        ? by + 34
        : (anim == UnitAnimationState.attack && frame == 0 ? by + 8 : by + 16);
    c.fillRect(clubX, clubY + 12, 4, 14, _Colors.woodDark);
    c.fillRect(clubX - 2, clubY, 10, 16, p.outline);
    c.fillRect(clubX, clubY + 2, 6, 12, _Colors.wood);
    c.fillRect(clubX, clubY + 4, 6, 2, p.goldOrTrim);
  }

  static void _drawSword(
    _PixelCanvas c,
    int handX,
    int handY,
    _FactionPalette p,
    UnitAnimationState anim,
    int frame,
  ) {
    if (anim == UnitAnimationState.attack && frame == 1) {
      // Forward slash!
      c.fillRect(handX, handY, 3, 3, p.goldOrTrim);
      c.fillRect(handX + 3, handY, 9, 3, _Colors.white);
      c.fillRect(handX + 11, handY + 1, 2, 1, p.accent);
    } else if (anim == UnitAnimationState.attack && frame == 0) {
      // Raised wind-up.
      c.fillRect(handX - 2, handY - 9, 3, 9, _Colors.white);
      c.fillRect(handX - 2, handY - 1, 4, 2, p.goldOrTrim);
    } else {
      // Ready upright sword.
      c.fillRect(handX + 1, handY - 8, 2, 8, _Colors.white);
      c.fillRect(handX - 1, handY - 1, 6, 2, p.goldOrTrim);
      c.fillRect(handX + 1, handY + 1, 2, 3, _Colors.woodDark);
    }
  }

  static void _drawBow(
    _PixelCanvas c,
    int handX,
    int handY,
    _FactionPalette p,
    UnitAnimationState anim,
    int frame,
  ) {
    c.fillRect(handX + 1, handY, 2, 11, _Colors.wood);
    c.setPixel(handX, handY, _Colors.woodDark);
    c.setPixel(handX, handY + 10, _Colors.woodDark);
    c.fillRect(handX, handY + 1, 1, 9, _Colors.white);
    if (anim == UnitAnimationState.attack && frame == 1) {
      c.fillRect(handX - 2, handY + 5, 11, 1, p.goldOrTrim);
    }
  }

  static void _drawPickaxe(_PixelCanvas c, int handX, int handY, bool swung) {
    if (swung) {
      c.fillRect(handX, handY, 8, 2, _Colors.wood);
      c.fillRect(handX + 7, handY - 2, 2, 7, _Colors.softGray);
    } else {
      c.fillRect(handX, handY - 5, 2, 9, _Colors.wood);
      c.fillRect(handX - 2, handY - 7, 7, 2, _Colors.softGray);
    }
  }

  static void _drawPitchfork(_PixelCanvas c, int handX, int handY, bool swung) {
    final int y = swung ? handY + 2 : handY - 4;
    c.fillRect(handX, y, 2, 12, _Colors.wood);
    c.fillRect(handX - 2, y - 2, 6, 2, _Colors.softGray);
    c.setPixel(handX - 2, y - 4, _Colors.softGray);
    c.setPixel(handX + 1, y - 4, _Colors.softGray);
    c.setPixel(handX + 3, y - 4, _Colors.softGray);
  }

  static void _drawRollingPin(_PixelCanvas c, int handX, int handY, bool swung) {
    final int y = swung ? handY + 1 : handY - 1;
    c.fillRect(handX, y, 7, 3, _Colors.wood);
    c.setPixel(handX - 1, y + 1, _Colors.woodDark);
    c.setPixel(handX + 7, y + 1, _Colors.woodDark);
  }
}

abstract final class _Colors {
  static const int white = 0xFFF8FAFC;
  static const int gold = 0xFFFACC15;
  static const int softGray = 0xFFCBD5E1;
  static const int straw = 0xFFEAB308;
  static const int strawDark = 0xFFA16207;
  static const int wood = 0xFFA16207;
  static const int woodDark = 0xFF713F12;
}

class _FactionPalette {
  const _FactionPalette({
    required this.primary,
    required this.accent,
    required this.goldOrTrim,
    required this.trim,
    required this.outline,
    required this.skin,
    required this.eye,
    required this.blush,
  });

  final int primary;
  final int accent;
  final int goldOrTrim;
  final int trim;
  final int outline;
  final int skin;
  final int eye;
  final int blush;

  static const _FactionPalette light = _FactionPalette(
    primary: 0xFFF8FAFC, // white
    accent: 0xFF38BDF8, // sky blue
    goldOrTrim: 0xFFFACC15, // gold
    trim: 0xFF94A3B8,
    outline: 0xFF1E293B,
    skin: 0xFFFFE0BD,
    eye: 0xFF0F172A,
    blush: 0xFFFDA4AF,
  );

  static const _FactionPalette dark = _FactionPalette(
    primary: 0xFF4C1D95, // purple
    accent: 0xFFDC2626, // red
    goldOrTrim: 0xFFEF4444, // crimson trim
    trim: 0xFF18181B, // black
    outline: 0xFF09090B, // black outline
    skin: 0xFFDDD6FE,
    eye: 0xFFEF4444, // glowing red eyes
    blush: 0xFF7C3AED,
  );

  static _FactionPalette forSide(KingdomSide side) =>
      side == KingdomSide.light ? light : dark;
}

class _PixelCanvas {
  _PixelCanvas({required this.size}) : rgba = Uint8List(size * size * 4);

  final int size;
  final Uint8List rgba;

  void setPixel(int x, int y, int argb) {
    if (x < 0 || x >= size || y < 0 || y >= size) {
      return;
    }
    final int idx = (y * size + x) * 4;
    rgba[idx] = (argb >> 16) & 0xFF; // R
    rgba[idx + 1] = (argb >> 8) & 0xFF; // G
    rgba[idx + 2] = argb & 0xFF; // B
    rgba[idx + 3] = (argb >> 24) & 0xFF; // A
  }

  void fillRect(int x, int y, int w, int h, int argb) {
    for (int dy = 0; dy < h; dy++) {
      for (int dx = 0; dx < w; dx++) {
        setPixel(x + dx, y + dy, argb);
      }
    }
  }

  Uint8List toFlippedRgba() {
    final Uint8List out = Uint8List(rgba.length);
    for (int y = 0; y < size; y++) {
      for (int x = 0; x < size; x++) {
        final int src = (y * size + x) * 4;
        final int dst = (y * size + (size - 1 - x)) * 4;
        out[dst] = rgba[src];
        out[dst + 1] = rgba[src + 1];
        out[dst + 2] = rgba[src + 2];
        out[dst + 3] = rgba[src + 3];
      }
    }
    return out;
  }
}
