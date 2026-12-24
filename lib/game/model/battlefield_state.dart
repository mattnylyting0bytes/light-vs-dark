import 'dart:collection';
import 'dart:math' as math;

import 'army_order.dart';
import 'building.dart';
import 'day_phase.dart';
import 'game_constants.dart';
import 'kingdom_side.dart';
import 'kingdom_state.dart';
import 'network_snapshot_types.dart';
import 'practice_bot.dart';
import 'soldier.dart';
import 'worker.dart';

/// Top-level simulation state holding both kingdoms, day/night cycle, combat, and camera.
class BattlefieldState {
  BattlefieldState({
    required this.light,
    required this.dark,
    this.bot,
    this.elapsedTime = 0.0,
    this.cameraX = 0.0,
    this.winner,
  }) : _fallingUnits = <FallingUnit>[] {
    GameConstants.validateNonNegativeFinite(elapsedTime, 'elapsedTime');
    GameConstants.validateNonNegativeFinite(cameraX, 'cameraX');
    fallingUnits = UnmodifiableListView<FallingUnit>(_fallingUnits);
  }

  factory BattlefieldState.initial() {
    return BattlefieldState(
      light: KingdomState.initial(KingdomSide.light),
      dark: KingdomState.initial(KingdomSide.dark),
    );
  }

  factory BattlefieldState.withPracticeBot() {
    return BattlefieldState(
      light: KingdomState.initial(KingdomSide.light),
      dark: KingdomState.initial(KingdomSide.dark),
      bot: PracticeBot(side: KingdomSide.dark),
    );
  }

  final KingdomState light;
  final KingdomState dark;
  final PracticeBot? bot;
  final List<FallingUnit> _fallingUnits;
  final List<GameSound> _pendingSounds = <GameSound>[];

  late final UnmodifiableListView<FallingUnit> fallingUnits;

  double elapsedTime;
  double cameraX;
  KingdomSide? winner;

  DayPhase phase = DayPhase.day;
  double phaseTimer = 0.0;

  bool get isMatchOver => winner != null;

  double get phaseTimeRemaining =>
      (GameConstants.phaseDurationSeconds - phaseTimer).clamp(0.0, GameConstants.phaseDurationSeconds);

  /// Smooth visual blend factor: 0.0 = full Day, 1.0 = full Night.
  double get nightFactor {
    final double remaining = phaseTimeRemaining;
    if (remaining <= GameConstants.phaseTransitionBlendSeconds) {
      final double t = 1.0 - (remaining / GameConstants.phaseTransitionBlendSeconds);
      return phase == DayPhase.day ? t : 1.0 - t;
    }
    return phase == DayPhase.night ? 1.0 : 0.0;
  }

  /// Queues a soldier for [side] and records a train sound for the player side.
  bool trainUnit(KingdomSide side, SoldierType type) {
    if (isMatchOver) {
      return false;
    }
    final KingdomState kingdom = side == KingdomSide.light ? light : dark;
    final bool ok = kingdom.queueTraining(type);
    if (ok && side == KingdomSide.light) {
      _pendingSounds.add(GameSound.train);
    }
    return ok;
  }

  /// Issues an army order for [side] and records an order sound for the player side.
  void issueOrder(KingdomSide side, ArmyOrder order) {
    if (isMatchOver) {
      return;
    }
    final KingdomState kingdom = side == KingdomSide.light ? light : dark;
    kingdom.setOrder(order);
    if (side == KingdomSide.light) {
      _pendingSounds.add(GameSound.order);
    }
  }

  /// Returns queued sound events since the last drain and clears the buffer.
  List<GameSound> drainSoundEvents() {
    if (_pendingSounds.isEmpty) {
      return const <GameSound>[];
    }
    final List<GameSound> events = List<GameSound>.from(_pendingSounds);
    _pendingSounds.clear();
    return events;
  }

  void update(double dt) {
    GameConstants.validateNonNegativeFinite(dt, 'dt');
    if (isMatchOver || dt == 0.0) {
      return;
    }

    double remaining = dt;
    while (remaining > GameConstants.timingEpsilon) {
      if (isMatchOver) {
        break;
      }
      final double step = math.min(remaining, GameConstants.maxSimulationSubstep);
      elapsedTime += step;
      _stepPhase(step);
      _stepFallingUnits(step);
      light.stepEconomyAndTraining(step);
      dark.stepEconomyAndTraining(step);
      bot?.update(step, this);
      _stepCombat(step);
      remaining -= step;
    }
  }

  /// Applies an authoritative host snapshot on the guest client.
  void applyNetworkState({
    required double elapsedTime,
    required DayPhase phase,
    required double phaseTimer,
    required KingdomSide? winner,
    required KingdomNetworkState lightState,
    required KingdomNetworkState darkState,
    required List<FallingUnitNetworkState> fallingUnitStates,
    required bool smoothPositions,
    KingdomSide localSide = KingdomSide.dark,
  }) {
    final DayPhase previousPhase = this.phase;
    final KingdomSide? previousWinner = this.winner;

    this.elapsedTime = elapsedTime;
    this.phase = phase;
    this.phaseTimer = phaseTimer;
    this.winner = winner;

    light.applyNetworkSnapshot(snapshot: lightState, smoothPositions: smoothPositions);
    dark.applyNetworkSnapshot(snapshot: darkState, smoothPositions: smoothPositions);

    _fallingUnits.clear();
    for (int i = 0; i < fallingUnitStates.length; i++) {
      final FallingUnitNetworkState fu = fallingUnitStates[i];
      final FallingUnit unit = FallingUnit(
        side: fu.side,
        kind: fu.kind,
        x: fu.x,
        duration: fu.duration,
      )..elapsed = fu.elapsed;
      _fallingUnits.add(unit);
    }

    if (previousPhase != phase) {
      _pendingSounds.add(GameSound.phaseChange);
    }
    if (previousWinner == null && winner != null) {
      _pendingSounds.add(winner == localSide ? GameSound.victory : GameSound.defeat);
    }
  }

  /// Smoothly interpolates worker and soldier positions on guest clients between host snapshots (O(N)).
  void interpolateRemotePositions(double dt) {
    GameConstants.validateNonNegativeFinite(dt, 'dt');
    if (dt == 0.0) {
      return;
    }
    final double alpha = (dt * GameConstants.guestInterpolationRate).clamp(0.0, 1.0);
    _interpolateKingdom(light, alpha);
    _interpolateKingdom(dark, alpha);
  }

  void _interpolateKingdom(KingdomState kingdom, double alpha) {
    for (int i = 0; i < kingdom.workers.length; i++) {
      final Worker worker = kingdom.workers[i];
      final double? target = worker.networkTargetX;
      if (target == null) {
        continue;
      }
      final double diff = target - worker.x;
      if (diff.abs() <= 0.5) {
        worker.x = target;
        worker.networkTargetX = null;
      } else {
        worker.x += diff * alpha;
      }
    }
    for (int i = 0; i < kingdom.soldiers.length; i++) {
      final Soldier soldier = kingdom.soldiers[i];
      final double? target = soldier.networkTargetX;
      if (target == null) {
        continue;
      }
      final double diff = target - soldier.x;
      if (diff.abs() <= 0.5) {
        soldier.x = target;
        soldier.networkTargetX = null;
      } else {
        soldier.x += diff * alpha;
      }
    }
  }

  void moveCamera(double deltaX, double viewportWidth) {
    if (!deltaX.isFinite) {
      throw ArgumentError.value(deltaX, 'deltaX', 'Must be finite');
    }
    if (!viewportWidth.isFinite || viewportWidth <= 0.0) {
      throw ArgumentError.value(viewportWidth, 'viewportWidth', 'Must be finite and > 0');
    }

    final double maxCameraX = math.max(0.0, GameConstants.worldWidth - viewportWidth);
    cameraX = (cameraX + deltaX).clamp(0.0, maxCameraX);
  }

  void _stepPhase(double step) {
    phaseTimer += step;
    while (phaseTimer + GameConstants.timingEpsilon >= GameConstants.phaseDurationSeconds) {
      phaseTimer = math.max(0.0, phaseTimer - GameConstants.phaseDurationSeconds);
      phase = phase == DayPhase.day ? DayPhase.night : DayPhase.day;
      light.setPhaseBonusActive(phase == DayPhase.day);
      dark.setPhaseBonusActive(phase == DayPhase.night);
      _pendingSounds.add(GameSound.phaseChange);
    }
  }

  void _stepFallingUnits(double step) {
    for (int i = _fallingUnits.length - 1; i >= 0; i--) {
      final FallingUnit unit = _fallingUnits[i];
      unit.elapsed += step;
      if (unit.isFinished) {
        _fallingUnits.removeAt(i);
      }
    }
  }

  void _stepCombat(double step) {
    final List<_CombatTarget> lightTargets = _buildSortedTargets(light);
    final List<_CombatTarget> darkTargets = _buildSortedTargets(dark);
    final List<_PendingDamage> pendingDamages = <_PendingDamage>[];

    final bool lightHit = _processArmyStep(light, dark.castle, darkTargets, step, pendingDamages);
    final bool darkHit = _processArmyStep(dark, light.castle, lightTargets, step, pendingDamages);

    if (lightHit || darkHit) {
      _pendingSounds.add(GameSound.hit);
    }

    for (int i = 0; i < pendingDamages.length; i++) {
      final _PendingDamage pending = pendingDamages[i];
      final bool wasAliveWorker = pending.target.worker?.isAlive ?? false;
      pending.apply();
      final Worker? worker = pending.target.worker;
      if (wasAliveWorker && worker != null && !worker.isAlive) {
        _fallingUnits.add(
          FallingUnit(
            side: worker.side,
            kind: _fallingKindForWorker(worker.role),
            x: worker.x,
          ),
        );
      }
    }

    final List<Soldier> deadLight = light.removeDeadSoldiers();
    final List<Soldier> deadDark = dark.removeDeadSoldiers();
    for (int i = 0; i < deadLight.length; i++) {
      final Soldier soldier = deadLight[i];
      _fallingUnits.add(
        FallingUnit(
          side: soldier.side,
          kind: _fallingKindForSoldier(soldier.type),
          x: soldier.x,
        ),
      );
    }
    for (int i = 0; i < deadDark.length; i++) {
      final Soldier soldier = deadDark[i];
      _fallingUnits.add(
        FallingUnit(
          side: soldier.side,
          kind: _fallingKindForSoldier(soldier.type),
          x: soldier.x,
        ),
      );
    }

    if (dark.castle.isDestroyed) {
      winner = KingdomSide.light;
      _pendingSounds.add(GameSound.victory);
    } else if (light.castle.isDestroyed) {
      winner = KingdomSide.dark;
      _pendingSounds.add(GameSound.defeat);
    }
  }

  FallingUnitKind _fallingKindForWorker(WorkerRole role) {
    switch (role) {
      case WorkerRole.miner:
        return FallingUnitKind.workerMiner;
      case WorkerRole.farmer:
        return FallingUnitKind.workerFarmer;
      case WorkerRole.baker:
        return FallingUnitKind.workerBaker;
    }
  }

  FallingUnitKind _fallingKindForSoldier(SoldierType type) {
    switch (type) {
      case SoldierType.swordsman:
        return FallingUnitKind.swordsman;
      case SoldierType.archer:
        return FallingUnitKind.archer;
      case SoldierType.giant:
        return FallingUnitKind.giant;
    }
  }

  List<_CombatTarget> _buildSortedTargets(KingdomState kingdom) {
    final List<_CombatTarget> targets = <_CombatTarget>[];

    for (int i = 0; i < kingdom.soldiers.length; i++) {
      final Soldier soldier = kingdom.soldiers[i];
      if (soldier.isAlive && !soldier.isSafeInCastle) {
        targets.add(_CombatTarget.soldier(soldier));
      }
    }
    for (int i = 0; i < kingdom.workers.length; i++) {
      final Worker worker = kingdom.workers[i];
      if (worker.isAlive && !worker.isSafeInCastle) {
        targets.add(_CombatTarget.worker(worker));
      }
    }
    if (!kingdom.castle.isDestroyed) {
      targets.add(_CombatTarget.castle(kingdom.castle));
    }

    targets.sort((_CombatTarget a, _CombatTarget b) => a.x.compareTo(b.x));
    return targets;
  }

  bool _processArmyStep(
    KingdomState kingdom,
    Building enemyCastle,
    List<_CombatTarget> enemyTargets,
    double step,
    List<_PendingDamage> pendingDamages,
  ) {
    bool anyHit = false;

    for (int i = 0; i < kingdom.soldiers.length; i++) {
      final Soldier soldier = kingdom.soldiers[i];
      if (!soldier.isAlive) {
        continue;
      }

      final double prevX = soldier.x;
      if (soldier.attackVisualTimer > 0.0) {
        soldier.attackVisualTimer = math.max(0.0, soldier.attackVisualTimer - step);
      }

      switch (kingdom.order) {
        case ArmyOrder.retreat:
          soldier.attackTimer = 0.0;
          _moveToward(soldier, kingdom.castle.x, step);
          soldier.isSafeInCastle =
              (soldier.x - kingdom.castle.x).abs() <= GameConstants.castleSafeRadius;
        case ArmyOrder.attack:
          soldier.isSafeInCastle = false;
          final _CombatTarget? nearest = _findNearestTarget(enemyTargets, soldier.x);
          if (nearest != null &&
              (nearest.x - soldier.x).abs() <= soldier.stats.attackRange) {
            if (_advanceAttack(soldier, nearest, step, pendingDamages)) {
              anyHit = true;
            }
          } else {
            soldier.attackTimer = 0.0;
            _moveToward(soldier, nearest?.x ?? enemyCastle.x, step);
          }
        case ArmyOrder.defend:
          soldier.isSafeInCastle = false;
          final _CombatTarget? nearest = _findNearestTarget(enemyTargets, soldier.x);
          if (nearest != null &&
              (nearest.x - soldier.x).abs() <= soldier.stats.attackRange) {
            if (_advanceAttack(soldier, nearest, step, pendingDamages)) {
              anyHit = true;
            }
          } else if (nearest != null &&
              !nearest.isCastle &&
              _isInsideDefendZone(kingdom.side, nearest.x)) {
            soldier.attackTimer = 0.0;
            _moveToward(soldier, nearest.x, step);
          } else {
            soldier.attackTimer = 0.0;
            final double holdOffset = soldier.type == SoldierType.archer
                ? (kingdom.side == KingdomSide.light
                    ? -GameConstants.archerDefendBackOffset
                    : GameConstants.archerDefendBackOffset)
                : 0.0;
            _moveToward(soldier, kingdom.defendLineX + holdOffset, step);
          }
      }

      if (soldier.attackVisualTimer > 0.0) {
        soldier.animationState = UnitAnimationState.attack;
      } else if ((soldier.x - prevX).abs() > 1e-4) {
        soldier.animationState = UnitAnimationState.walk;
      } else {
        soldier.animationState = UnitAnimationState.idle;
      }
    }

    return anyHit;
  }

  bool _advanceAttack(
    Soldier soldier,
    _CombatTarget target,
    double step,
    List<_PendingDamage> pendingDamages,
  ) {
    bool hit = false;
    soldier.attackTimer += step;
    while (soldier.attackTimer + GameConstants.timingEpsilon >=
        GameConstants.attackIntervalSeconds) {
      pendingDamages.add(
        _PendingDamage(
          target: target,
          amount: soldier.effectiveDamagePerSecond * GameConstants.attackIntervalSeconds,
        ),
      );
      soldier.attackTimer =
          math.max(0.0, soldier.attackTimer - GameConstants.attackIntervalSeconds);
      soldier.attackVisualTimer = GameConstants.attackVisualDurationSeconds;
      soldier.lastAttackTargetX = target.x;
      hit = true;
    }
    return hit;
  }

  void _moveToward(Soldier soldier, double targetX, double step) {
    final double diff = targetX - soldier.x;
    final double maxMove = soldier.stats.moveSpeed * step;
    if (diff.abs() <= maxMove) {
      soldier.x = targetX.clamp(0.0, GameConstants.worldWidth);
    } else {
      soldier.x = (soldier.x + diff.sign * maxMove).clamp(0.0, GameConstants.worldWidth);
    }
  }

  bool _isInsideDefendZone(KingdomSide side, double targetX) {
    if (side == KingdomSide.light) {
      return targetX <= GameConstants.lightDefendX + GameConstants.defendEngageRadius;
    }
    return targetX >= GameConstants.darkDefendX - GameConstants.defendEngageRadius;
  }

  /// Binary search for the nearest target in a sorted list (O(log N)).
  _CombatTarget? _findNearestTarget(List<_CombatTarget> sortedTargets, double x) {
    if (sortedTargets.isEmpty) {
      return null;
    }
    int low = 0;
    int high = sortedTargets.length;
    while (low < high) {
      final int mid = low + ((high - low) >> 1);
      if (sortedTargets[mid].x < x) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }

    if (low == 0) {
      return sortedTargets.first;
    }
    if (low >= sortedTargets.length) {
      return sortedTargets.last;
    }
    final _CombatTarget left = sortedTargets[low - 1];
    final _CombatTarget right = sortedTargets[low];
    return (x - left.x).abs() <= (right.x - x).abs() ? left : right;
  }
}

class _CombatTarget {
  _CombatTarget.soldier(Soldier soldier)
      : x = soldier.x,
        isCastle = false,
        worker = null,
        _applyDamage = soldier.takeDamage;

  _CombatTarget.worker(Worker this.worker)
      : x = worker.x,
        isCastle = false,
        _applyDamage = worker.takeDamage;

  _CombatTarget.castle(Building castle)
      : x = castle.x,
        isCastle = true,
        worker = null,
        _applyDamage = castle.takeDamage;

  final double x;
  final bool isCastle;
  final Worker? worker;
  final void Function(double amount) _applyDamage;
}

class _PendingDamage {
  _PendingDamage({required this.target, required this.amount});

  final _CombatTarget target;
  final double amount;

  void apply() => target._applyDamage(amount);
}
