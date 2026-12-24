import 'package:flutter_test/flutter_test.dart';
import 'package:lightvsdark/game/model/army_order.dart';
import 'package:lightvsdark/game/model/building.dart';
import 'package:lightvsdark/game/model/game_constants.dart';
import 'package:lightvsdark/game/model/kingdom_side.dart';
import 'package:lightvsdark/game/model/kingdom_state.dart';
import 'package:lightvsdark/game/model/worker.dart';

void main() {
  group('KingdomState initialization', () {
    for (final KingdomSide side in KingdomSide.values) {
      test('initializes starting resources, buildings, and workers for $side', () {
        final KingdomState kingdom = KingdomState.initial(side);

        expect(kingdom.side, side);
        expect(kingdom.gold, GameConstants.startingGold);
        expect(kingdom.wheat, GameConstants.startingWheat);
        expect(kingdom.bread, GameConstants.startingBread);

        // 1 castle + 2 mines + 1 farm + 2 bakeries = 6 buildings (castle is home for workers).
        expect(kingdom.buildings.length, 6);
        expect(_countBuildings(kingdom, BuildingType.castle), 1);
        expect(_countBuildings(kingdom, BuildingType.mine), 2);
        expect(_countBuildings(kingdom, BuildingType.farm), 1);
        expect(_countBuildings(kingdom, BuildingType.bakery), 2);

        expect(kingdom.castle.maxHealth, 1000.0);
        expect(kingdom.castle.health, 1000.0);
        expect(kingdom.castle.isDestructible, isTrue);
        expect(kingdom.castle.isDestroyed, isFalse);

        for (final Building building in kingdom.buildings) {
          if (building.type != BuildingType.castle) {
            expect(building.isDestructible, isFalse);
            expect(building.isDestroyed, isFalse);
          }
        }

        expect(kingdom.workers.length, 8);
        expect(_countWorkers(kingdom, WorkerRole.miner), 2);
        expect(_countWorkers(kingdom, WorkerRole.farmer), 2);
        expect(_countWorkers(kingdom, WorkerRole.baker), 4);

        final Set<String> buildingIds = kingdom.buildings.map((Building b) => b.id).toSet();
        for (final Worker worker in kingdom.workers) {
          expect(worker.isAlive, isTrue);
          expect(worker.health, 30.0);
          expect(worker.maxHealth, 30.0);
          expect(worker.homeBuildingId, kingdom.castle.id);
          expect(worker.homeX, kingdom.castle.x);
          expect(buildingIds.contains(worker.workBuildingId), isTrue);
        }
      });
    }

    test('places light and dark buildings symmetrically on opposite halves', () {
      final KingdomState light = KingdomState.initial(KingdomSide.light);
      final KingdomState dark = KingdomState.initial(KingdomSide.dark);
      const double midpoint = GameConstants.worldWidth / 2;

      for (final Building building in light.buildings) {
        expect(building.x, lessThan(midpoint));
      }
      for (final Building building in dark.buildings) {
        expect(building.x, greaterThan(midpoint));
      }

      for (int i = 0; i < light.buildings.length; i++) {
        expect(
          light.buildings[i].x + dark.buildings[i].x,
          closeTo(GameConstants.worldWidth, 1e-6),
        );
      }
    });
  });

  group('KingdomState production timing', () {
    test('update(0.0) is a safe no-op', () {
      final KingdomState kingdom = KingdomState.initial(KingdomSide.light);
      kingdom.update(0.0);

      expect(kingdom.gold, 100);
      expect(kingdom.wheat, 0);
      expect(kingdom.bread, 5);
    });

    test('update(4.9) produces nothing before 5s cycle finishes', () {
      final KingdomState kingdom = KingdomState.initial(KingdomSide.light);
      kingdom.update(4.9);

      expect(kingdom.gold, 100);
      expect(kingdom.wheat, 0);
      expect(kingdom.bread, 5);
    });

    test('update(5.0) produces gold, wheat, and converts wheat to bread', () {
      final KingdomState kingdom = KingdomState.initial(KingdomSide.light);
      kingdom.update(5.0);

      expect(kingdom.gold, 120);
      expect(kingdom.wheat, 0);
      expect(kingdom.bread, 9);
    });

    test('update(10.0) runs two full production cycles', () {
      final KingdomState kingdom = KingdomState.initial(KingdomSide.light);
      kingdom.update(10.0);

      expect(kingdom.gold, 140);
      expect(kingdom.wheat, 0);
      expect(kingdom.bread, 13);
    });

    test('300 frame steps of 1/60s trigger exact 5s production', () {
      final KingdomState kingdom = KingdomState.initial(KingdomSide.light);
      for (int i = 0; i < 300; i++) {
        kingdom.update(1.0 / 60.0);
      }

      expect(kingdom.gold, 120);
      expect(kingdom.wheat, 0);
      expect(kingdom.bread, 9);
    });
  });

  group('KingdomState baker wheat edge cases', () {
    test('when both farmers are dead, bakers produce 0 bread and wheat never goes negative', () {
      final KingdomState kingdom = KingdomState.initial(KingdomSide.light);
      for (final Worker worker in kingdom.workers) {
        if (worker.role == WorkerRole.farmer) {
          worker.takeDamage(30.0);
        }
      }

      kingdom.update(5.0);
      expect(kingdom.wheat, 0);
      expect(kingdom.bread, 5);
      expect(kingdom.gold, 120);
    });

    test('when 1 farmer is dead, only 2 bakers bake bread from 2 wheat', () {
      final KingdomState kingdom = KingdomState.initial(KingdomSide.light);
      final Worker firstFarmer = kingdom.workers.firstWhere(
        (Worker w) => w.role == WorkerRole.farmer,
      );
      firstFarmer.takeDamage(30.0);

      kingdom.update(5.0);
      expect(kingdom.wheat, 0);
      expect(kingdom.bread, 7);
    });

    test('waiting bakers do not burst-produce backlogged loaves when wheat arrives', () {
      final KingdomState kingdom = KingdomState.initial(KingdomSide.light);
      for (final Worker worker in kingdom.workers) {
        if (worker.role == WorkerRole.farmer) {
          worker.takeDamage(30.0);
        }
      }

      // Let miners run and bakers sit idle waiting for wheat across 3 cycles.
      kingdom.update(15.0);
      expect(kingdom.wheat, 0);
      expect(kingdom.bread, 5);

      // Farmers respawn at 20s and each produces 2 wheat at 25s (4 wheat total).
      kingdom.update(10.0);
      // Waiting bakers bake at most 1 loaf each from the 4 wheat (5 + 4 = 9, no backlog burst).
      expect(kingdom.wheat, 0);
      expect(kingdom.bread, 9);
    });
  });

  group('Worker death and respawn', () {
    test('takeDamage kills worker and overkill clamps health to 0.0', () {
      final KingdomState kingdom = KingdomState.initial(KingdomSide.light);
      final Worker miner = kingdom.workers.firstWhere(
        (Worker w) => w.role == WorkerRole.miner,
      );

      miner.takeDamage(30.0);
      expect(miner.isAlive, isFalse);
      expect(miner.health, 0.0);

      final Worker secondMiner = kingdom.workers.lastWhere(
        (Worker w) => w.role == WorkerRole.miner,
      );
      secondMiner.takeDamage(500.0);
      expect(secondMiner.isAlive, isFalse);
      expect(secondMiner.health, 0.0);
    });

    test('dead miner stops producing and respawns at house after exactly 20s', () {
      final KingdomState kingdom = KingdomState.initial(KingdomSide.light);
      final Worker miner = kingdom.workers.firstWhere(
        (Worker w) => w.role == WorkerRole.miner,
      );
      miner.takeDamage(30.0);

      kingdom.update(5.0);
      // Only 1 alive miner -> +10 gold.
      expect(kingdom.gold, 110);
      expect(miner.isAlive, isFalse);

      kingdom.update(14.9); // Total 19.9s
      expect(miner.isAlive, isFalse);

      kingdom.update(0.1); // Total 20.0s
      expect(miner.isAlive, isTrue);
      expect(miner.health, 30.0);
      expect(miner.x, miner.homeX);

      // Next full 5s cycle: both miners produce (+20 gold from 140 -> 160).
      final int goldBefore = kingdom.gold;
      kingdom.update(5.0);
      expect(kingdom.gold, goldBefore + 20);
    });

    test('workers retreat to castle, become safe, pause production, and return on defend', () {
      final KingdomState kingdom = KingdomState.initial(KingdomSide.light);
      final int startGold = kingdom.gold;
      final int startWheat = kingdom.wheat;
      final int startBread = kingdom.bread;

      kingdom.setOrder(ArmyOrder.retreat);
      kingdom.update(10.0);

      // No resources produced while retreating / sheltered in the castle.
      expect(kingdom.gold, startGold);
      expect(kingdom.wheat, startWheat);
      expect(kingdom.bread, startBread);

      for (final Worker worker in kingdom.workers) {
        expect(worker.isSafeInCastle, isTrue);
        expect((worker.x - kingdom.castle.x).abs(),
            lessThanOrEqualTo(GameConstants.castleSafeRadius));
        // Safe workers cannot take damage.
        worker.takeDamage(30.0);
        expect(worker.isAlive, isTrue);
        expect(worker.health, worker.maxHealth);
      }

      // Leaving retreat clears safety immediately and resumes production.
      kingdom.setOrder(ArmyOrder.defend);
      for (final Worker worker in kingdom.workers) {
        expect(worker.isSafeInCastle, isFalse);
      }

      kingdom.update(5.0);
      expect(kingdom.gold, startGold + 20);
      expect(kingdom.bread, startBread + 4);
    });
  });

  group('Building destructibility', () {
    test('non-castle buildings ignore damage', () {
      final KingdomState kingdom = KingdomState.initial(KingdomSide.light);
      for (final Building building in kingdom.buildings) {
        if (!building.isDestructible) {
          final double initialHealth = building.health;
          building.takeDamage(500.0);
          expect(building.health, initialHealth);
          expect(building.isDestroyed, isFalse);
        }
      }
    });

    test('castle takes damage and clamps health to 0 when destroyed', () {
      final KingdomState kingdom = KingdomState.initial(KingdomSide.dark);
      kingdom.castle.takeDamage(400.0);
      expect(kingdom.castle.health, 600.0);
      expect(kingdom.castle.isDestroyed, isFalse);

      kingdom.castle.takeDamage(9999.0);
      expect(kingdom.castle.health, 0.0);
      expect(kingdom.castle.isDestroyed, isTrue);
    });
  });

  group('Defensive input validation', () {
    test('kingdom.update rejects negative, NaN, and infinite dt', () {
      final KingdomState kingdom = KingdomState.initial(KingdomSide.light);
      expect(() => kingdom.update(-0.1), throwsArgumentError);
      expect(() => kingdom.update(double.nan), throwsArgumentError);
      expect(() => kingdom.update(double.infinity), throwsArgumentError);
    });

    test('worker.takeDamage rejects negative and NaN values', () {
      final KingdomState kingdom = KingdomState.initial(KingdomSide.light);
      final Worker worker = kingdom.workers.first;
      expect(() => worker.takeDamage(-5.0), throwsArgumentError);
      expect(() => worker.takeDamage(double.nan), throwsArgumentError);
    });

    test('building.takeDamage rejects negative and infinite values', () {
      final KingdomState kingdom = KingdomState.initial(KingdomSide.light);
      expect(() => kingdom.castle.takeDamage(-1.0), throwsArgumentError);
      expect(() => kingdom.castle.takeDamage(double.infinity), throwsArgumentError);
    });
  });
}

int _countBuildings(KingdomState kingdom, BuildingType type) {
  return kingdom.buildings.where((Building b) => b.type == type).length;
}

int _countWorkers(KingdomState kingdom, WorkerRole role) {
  return kingdom.workers.where((Worker w) => w.role == role).length;
}
