import 'package:flutter_test/flutter_test.dart';
import 'package:lightvsdark/game/model/army_order.dart';
import 'package:lightvsdark/game/model/battlefield_state.dart';
import 'package:lightvsdark/game/model/day_phase.dart';
import 'package:lightvsdark/game/model/game_constants.dart';
import 'package:lightvsdark/game/model/kingdom_side.dart';
import 'package:lightvsdark/game/model/soldier.dart';

void main() {
  group('Day and night cycle', () {
    test('match starts at Day with Light +25% bonus active and Dark at 1.0x', () {
      final BattlefieldState state = BattlefieldState.initial();

      expect(state.phase, DayPhase.day);
      expect(state.phaseTimeRemaining, closeTo(GameConstants.phaseDurationSeconds, 1e-6));
      expect(state.light.isPhaseBonusActive, isTrue);
      expect(state.light.phaseMultiplier, 1.25);
      expect(state.dark.isPhaseBonusActive, isFalse);
      expect(state.dark.phaseMultiplier, 1.0);

      final Soldier lightSword = state.light.spawnSoldier(SoldierType.swordsman);
      final Soldier darkSword = state.dark.spawnSoldier(SoldierType.swordsman);

      expect(lightSword.maxHealth, closeTo(125.0, 1e-6));
      expect(lightSword.health, closeTo(125.0, 1e-6));
      expect(lightSword.effectiveDamagePerSecond, closeTo(18.75, 1e-6));

      expect(darkSword.maxHealth, closeTo(100.0, 1e-6));
      expect(darkSword.health, closeTo(100.0, 1e-6));
      expect(darkSword.effectiveDamagePerSecond, closeTo(15.0, 1e-6));
    });

    test('phase flips at exact 90s and 180s boundaries and emits phaseChange', () {
      final BattlefieldState state = BattlefieldState.initial();

      state.update(89.875);
      expect(state.phase, DayPhase.day);
      expect(state.drainSoundEvents(), isNot(contains(GameSound.phaseChange)));

      state.update(0.125); // 90.0 s
      expect(state.phase, DayPhase.night);
      expect(state.phaseTimeRemaining, closeTo(90.0, 1e-6));
      expect(state.light.isPhaseBonusActive, isFalse);
      expect(state.dark.isPhaseBonusActive, isTrue);
      expect(state.drainSoundEvents(), contains(GameSound.phaseChange));

      state.update(90.0); // 180.0 s
      expect(state.phase, DayPhase.day);
      expect(state.light.isPhaseBonusActive, isTrue);
      expect(state.dark.isPhaseBonusActive, isFalse);
      expect(state.drainSoundEvents(), contains(GameSound.phaseChange));
    });

    test('preserves exact health percentage when bonus ends and restarts', () {
      final BattlefieldState state = BattlefieldState.initial();
      final Soldier lightSword = state.light.spawnSoldier(SoldierType.swordsman, x: 500.0);
      final Soldier darkSword = state.dark.spawnSoldier(SoldierType.swordsman, x: 1900.0);

      lightSword.takeDamage(62.5); // 50% of 125.0
      darkSword.takeDamage(50.0); // 50% of 100.0
      expect(lightSword.health / lightSword.maxHealth, closeTo(0.5, 1e-6));
      expect(darkSword.health / darkSword.maxHealth, closeTo(0.5, 1e-6));

      state.update(90.0); // Flip to Night
      expect(lightSword.maxHealth, closeTo(100.0, 1e-6));
      expect(lightSword.health, closeTo(50.0, 1e-6));
      expect(darkSword.maxHealth, closeTo(125.0, 1e-6));
      expect(darkSword.health, closeTo(62.5, 1e-6));

      state.update(90.0); // Flip back to Day
      expect(lightSword.maxHealth, closeTo(125.0, 1e-6));
      expect(lightSword.health, closeTo(62.5, 1e-6));
      expect(darkSword.maxHealth, closeTo(100.0, 1e-6));
      expect(darkSword.health, closeTo(50.0, 1e-6));
    });

    test('Dark receives +25% attack and health during Night combat', () {
      final BattlefieldState state = BattlefieldState.initial();
      state.update(90.0); // Night
      expect(state.phase, DayPhase.night);

      state.light.setOrder(ArmyOrder.attack);
      state.dark.setOrder(ArmyOrder.attack);

      final Soldier lightSword = state.light.spawnSoldier(SoldierType.swordsman, x: 1000.0);
      final Soldier darkSword = state.dark.spawnSoldier(SoldierType.swordsman, x: 1020.0);

      state.update(1.0);
      expect(lightSword.health, closeTo(81.25, 1e-6));
      expect(darkSword.health, closeTo(110.0, 1e-6));
    });
  });

  group('Animation states and falling units', () {
    test('tracks walk, idle, attack, and falling death animations', () {
      final BattlefieldState state = BattlefieldState.initial();
      state.light.setOrder(ArmyOrder.defend);
      final Soldier defender = state.light.spawnSoldier(
        SoldierType.swordsman,
        x: GameConstants.lightDefendX,
      );

      state.update(0.125);
      expect(defender.animationState, UnitAnimationState.idle);

      // Moving soldier walks.
      final Soldier walker = state.light.spawnSoldier(
        SoldierType.swordsman,
        x: state.light.castle.x,
      );
      state.update(0.125);
      expect(walker.animationState, UnitAnimationState.walk);

      // Attacking soldier plays attack animation on hit.
      state.light.setOrder(ArmyOrder.attack);
      state.dark.setOrder(ArmyOrder.attack);
      final Soldier enemy = state.dark.spawnSoldier(
        SoldierType.swordsman,
        x: defender.x + 20.0,
      );
      state.update(1.0);
      expect(defender.animationState, UnitAnimationState.attack);

      // Kill enemy in combat -> creates a FallingUnit that clears after fall duration.
      enemy.takeDamage(enemy.health - 1.0);
      state.update(1.0);
      expect(state.fallingUnits, isNotEmpty);

      state.update(GameConstants.fallAnimationDurationSeconds);
      expect(state.fallingUnits, isEmpty);
    });
  });

  group('Sound event emission', () {
    test('emits train, order, hit, phaseChange, and clears on drain', () {
      final BattlefieldState state = BattlefieldState.initial();

      expect(state.trainUnit(KingdomSide.light, SoldierType.swordsman), isTrue);
      expect(state.drainSoundEvents(), <GameSound>[GameSound.train]);
      expect(state.drainSoundEvents(), isEmpty);

      state.issueOrder(KingdomSide.light, ArmyOrder.attack);
      expect(state.drainSoundEvents(), <GameSound>[GameSound.order]);

      state.light.spawnSoldier(SoldierType.swordsman, x: 1000.0);
      state.dark.spawnSoldier(SoldierType.swordsman, x: 1020.0);
      state.update(1.0);
      expect(state.drainSoundEvents(), contains(GameSound.hit));

      // Verify phase change sound on a fresh state before any castle falls.
      final BattlefieldState phaseState = BattlefieldState.initial();
      phaseState.update(90.0);
      expect(phaseState.drainSoundEvents(), contains(GameSound.phaseChange));
    });

    test('emits victory when Dark castle falls and defeat when Light castle falls', () {
      final BattlefieldState winState = BattlefieldState.initial();
      winState.dark.castle.takeDamage(1000.0);
      winState.update(0.125);
      expect(winState.drainSoundEvents(), contains(GameSound.victory));

      final BattlefieldState loseState = BattlefieldState.initial();
      loseState.light.castle.takeDamage(1000.0);
      loseState.update(0.125);
      expect(loseState.drainSoundEvents(), contains(GameSound.defeat));
    });
  });
}
