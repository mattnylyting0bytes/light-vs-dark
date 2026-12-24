import 'dart:async';
import 'dart:math' as math;

import '../model/army_order.dart';
import '../model/battlefield_state.dart';
import '../model/game_constants.dart';
import '../model/kingdom_side.dart';
import '../model/soldier.dart';
import 'online_protocol.dart';
import 'online_room_backend.dart';

/// Role held by the local device in an online match.
enum OnlineRole { host, guest }

/// Coordinates host-authoritative simulation, 5 Hz state sync, guest commands,
/// smooth movement interpolation, and 30-second disconnect pauses.
class OnlineMatchController {
  OnlineMatchController._({
    required this.backend,
    required this.role,
    required this.roomCode,
    required this.localUid,
    required this.state,
    this.onChanged,
  });

  final OnlineRoomBackend backend;
  final OnlineRole role;
  final String roomCode;
  final String localUid;
  final BattlefieldState state;
  VoidCallback? onChanged;

  String? _guestUid;
  bool isWaitingForOpponent = true;
  bool _opponentHasJoined = false;
  bool isPausedForDisconnect = false;
  double disconnectRemainingSeconds = 0.0;
  bool endedByDisconnect = false;

  double _syncTimer = 0.0;
  bool _publishedFinalState = false;
  bool _hasAppliedFirstSnapshot = false;
  bool _disposed = false;
  int _nextCommandId = 1;
  final Set<String> _processedCommandIds = <String>{};

  StreamSubscription<RoomPresence>? _presenceSub;
  StreamSubscription<PlayerCommand>? _commandSub;
  StreamSubscription<GameStateSnapshot>? _stateSub;

  KingdomSide get localSide => role == OnlineRole.host ? KingdomSide.light : KingdomSide.dark;

  static Future<OnlineMatchController> createRoom({
    required OnlineRoomBackend backend,
    String? roomCode,
    VoidCallback? onChanged,
  }) async {
    final String uid = await backend.signInAnonymously();
    final String code =
        roomCode == null ? RoomCode.generate() : (RoomCode.normalizeAndValidate(roomCode) ?? '');
    if (code.isEmpty) {
      throw const OnlineConnectionException('Invalid room code.');
    }

    await backend.createRoom(code, uid);
    final OnlineMatchController controller = OnlineMatchController._(
      backend: backend,
      role: OnlineRole.host,
      roomCode: code,
      localUid: uid,
      state: BattlefieldState.initial(),
      onChanged: onChanged,
    );
    controller._startHostListeners();
    return controller;
  }

  static Future<OnlineMatchController> joinRoom({
    required OnlineRoomBackend backend,
    required String roomCode,
    VoidCallback? onChanged,
  }) async {
    final String? validCode = RoomCode.normalizeAndValidate(roomCode);
    if (validCode == null) {
      throw const OnlineConnectionException('Enter a valid 6-character room code.');
    }

    final String uid = await backend.signInAnonymously();
    await backend.joinRoom(validCode, uid);

    final BattlefieldState state = BattlefieldState.initial()
      ..cameraX = GameConstants.worldWidth - GameConstants.viewportWidth;

    final OnlineMatchController controller = OnlineMatchController._(
      backend: backend,
      role: OnlineRole.guest,
      roomCode: validCode,
      localUid: uid,
      state: state,
      onChanged: onChanged,
    )
      ..isWaitingForOpponent = false
      .._opponentHasJoined = true;

    controller._startGuestListeners();
    return controller;
  }

  void _startHostListeners() {
    _presenceSub = backend.watchPresence(roomCode).listen((RoomPresence presence) async {
      if (_disposed) {
        return;
      }
      if (presence.darkConnected) {
        if (!_opponentHasJoined) {
          _opponentHasJoined = true;
          isWaitingForOpponent = false;
          final RoomInfo? info = await backend.fetchRoom(roomCode);
          _guestUid = info?.guestUid;
          await _publishCurrentState();
        } else if (isPausedForDisconnect) {
          isPausedForDisconnect = false;
          disconnectRemainingSeconds = 0.0;
        }
        onChanged?.call();
      } else if (_opponentHasJoined && !state.isMatchOver && !isPausedForDisconnect) {
        isPausedForDisconnect = true;
        disconnectRemainingSeconds = GameConstants.disconnectPauseSeconds;
        await _publishCurrentState();
        onChanged?.call();
      }
    });

    _commandSub = backend.watchCommands(roomCode).listen((PlayerCommand cmd) {
      if (_disposed) {
        return;
      }
      unawaited(_handleRemoteCommand(cmd));
    });
  }

  void _startGuestListeners() {
    _presenceSub = backend.watchPresence(roomCode).listen((RoomPresence presence) {
      if (_disposed) {
        return;
      }
      if (presence.lightConnected) {
        if (isPausedForDisconnect) {
          isPausedForDisconnect = false;
          disconnectRemainingSeconds = 0.0;
          onChanged?.call();
        }
      } else if (!state.isMatchOver && !isPausedForDisconnect) {
        isPausedForDisconnect = true;
        disconnectRemainingSeconds = GameConstants.disconnectPauseSeconds;
        onChanged?.call();
      }
    });

    _stateSub = backend.watchState(roomCode).listen((GameStateSnapshot snapshot) {
      if (_disposed) {
        return;
      }
      _applySnapshot(snapshot);
    });
  }

  Future<void> _handleRemoteCommand(PlayerCommand cmd) async {
    if (state.isMatchOver || isWaitingForOpponent || isPausedForDisconnect) {
      return;
    }

    // Lazily load authorized guestUid if command arrives slightly before presence update.
    if (_guestUid == null) {
      final RoomInfo? info = await backend.fetchRoom(roomCode);
      _guestUid = info?.guestUid;
    }

    // Least privilege: accept commands only from the authorized Dark guest player.
    if (_guestUid == null || cmd.senderUid != _guestUid) {
      return;
    }
    if (_processedCommandIds.contains(cmd.id)) {
      return;
    }
    _processedCommandIds.add(cmd.id);

    switch (cmd.type) {
      case OnlineCommandType.train:
        if (cmd.soldierType != null) {
          state.trainUnit(KingdomSide.dark, cmd.soldierType!);
        }
      case OnlineCommandType.order:
        if (cmd.order != null) {
          state.issueOrder(KingdomSide.dark, cmd.order!);
        }
    }
  }

  void _applySnapshot(GameStateSnapshot snapshot) {
    final bool smooth = _hasAppliedFirstSnapshot;
    _hasAppliedFirstSnapshot = true;

    isPausedForDisconnect = snapshot.pausedForDisconnect;
    disconnectRemainingSeconds = snapshot.disconnectRemainingSeconds;

    state.applyNetworkState(
      elapsedTime: snapshot.elapsedTime,
      phase: snapshot.phase,
      phaseTimer: snapshot.phaseTimer,
      winner: snapshot.winner,
      lightState: snapshot.light,
      darkState: snapshot.dark,
      fallingUnitStates: snapshot.fallingUnits,
      smoothPositions: smooth,
      localSide: KingdomSide.dark,
    );
    onChanged?.call();
  }

  Future<bool> sendTrain(SoldierType type) async {
    if (_disposed || state.isMatchOver || isWaitingForOpponent || isPausedForDisconnect) {
      return false;
    }
    if (role == OnlineRole.host) {
      final bool ok = state.trainUnit(KingdomSide.light, type);
      if (ok) {
        onChanged?.call();
      }
      return ok;
    }

    if (!state.dark.canTrain(type)) {
      return false;
    }
    final PlayerCommand command = PlayerCommand.train(
      id: '${localUid}_${_nextCommandId++}',
      senderUid: localUid,
      soldierType: type,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    await backend.sendCommand(roomCode, command);
    return true;
  }

  Future<void> sendOrder(ArmyOrder order) async {
    if (_disposed || state.isMatchOver || isWaitingForOpponent || isPausedForDisconnect) {
      return;
    }
    if (role == OnlineRole.host) {
      state.issueOrder(KingdomSide.light, order);
      onChanged?.call();
      return;
    }

    final PlayerCommand command = PlayerCommand.order(
      id: '${localUid}_${_nextCommandId++}',
      senderUid: localUid,
      order: order,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    await backend.sendCommand(roomCode, command);
  }

  void tick(double dt) {
    GameConstants.validateNonNegativeFinite(dt, 'dt');
    if (_disposed || isWaitingForOpponent) {
      return;
    }

    if (state.isMatchOver) {
      if (role == OnlineRole.host && !_publishedFinalState) {
        _publishedFinalState = true;
        unawaited(_publishCurrentState());
      }
      return;
    }

    if (isPausedForDisconnect) {
      disconnectRemainingSeconds = math.max(0.0, disconnectRemainingSeconds - dt);
      if (disconnectRemainingSeconds <= GameConstants.timingEpsilon) {
        endedByDisconnect = true;
        state.winner = localSide;
        if (role == OnlineRole.host && !_publishedFinalState) {
          _publishedFinalState = true;
          unawaited(_publishCurrentState());
        }
        onChanged?.call();
      }
      return;
    }

    if (role == OnlineRole.host) {
      state.update(dt);
      _syncTimer += dt;
      if (state.isMatchOver && !_publishedFinalState) {
        _publishedFinalState = true;
        _syncTimer = 0.0;
        unawaited(_publishCurrentState());
      } else if (_syncTimer + GameConstants.timingEpsilon >=
          GameConstants.onlineSyncIntervalSeconds) {
        _syncTimer = 0.0;
        unawaited(_publishCurrentState());
      }
    } else {
      state.interpolateRemotePositions(dt);
    }
  }

  Future<void> _publishCurrentState() {
    final GameStateSnapshot snapshot = GameStateSnapshot.fromState(
      state,
      pausedForDisconnect: isPausedForDisconnect,
      disconnectRemainingSeconds: disconnectRemainingSeconds,
    );
    return backend.publishState(roomCode, snapshot);
  }

  Future<void> dispose() async {
    if (_disposed) {
      return;
    }
    _disposed = true;
    final List<Future<void>> cancellations = <Future<void>>[];
    final StreamSubscription<RoomPresence>? presenceSub = _presenceSub;
    final StreamSubscription<PlayerCommand>? commandSub = _commandSub;
    final StreamSubscription<GameStateSnapshot>? stateSub = _stateSub;
    if (presenceSub != null) {
      cancellations.add(presenceSub.cancel());
    }
    if (commandSub != null) {
      cancellations.add(commandSub.cancel());
    }
    if (stateSub != null) {
      cancellations.add(stateSub.cancel());
    }
    if (cancellations.isNotEmpty) {
      await Future.wait(cancellations);
    }
    await backend.setPresence(roomCode, localSide, false);
  }
}

/// Pure-Dart callback alias so this file avoids importing Flutter.
typedef VoidCallback = void Function();
