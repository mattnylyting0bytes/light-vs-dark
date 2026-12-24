import 'package:flutter_test/flutter_test.dart';
import 'package:lightvsdark/game/model/army_order.dart';
import 'package:lightvsdark/game/model/battlefield_state.dart';
import 'package:lightvsdark/game/model/day_phase.dart';
import 'package:lightvsdark/game/model/game_constants.dart';
import 'package:lightvsdark/game/model/kingdom_side.dart';
import 'package:lightvsdark/game/model/soldier.dart';
import 'package:lightvsdark/game/net/online_protocol.dart';

void main() {
  group('RoomCode', () {
    test('generate creates valid 6-char uppercase codes without ambiguous chars', () {
      final RegExp pattern = RegExp(r'^[A-HJ-NP-Z2-9]{6}$');
      for (int i = 0; i < 40; i++) {
        final String code = RoomCode.generate();
        expect(code.length, 6);
        expect(pattern.hasMatch(code), isTrue, reason: 'Invalid code: $code');
      }
    });

    test('normalizeAndValidate trims, uppercases, and rejects invalid inputs', () {
      expect(RoomCode.normalizeAndValidate(' ab23cd '), 'AB23CD');
      expect(RoomCode.normalizeAndValidate('Z9K4M2'), 'Z9K4M2');

      expect(RoomCode.normalizeAndValidate(null), isNull);
      expect(RoomCode.normalizeAndValidate(''), isNull);
      expect(RoomCode.normalizeAndValidate('   '), isNull);
      expect(RoomCode.normalizeAndValidate('12345'), isNull);
      expect(RoomCode.normalizeAndValidate('ABCDEFG'), isNull);
      expect(RoomCode.normalizeAndValidate('AB01CD'), isNull);
      expect(RoomCode.normalizeAndValidate('ABOI23'), isNull);
      expect(RoomCode.normalizeAndValidate('AB!@CD'), isNull);
    });
  });

  group('PlayerCommand', () {
    test('round-trips train and order commands accurately', () {
      final PlayerCommand trainCmd = PlayerCommand.train(
        id: 'cmd_1',
        senderUid: 'guest_uid',
        soldierType: SoldierType.archer,
        createdAtMs: 123456,
      );
      final PlayerCommand? parsedTrain = PlayerCommand.tryParse(trainCmd.toMap());
      expect(parsedTrain, isNotNull);
      expect(parsedTrain!.id, 'cmd_1');
      expect(parsedTrain.senderUid, 'guest_uid');
      expect(parsedTrain.type, OnlineCommandType.train);
      expect(parsedTrain.soldierType, SoldierType.archer);
      expect(parsedTrain.order, isNull);
      expect(parsedTrain.createdAtMs, 123456);

      final PlayerCommand orderCmd = PlayerCommand.order(
        id: 'cmd_2',
        senderUid: 'guest_uid',
        order: ArmyOrder.attack,
        createdAtMs: 123499,
      );
      final PlayerCommand? parsedOrder = PlayerCommand.tryParse(orderCmd.toMap());
      expect(parsedOrder, isNotNull);
      expect(parsedOrder!.type, OnlineCommandType.order);
      expect(parsedOrder.order, ArmyOrder.attack);
      expect(parsedOrder.soldierType, isNull);
    });

    test('tryParse rejects malformed, empty, or unexpected inputs', () {
      expect(PlayerCommand.tryParse(null), isNull);
      expect(PlayerCommand.tryParse('not a map'), isNull);
      expect(PlayerCommand.tryParse(<String, Object?>{}), isNull);
      expect(
        PlayerCommand.tryParse(<String, Object?>{
          'id': '',
          'senderUid': 'u1',
          'type': 'train',
          'soldierType': 'swordsman',
          'createdAtMs': 1,
        }),
        isNull,
      );
      expect(
        PlayerCommand.tryParse(<String, Object?>{
          'id': 'c1',
          'senderUid': '',
          'type': 'order',
          'order': 'attack',
          'createdAtMs': 1,
        }),
        isNull,
      );
      expect(
        PlayerCommand.tryParse(<String, Object?>{
          'id': 'c1',
          'senderUid': 'u1',
          'type': 'hack_gold',
          'createdAtMs': 1,
        }),
        isNull,
      );
      expect(
        PlayerCommand.tryParse(<String, Object?>{
          'id': 'c1',
          'senderUid': 'u1',
          'type': 'train',
          'soldierType': 'dragon',
          'createdAtMs': 1,
        }),
        isNull,
      );
      expect(
        PlayerCommand.tryParse(<String, Object?>{
          'id': 'c1',
          'senderUid': 'u1',
          'type': 'order',
          'order': 'surrender',
          'createdAtMs': 1,
        }),
        isNull,
      );
      expect(
        PlayerCommand.tryParse(<String, Object?>{
          'id': 'c1',
          'senderUid': 'u1',
          'type': 'order',
          'order': 'attack',
          'createdAtMs': 'bad',
        }),
        isNull,
      );
    });
  });

  group('GameStateSnapshot', () {
    test('round-trips full BattlefieldState safely', () {
      final BattlefieldState state = BattlefieldState.initial();
      state.light.spawnSoldier(SoldierType.swordsman, x: 500.0);
      state.light.queueTraining(SoldierType.archer);
      state.light.workers.first.isSafeInCastle = true;
      state.dark.setOrder(ArmyOrder.attack);
      state.dark.castle.takeDamage(250.0);
      state.update(1.0);
      state.light.workers.first.isSafeInCastle = true;

      final GameStateSnapshot snap = GameStateSnapshot.fromState(
        state,
        pausedForDisconnect: true,
        disconnectRemainingSeconds: 24.5,
      );
      final GameStateSnapshot? parsed = GameStateSnapshot.tryParse(snap.toMap());

      expect(parsed, isNotNull);
      expect(parsed!.elapsedTime, closeTo(state.elapsedTime, 1e-6));
      expect(parsed.phase, DayPhase.day);
      expect(parsed.pausedForDisconnect, isTrue);
      expect(parsed.disconnectRemainingSeconds, closeTo(24.5, 1e-6));
      expect(parsed.light.soldiers.length, state.light.soldiers.length);
      expect(parsed.light.trainingQueue, <SoldierType>[SoldierType.archer]);
      expect(parsed.light.workers.first.isSafeInCastle, isTrue);
      expect(parsed.dark.order, ArmyOrder.attack);
      expect(parsed.dark.castleHealth, closeTo(750.0, 1e-6));
    });

    test('tryParse rejects NaN, negative values, invalid enums, and oversized lists', () {
      expect(GameStateSnapshot.tryParse(null), isNull);
      expect(GameStateSnapshot.tryParse(42), isNull);

      final BattlefieldState state = BattlefieldState.initial();
      final Map<String, Object?> base = GameStateSnapshot.fromState(state).toMap();

      // Negative elapsedTime.
      final Map<String, Object?> negTime = Map<String, Object?>.from(base)
        ..['elapsedTime'] = -1.0;
      expect(GameStateSnapshot.tryParse(negTime), isNull);

      // NaN elapsedTime.
      final Map<String, Object?> nanTime = Map<String, Object?>.from(base)
        ..['elapsedTime'] = double.nan;
      expect(GameStateSnapshot.tryParse(nanTime), isNull);

      // Invalid phase string.
      final Map<String, Object?> badPhase = Map<String, Object?>.from(base)
        ..['phase'] = 'eclipse';
      expect(GameStateSnapshot.tryParse(badPhase), isNull);

      // Negative gold in light kingdom.
      final Map<String, Object?> badGoldMap = Map<String, Object?>.from(base);
      final Map<String, Object?> badLight =
          Map<String, Object?>.from(base['light']! as Map<Object?, Object?>)
            ..['gold'] = -50;
      badGoldMap['light'] = badLight;
      expect(GameStateSnapshot.tryParse(badGoldMap), isNull);

      // Oversized training queue (> 5).
      final Map<String, Object?> badQueueMap = Map<String, Object?>.from(base);
      final Map<String, Object?> badQueueLight =
          Map<String, Object?>.from(base['light']! as Map<Object?, Object?>)
            ..['trainingQueue'] = List<String>.filled(
              GameConstants.maxTrainingQueueSize + 1,
              'swordsman',
            );
      badQueueMap['light'] = badQueueLight;
      expect(GameStateSnapshot.tryParse(badQueueMap), isNull);

      // Oversized soldiers list (> 20).
      final Map<String, Object?> badSoldiersMap = Map<String, Object?>.from(base);
      final Map<String, Object?> badSoldiersLight =
          Map<String, Object?>.from(base['light']! as Map<Object?, Object?>)
            ..['soldiers'] = List<Map<String, Object?>>.generate(
              GameConstants.maxArmySize + 1,
              (int i) => <String, Object?>{
                'id': 's_$i',
                'type': 'swordsman',
                'x': 100.0,
                'health': 100.0,
                'phaseMultiplier': 1.0,
                'isSafeInCastle': false,
                'attackVisualTimer': 0.0,
                'animationState': 'idle',
              },
            );
      badSoldiersMap['light'] = badSoldiersLight;
      expect(GameStateSnapshot.tryParse(badSoldiersMap), isNull);

      // Winner round-trip check.
      state.winner = KingdomSide.dark;
      final GameStateSnapshot? winSnap =
          GameStateSnapshot.tryParse(GameStateSnapshot.fromState(state).toMap());
      expect(winSnap?.winner, KingdomSide.dark);
    });
  });
}
