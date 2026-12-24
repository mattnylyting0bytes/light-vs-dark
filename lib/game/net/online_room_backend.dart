import 'dart:async';

import '../model/kingdom_side.dart';
import 'online_protocol.dart';

/// User-facing exception thrown for room creation, join, or connectivity errors.
class OnlineConnectionException implements Exception {
  const OnlineConnectionException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Metadata identifying the two authorized players of a room.
class RoomInfo {
  const RoomInfo({
    required this.roomCode,
    required this.hostUid,
    required this.guestUid,
  });

  final String roomCode;
  final String hostUid;
  final String? guestUid;
}

/// Live connection flags for both sides in a room.
class RoomPresence {
  const RoomPresence({
    required this.lightConnected,
    required this.darkConnected,
  });

  final bool lightConnected;
  final bool darkConnected;
}

/// Backend interface for anonymous auth, room codes, state sync, commands, and presence.
abstract interface class OnlineRoomBackend {
  Future<String> signInAnonymously();
  Future<RoomInfo> createRoom(String roomCode, String hostUid);
  Future<RoomInfo> joinRoom(String roomCode, String guestUid);
  Future<void> publishState(String roomCode, GameStateSnapshot snapshot);
  Stream<GameStateSnapshot> watchState(String roomCode);
  Future<void> sendCommand(String roomCode, PlayerCommand command);
  Stream<PlayerCommand> watchCommands(String roomCode);
  Future<void> setPresence(String roomCode, KingdomSide side, bool connected);
  Stream<RoomPresence> watchPresence(String roomCode);
  Future<RoomInfo?> fetchRoom(String roomCode);
}

/// Fast in-memory room backend used by unit and widget tests.
class InMemoryRoomBackend implements OnlineRoomBackend {
  final Map<String, _InMemoryRoom> _rooms = <String, _InMemoryRoom>{};
  int _nextUid = 1;

  @override
  Future<String> signInAnonymously() async {
    return 'anon_${_nextUid++}';
  }

  @override
  Future<RoomInfo> createRoom(String roomCode, String hostUid) async {
    final String? validCode = RoomCode.normalizeAndValidate(roomCode);
    if (validCode == null) {
      throw const OnlineConnectionException('Invalid room code.');
    }
    if (_rooms.containsKey(validCode)) {
      throw const OnlineConnectionException('Room code already in use.');
    }
    final _InMemoryRoom room = _InMemoryRoom(roomCode: validCode, hostUid: hostUid);
    _rooms[validCode] = room;
    return room.toInfo();
  }

  @override
  Future<RoomInfo> joinRoom(String roomCode, String guestUid) async {
    final String? validCode = RoomCode.normalizeAndValidate(roomCode);
    if (validCode == null) {
      throw const OnlineConnectionException('Enter a valid 6-character room code.');
    }
    final _InMemoryRoom? room = _rooms[validCode];
    if (room == null) {
      throw const OnlineConnectionException('Room not found.');
    }
    if (room.guestUid != null && room.guestUid != guestUid) {
      throw const OnlineConnectionException('Room is full.');
    }
    room.guestUid = guestUid;
    room.darkConnected = true;
    room.emitPresence();
    return room.toInfo();
  }

  @override
  Future<RoomInfo?> fetchRoom(String roomCode) async {
    return _rooms[roomCode]?.toInfo();
  }

  @override
  Future<void> publishState(String roomCode, GameStateSnapshot snapshot) async {
    final _InMemoryRoom? room = _rooms[roomCode];
    if (room == null) {
      return;
    }
    // Round-trip through map to mirror real Firebase serialization and validation.
    final GameStateSnapshot? validated = GameStateSnapshot.tryParse(snapshot.toMap());
    if (validated == null) {
      return;
    }
    room.latestSnapshot = validated;
    room.stateController.add(validated);
  }

  @override
  Stream<GameStateSnapshot> watchState(String roomCode) {
    final _InMemoryRoom? room = _rooms[roomCode];
    if (room == null) {
      return const Stream<GameStateSnapshot>.empty();
    }
    return room.stateController.stream;
  }

  @override
  Future<void> sendCommand(String roomCode, PlayerCommand command) async {
    final _InMemoryRoom? room = _rooms[roomCode];
    if (room == null) {
      return;
    }
    final PlayerCommand? validated = PlayerCommand.tryParse(command.toMap());
    if (validated == null) {
      return;
    }
    room.commandController.add(validated);
  }

  @override
  Stream<PlayerCommand> watchCommands(String roomCode) {
    final _InMemoryRoom? room = _rooms[roomCode];
    if (room == null) {
      return const Stream<PlayerCommand>.empty();
    }
    return room.commandController.stream;
  }

  @override
  Future<void> setPresence(String roomCode, KingdomSide side, bool connected) async {
    final _InMemoryRoom? room = _rooms[roomCode];
    if (room == null) {
      return;
    }
    if (side == KingdomSide.light) {
      room.lightConnected = connected;
    } else {
      room.darkConnected = connected;
    }
    room.emitPresence();
  }

  @override
  Stream<RoomPresence> watchPresence(String roomCode) {
    final _InMemoryRoom? room = _rooms[roomCode];
    if (room == null) {
      return const Stream<RoomPresence>.empty();
    }
    return room.presenceController.stream;
  }

  Future<void> dispose() async {
    for (final _InMemoryRoom room in _rooms.values) {
      await room.dispose();
    }
    _rooms.clear();
  }
}

class _InMemoryRoom {
  _InMemoryRoom({required this.roomCode, required this.hostUid});

  final String roomCode;
  final String hostUid;
  String? guestUid;
  bool lightConnected = true;
  bool darkConnected = false;
  GameStateSnapshot? latestSnapshot;

  final StreamController<GameStateSnapshot> stateController =
      StreamController<GameStateSnapshot>.broadcast();
  final StreamController<PlayerCommand> commandController =
      StreamController<PlayerCommand>.broadcast();
  final StreamController<RoomPresence> presenceController =
      StreamController<RoomPresence>.broadcast();

  RoomInfo toInfo() => RoomInfo(
        roomCode: roomCode,
        hostUid: hostUid,
        guestUid: guestUid,
      );

  void emitPresence() {
    if (!presenceController.isClosed) {
      presenceController.add(
        RoomPresence(
          lightConnected: lightConnected,
          darkConnected: darkConnected,
        ),
      );
    }
  }

  Future<void> dispose() async {
    await stateController.close();
    await commandController.close();
    await presenceController.close();
  }
}
