import 'army_order.dart';
import 'battlefield_state.dart';
import 'game_constants.dart';
import 'kingdom_side.dart';
import 'kingdom_state.dart';
import 'soldier.dart';

/// Simple practice AI opponent that trains units legally and gives army orders.
class PracticeBot {
  PracticeBot({this.side = KingdomSide.dark});

  final KingdomSide side;
  double _decisionTimer = 0.0;
  int _trainCycleIndex = 0;

  static const List<SoldierType> _trainCycle = <SoldierType>[
    SoldierType.swordsman,
    SoldierType.archer,
    SoldierType.swordsman,
  ];

  void update(double dt, BattlefieldState state) {
    GameConstants.validateNonNegativeFinite(dt, 'dt');
    if (state.isMatchOver || dt == 0.0) {
      return;
    }

    _decisionTimer += dt;
    if (_decisionTimer + GameConstants.timingEpsilon <
        GameConstants.botDecisionIntervalSeconds) {
      return;
    }
    _decisionTimer = 0.0;

    final KingdomState botKingdom = side == KingdomSide.light ? state.light : state.dark;
    final KingdomState enemyKingdom = side == KingdomSide.light ? state.dark : state.light;

    final bool enemyNearVillage = _isEnemyNearVillage(botKingdom, enemyKingdom);

    // Training decision.
    if (enemyNearVillage && botKingdom.soldiers.length < 2) {
      botKingdom.queueTraining(SoldierType.swordsman);
    } else if (botKingdom.soldiers.length >= 4 && botKingdom.canTrain(SoldierType.giant)) {
      botKingdom.queueTraining(SoldierType.giant);
    } else {
      final SoldierType nextType = _trainCycle[_trainCycleIndex % _trainCycle.length];
      if (botKingdom.queueTraining(nextType)) {
        _trainCycleIndex++;
      }
    }

    // Order decision.
    if (enemyNearVillage) {
      botKingdom.setOrder(
        botKingdom.soldiers.length >= 5 ? ArmyOrder.attack : ArmyOrder.defend,
      );
    } else if (botKingdom.soldiers.length >= 4) {
      botKingdom.setOrder(ArmyOrder.attack);
    } else {
      botKingdom.setOrder(ArmyOrder.defend);
    }
  }

  bool _isEnemyNearVillage(KingdomState botKingdom, KingdomState enemyKingdom) {
    final double boundaryX = side == KingdomSide.light
        ? botKingdom.defendLineX + GameConstants.defendEngageRadius
        : botKingdom.defendLineX - GameConstants.defendEngageRadius;

    for (int i = 0; i < enemyKingdom.soldiers.length; i++) {
      final Soldier soldier = enemyKingdom.soldiers[i];
      if (!soldier.isAlive || soldier.isSafeInCastle) {
        continue;
      }
      final bool near =
          side == KingdomSide.light ? soldier.x <= boundaryX : soldier.x >= boundaryX;
      if (near) {
        return true;
      }
    }
    return false;
  }
}
