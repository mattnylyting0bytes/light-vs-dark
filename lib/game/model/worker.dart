import 'day_phase.dart';
import 'game_constants.dart';
import 'kingdom_side.dart';

/// Economic worker roles per kingdom.
enum WorkerRole { miner, farmer, baker }

/// Represents a single kingdom worker who produces resources and respawns at a house.
class Worker {
  Worker({
    required this.id,
    required this.side,
    required this.role,
    required this.homeBuildingId,
    required this.workBuildingId,
    required this.homeX,
    required this.workX,
    this.maxHealth = GameConstants.workerMaxHealth,
  })  : _health = maxHealth,
        x = workX {
    if (id.isEmpty) {
      throw ArgumentError.value(id, 'id', 'Must not be empty');
    }
    if (homeBuildingId.isEmpty) {
      throw ArgumentError.value(homeBuildingId, 'homeBuildingId', 'Must not be empty');
    }
    if (workBuildingId.isEmpty) {
      throw ArgumentError.value(workBuildingId, 'workBuildingId', 'Must not be empty');
    }
    GameConstants.validateNonNegativeFinite(homeX, 'homeX');
    GameConstants.validateNonNegativeFinite(workX, 'workX');
    GameConstants.validateNonNegativeFinite(maxHealth, 'maxHealth');
  }

  final String id;
  final KingdomSide side;
  final WorkerRole role;
  final String homeBuildingId;
  final String workBuildingId;
  final double homeX;
  final double workX;
  final double maxHealth;

  double x;
  double? networkTargetX;
  double _health;
  double workTimer = 0.0;
  double respawnTimer = 0.0;
  bool isSafeInCastle = false;
  UnitAnimationState animationState = UnitAnimationState.idle;

  double get health => _health;

  bool get isAlive => _health > 0.0;

  void takeDamage(double amount) {
    GameConstants.validateNonNegativeFinite(amount, 'amount');
    if (!isAlive || isSafeInCastle) {
      return;
    }
    _health = (_health - amount).clamp(0.0, maxHealth);
    if (!isAlive) {
      workTimer = 0.0;
      respawnTimer = GameConstants.workerRespawnSeconds;
      animationState = UnitAnimationState.fall;
    }
  }

  void respawn() {
    _health = maxHealth;
    x = homeX;
    networkTargetX = null;
    workTimer = 0.0;
    respawnTimer = 0.0;
    isSafeInCastle = false;
    animationState = UnitAnimationState.idle;
  }

  /// Applies an authoritative host snapshot update on the guest client.
  void applyNetworkState({
    required double x,
    required double health,
    required double respawnTimer,
    required UnitAnimationState animationState,
    required bool smoothPosition,
    bool isSafeInCastle = false,
  }) {
    GameConstants.validateNonNegativeFinite(x, 'x');
    GameConstants.validateNonNegativeFinite(health, 'health');
    GameConstants.validateNonNegativeFinite(respawnTimer, 'respawnTimer');
    _health = health.clamp(0.0, maxHealth);
    this.respawnTimer = respawnTimer;
    this.animationState = animationState;
    this.isSafeInCastle = isSafeInCastle;
    if (smoothPosition) {
      networkTargetX = x.clamp(0.0, GameConstants.worldWidth);
    } else {
      this.x = x.clamp(0.0, GameConstants.worldWidth);
      networkTargetX = null;
    }
  }
}
