import 'package:flutter_test/flutter_test.dart';
import 'package:lightvsdark/game/model/army_order.dart';
import 'package:lightvsdark/game/model/battlefield_state.dart';
import 'package:lightvsdark/game/model/game_constants.dart';
import 'package:lightvsdark/game/model/kingdom_side.dart';
import 'package:lightvsdark/game/model/soldier.dart';
import 'package:lightvsdark/game/model/worker.dart';

void main() {
  group('Combat DPS and range', () {
    test('Swordsman, Archer, and Giant deal exact DPS per second', () {
      final BattlefieldState state = BattlefieldState.initial();
      state.light.setOrder(ArmyOrder.attack);
      state.dark.setOrder(ArmyOrder.attack);

      final Soldier lightSword = state.light.spawnSoldier(SoldierType.swordsman, x: 1000.0);
      final Soldier darkSword = state.dark.spawnSoldier(SoldierType.swordsman, x: 1020.0);

      state.update(1.0);
      // During Day, Light gets +25% attack (18.75) and health (125.0); Dark is 1.0x (15.0, 100.0).
      expect(darkSword.health, closeTo(81.25, 1e-6));
      expect(lightSword.health, closeTo(110.0, 1e-6));

      // Giant deals 30 * 1.25 = 37.5 DPS during Day.
      final BattlefieldState giantState = BattlefieldState.initial();
      giantState.light.setOrder(ArmyOrder.attack);
      giantState.dark.setOrder(ArmyOrder.attack);
      giantState.light.spawnSoldier(SoldierType.giant, x: 1000.0);
      final Soldier target = giantState.dark.spawnSoldier(SoldierType.swordsman, x: 1030.0);

      giantState.update(1.0);
      expect(target.health, closeTo(62.5, 1e-6));
    });

    test('Archer hits from 200 px while Swordsman cannot hit back yet', () {
      final BattlefieldState state = BattlefieldState.initial();
      state.light.setOrder(ArmyOrder.attack);
      state.dark.setOrder(ArmyOrder.attack);

      final Soldier archer = state.light.spawnSoldier(SoldierType.archer, x: 1000.0);
      final Soldier enemySword = state.dark.spawnSoldier(SoldierType.swordsman, x: 1200.0);

      state.update(1.0);
      // Light Archer deals 12 * 1.25 = 15.0 during Day and starts at 60 * 1.25 = 75.0 HP.
      expect(enemySword.health, closeTo(85.0, 1e-6));
      expect(archer.health, closeTo(75.0, 1e-6));
    });

    test('Archer targets the nearer enemy soldier when two are in range', () {
      final BattlefieldState state = BattlefieldState.initial();
      state.light.setOrder(ArmyOrder.attack);
      state.dark.setOrder(ArmyOrder.defend);

      state.light.spawnSoldier(SoldierType.archer, x: 1000.0);
      final Soldier nearer = state.dark.spawnSoldier(SoldierType.swordsman, x: 1040.0);
      final Soldier farther = state.dark.spawnSoldier(SoldierType.swordsman, x: 1180.0);

      state.update(1.0);
      expect(nearer.health, lessThan(nearer.maxHealth));
      expect(farther.health, farther.maxHealth);
    });
  });

  group('Orders: Attack, Defend, Retreat', () {
    test('Attack order kills enemy workers and they respawn after 20s', () {
      final BattlefieldState state = BattlefieldState.initial();
      state.light.setOrder(ArmyOrder.attack);
      final Worker targetWorker = state.dark.workers.firstWhere(
        (Worker w) => w.role == WorkerRole.baker,
      );
      state.light.spawnSoldier(SoldierType.swordsman, x: targetWorker.x - 10.0);

      state.update(2.0);
      expect(targetWorker.isAlive, isFalse);

      // Kill the attacker so it doesn't keep killing after respawn.
      state.light.soldiers.first.takeDamage(1000.0);
      state.light.removeDeadSoldiers();

      state.update(20.0);
      expect(targetWorker.isAlive, isTrue);
      expect(targetWorker.health, 30.0);
    });

    test('Defend holds line at 840 and intercepts approaching enemies', () {
      final BattlefieldState state = BattlefieldState.initial();
      state.light.setOrder(ArmyOrder.defend);
      final Soldier defender = state.light.spawnSoldier(
        SoldierType.swordsman,
        x: state.light.castle.x,
      );

      state.update(15.0);
      expect(defender.x, closeTo(GameConstants.lightDefendX, 1.0));

      // Place a Dark enemy inside the defend engage zone (<= 840 + 180).
      state.dark.setOrder(ArmyOrder.attack);
      final Soldier intruder = state.dark.spawnSoldier(SoldierType.swordsman, x: 960.0);
      state.update(3.0);
      expect(intruder.health, lessThan(intruder.maxHealth));
    });

    test('Retreat reaches castle safely and cannot fight or take damage', () {
      final BattlefieldState state = BattlefieldState.initial();
      state.light.setOrder(ArmyOrder.retreat);
      state.dark.setOrder(ArmyOrder.attack);

      final Soldier retreating = state.light.spawnSoldier(
        SoldierType.swordsman,
        x: state.light.castle.x + 12.0,
      );
      final Soldier attacker = state.dark.spawnSoldier(
        SoldierType.swordsman,
        x: state.light.castle.x + 20.0,
      );

      state.update(2.0);
      expect(retreating.isSafeInCastle, isTrue);
      expect(retreating.health, retreating.maxHealth);
      expect(attacker.health, attacker.maxHealth);
      expect(state.light.castle.health, lessThan(state.light.castle.maxHealth));
    });

    test('retreating workers inside the castle are ignored and undamaged by enemies', () {
      final BattlefieldState state = BattlefieldState.initial();
      state.light.setOrder(ArmyOrder.retreat);
      state.dark.setOrder(ArmyOrder.attack);

      final Worker miner = state.light.workers.first;
      miner.x = state.light.castle.x;
      miner.isSafeInCastle = true;

      final Soldier attacker = state.dark.spawnSoldier(
        SoldierType.swordsman,
        x: state.light.castle.x + 10.0,
      );

      state.update(2.0);
      expect(miner.isAlive, isTrue);
      expect(miner.health, miner.maxHealth);
      expect(miner.isSafeInCastle, isTrue);
      expect(attacker.isAlive, isTrue);
      expect(state.light.castle.health, lessThan(state.light.castle.maxHealth));
    });
  });

  group('Victory and PracticeBot', () {
    test('destroying Dark castle declares Light winner and halts simulation', () {
      final BattlefieldState state = BattlefieldState.initial();
      state.dark.castle.takeDamage(1000.0);

      state.update(0.125);
      expect(state.isMatchOver, isTrue);
      expect(state.winner, KingdomSide.light);

      final double frozenTime = state.elapsedTime;
      final int frozenGold = state.light.gold;
      state.update(5.0);
      expect(state.elapsedTime, frozenTime);
      expect(state.light.gold, frozenGold);
    });

    test('destroying Light castle declares Dark winner', () {
      final BattlefieldState state = BattlefieldState.initial();
      state.light.castle.takeDamage(1000.0);

      state.update(0.125);
      expect(state.isMatchOver, isTrue);
      expect(state.winner, KingdomSide.dark);
    });

    test('PracticeBot trains soldiers legally and transitions orders over 60s', () {
      final BattlefieldState state = BattlefieldState.withPracticeBot();

      state.update(60.0);

      expect(state.dark.gold, greaterThanOrEqualTo(0));
      expect(state.dark.bread, greaterThanOrEqualTo(0));
      expect(state.dark.soldiers.length + state.dark.trainingQueue.length,
          lessThanOrEqualTo(GameConstants.maxArmySize));
      expect(state.dark.trainingQueue.length,
          lessThanOrEqualTo(GameConstants.maxTrainingQueueSize));
      expect(state.dark.soldiers.length, greaterThanOrEqualTo(1));
      expect(state.dark.order, anyOf(ArmyOrder.defend, ArmyOrder.attack));
    });
  });
}
