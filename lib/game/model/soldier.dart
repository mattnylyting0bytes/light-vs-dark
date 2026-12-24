import 'day_phase.dart';
import 'game_constants.dart';
import 'kingdom_side.dart';

/// Playable soldier unit types trained from the castle.
enum SoldierType { swordsman, archer, giant }

/// Immutable combat and training specification for a [SoldierType].
class SoldierStats {
  const SoldierStats({
    required this.goldCost,
    required this.breadCost,
    required this.maxHealth,
    required this.damagePerSecond,
    required this.trainTimeSeconds,
    required this.moveSpeed,
    required this.attackRange,
  });

  final int goldCost;
  final int breadCost;
  final double maxHealth;
  final double damagePerSecond;
  final double trainTimeSeconds;
  final double moveSpeed;
  final double attackRange;

  static const SoldierStats swordsman = SoldierStats(
    goldCost: 50,
    breadCost: 1,
    maxHealth: 100.0,
    damagePerSecond: 15.0,
    trainTimeSeconds: 5.0,
    moveSpeed: 85.0,
    attackRange: 36.0,
  );

  static const SoldierStats archer = SoldierStats(
    goldCost: 80,
    breadCost: 2,
    maxHealth: 60.0,
    damagePerSecond: 12.0,
    trainTimeSeconds: 7.0,
    moveSpeed: 75.0,
    attackRange: 220.0,
  );

  static const SoldierStats giant = SoldierStats(
    goldCost: 200,
    breadCost: 6,
    maxHealth: 400.0,
    damagePerSecond: 30.0,
    trainTimeSeconds: 15.0,
    moveSpeed: 48.0,
    attackRange: 46.0,
  );

  static SoldierStats forType(SoldierType type) {
    switch (type) {
      case SoldierType.swordsman:
        return swordsman;
      case SoldierType.archer:
        return archer;
      case SoldierType.giant:
        return giant;
    }
  }
}

/// Represents a trained soldier on the battlefield.
class Soldier {
  Soldier({
    required this.id,
    required this.side,
    required this.type,
    required this.x,
    double phaseMultiplier = 1.0,
  })  : stats = SoldierStats.forType(type),
        _phaseMultiplier = phaseMultiplier,
        _health = SoldierStats.forType(type).maxHealth * phaseMultiplier {
    if (id.isEmpty) {
      throw ArgumentError.value(id, 'id', 'Must not be empty');
    }
    GameConstants.validateNonNegativeFinite(x, 'x');
    if (!phaseMultiplier.isFinite || phaseMultiplier <= 0.0) {
      throw ArgumentError.value(phaseMultiplier, 'phaseMultiplier', 'Must be finite and > 0');
    }
  }

  final String id;
  final KingdomSide side;
  final SoldierType type;
  final SoldierStats stats;

  double x;
  double? networkTargetX;
  double _phaseMultiplier;
  double _health;
  double attackTimer = 0.0;
  double attackVisualTimer = 0.0;
  double? lastAttackTargetX;
  bool isSafeInCastle = false;
  UnitAnimationState animationState = UnitAnimationState.idle;

  double get phaseMultiplier => _phaseMultiplier;

  double get health => _health;

  double get maxHealth => stats.maxHealth * _phaseMultiplier;

  double get effectiveDamagePerSecond => stats.damagePerSecond * _phaseMultiplier;

  bool get isAlive => _health > 0.0;

  void applyPhaseMultiplier(double newMultiplier) {
    if (!newMultiplier.isFinite || newMultiplier <= 0.0) {
      throw ArgumentError.value(newMultiplier, 'newMultiplier', 'Must be finite and > 0');
    }
    if (newMultiplier == _phaseMultiplier) {
      return;
    }
    final double ratio = isAlive ? (_health / maxHealth).clamp(0.0, 1.0) : 0.0;
    _phaseMultiplier = newMultiplier;
    _health = (ratio * maxHealth).clamp(0.0, maxHealth);
  }

  void takeDamage(double amount) {
    GameConstants.validateNonNegativeFinite(amount, 'amount');
    if (!isAlive || isSafeInCastle) {
      return;
    }
    _health = (_health - amount).clamp(0.0, maxHealth);
    if (!isAlive) {
      animationState = UnitAnimationState.fall;
    }
  }

  /// Applies an authoritative host snapshot update on the guest client.
  void applyNetworkState({
    required double x,
    required double health,
    required double phaseMultiplier,
    required bool isSafeInCastle,
    required double attackVisualTimer,
    required double? lastAttackTargetX,
    required UnitAnimationState animationState,
    required bool smoothPosition,
  }) {
    GameConstants.validateNonNegativeFinite(x, 'x');
    GameConstants.validateNonNegativeFinite(health, 'health');
    GameConstants.validateNonNegativeFinite(attackVisualTimer, 'attackVisualTimer');
    if (!phaseMultiplier.isFinite || phaseMultiplier <= 0.0) {
      throw ArgumentError.value(phaseMultiplier, 'phaseMultiplier', 'Must be finite and > 0');
    }
    _phaseMultiplier = phaseMultiplier;
    _health = health.clamp(0.0, maxHealth);
    this.isSafeInCastle = isSafeInCastle;
    this.attackVisualTimer = attackVisualTimer;
    this.lastAttackTargetX = lastAttackTargetX;
    this.animationState = animationState;
    if (smoothPosition) {
      networkTargetX = x.clamp(0.0, GameConstants.worldWidth);
    } else {
      this.x = x.clamp(0.0, GameConstants.worldWidth);
      networkTargetX = null;
    }
  }
}
