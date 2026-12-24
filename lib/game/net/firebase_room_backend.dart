import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';

import '../model/kingdom_side.dart';
import 'online_protocol.dart';
import 'online_room_backend.dart';

/// Firebase Realtime Database + Anonymous Auth implementation of [OnlineRoomBackend].
///
/// Requires `flutterfire configure` to have initialized Firebase before live use.
class FirebaseRoomBackend implements OnlineRoomBackend {
  static const String _notConfiguredMessage =
      'Firebase is not linked yet. Run flutterfire configure to enable online rooms.';

  void _ensureConfigured() {
    if (Firebase.apps.isEmpty) {
      throw const OnlineConnectionException(_notConfiguredMessage);
    }
  }

  FirebaseDatabase get _db => FirebaseDatabase.instance;

  DatabaseReference _roomRef(String roomCode) => _db.ref('rooms/$roomCode');

  @override
  Future<String> signInAnonymously() async {
    _ensureConfigured();
    try {
      final User? existing = FirebaseAuth.instance.currentUser;
      if (existing != null) {
        return existing.uid;
      }
      final UserCredential credential = await FirebaseAuth.instance.signInAnonymously();
      final String? uid = credential.user?.uid;
      if (uid == null || uid.isEmpty) {
        throw const OnlineConnectionException('Anonymous sign-in returned no user ID.');
      }
      return uid;
    } on OnlineConnectionException {
      rethrow;
    } catch (error) {
      throw OnlineConnectionException('Could not sign in anonymously: $error');
    }
  }

  @override
  Future<RoomInfo> createRoom(String roomCode, String hostUid) async {
    _ensureConfigured();
    final String? validCode = RoomCode.normalizeAndValidate(roomCode);
    if (validCode == null) {
      throw const OnlineConnectionException('Invalid room code.');
    }

    final DatabaseReference ref = _roomRef(validCode);
    final DataSnapshot existing = await ref.get();
    if (existing.exists) {
      throw const OnlineConnectionException('Room code already in use. Try again.');
    }

    await ref.set(<String, Object?>{
      'hostUid': hostUid,
      'createdAt': ServerValue.timestamp,
      'presence': <String, Object?>{
        'light': true,
        'dark': false,
      },
    });
    await ref.child('presence/light').onDisconnect().set(false);
    return RoomInfo(roomCode: validCode, hostUid: hostUid, guestUid: null);
  }

  @override
  Future<RoomInfo> joinRoom(String roomCode, String guestUid) async {
    _ensureConfigured();
    final String? validCode = RoomCode.normalizeAndValidate(roomCode);
    if (validCode == null) {
      throw const OnlineConnectionException('Enter a valid 6-character room code.');
    }

    final DatabaseReference ref = _roomRef(validCode);
    final DataSnapshot roomSnapshot = await ref.get();
    if (!roomSnapshot.exists) {
      throw const OnlineConnectionException('Room not found.');
    }

    final Object? hostUidRaw = roomSnapshot.child('hostUid').value;
    if (hostUidRaw is! String || hostUidRaw.isEmpty) {
      throw const OnlineConnectionException('Room data is invalid.');
    }

    // Use a transaction so two friends cannot claim the guest slot simultaneously.
    final TransactionResult result = await ref.child('guestUid').runTransaction((Object? current) {
      if (current == null || current == guestUid) {
        return Transaction.success(guestUid);
      }
      return Transaction.abort();
    });

    if (!result.committed) {
      throw const OnlineConnectionException('Room is full.');
    }

    await ref.child('presence/dark').set(true);
    await ref.child('presence/dark').onDisconnect().set(false);
    return RoomInfo(roomCode: validCode, hostUid: hostUidRaw, guestUid: guestUid);
  }

  @override
  Future<RoomInfo?> fetchRoom(String roomCode) async {
    _ensureConfigured();
    final DataSnapshot snapshot = await _roomRef(roomCode).get();
    if (!snapshot.exists) {
      return null;
    }
    final Object? hostUid = snapshot.child('hostUid').value;
    final Object? guestUid = snapshot.child('guestUid').value;
    if (hostUid is! String || hostUid.isEmpty) {
      return null;
    }
    return RoomInfo(
      roomCode: roomCode,
      hostUid: hostUid,
      guestUid: guestUid is String && guestUid.isNotEmpty ? guestUid : null,
    );
  }

  @override
  Future<void> publishState(String roomCode, GameStateSnapshot snapshot) async {
    _ensureConfigured();
    await _roomRef(roomCode).child('state').set(snapshot.toMap());
  }

  @override
  Stream<GameStateSnapshot> watchState(String roomCode) {
    _ensureConfigured();
    return _roomRef(roomCode).child('state').onValue.map((DatabaseEvent event) {
      return GameStateSnapshot.tryParse(event.snapshot.value);
    }).where((GameStateSnapshot? snap) => snap != null).cast<GameStateSnapshot>();
  }

  @override
  Future<void> sendCommand(String roomCode, PlayerCommand command) async {
    _ensureConfigured();
    await _roomRef(roomCode).child('commands/${command.id}').set(command.toMap());
  }

  @override
  Stream<PlayerCommand> watchCommands(String roomCode) {
    _ensureConfigured();
    return _roomRef(roomCode).child('commands').onChildAdded.map((DatabaseEvent event) {
      return PlayerCommand.tryParse(event.snapshot.value);
    }).where((PlayerCommand? cmd) => cmd != null).cast<PlayerCommand>();
  }

  @override
  Future<void> setPresence(String roomCode, KingdomSide side, bool connected) async {
    _ensureConfigured();
    await _roomRef(roomCode).child('presence/${side.name}').set(connected);
  }

  @override
  Stream<RoomPresence> watchPresence(String roomCode) {
    _ensureConfigured();
    return _roomRef(roomCode).child('presence').onValue.map((DatabaseEvent event) {
      final Object? light = event.snapshot.child('light').value;
      final Object? dark = event.snapshot.child('dark').value;
      return RoomPresence(
        lightConnected: light == true,
        darkConnected: dark == true,
      );
    });
  }
}
