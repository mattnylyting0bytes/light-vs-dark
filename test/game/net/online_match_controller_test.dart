import 'package:flutter_test/flutter_test.dart';
import 'package:lightvsdark/game/model/army_order.dart';
import 'package:lightvsdark/game/model/game_constants.dart';
import 'package:lightvsdark/game/model/kingdom_side.dart';
import 'package:lightvsdark/game/model/soldier.dart';
import 'package:lightvsdark/game/net/online_match_controller.dart';
import 'package:lightvsdark/game/net/online_protocol.dart';
import 'package:lightvsdark/game/net/online_room_backend.dart';

Future<void> _flushMicrotasks() async {
  for (int i = 0; i < 6; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  group('OnlineMatchController room lifecycle', () {
    test('host creates room, guest joins, 3rd player is rejected, bad code fails', () async {
      final InMemoryRoomBackend backend = InMemoryRoomBackend();

      final OnlineMatchController host =
          await OnlineMatchController.createRoom(backend: backend);
      expect(RoomCode.normalizeAndValidate(host.roomCode), host.roomCode);
      expect(host.isWaitingForOpponent, isTrue);
      expect(host.localSide, KingdomSide.light);

      // Invalid code fails cleanly.
      await expectLater(
        () => OnlineMatchController.joinRoom(backend: backend, roomCode: '12'),
        throwsA(isA<OnlineConnectionException>()),
      );

      // Nonexistent code fails cleanly.
      await expectLater(
        () => OnlineMatchController.joinRoom(backend: backend, roomCode: 'ZZZZZZ'),
        throwsA(isA<OnlineConnectionException>()),
      );

      final OnlineMatchController guest = await OnlineMatchController.joinRoom(
        backend: backend,
        roomCode: host.roomCode.toLowerCase(),
      );
      await _flushMicrotasks();

      expect(guest.localSide, KingdomSide.dark);
      expect(host.isWaitingForOpponent, isFalse);
      expect(guest.isWaitingForOpponent, isFalse);

      // 3rd player rejected cleanly.
      await expectLater(
        () => OnlineMatchController.joinRoom(backend: backend, roomCode: host.roomCode),
        throwsA(isA<OnlineConnectionException>()),
      );

      await host.dispose();
      await guest.dispose();
    });
  });

  group('OnlineMatchController command sync, smoothing, and validation', () {
    test('guest commands run on host, publish at 5 Hz, and guest smooths movement', () async {
      final InMemoryRoomBackend backend = InMemoryRoomBackend();
      final OnlineMatchController host =
          await OnlineMatchController.createRoom(backend: backend);
      final OnlineMatchController guest = await OnlineMatchController.joinRoom(
        backend: backend,
        roomCode: host.roomCode,
      );
      await _flushMicrotasks();

      final bool queued = await guest.sendTrain(SoldierType.swordsman);
      expect(queued, isTrue);
      await guest.sendOrder(ArmyOrder.attack);
      await _flushMicrotasks();

      // Host applies guest commands only to Dark.
      expect(host.state.dark.order, ArmyOrder.attack);
      expect(host.state.dark.trainingQueue, <SoldierType>[SoldierType.swordsman]);
      expect(host.state.light.order, ArmyOrder.defend);
      expect(host.state.light.trainingQueue, isEmpty);

      // Advance host past 5s training + a bit of marching, triggering 5 Hz snapshots.
      for (int i = 0; i < 30; i++) {
        host.tick(0.2);
      }
      await _flushMicrotasks();

      expect(host.state.dark.soldiers.length, 1);
      expect(guest.state.dark.soldiers.length, 1);
      expect(guest.state.dark.order, ArmyOrder.attack);
      expect(guest.state.dark.gold, host.state.dark.gold);
      expect(guest.state.dark.bread, host.state.dark.bread);

      // Guest soldier smoothly moves toward latest host position instead of snapping immediately.
      final double hostDarkX = host.state.dark.soldiers.first.x;
      host.tick(0.5); // Move further left on host and publish snapshot.
      await _flushMicrotasks();
      final double newHostDarkX = host.state.dark.soldiers.first.x;
      expect(newHostDarkX, lessThan(hostDarkX));

      final double guestBefore = guest.state.dark.soldiers.first.x;
      guest.tick(0.016); // One 60 FPS frame of interpolation.
      final double guestAfter = guest.state.dark.soldiers.first.x;
      expect(guestAfter, lessThan(guestBefore));
      expect(guestAfter, greaterThan(newHostDarkX));

      await host.dispose();
      await guest.dispose();
    });

    test('host ignores malformed and duplicate command IDs safely', () async {
      final InMemoryRoomBackend backend = InMemoryRoomBackend();
      final OnlineMatchController host =
          await OnlineMatchController.createRoom(backend: backend);
      final OnlineMatchController guest = await OnlineMatchController.joinRoom(
        backend: backend,
        roomCode: host.roomCode,
      );
      await _flushMicrotasks();

      // Inject a spoofed command with wrong senderUid.
      await backend.sendCommand(
        host.roomCode,
        PlayerCommand.train(
          id: 'spoof_1',
          senderUid: 'intruder_uid',
          soldierType: SoldierType.swordsman,
          createdAtMs: 1,
        ),
      );

      // Inject valid command twice with same ID.
      final PlayerCommand valid = PlayerCommand.train(
        id: 'dup_1',
        senderUid: guest.localUid,
        soldierType: SoldierType.swordsman,
        createdAtMs: 2,
      );
      await backend.sendCommand(host.roomCode, valid);
      await backend.sendCommand(host.roomCode, valid);
      await _flushMicrotasks();

      // Only applied once -> 50g spent, 1 queued soldier.
      expect(host.state.dark.gold, 50);
      expect(host.state.dark.bread, 4);
      expect(host.state.dark.trainingQueue.length, 1);

      await host.dispose();
      await guest.dispose();
    });
  });

  group('Disconnect pause and match completion', () {
    test('pauses 30s on disconnect and resumes if opponent reconnects', () async {
      final InMemoryRoomBackend backend = InMemoryRoomBackend();
      final OnlineMatchController host =
          await OnlineMatchController.createRoom(backend: backend);
      final OnlineMatchController guest = await OnlineMatchController.joinRoom(
        backend: backend,
        roomCode: host.roomCode,
      );
      await _flushMicrotasks();

      await backend.setPresence(host.roomCode, KingdomSide.dark, false);
      await _flushMicrotasks();

      expect(host.isPausedForDisconnect, isTrue);
      expect(host.disconnectRemainingSeconds, closeTo(GameConstants.disconnectPauseSeconds, 1e-6));

      final double frozenElapsed = host.state.elapsedTime;
      host.tick(15.0);
      expect(host.state.elapsedTime, frozenElapsed);
      expect(host.disconnectRemainingSeconds, closeTo(15.0, 1e-6));
      expect(host.state.isMatchOver, isFalse);

      // Reconnect before 30 s expires.
      await backend.setPresence(host.roomCode, KingdomSide.dark, true);
      await _flushMicrotasks();

      expect(host.isPausedForDisconnect, isFalse);
      host.tick(1.0);
      expect(host.state.elapsedTime, greaterThan(frozenElapsed));

      await host.dispose();
      await guest.dispose();
    });

    test('ends match and awards win after 30s disconnect timeout', () async {
      final InMemoryRoomBackend backend = InMemoryRoomBackend();
      final OnlineMatchController host =
          await OnlineMatchController.createRoom(backend: backend);
      final OnlineMatchController guest = await OnlineMatchController.joinRoom(
        backend: backend,
        roomCode: host.roomCode,
      );
      await _flushMicrotasks();

      await backend.setPresence(host.roomCode, KingdomSide.dark, false);
      await _flushMicrotasks();

      host.tick(30.0);
      expect(host.endedByDisconnect, isTrue);
      expect(host.state.isMatchOver, isTrue);
      expect(host.state.winner, KingdomSide.light);

      await host.dispose();
      await guest.dispose();
    });

    test('both host and guest show the same winner when a match finishes', () async {
      final InMemoryRoomBackend backend = InMemoryRoomBackend();
      final OnlineMatchController host =
          await OnlineMatchController.createRoom(backend: backend);
      final OnlineMatchController guest = await OnlineMatchController.joinRoom(
        backend: backend,
        roomCode: host.roomCode,
      );
      await _flushMicrotasks();

      host.state.dark.castle.takeDamage(1000.0);
      host.tick(0.125);
      await _flushMicrotasks();

      expect(host.state.isMatchOver, isTrue);
      expect(guest.state.isMatchOver, isTrue);
      expect(host.state.winner, KingdomSide.light);
      expect(guest.state.winner, KingdomSide.light);

      await host.dispose();
      await guest.dispose();
    });
  });
}
