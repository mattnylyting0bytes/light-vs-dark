import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flame/components.dart';
import 'package:flame/game.dart';
import 'package:flutter/material.dart';

import 'art/pixel_art_generator.dart';
import 'art/sprite_cache.dart';
import 'audio/sound_service.dart';
import 'model/battlefield_state.dart';
import 'model/building.dart';
import 'model/day_phase.dart';
import 'model/game_constants.dart';
import 'model/kingdom_side.dart';
import 'model/kingdom_state.dart';
import 'model/soldier.dart';
import 'model/worker.dart';
import 'net/online_match_controller.dart';

/// Flame game rendering the day/night battlefield, pixel-art sprites, and sound events.
class LightVsDarkGame extends FlameGame {
  LightVsDarkGame({
    required this.state,
    this.onlineController,
    SoundService? soundService,
    this.onStateUpdated,
  })  : soundService = soundService ?? NoopSoundService(),
        super(
          camera: CameraComponent.withFixedResolution(
            width: GameConstants.viewportWidth,
            height: GameConstants.viewportHeight,
          ),
        );

  final BattlefieldState state;
  final OnlineMatchController? onlineController;
  final SoundService soundService;
  final VoidCallback? onStateUpdated;

  final SpriteCache _spriteCache = SpriteCache();

  static const double _hudNotifyIntervalSeconds = 0.1;
  double _notifyAccumulator = 0.0;

  @override
  Future<void> onLoad() async {
    await super.onLoad();
    camera.viewfinder.anchor = Anchor.topLeft;
    camera.viewfinder.position = Vector2(state.cameraX, 0.0);
    await world.add(
      _BattlefieldRenderComponent(
        state: state,
        spriteCache: _spriteCache,
      ),
    );
    // Decode pixel sprites asynchronously so the game loop starts immediately.
    unawaited(_spriteCache.loadAll());
  }

  @override
  void onRemove() {
    _spriteCache.dispose();
    super.onRemove();
  }

  @override
  void update(double dt) {
    super.update(dt);
    final double clampedDt = dt.isFinite ? dt.clamp(0.0, 0.1) : 0.0;
    if (onlineController != null) {
      onlineController!.tick(clampedDt);
    } else {
      state.update(clampedDt);
    }
    camera.viewfinder.position = Vector2(state.cameraX, 0.0);

    final List<GameSound> sounds = state.drainSoundEvents();
    for (int i = 0; i < sounds.length; i++) {
      soundService.play(sounds[i]);
    }

    _notifyAccumulator += clampedDt;
    if (_notifyAccumulator >= _hudNotifyIntervalSeconds) {
      _notifyAccumulator = 0.0;
      onStateUpdated?.call();
    }
  }
}

class _BattlefieldRenderComponent extends PositionComponent {
  _BattlefieldRenderComponent({
    required this.state,
    required this.spriteCache,
  }) : super(
          position: Vector2.zero(),
          size: Vector2(GameConstants.worldWidth, GameConstants.worldHeight),
        );

  final BattlefieldState state;
  final SpriteCache spriteCache;

  static const Color _daySkyTop = Color(0xFF38BDF8);
  static const Color _daySkyBottom = Color(0xFFBAE6FD);
  static const Color _nightSkyTop = Color(0xFF0F172A);
  static const Color _nightSkyBottom = Color(0xFF312E81);

  static const Color _dayHillFar = Color(0xFF7CB88E);
  static const Color _nightHillFar = Color(0xFF1E293B);
  static const Color _dayHillNear = Color(0xFF5CA36E);
  static const Color _nightHillNear = Color(0xFF172554);

  static const Color _dayGrass = Color(0xFF4CAF50);
  static const Color _nightGrass = Color(0xFF1E3A2F);
  static const Color _dayDirt = Color(0xFF8D6E63);
  static const Color _nightDirt = Color(0xFF3E2723);

  static const Color _lightPrimary = Color(0xFFF8FAFC);
  static const Color _lightAccent = Color(0xFF38BDF8);
  static const Color _lightTrim = Color(0xFFFACC15);
  static const Color _lightStroke = Color(0xFF334155);

  static const Color _darkPrimary = Color(0xFF2E1A47);
  static const Color _darkAccent = Color(0xFFDC2626);
  static const Color _darkTrim = Color(0xFF18181B);
  static const Color _darkStroke = Color(0xFF09090B);

  final Paint _fillPaint = Paint()..style = PaintingStyle.fill;
  final Paint _strokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.0;
  final Paint _spritePaint = Paint()
    ..filterQuality = FilterQuality.none
    ..isAntiAlias = false;

  @override
  void render(Canvas canvas) {
    super.render(canvas);
    final double night = state.nightFactor.clamp(0.0, 1.0);
    _drawBackground(canvas, night);
    _drawDefendPost(canvas, GameConstants.lightDefendX, _lightAccent);
    _drawDefendPost(canvas, GameConstants.darkDefendX, _darkAccent);
    _drawCenterMarker(canvas);
    _drawKingdom(canvas, state.light, night);
    _drawKingdom(canvas, state.dark, night);
    _drawFallingUnits(canvas);
  }

  void _drawBackground(Canvas canvas, double night) {
    const Rect skyRect = Rect.fromLTWH(
      0.0,
      0.0,
      GameConstants.worldWidth,
      GameConstants.groundY,
    );
    final Color skyTop = Color.lerp(_daySkyTop, _nightSkyTop, night)!;
    final Color skyBottom = Color.lerp(_daySkyBottom, _nightSkyBottom, night)!;

    final Paint skyPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[skyTop, skyBottom],
      ).createShader(skyRect);
    canvas.drawRect(skyRect, skyPaint);

    // Day sun & pixel clouds.
    if (night < 0.99) {
      final double dayAlpha = (1.0 - night).clamp(0.0, 1.0);
      _fillPaint.color = const Color(0xFFFDE047).withValues(alpha: dayAlpha);
      canvas.drawRect(const Rect.fromLTWH(560.0, 48.0, 44.0, 44.0), _fillPaint);
      _fillPaint.color = const Color(0xFFFEF08A).withValues(alpha: dayAlpha * 0.45);
      canvas.drawRect(const Rect.fromLTWH(550.0, 38.0, 64.0, 64.0), _fillPaint);

      _fillPaint.color = Colors.white.withValues(alpha: dayAlpha * 0.85);
      final double cloudDrift = (state.elapsedTime * 6.0) % 400.0;
      for (double x = 100.0; x < GameConstants.worldWidth; x += 420.0) {
        final double cx = (x + cloudDrift) % GameConstants.worldWidth;
        canvas.drawRect(Rect.fromLTWH(cx, 72.0, 64.0, 18.0), _fillPaint);
        canvas.drawRect(Rect.fromLTWH(cx + 12.0, 58.0, 38.0, 16.0), _fillPaint);
      }
    }

    // Night moon & twinkling pixel stars.
    if (night > 0.01) {
      _fillPaint.color = const Color(0xFFE2E8F0).withValues(alpha: night);
      canvas.drawRect(const Rect.fromLTWH(1800.0, 46.0, 38.0, 38.0), _fillPaint);
      _fillPaint.color = skyTop.withValues(alpha: night);
      canvas.drawRect(const Rect.fromLTWH(1814.0, 42.0, 26.0, 28.0), _fillPaint);

      for (int i = 0; i < 48; i++) {
        final double sx = (i * 53.0 + 19.0) % GameConstants.worldWidth;
        final double sy = 20.0 + ((i * 37.0) % 150.0);
        final double twinkle = 0.55 + 0.45 * math.sin(state.elapsedTime * 3.0 + i);
        _fillPaint.color = Colors.white.withValues(alpha: night * twinkle);
        final double starSize = i.isEven ? 3.0 : 2.0;
        canvas.drawRect(Rect.fromLTWH(sx, sy, starSize, starSize), _fillPaint);
      }
    }

    // Distant rolling hills.
    _fillPaint.color = Color.lerp(_dayHillFar, _nightHillFar, night)!;
    for (double x = 0.0; x < GameConstants.worldWidth; x += 300.0) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(x + 150.0, GameConstants.groundY),
          width: 420.0,
          height: 150.0,
        ),
        _fillPaint,
      );
    }

    _fillPaint.color = Color.lerp(_dayHillNear, _nightHillNear, night)!;
    for (double x = -80.0; x < GameConstants.worldWidth + 160.0; x += 260.0) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(x + 130.0, GameConstants.groundY + 10.0),
          width: 300.0,
          height: 95.0,
        ),
        _fillPaint,
      );
    }

    // Ground strip.
    _fillPaint.color = Color.lerp(_dayGrass, _nightGrass, night)!;
    canvas.drawRect(
      const Rect.fromLTWH(0.0, GameConstants.groundY, GameConstants.worldWidth, 18.0),
      _fillPaint,
    );
    _fillPaint.color = Color.lerp(_dayDirt, _nightDirt, night)!;
    canvas.drawRect(
      const Rect.fromLTWH(
        0.0,
        GameConstants.groundY + 18.0,
        GameConstants.worldWidth,
        GameConstants.worldHeight - GameConstants.groundY - 18.0,
      ),
      _fillPaint,
    );

    // Subtle territory zone markers.
    _fillPaint.color = const Color(0x33FFFFFF);
    canvas.drawRect(
      const Rect.fromLTWH(0.0, GameConstants.groundY + 2.0, 820.0, 4.0),
      _fillPaint,
    );
    _fillPaint.color = const Color(0x33991B1B);
    canvas.drawRect(
      const Rect.fromLTWH(
        GameConstants.worldWidth - 820.0,
        GameConstants.groundY + 2.0,
        820.0,
        4.0,
      ),
      _fillPaint,
    );
  }

  void _drawDefendPost(Canvas canvas, double x, Color color) {
    _fillPaint.color = const Color(0xFF475569);
    canvas.drawRect(
      Rect.fromLTWH(x - 2.0, GameConstants.groundY - 28.0, 4.0, 28.0),
      _fillPaint,
    );
    _fillPaint.color = color;
    canvas.drawRect(
      Rect.fromLTWH(x - 6.0, GameConstants.groundY - 34.0, 12.0, 8.0),
      _fillPaint,
    );
  }

  void _drawCenterMarker(Canvas canvas) {
    const double midX = GameConstants.worldWidth / 2;
    _fillPaint.color = const Color(0xFF475569);
    canvas.drawRect(
      const Rect.fromLTWH(midX - 2.0, GameConstants.groundY - 46.0, 4.0, 46.0),
      _fillPaint,
    );
    final Path flag = Path()
      ..moveTo(midX + 2.0, GameConstants.groundY - 46.0)
      ..lineTo(midX + 24.0, GameConstants.groundY - 38.0)
      ..lineTo(midX + 2.0, GameConstants.groundY - 30.0)
      ..close();
    _fillPaint.color = const Color(0xFFE2E8F0);
    canvas.drawPath(flag, _fillPaint);
  }

  void _drawKingdom(Canvas canvas, KingdomState kingdom, double night) {
    int shelteredCount = 0;
    for (int i = 0; i < kingdom.soldiers.length; i++) {
      if (kingdom.soldiers[i].isAlive && kingdom.soldiers[i].isSafeInCastle) {
        shelteredCount++;
      }
    }

    for (int i = 0; i < kingdom.buildings.length; i++) {
      _drawBuilding(
        canvas,
        kingdom.buildings[i],
        night,
        shelteredCount: shelteredCount,
      );
    }

    // Track worker index per building to stagger pairs visually (O(N)).
    final Map<String, int> slotByBuilding = <String, int>{};
    for (int i = 0; i < kingdom.workers.length; i++) {
      final Worker worker = kingdom.workers[i];
      if (!worker.isAlive) {
        continue;
      }
      final int slot = slotByBuilding[worker.workBuildingId] ?? 0;
      slotByBuilding[worker.workBuildingId] = slot + 1;
      final double visualOffsetX = slot == 0 ? -12.0 : 12.0;
      _drawWorker(canvas, worker, visualOffsetX);
    }

    for (int i = 0; i < kingdom.soldiers.length; i++) {
      final Soldier soldier = kingdom.soldiers[i];
      if (!soldier.isAlive || soldier.isSafeInCastle) {
        continue;
      }
      _drawSoldier(canvas, soldier);
    }
  }

  void _drawBuilding(
    Canvas canvas,
    Building building,
    double night, {
    int shelteredCount = 0,
  }) {
    final bool isLight = building.side == KingdomSide.light;
    final Color primary = isLight ? _lightPrimary : _darkPrimary;
    final Color accent = isLight ? _lightAccent : _darkAccent;
    final Color trim = isLight ? _lightTrim : _darkTrim;
    final Color stroke = isLight ? _lightStroke : _darkStroke;
    final bool windowsLit = night > 0.35;

    final double cx = building.x;
    const double gy = GameConstants.groundY;
    _strokePaint.color = stroke;

    switch (building.type) {
      case BuildingType.castle:
        final Rect body = Rect.fromLTWH(cx - 46.0, gy - 96.0, 92.0, 96.0);
        _fillPaint.color = primary;
        canvas.drawRect(body, _fillPaint);
        canvas.drawRect(body, _strokePaint);

        for (int i = 0; i < 4; i++) {
          final Rect merlon = Rect.fromLTWH(cx - 46.0 + i * 24.0, gy - 110.0, 16.0, 14.0);
          _fillPaint.color = trim;
          canvas.drawRect(merlon, _fillPaint);
          canvas.drawRect(merlon, _strokePaint);
        }

        // Castle windows glow warm at night.
        _fillPaint.color = windowsLit ? const Color(0xFFFDE047) : stroke;
        canvas.drawRect(Rect.fromLTWH(cx - 28.0, gy - 72.0, 12.0, 16.0), _fillPaint);
        canvas.drawRect(Rect.fromLTWH(cx + 16.0, gy - 72.0, 12.0, 16.0), _fillPaint);

        _fillPaint.color = accent;
        canvas.drawRect(Rect.fromLTWH(cx - 14.0, gy - 34.0, 28.0, 34.0), _fillPaint);
        canvas.drawRect(Rect.fromLTWH(cx - 2.0, gy - 134.0, 4.0, 24.0), _strokePaint);
        canvas.drawRect(Rect.fromLTWH(cx + 2.0, gy - 134.0, 20.0, 12.0), _fillPaint);

        _drawHealthBar(
          canvas,
          cx,
          gy - 148.0,
          76.0,
          building.health / building.maxHealth,
          isLight ? const Color(0xFF0EA5E9) : const Color(0xFFEF4444),
        );

        if (shelteredCount > 0) {
          _fillPaint.color = const Color(0xDD0F172A);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset(cx, gy - 54.0), width: 38.0, height: 18.0),
              const Radius.circular(4.0),
            ),
            _fillPaint,
          );
          _drawLabel(canvas, 'IN:$shelteredCount', cx, gy - 60.0);
        }
        _drawLabel(canvas, 'CASTLE', cx, gy + 26.0);
      case BuildingType.house:
        final Rect body = Rect.fromLTWH(cx - 22.0, gy - 36.0, 44.0, 36.0);
        _fillPaint.color = primary;
        canvas.drawRect(body, _fillPaint);
        canvas.drawRect(body, _strokePaint);

        final Path roof = Path()
          ..moveTo(cx - 26.0, gy - 36.0)
          ..lineTo(cx, gy - 58.0)
          ..lineTo(cx + 26.0, gy - 36.0)
          ..close();
        _fillPaint.color = accent;
        canvas.drawPath(roof, _fillPaint);
        canvas.drawPath(roof, _strokePaint);

        _fillPaint.color = windowsLit ? const Color(0xFFFDE047) : const Color(0xFF93C5FD);
        canvas.drawRect(Rect.fromLTWH(cx - 16.0, gy - 26.0, 8.0, 8.0), _fillPaint);

        _fillPaint.color = trim;
        canvas.drawRect(Rect.fromLTWH(cx - 4.0, gy - 18.0, 12.0, 18.0), _fillPaint);
        _drawLabel(canvas, 'HOUSE', cx, gy + 26.0);
      case BuildingType.mine:
        _fillPaint.color = const Color(0xFF57534E);
        canvas.drawRect(Rect.fromLTWH(cx - 26.0, gy - 44.0, 52.0, 44.0), _fillPaint);
        canvas.drawRect(Rect.fromLTWH(cx - 26.0, gy - 44.0, 52.0, 44.0), _strokePaint);

        _fillPaint.color = const Color(0xFF1C1917);
        canvas.drawRect(Rect.fromLTWH(cx - 14.0, gy - 28.0, 28.0, 28.0), _fillPaint);
        _fillPaint.color = const Color(0xFFFACC15);
        canvas.drawRect(Rect.fromLTWH(cx - 16.0, gy - 34.0, 32.0, 6.0), _fillPaint);
        canvas.drawCircle(Offset(cx - 20.0, gy - 6.0), 4.0, _fillPaint);
        canvas.drawCircle(Offset(cx + 18.0, gy - 5.0), 3.0, _fillPaint);
        _drawLabel(canvas, 'MINE', cx, gy + 26.0);
      case BuildingType.farm:
        _fillPaint.color = const Color(0xFF92400E);
        canvas.drawRect(Rect.fromLTWH(cx - 32.0, gy - 10.0, 64.0, 10.0), _fillPaint);
        _fillPaint.color = const Color(0xFFEAB308);
        for (int i = -2; i <= 2; i++) {
          canvas.drawRect(Rect.fromLTWH(cx + i * 11.0 - 3.0, gy - 28.0, 6.0, 22.0), _fillPaint);
        }
        _fillPaint.color = accent;
        canvas.drawRect(Rect.fromLTWH(cx - 30.0, gy - 16.0, 60.0, 3.0), _fillPaint);
        _drawLabel(canvas, 'FARM', cx, gy + 26.0);
      case BuildingType.bakery:
        final Rect body = Rect.fromLTWH(cx - 24.0, gy - 42.0, 48.0, 42.0);
        _fillPaint.color = primary;
        canvas.drawRect(body, _fillPaint);
        canvas.drawRect(body, _strokePaint);

        final Rect chimney = Rect.fromLTWH(cx + 10.0, gy - 62.0, 10.0, 22.0);
        _fillPaint.color = const Color(0xFF78716C);
        canvas.drawRect(chimney, _fillPaint);
        canvas.drawRect(chimney, _strokePaint);

        _fillPaint.color = windowsLit ? const Color(0xFFFB923C) : const Color(0xFFF59E0B);
        canvas.drawRect(Rect.fromLTWH(cx - 16.0, gy - 24.0, 22.0, 14.0), _fillPaint);
        _fillPaint.color = accent;
        canvas.drawRect(Rect.fromLTWH(cx - 26.0, gy - 46.0, 52.0, 6.0), _fillPaint);
        _drawLabel(canvas, 'BAKERY', cx, gy + 26.0);
    }
  }

  void _drawWorker(Canvas canvas, Worker worker, double visualOffsetX) {
    final SpriteUnitKind kind = _spriteKindForWorker(worker.role);
    final int frame = _frameForAnimation(worker.animationState, state.elapsedTime, worker.id.hashCode);
    final ui.Image? sprite = spriteCache.getFrame(
      side: worker.side,
      kind: kind,
      animation: worker.animationState,
      frameIndex: frame,
    );

    final double cx = worker.x + visualOffsetX;
    if (sprite != null) {
      final Rect src = Rect.fromLTWH(0.0, 0.0, sprite.width.toDouble(), sprite.height.toDouble());
      final Rect dst = Rect.fromLTWH(cx - 18.0, GameConstants.groundY - 36.0, 36.0, 36.0);
      canvas.drawImageRect(sprite, src, dst, _spritePaint);
      return;
    }

    // Minimal fallback while sprites decode on frame 0.
    _fillPaint.color = worker.side == KingdomSide.light ? _lightPrimary : _darkPrimary;
    canvas.drawRect(Rect.fromLTWH(cx - 7.0, GameConstants.groundY - 26.0, 14.0, 26.0), _fillPaint);
  }

  void _drawSoldier(Canvas canvas, Soldier soldier) {
    final SpriteUnitKind kind = _spriteKindForSoldier(soldier.type);
    final bool isGiant = soldier.type == SoldierType.giant;
    final double drawSize = isGiant ? 72.0 : 40.0;
    final int frame = _frameForAnimation(soldier.animationState, state.elapsedTime, soldier.id.hashCode);
    final ui.Image? sprite = spriteCache.getFrame(
      side: soldier.side,
      kind: kind,
      animation: soldier.animationState,
      frameIndex: frame,
    );

    final double cx = soldier.x;
    const double footY = GameConstants.groundY;

    if (sprite != null) {
      final Rect src = Rect.fromLTWH(0.0, 0.0, sprite.width.toDouble(), sprite.height.toDouble());
      final Rect dst = Rect.fromLTWH(cx - drawSize / 2, footY - drawSize, drawSize, drawSize);
      canvas.drawImageRect(sprite, src, dst, _spritePaint);
    } else {
      _fillPaint.color = soldier.side == KingdomSide.light ? _lightPrimary : _darkPrimary;
      canvas.drawRect(
        Rect.fromLTWH(cx - drawSize * 0.25, footY - drawSize * 0.8, drawSize * 0.5, drawSize * 0.8),
        _fillPaint,
      );
    }

    // Arrow streak for attacking Archers.
    final double? targetX = soldier.lastAttackTargetX;
    if (soldier.type == SoldierType.archer && soldier.attackVisualTimer > 0.0 && targetX != null) {
      final double facing = soldier.side == KingdomSide.light ? 1.0 : -1.0;
      _strokePaint.color = soldier.side == KingdomSide.light ? _lightTrim : _darkAccent;
      canvas.drawLine(
        Offset(cx + facing * 14.0, footY - 20.0),
        Offset(targetX, footY - 20.0),
        _strokePaint,
      );
    }

    if (soldier.health < soldier.maxHealth) {
      _drawHealthBar(
        canvas,
        cx,
        footY - drawSize - 10.0,
        isGiant ? 48.0 : 26.0,
        soldier.health / soldier.maxHealth,
        soldier.side == KingdomSide.light ? const Color(0xFF0EA5E9) : const Color(0xFFEF4444),
      );
    }
  }

  void _drawFallingUnits(Canvas canvas) {
    for (int i = 0; i < state.fallingUnits.length; i++) {
      final FallingUnit unit = state.fallingUnits[i];
      final SpriteUnitKind kind = _spriteKindForFalling(unit.kind);
      final bool isGiant = kind == SpriteUnitKind.giant;
      final double drawSize = isGiant ? 72.0 : 40.0;
      final int frameCount = PixelArtGenerator.frameCountFor(UnitAnimationState.fall);
      final int frame = (unit.progress * frameCount).floor().clamp(0, frameCount - 1);
      final ui.Image? sprite = spriteCache.getFrame(
        side: unit.side,
        kind: kind,
        animation: UnitAnimationState.fall,
        frameIndex: frame,
      );
      if (sprite == null) {
        continue;
      }

      final double fade = (1.0 - unit.progress * 0.6).clamp(0.2, 1.0);
      final Paint fadePaint = Paint()
        ..filterQuality = FilterQuality.none
        ..isAntiAlias = false
        ..color = Color.fromRGBO(255, 255, 255, fade);
      final Rect src = Rect.fromLTWH(0.0, 0.0, sprite.width.toDouble(), sprite.height.toDouble());
      final Rect dst = Rect.fromLTWH(unit.x - drawSize / 2, GameConstants.groundY - drawSize, drawSize, drawSize);
      canvas.drawImageRect(sprite, src, dst, fadePaint);
    }
  }

  int _frameForAnimation(UnitAnimationState anim, double time, int seed) {
    final int count = PixelArtGenerator.frameCountFor(anim);
    final double speed = switch (anim) {
      UnitAnimationState.idle => 2.0,
      UnitAnimationState.walk => 8.0,
      UnitAnimationState.attack => 10.0,
      UnitAnimationState.fall => 5.0,
    };
    return ((time * speed + (seed & 7)).floor()) % count;
  }

  SpriteUnitKind _spriteKindForWorker(WorkerRole role) {
    switch (role) {
      case WorkerRole.miner:
        return SpriteUnitKind.miner;
      case WorkerRole.farmer:
        return SpriteUnitKind.farmer;
      case WorkerRole.baker:
        return SpriteUnitKind.baker;
    }
  }

  SpriteUnitKind _spriteKindForSoldier(SoldierType type) {
    switch (type) {
      case SoldierType.swordsman:
        return SpriteUnitKind.swordsman;
      case SoldierType.archer:
        return SpriteUnitKind.archer;
      case SoldierType.giant:
        return SpriteUnitKind.giant;
    }
  }

  SpriteUnitKind _spriteKindForFalling(FallingUnitKind kind) {
    switch (kind) {
      case FallingUnitKind.workerMiner:
        return SpriteUnitKind.miner;
      case FallingUnitKind.workerFarmer:
        return SpriteUnitKind.farmer;
      case FallingUnitKind.workerBaker:
        return SpriteUnitKind.baker;
      case FallingUnitKind.swordsman:
        return SpriteUnitKind.swordsman;
      case FallingUnitKind.archer:
        return SpriteUnitKind.archer;
      case FallingUnitKind.giant:
        return SpriteUnitKind.giant;
    }
  }

  void _drawHealthBar(
    Canvas canvas,
    double centerX,
    double topY,
    double width,
    double ratio,
    Color fillColor,
  ) {
    final double clamped = ratio.clamp(0.0, 1.0);
    _fillPaint.color = const Color(0xCC0F172A);
    canvas.drawRect(Rect.fromLTWH(centerX - width / 2, topY, width, 8.0), _fillPaint);
    _fillPaint.color = fillColor;
    canvas.drawRect(
      Rect.fromLTWH(centerX - width / 2 + 1.0, topY + 1.0, (width - 2.0) * clamped, 6.0),
      _fillPaint,
    );
  }

  void _drawLabel(Canvas canvas, String text, double centerX, double y) {
    final TextPainter painter = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(
          color: Color(0xFFF8FAFC),
          fontSize: 9.0,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, Offset(centerX - painter.width / 2, y));
  }
}
