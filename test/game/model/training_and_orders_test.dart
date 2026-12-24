import 'package:flutter_test/flutter_test.dart';
import 'package:lightvsdark/game/model/army_order.dart';
import 'package:lightvsdark/game/model/game_constants.dart';
import 'package:lightvsdark/game/model/kingdom_side.dart';
import 'package:lightvsdark/game/model/kingdom_state.dart';
import 'package:lightvsdark/game/model/soldier.dart';

void main() {
  group('SoldierStats', () {
    test('matches v3 documentation unit specs', () {
      final SoldierStats sword = SoldierStats.forType(SoldierType.swordsman);
      expect(sword.goldCost, 50);
      expect(sword.breadCost, 1);
      expect(sword.maxHealth, 100.0);
      expect(sword.damagePerSecond, 15.0);
      expect(sword.trainTimeSeconds, 5.0);

      final SoldierStats archer = SoldierStats.forType(SoldierType.archer);
      expect(archer.goldCost, 80);
      expect(archer.breadCost, 2);
      expect(archer.maxHealth, 60.0);
      expect(archer.damagePerSecond, 12.0);
      expect(archer.trainTimeSeconds, 7.0);

      final SoldierStats giant = SoldierStats.forType(SoldierType.giant);
      expect(giant.goldCost, 200);
      expect(giant.breadCost, 6);
      expect(giant.maxHealth, 400.0);
      expect(giant.damagePerSecond, 30.0);
      expect(giant.trainTimeSeconds, 15.0);
    });
  });

  group('Training queue and limits', () {
    test('queueTraining deducts resources and spawns after exact train time', () {
      final KingdomState kingdom = KingdomState.initial(KingdomSide.light);

      expect(kingdom.queueTraining(SoldierType.swordsman), isTrue);
      expect(kingdom.gold, 50);
      expect(kingdom.bread, 4);
      expect(kingdom.trainingQueue.length, 1);
      expect(kingdom.soldiers, isEmpty);

      kingdom.update(4.9);
      expect(kingdom.soldiers, isEmpty);
      expect(kingdom.trainingQueue.length, 1);

      kingdom.update(0.1);
      expect(kingdom.trainingQueue, isEmpty);
      expect(kingdom.soldiers.length, 1);
      expect(kingdom.soldiers.first.type, SoldierType.swordsman);
      expect(kingdom.soldiers.first.x, kingdom.castle.x);
      // Light gets +25% health during Day.
      expect(kingdom.soldiers.first.health, 125.0);

      // Dark has no Day bonus.
      final KingdomState dark = KingdomState.initial(KingdomSide.dark);
      final Soldier darkSword = dark.spawnSoldier(SoldierType.swordsman);
      expect(darkSword.health, 100.0);
    });

    test('trains queued soldiers sequentially one at a time', () {
      final KingdomState kingdom = KingdomState.initial(KingdomSide.light);

      expect(kingdom.queueTraining(SoldierType.swordsman), isTrue);
      expect(kingdom.queueTraining(SoldierType.swordsman), isTrue);
      expect(kingdom.gold, 0);
      expect(kingdom.bread, 3);
      expect(kingdom.trainingQueue.length, 2);

      kingdom.update(5.0);
      expect(kingdom.soldiers.length, 1);
      expect(kingdom.trainingQueue.length, 1);

      kingdom.update(5.0);
      expect(kingdom.soldiers.length, 2);
      expect(kingdom.trainingQueue, isEmpty);
    });

    test('enforces max training queue size of 5 without deducting resources', () {
      final KingdomState kingdom = KingdomState.initial(KingdomSide.light);
      kingdom.gold = 2000;
      kingdom.bread = 50;

      for (int i = 0; i < GameConstants.maxTrainingQueueSize; i++) {
        expect(kingdom.queueTraining(SoldierType.swordsman), isTrue);
      }
      expect(kingdom.trainingQueue.length, 5);
      final int goldBefore = kingdom.gold;
      final int breadBefore = kingdom.bread;

      expect(kingdom.queueTraining(SoldierType.swordsman), isFalse);
      expect(kingdom.trainingQueue.length, 5);
      expect(kingdom.gold, goldBefore);
      expect(kingdom.bread, breadBefore);
    });

    test('enforces army limit of 20 including queued soldiers', () {
      final KingdomState kingdom = KingdomState.initial(KingdomSide.light);
      kingdom.gold = 5000;
      kingdom.bread = 100;

      for (int i = 0; i < 18; i++) {
        kingdom.spawnSoldier(SoldierType.swordsman);
      }
      expect(kingdom.queueTraining(SoldierType.swordsman), isTrue);
      expect(kingdom.queueTraining(SoldierType.swordsman), isTrue);
      expect(kingdom.soldiers.length + kingdom.trainingQueue.length, 20);

      expect(kingdom.queueTraining(SoldierType.swordsman), isFalse);

      // Killing one soldier frees a slot (account for Day +25% HP bonus).
      kingdom.soldiers.first.takeDamage(kingdom.soldiers.first.maxHealth);
      kingdom.removeDeadSoldiers();
      expect(kingdom.soldiers.length, 17);
      expect(kingdom.queueTraining(SoldierType.swordsman), isTrue);
    });

    test('rejects training when gold or bread is insufficient', () {
      final KingdomState kingdom = KingdomState.initial(KingdomSide.light);
      kingdom.gold = 49;
      kingdom.bread = 5;
      expect(kingdom.queueTraining(SoldierType.swordsman), isFalse);
      expect(kingdom.gold, 49);
      expect(kingdom.bread, 5);
      expect(kingdom.trainingQueue, isEmpty);

      kingdom.gold = 500;
      kingdom.bread = 0;
      expect(kingdom.queueTraining(SoldierType.swordsman), isFalse);
      expect(kingdom.gold, 500);
      expect(kingdom.bread, 0);
      expect(kingdom.trainingQueue, isEmpty);
    });

    test('rejects training when castle is destroyed', () {
      final KingdomState kingdom = KingdomState.initial(KingdomSide.light);
      kingdom.castle.takeDamage(1000.0);
      expect(kingdom.castle.isDestroyed, isTrue);

      expect(kingdom.queueTraining(SoldierType.swordsman), isFalse);
      expect(kingdom.trainingQueue, isEmpty);
      expect(kingdom.gold, GameConstants.startingGold);
      expect(kingdom.bread, GameConstants.startingBread);
    });
  });

  group('Army orders and validation', () {
    test('defaults to defend and applies setOrder across entire army', () {
      final KingdomState kingdom = KingdomState.initial(KingdomSide.light);
      expect(kingdom.order, ArmyOrder.defend);

      kingdom.setOrder(ArmyOrder.attack);
      expect(kingdom.order, ArmyOrder.attack);

      kingdom.queueTraining(SoldierType.swordsman);
      kingdom.update(5.0);
      expect(kingdom.soldiers.length, 1);
      expect(kingdom.order, ArmyOrder.attack);
    });

    test('setOrder out of retreat clears isSafeInCastle immediately', () {
      final KingdomState kingdom = KingdomState.initial(KingdomSide.light);
      final Soldier soldier = kingdom.spawnSoldier(SoldierType.swordsman);
      kingdom.setOrder(ArmyOrder.retreat);
      soldier.isSafeInCastle = true;

      kingdom.setOrder(ArmyOrder.attack);
      expect(soldier.isSafeInCastle, isFalse);
    });

    test('soldier.takeDamage validates negative and NaN inputs', () {
      final KingdomState kingdom = KingdomState.initial(KingdomSide.light);
      final Soldier soldier = kingdom.spawnSoldier(SoldierType.swordsman);

      expect(() => soldier.takeDamage(-1.0), throwsArgumentError);
      expect(() => soldier.takeDamage(double.nan), throwsArgumentError);
    });
  });
}
