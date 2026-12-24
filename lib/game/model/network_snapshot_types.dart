import 'army_order.dart';
import 'day_phase.dart';
import 'kingdom_side.dart';
import 'soldier.dart';

/// Pure-Dart immutable snapshot types shared between model sync and networking.
class WorkerNetworkState {
  const WorkerNetworkState({
    required this.id,
    required this.x,
    required this.health,
    required this.respawnTimer,
    required this.animationState,
    this.isSafeInCastle = false,
  });

  final String id;
  final double x;
  final double health;
  final double respawnTimer;
  final UnitAnimationState animationState;
  final bool isSafeInCastle;
}

class SoldierNetworkState {
  const SoldierNetworkState({
    required this.id,
    required this.type,
    required this.x,
    required this.health,
    required this.phaseMultiplier,
    required this.isSafeInCastle,
    required this.attackVisualTimer,
    required this.lastAttackTargetX,
    required this.animationState,
  });

  final String id;
  final SoldierType type;
  final double x;
  final double health;
  final double phaseMultiplier;
  final bool isSafeInCastle;
  final double attackVisualTimer;
  final double? lastAttackTargetX;
  final UnitAnimationState animationState;
}

class KingdomNetworkState {
  const KingdomNetworkState({
    required this.gold,
    required this.wheat,
    required this.bread,
    required this.castleHealth,
    required this.order,
    required this.isPhaseBonusActive,
    required this.trainingQueue,
    required this.trainingTimer,
    required this.workers,
    required this.soldiers,
  });

  final int gold;
  final int wheat;
  final int bread;
  final double castleHealth;
  final ArmyOrder order;
  final bool isPhaseBonusActive;
  final List<SoldierType> trainingQueue;
  final double trainingTimer;
  final List<WorkerNetworkState> workers;
  final List<SoldierNetworkState> soldiers;
}

class FallingUnitNetworkState {
  const FallingUnitNetworkState({
    required this.side,
    required this.kind,
    required this.x,
    required this.elapsed,
    required this.duration,
  });

  final KingdomSide side;
  final FallingUnitKind kind;
  final double x;
  final double elapsed;
  final double duration;
}
