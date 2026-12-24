import 'dart:collection';
import 'dart:math' as math;

import 'army_order.dart';
import 'building.dart';
import 'day_phase.dart';
import 'game_constants.dart';
import 'kingdom_side.dart';
import 'network_snapshot_types.dart';
import 'soldier.dart';
import 'worker.dart';

/// Holds resources, buildings, workers, army, and training queue for one side.
class KingdomState {
  KingdomState._({
    required this.side,
    required List<Building> buildings,
    required List<Worker> workers,
    required this.castle,
    required this._isPhaseBonusActive,
  })  : _workers = workers,
        _soldiers = <Soldier>[],
        _trainingQueue = <SoldierType>[],
        buildings = UnmodifiableListView<Building>(buildings),
        workers = UnmodifiableListView<Worker>(workers),
        gold = GameConstants.startingGold,
        wheat = GameConstants.startingWheat,
        bread = GameConstants.startingBread {
    soldiers = UnmodifiableListView<Soldier>(_soldiers);
    trainingQueue = UnmodifiableListView<SoldierType>(_trainingQueue);
  }

  factory KingdomState.initial(KingdomSide side) {
    final String prefix = side.name;
    double worldX(double lightX) =>
        side == KingdomSide.light ? lightX : GameConstants.worldWidth - lightX;

    final Building castle = Building(
      id: '${prefix}_castle',
      side: side,
      type: BuildingType.castle,
      x: worldX(120.0),
      maxHealth: GameConstants.castleMaxHealth,
    );
    final Building mine1 = Building(
      id: '${prefix}_mine_1',
      side: side,
      type: BuildingType.mine,
      x: worldX(260.0),
      maxHealth: 1.0,
    );
    final Building mine2 = Building(
      id: '${prefix}_mine_2',
      side: side,
      type: BuildingType.mine,
      x: worldX(350.0),
      maxHealth: 1.0,
    );
    final Building farm = Building(
      id: '${prefix}_farm_1',
      side: side,
      type: BuildingType.farm,
      x: worldX(450.0),
      maxHealth: 1.0,
    );
    final Building bakery1 = Building(
      id: '${prefix}_bakery_1',
      side: side,
      type: BuildingType.bakery,
      x: worldX(550.0),
      maxHealth: 1.0,
    );
    final Building bakery2 = Building(
      id: '${prefix}_bakery_2',
      side: side,
      type: BuildingType.bakery,
      x: worldX(640.0),
      maxHealth: 1.0,
    );

    final List<Building> buildings = <Building>[
      castle,
      mine1,
      mine2,
      farm,
      bakery1,
      bakery2,
    ];

    final List<Worker> workers = <Worker>[
      Worker(
        id: '${prefix}_miner_1',
        side: side,
        role: WorkerRole.miner,
        homeBuildingId: castle.id,
        workBuildingId: mine1.id,
        homeX: castle.x,
        workX: mine1.x,
      ),
      Worker(
        id: '${prefix}_miner_2',
        side: side,
        role: WorkerRole.miner,
        homeBuildingId: castle.id,
        workBuildingId: mine2.id,
        homeX: castle.x,
        workX: mine2.x,
      ),
      Worker(
        id: '${prefix}_farmer_1',
        side: side,
        role: WorkerRole.farmer,
        homeBuildingId: castle.id,
        workBuildingId: farm.id,
        homeX: castle.x,
        workX: farm.x,
      ),
      Worker(
        id: '${prefix}_farmer_2',
        side: side,
        role: WorkerRole.farmer,
        homeBuildingId: castle.id,
        workBuildingId: farm.id,
        homeX: castle.x,
        workX: farm.x,
      ),
      Worker(
        id: '${prefix}_baker_1',
        side: side,
        role: WorkerRole.baker,
        homeBuildingId: castle.id,
        workBuildingId: bakery1.id,
        homeX: castle.x,
        workX: bakery1.x,
      ),
      Worker(
        id: '${prefix}_baker_2',
        side: side,
        role: WorkerRole.baker,
        homeBuildingId: castle.id,
        workBuildingId: bakery1.id,
        homeX: castle.x,
        workX: bakery1.x,
      ),
      Worker(
        id: '${prefix}_baker_3',
        side: side,
        role: WorkerRole.baker,
        homeBuildingId: castle.id,
        workBuildingId: bakery2.id,
        homeX: castle.x,
        workX: bakery2.x,
      ),
      Worker(
        id: '${prefix}_baker_4',
        side: side,
        role: WorkerRole.baker,
        homeBuildingId: castle.id,
        workBuildingId: bakery2.id,
        homeX: castle.x,
        workX: bakery2.x,
      ),
    ];

    return KingdomState._(
      side: side,
      buildings: buildings,
      workers: workers,
      castle: castle,
      // Matches start at Day, so Light begins with its +25% bonus active.
      isPhaseBonusActive: side == KingdomSide.light,
    );
  }

  final KingdomSide side;
  final List<Worker> _workers;
  final List<Soldier> _soldiers;
  final List<SoldierType> _trainingQueue;

  final UnmodifiableListView<Building> buildings;
  final UnmodifiableListView<Worker> workers;
  late final UnmodifiableListView<Soldier> soldiers;
  late final UnmodifiableListView<SoldierType> trainingQueue;
  final Building castle;

  bool _isPhaseBonusActive;
  int gold;
  int wheat;
  int bread;
  ArmyOrder order = ArmyOrder.defend;
  double trainingTimer = 0.0;
  int _nextSoldierId = 1;

  bool get isPhaseBonusActive => _isPhaseBonusActive;

  double get phaseMultiplier =>
      _isPhaseBonusActive ? GameConstants.phaseBonusMultiplier : 1.0;

  double get defendLineX =>
      side == KingdomSide.light ? GameConstants.lightDefendX : GameConstants.darkDefendX;

  double get currentTrainingProgress {
    if (_trainingQueue.isEmpty) {
      return 0.0;
    }
    final double trainTime = SoldierStats.forType(_trainingQueue.first).trainTimeSeconds;
    return (trainingTimer / trainTime).clamp(0.0, 1.0);
  }

  void setPhaseBonusActive(bool active) {
    _isPhaseBonusActive = active;
    final double multiplier = phaseMultiplier;
    for (int i = 0; i < _soldiers.length; i++) {
      _soldiers[i].applyPhaseMultiplier(multiplier);
    }
  }

  bool canTrain(SoldierType type) {
    if (castle.isDestroyed) {
      return false;
    }
    if (_trainingQueue.length >= GameConstants.maxTrainingQueueSize) {
      return false;
    }
    if (_soldiers.length + _trainingQueue.length >= GameConstants.maxArmySize) {
      return false;
    }
    final SoldierStats stats = SoldierStats.forType(type);
    return gold >= stats.goldCost && bread >= stats.breadCost;
  }

  bool queueTraining(SoldierType type) {
    if (!canTrain(type)) {
      return false;
    }
    final SoldierStats stats = SoldierStats.forType(type);
    gold -= stats.goldCost;
    bread -= stats.breadCost;
    _trainingQueue.add(type);
    return true;
  }

  void setOrder(ArmyOrder newOrder) {
    order = newOrder;
    if (newOrder != ArmyOrder.retreat) {
      for (int i = 0; i < _soldiers.length; i++) {
        _soldiers[i].isSafeInCastle = false;
      }
      for (int i = 0; i < _workers.length; i++) {
        _workers[i].isSafeInCastle = false;
      }
    }
  }

  Soldier spawnSoldier(SoldierType type, {double? x}) {
    final double spawnX = (x ?? castle.x).clamp(0.0, GameConstants.worldWidth);
    final Soldier soldier = Soldier(
      id: '${side.name}_soldier_${_nextSoldierId++}',
      side: side,
      type: type,
      x: spawnX,
      phaseMultiplier: phaseMultiplier,
    );
    _soldiers.add(soldier);
    return soldier;
  }

  /// Applies an authoritative host snapshot in O(N), preserving existing soldier instances
  /// so movement interpolation stays smooth between 5 Hz updates.
  void applyNetworkSnapshot({
    required KingdomNetworkState snapshot,
    required bool smoothPositions,
  }) {
    gold = snapshot.gold < 0 ? 0 : snapshot.gold;
    wheat = snapshot.wheat < 0 ? 0 : snapshot.wheat;
    bread = snapshot.bread < 0 ? 0 : snapshot.bread;
    castle.setHealth(snapshot.castleHealth);
    order = snapshot.order;
    _isPhaseBonusActive = snapshot.isPhaseBonusActive;
    trainingTimer = snapshot.trainingTimer;
    _trainingQueue
      ..clear()
      ..addAll(snapshot.trainingQueue.take(GameConstants.maxTrainingQueueSize));

    final Map<String, Worker> workerById = <String, Worker>{
      for (int i = 0; i < _workers.length; i++) _workers[i].id: _workers[i],
    };
    for (int i = 0; i < snapshot.workers.length; i++) {
      final WorkerNetworkState ws = snapshot.workers[i];
      final Worker? worker = workerById[ws.id];
      if (worker != null) {
        worker.applyNetworkState(
          x: ws.x,
          health: ws.health,
          respawnTimer: ws.respawnTimer,
          animationState: ws.animationState,
          smoothPosition: smoothPositions,
          isSafeInCastle: ws.isSafeInCastle,
        );
      }
    }

    final Map<String, Soldier> existingSoldiers = <String, Soldier>{
      for (int i = 0; i < _soldiers.length; i++) _soldiers[i].id: _soldiers[i],
    };
    final List<Soldier> nextSoldiers = <Soldier>[];
    for (int i = 0; i < snapshot.soldiers.length && i < GameConstants.maxArmySize; i++) {
      final SoldierNetworkState ss = snapshot.soldiers[i];
      final Soldier soldier = existingSoldiers[ss.id] ??
          Soldier(
            id: ss.id,
            side: side,
            type: ss.type,
            x: ss.x.clamp(0.0, GameConstants.worldWidth),
            phaseMultiplier: ss.phaseMultiplier,
          );
      final bool isExisting = existingSoldiers.containsKey(ss.id);
      soldier.applyNetworkState(
        x: ss.x,
        health: ss.health,
        phaseMultiplier: ss.phaseMultiplier,
        isSafeInCastle: ss.isSafeInCastle,
        attackVisualTimer: ss.attackVisualTimer,
        lastAttackTargetX: ss.lastAttackTargetX,
        animationState: ss.animationState,
        smoothPosition: smoothPositions && isExisting,
      );
      nextSoldiers.add(soldier);
    }
    _soldiers
      ..clear()
      ..addAll(nextSoldiers);
  }

  /// Removes defeated soldiers and returns them so falling animations can be spawned.
  List<Soldier> removeDeadSoldiers() {
    final List<Soldier> removed = <Soldier>[];
    for (int i = _soldiers.length - 1; i >= 0; i--) {
      if (!_soldiers[i].isAlive) {
        removed.add(_soldiers.removeAt(i));
      }
    }
    return removed;
  }

  void update(double dt) {
    GameConstants.validateNonNegativeFinite(dt, 'dt');
    if (dt == 0.0) {
      return;
    }

    double remaining = dt;
    while (remaining > GameConstants.timingEpsilon) {
      final double step = math.min(remaining, GameConstants.maxSimulationSubstep);
      stepEconomyAndTraining(step);
      remaining -= step;
    }
  }

  /// Advances one small simulation step for workers, resources, and castle training.
  void stepEconomyAndTraining(double step) {
    final bool retreating = order == ArmyOrder.retreat;

    // Pass 1: Respawn timers, movement (retreat to castle or return to work), and work timer (O(N)).
    for (int i = 0; i < _workers.length; i++) {
      final Worker worker = _workers[i];
      if (!worker.isAlive) {
        worker.animationState = UnitAnimationState.fall;
        worker.respawnTimer -= step;
        if (worker.respawnTimer <= GameConstants.timingEpsilon) {
          worker.respawn();
        }
        continue;
      }

      if (retreating) {
        final double diff = castle.x - worker.x;
        final double maxMove = GameConstants.workerWalkSpeed * step;
        final bool moving = diff.abs() > 1e-4;
        if (diff.abs() <= maxMove) {
          worker.x = castle.x;
        } else {
          worker.x += diff.sign * maxMove;
        }
        worker.isSafeInCastle = (worker.x - castle.x).abs() <= GameConstants.castleSafeRadius;
        worker.animationState = moving ? UnitAnimationState.walk : UnitAnimationState.idle;
        continue;
      }

      worker.isSafeInCastle = false;
      final bool walking = worker.x != worker.workX;
      if (walking) {
        final double diff = worker.workX - worker.x;
        final double maxMove = GameConstants.workerWalkSpeed * step;
        if (diff.abs() <= maxMove) {
          worker.x = worker.workX;
        } else {
          worker.x += diff.sign * maxMove;
        }
      }

      worker.workTimer += step;
      if (walking) {
        worker.animationState = UnitAnimationState.walk;
      } else {
        worker.animationState =
            (worker.workTimer % 1.0) < 0.45 ? UnitAnimationState.attack : UnitAnimationState.idle;
      }
    }

    // Pass 2: Produce gold and wheat before bakers consume wheat (deterministic, O(N)).
    for (int i = 0; i < _workers.length; i++) {
      final Worker worker = _workers[i];
      if (!worker.isAlive || retreating || worker.isSafeInCastle) {
        continue;
      }
      if (worker.role == WorkerRole.miner) {
        while (worker.workTimer + GameConstants.timingEpsilon >=
            GameConstants.productionIntervalSeconds) {
          gold += GameConstants.minerGoldPerCycle;
          worker.workTimer =
              math.max(0.0, worker.workTimer - GameConstants.productionIntervalSeconds);
        }
      } else if (worker.role == WorkerRole.farmer) {
        while (worker.workTimer + GameConstants.timingEpsilon >=
            GameConstants.productionIntervalSeconds) {
          wheat += GameConstants.farmerWheatPerCycle;
          worker.workTimer =
              math.max(0.0, worker.workTimer - GameConstants.productionIntervalSeconds);
        }
      }
    }

    // Pass 3: Bakers convert available wheat into bread without backlog bursts (O(N)).
    for (int i = 0; i < _workers.length; i++) {
      final Worker worker = _workers[i];
      if (!worker.isAlive ||
          retreating ||
          worker.isSafeInCastle ||
          worker.role != WorkerRole.baker) {
        continue;
      }
      if (worker.workTimer + GameConstants.timingEpsilon >=
          GameConstants.productionIntervalSeconds) {
        if (wheat >= GameConstants.bakerWheatInput) {
          wheat -= GameConstants.bakerWheatInput;
          bread += GameConstants.bakerBreadOutput;
          worker.workTimer =
              math.max(0.0, worker.workTimer - GameConstants.productionIntervalSeconds);
        } else {
          worker.workTimer = GameConstants.productionIntervalSeconds;
        }
      }
    }

    // Pass 4: Castle trains one soldier at a time sequentially.
    if (_trainingQueue.isEmpty || castle.isDestroyed) {
      trainingTimer = 0.0;
      return;
    }

    trainingTimer += step;
    while (_trainingQueue.isNotEmpty) {
      final SoldierType nextType = _trainingQueue.first;
      final double trainTime = SoldierStats.forType(nextType).trainTimeSeconds;
      if (trainingTimer + GameConstants.timingEpsilon >= trainTime) {
        trainingTimer = math.max(0.0, trainingTimer - trainTime);
        _trainingQueue.removeAt(0);
        spawnSoldier(nextType);
      } else {
        break;
      }
    }

    if (_trainingQueue.isEmpty) {
      trainingTimer = 0.0;
    }
  }
}
