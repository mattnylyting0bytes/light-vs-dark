import 'dart:math' as math;

import '../model/army_order.dart';
import '../model/battlefield_state.dart';
import '../model/day_phase.dart';
import '../model/game_constants.dart';
import '../model/kingdom_side.dart';
import '../model/kingdom_state.dart';
import '../model/network_snapshot_types.dart';
import '../model/soldier.dart';
import '../model/worker.dart';

/// Helper for generating and validating 6-character room codes.
abstract final class RoomCode {
  static const String _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  static final RegExp _validPattern = RegExp(r'^[A-HJ-NP-Z2-9]{6}$');

  static String generate({math.Random? random}) {
    final math.Random rng = random ?? math.Random.secure();
    final StringBuffer buffer = StringBuffer();
    for (int i = 0; i < 6; i++) {
      buffer.write(_alphabet[rng.nextInt(_alphabet.length)]);
    }
    return buffer.toString();
  }

  static String? normalizeAndValidate(String? raw) {
    if (raw == null) {
      return null;
    }
    final String normalized = raw.trim().toUpperCase();
    if (!_validPattern.hasMatch(normalized)) {
      return null;
    }
    return normalized;
  }
}

/// Allowed remote command kinds written by the guest phone.
enum OnlineCommandType { train, order }

/// Validated command sent from Guest (Dark) to Host (Light).
class PlayerCommand {
  const PlayerCommand._({
    required this.id,
    required this.senderUid,
    required this.type,
    required this.soldierType,
    required this.order,
    required this.createdAtMs,
  });

  factory PlayerCommand.train({
    required String id,
    required String senderUid,
    required SoldierType soldierType,
    required int createdAtMs,
  }) {
    return PlayerCommand._(
      id: id,
      senderUid: senderUid,
      type: OnlineCommandType.train,
      soldierType: soldierType,
      order: null,
      createdAtMs: createdAtMs,
    );
  }

  factory PlayerCommand.order({
    required String id,
    required String senderUid,
    required ArmyOrder order,
    required int createdAtMs,
  }) {
    return PlayerCommand._(
      id: id,
      senderUid: senderUid,
      type: OnlineCommandType.order,
      soldierType: null,
      order: order,
      createdAtMs: createdAtMs,
    );
  }

  final String id;
  final String senderUid;
  final OnlineCommandType type;
  final SoldierType? soldierType;
  final ArmyOrder? order;
  final int createdAtMs;

  Map<String, Object?> toMap() {
    return <String, Object?>{
      'id': id,
      'senderUid': senderUid,
      'type': type.name,
      if (soldierType != null) 'soldierType': soldierType!.name,
      if (order != null) 'order': order!.name,
      'createdAtMs': createdAtMs,
    };
  }

  static PlayerCommand? tryParse(Object? raw) {
    final Map<String, Object?>? map = _asStringMap(raw);
    if (map == null) {
      return null;
    }

    final String? id = _nonEmptyString(map['id']);
    final String? senderUid = _nonEmptyString(map['senderUid']);
    final OnlineCommandType? type = _enumByName(OnlineCommandType.values, map['type']);
    final int? createdAtMs = _asInt(map['createdAtMs']);
    if (id == null || senderUid == null || type == null || createdAtMs == null || createdAtMs < 0) {
      return null;
    }

    switch (type) {
      case OnlineCommandType.train:
        final SoldierType? soldierType = _enumByName(SoldierType.values, map['soldierType']);
        if (soldierType == null) {
          return null;
        }
        return PlayerCommand.train(
          id: id,
          senderUid: senderUid,
          soldierType: soldierType,
          createdAtMs: createdAtMs,
        );
      case OnlineCommandType.order:
        final ArmyOrder? order = _enumByName(ArmyOrder.values, map['order']);
        if (order == null) {
          return null;
        }
        return PlayerCommand.order(
          id: id,
          senderUid: senderUid,
          order: order,
          createdAtMs: createdAtMs,
        );
    }
  }
}

/// Authoritative game state snapshot published by the host at ~5 Hz.
class GameStateSnapshot {
  const GameStateSnapshot({
    required this.version,
    required this.elapsedTime,
    required this.phase,
    required this.phaseTimer,
    required this.winner,
    required this.pausedForDisconnect,
    required this.disconnectRemainingSeconds,
    required this.light,
    required this.dark,
    required this.fallingUnits,
  });

  static const int currentVersion = 1;

  final int version;
  final double elapsedTime;
  final DayPhase phase;
  final double phaseTimer;
  final KingdomSide? winner;
  final bool pausedForDisconnect;
  final double disconnectRemainingSeconds;
  final KingdomNetworkState light;
  final KingdomNetworkState dark;
  final List<FallingUnitNetworkState> fallingUnits;

  factory GameStateSnapshot.fromState(
    BattlefieldState state, {
    bool pausedForDisconnect = false,
    double disconnectRemainingSeconds = 0.0,
  }) {
    return GameStateSnapshot(
      version: currentVersion,
      elapsedTime: state.elapsedTime,
      phase: state.phase,
      phaseTimer: state.phaseTimer,
      winner: state.winner,
      pausedForDisconnect: pausedForDisconnect,
      disconnectRemainingSeconds: disconnectRemainingSeconds,
      light: _kingdomFromState(state.light),
      dark: _kingdomFromState(state.dark),
      fallingUnits: state.fallingUnits
          .map(
            (FallingUnit unit) => FallingUnitNetworkState(
              side: unit.side,
              kind: unit.kind,
              x: unit.x,
              elapsed: unit.elapsed,
              duration: unit.duration,
            ),
          )
          .toList(growable: false),
    );
  }

  static KingdomNetworkState _kingdomFromState(KingdomState kingdom) {
    return KingdomNetworkState(
      gold: kingdom.gold,
      wheat: kingdom.wheat,
      bread: kingdom.bread,
      castleHealth: kingdom.castle.health,
      order: kingdom.order,
      isPhaseBonusActive: kingdom.isPhaseBonusActive,
      trainingQueue: List<SoldierType>.from(kingdom.trainingQueue),
      trainingTimer: kingdom.trainingTimer,
      workers: kingdom.workers
          .map(
            (Worker w) => WorkerNetworkState(
              id: w.id,
              x: w.x,
              health: w.health,
              respawnTimer: w.respawnTimer,
              animationState: w.animationState,
              isSafeInCastle: w.isSafeInCastle,
            ),
          )
          .toList(growable: false),
      soldiers: kingdom.soldiers
          .map(
            (Soldier s) => SoldierNetworkState(
              id: s.id,
              type: s.type,
              x: s.x,
              health: s.health,
              phaseMultiplier: s.phaseMultiplier,
              isSafeInCastle: s.isSafeInCastle,
              attackVisualTimer: s.attackVisualTimer,
              lastAttackTargetX: s.lastAttackTargetX,
              animationState: s.animationState,
            ),
          )
          .toList(growable: false),
    );
  }

  Map<String, Object?> toMap() {
    return <String, Object?>{
      'version': version,
      'elapsedTime': elapsedTime,
      'phase': phase.name,
      'phaseTimer': phaseTimer,
      if (winner != null) 'winner': winner!.name,
      'pausedForDisconnect': pausedForDisconnect,
      'disconnectRemainingSeconds': disconnectRemainingSeconds,
      'light': _kingdomToMap(light),
      'dark': _kingdomToMap(dark),
      'fallingUnits': fallingUnits
          .map(
            (FallingUnitNetworkState f) => <String, Object?>{
              'side': f.side.name,
              'kind': f.kind.name,
              'x': f.x,
              'elapsed': f.elapsed,
              'duration': f.duration,
            },
          )
          .toList(growable: false),
    };
  }

  static Map<String, Object?> _kingdomToMap(KingdomNetworkState k) {
    return <String, Object?>{
      'gold': k.gold,
      'wheat': k.wheat,
      'bread': k.bread,
      'castleHealth': k.castleHealth,
      'order': k.order.name,
      'isPhaseBonusActive': k.isPhaseBonusActive,
      'trainingQueue': k.trainingQueue.map((SoldierType t) => t.name).toList(growable: false),
      'trainingTimer': k.trainingTimer,
      'workers': k.workers
          .map(
            (WorkerNetworkState w) => <String, Object?>{
              'id': w.id,
              'x': w.x,
              'health': w.health,
              'respawnTimer': w.respawnTimer,
              'animationState': w.animationState.name,
              'isSafeInCastle': w.isSafeInCastle,
            },
          )
          .toList(growable: false),
      'soldiers': k.soldiers
          .map(
            (SoldierNetworkState s) => <String, Object?>{
              'id': s.id,
              'type': s.type.name,
              'x': s.x,
              'health': s.health,
              'phaseMultiplier': s.phaseMultiplier,
              'isSafeInCastle': s.isSafeInCastle,
              'attackVisualTimer': s.attackVisualTimer,
              if (s.lastAttackTargetX != null) 'lastAttackTargetX': s.lastAttackTargetX,
              'animationState': s.animationState.name,
            },
          )
          .toList(growable: false),
    };
  }

  static GameStateSnapshot? tryParse(Object? raw) {
    final Map<String, Object?>? map = _asStringMap(raw);
    if (map == null) {
      return null;
    }

    final int? version = _asInt(map['version']);
    final double? elapsedTime = _asNonNegativeDouble(map['elapsedTime']);
    final DayPhase? phase = _enumByName(DayPhase.values, map['phase']);
    final double? phaseTimer = _asNonNegativeDouble(map['phaseTimer']);
    final bool? pausedForDisconnect = _asBool(map['pausedForDisconnect']);
    final double? disconnectRemaining = _asNonNegativeDouble(map['disconnectRemainingSeconds']);
    final KingdomSide? winner =
        map['winner'] == null ? null : _enumByName(KingdomSide.values, map['winner']);
    if (map['winner'] != null && winner == null) {
      return null;
    }

    final KingdomNetworkState? light = _parseKingdom(map['light']);
    final KingdomNetworkState? dark = _parseKingdom(map['dark']);
    final List<FallingUnitNetworkState>? falling = _parseFallingUnits(map['fallingUnits']);

    if (version == null ||
        version != currentVersion ||
        elapsedTime == null ||
        phase == null ||
        phaseTimer == null ||
        pausedForDisconnect == null ||
        disconnectRemaining == null ||
        light == null ||
        dark == null ||
        falling == null) {
      return null;
    }

    return GameStateSnapshot(
      version: version,
      elapsedTime: elapsedTime,
      phase: phase,
      phaseTimer: phaseTimer,
      winner: winner,
      pausedForDisconnect: pausedForDisconnect,
      disconnectRemainingSeconds: disconnectRemaining,
      light: light,
      dark: dark,
      fallingUnits: falling,
    );
  }

  static KingdomNetworkState? _parseKingdom(Object? raw) {
    final Map<String, Object?>? map = _asStringMap(raw);
    if (map == null) {
      return null;
    }

    final int? gold = _asNonNegativeInt(map['gold']);
    final int? wheat = _asNonNegativeInt(map['wheat']);
    final int? bread = _asNonNegativeInt(map['bread']);
    final double? castleHealth = _asNonNegativeDouble(map['castleHealth']);
    final ArmyOrder? order = _enumByName(ArmyOrder.values, map['order']);
    final bool? isPhaseBonusActive = _asBool(map['isPhaseBonusActive']);
    final double? trainingTimer = _asNonNegativeDouble(map['trainingTimer']);

    final List<SoldierType>? queue = _parseQueue(map['trainingQueue']);
    final List<WorkerNetworkState>? workers = _parseWorkers(map['workers']);
    final List<SoldierNetworkState>? soldiers = _parseSoldiers(map['soldiers']);

    if (gold == null ||
        wheat == null ||
        bread == null ||
        castleHealth == null ||
        castleHealth > GameConstants.castleMaxHealth + 1e-6 ||
        order == null ||
        isPhaseBonusActive == null ||
        trainingTimer == null ||
        queue == null ||
        workers == null ||
        soldiers == null) {
      return null;
    }

    return KingdomNetworkState(
      gold: gold,
      wheat: wheat,
      bread: bread,
      castleHealth: castleHealth,
      order: order,
      isPhaseBonusActive: isPhaseBonusActive,
      trainingQueue: queue,
      trainingTimer: trainingTimer,
      workers: workers,
      soldiers: soldiers,
    );
  }

  static List<SoldierType>? _parseQueue(Object? raw) {
    if (raw == null) {
      return const <SoldierType>[];
    }
    if (raw is! List<Object?> || raw.length > GameConstants.maxTrainingQueueSize) {
      return null;
    }
    final List<SoldierType> result = <SoldierType>[];
    for (int i = 0; i < raw.length; i++) {
      final SoldierType? type = _enumByName(SoldierType.values, raw[i]);
      if (type == null) {
        return null;
      }
      result.add(type);
    }
    return result;
  }

  static List<WorkerNetworkState>? _parseWorkers(Object? raw) {
    if (raw == null) {
      return const <WorkerNetworkState>[];
    }
    if (raw is! List<Object?> || raw.length > 16) {
      return null;
    }
    final List<WorkerNetworkState> result = <WorkerNetworkState>[];
    for (int i = 0; i < raw.length; i++) {
      final Map<String, Object?>? map = _asStringMap(raw[i]);
      if (map == null) {
        return null;
      }
      final String? id = _nonEmptyString(map['id']);
      final double? x = _asNonNegativeDouble(map['x']);
      final double? health = _asNonNegativeDouble(map['health']);
      final double? respawnTimer = _asNonNegativeDouble(map['respawnTimer']);
      final UnitAnimationState? anim =
          _enumByName(UnitAnimationState.values, map['animationState']);
      final bool? isSafeInCastle = map['isSafeInCastle'] == null
          ? false
          : _asBool(map['isSafeInCastle']);
      if (id == null ||
          x == null ||
          x > GameConstants.worldWidth ||
          health == null ||
          respawnTimer == null ||
          anim == null ||
          isSafeInCastle == null) {
        return null;
      }
      result.add(
        WorkerNetworkState(
          id: id,
          x: x,
          health: health,
          respawnTimer: respawnTimer,
          animationState: anim,
          isSafeInCastle: isSafeInCastle,
        ),
      );
    }
    return result;
  }

  static List<SoldierNetworkState>? _parseSoldiers(Object? raw) {
    if (raw == null) {
      return const <SoldierNetworkState>[];
    }
    if (raw is! List<Object?> || raw.length > GameConstants.maxArmySize) {
      return null;
    }
    final List<SoldierNetworkState> result = <SoldierNetworkState>[];
    for (int i = 0; i < raw.length; i++) {
      final Map<String, Object?>? map = _asStringMap(raw[i]);
      if (map == null) {
        return null;
      }
      final String? id = _nonEmptyString(map['id']);
      final SoldierType? type = _enumByName(SoldierType.values, map['type']);
      final double? x = _asNonNegativeDouble(map['x']);
      final double? health = _asNonNegativeDouble(map['health']);
      final double? phaseMultiplier = _asNonNegativeDouble(map['phaseMultiplier']);
      final bool? isSafeInCastle = _asBool(map['isSafeInCastle']);
      final double? attackVisualTimer = _asNonNegativeDouble(map['attackVisualTimer']);
      final double? lastAttackTargetX = map['lastAttackTargetX'] == null
          ? null
          : _asNonNegativeDouble(map['lastAttackTargetX']);
      if (map['lastAttackTargetX'] != null && lastAttackTargetX == null) {
        return null;
      }
      final UnitAnimationState? anim =
          _enumByName(UnitAnimationState.values, map['animationState']);
      if (id == null ||
          type == null ||
          x == null ||
          x > GameConstants.worldWidth ||
          health == null ||
          phaseMultiplier == null ||
          phaseMultiplier <= 0.0 ||
          isSafeInCastle == null ||
          attackVisualTimer == null ||
          anim == null) {
        return null;
      }
      result.add(
        SoldierNetworkState(
          id: id,
          type: type,
          x: x,
          health: health,
          phaseMultiplier: phaseMultiplier,
          isSafeInCastle: isSafeInCastle,
          attackVisualTimer: attackVisualTimer,
          lastAttackTargetX: lastAttackTargetX,
          animationState: anim,
        ),
      );
    }
    return result;
  }

  static List<FallingUnitNetworkState>? _parseFallingUnits(Object? raw) {
    if (raw == null) {
      return const <FallingUnitNetworkState>[];
    }
    if (raw is! List<Object?> || raw.length > 64) {
      return null;
    }
    final List<FallingUnitNetworkState> result = <FallingUnitNetworkState>[];
    for (int i = 0; i < raw.length; i++) {
      final Map<String, Object?>? map = _asStringMap(raw[i]);
      if (map == null) {
        return null;
      }
      final KingdomSide? side = _enumByName(KingdomSide.values, map['side']);
      final FallingUnitKind? kind = _enumByName(FallingUnitKind.values, map['kind']);
      final double? x = _asNonNegativeDouble(map['x']);
      final double? elapsed = _asNonNegativeDouble(map['elapsed']);
      final double? duration = _asNonNegativeDouble(map['duration']);
      if (side == null ||
          kind == null ||
          x == null ||
          elapsed == null ||
          duration == null ||
          duration <= 0.0) {
        return null;
      }
      result.add(
        FallingUnitNetworkState(
          side: side,
          kind: kind,
          x: x,
          elapsed: elapsed,
          duration: duration,
        ),
      );
    }
    return result;
  }
}

Map<String, Object?>? _asStringMap(Object? raw) {
  if (raw is! Map<Object?, Object?>) {
    return null;
  }
  final Map<String, Object?> result = <String, Object?>{};
  for (final MapEntry<Object?, Object?> entry in raw.entries) {
    final Object? key = entry.key;
    if (key is! String) {
      return null;
    }
    result[key] = entry.value;
  }
  return result;
}

String? _nonEmptyString(Object? raw) {
  if (raw is! String) {
    return null;
  }
  final String trimmed = raw.trim();
  return trimmed.isEmpty ? null : trimmed;
}

int? _asInt(Object? raw) {
  if (raw is int) {
    return raw;
  }
  return null;
}

int? _asNonNegativeInt(Object? raw) {
  final int? value = _asInt(raw);
  if (value == null || value < 0) {
    return null;
  }
  return value;
}

double? _asNonNegativeDouble(Object? raw) {
  if (raw is! num) {
    return null;
  }
  final double value = raw.toDouble();
  if (!value.isFinite || value < 0.0) {
    return null;
  }
  return value;
}

bool? _asBool(Object? raw) => raw is bool ? raw : null;

T? _enumByName<T extends Enum>(List<T> values, Object? raw) {
  if (raw is! String) {
    return null;
  }
  for (int i = 0; i < values.length; i++) {
    if (values[i].name == raw) {
      return values[i];
    }
  }
  return null;
}
