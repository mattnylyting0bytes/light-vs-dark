import 'package:flutter/material.dart';

import '../game/model/army_order.dart';
import '../game/model/game_constants.dart';
import '../game/model/kingdom_state.dart';
import '../game/model/soldier.dart';

/// Bottom control bar with 3 training buttons and 3 army order buttons (>= 48 dp tall).
class ControlsOverlay extends StatelessWidget {
  const ControlsOverlay({
    super.key,
    required this.kingdom,
    required this.onTrain,
    required this.onOrder,
  });

  final KingdomState kingdom;
  final ValueChanged<SoldierType> onTrain;
  final ValueChanged<ArmyOrder> onOrder;

  static const double _minButtonHeight = 52.0;

  @override
  Widget build(BuildContext context) {
    final int armyCount = kingdom.soldiers.length;
    final int queueCount = kingdom.trainingQueue.length;

    return SafeArea(
      top: false,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 6.0),
          padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 6.0),
          decoration: BoxDecoration(
            color: const Color(0xD90F172A),
            borderRadius: BorderRadius.circular(10.0),
            border: Border.all(color: const Color(0x66FFFFFF)),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                flex: 3,
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: _TrainButton(
                        key: const Key('btn_train_swordsman'),
                        label: 'Sword',
                        cost: '50g 1b',
                        enabled: kingdom.canTrain(SoldierType.swordsman),
                        onPressed: () => onTrain(SoldierType.swordsman),
                      ),
                    ),
                    const SizedBox(width: 6.0),
                    Expanded(
                      child: _TrainButton(
                        key: const Key('btn_train_archer'),
                        label: 'Archer',
                        cost: '80g 2b',
                        enabled: kingdom.canTrain(SoldierType.archer),
                        onPressed: () => onTrain(SoldierType.archer),
                      ),
                    ),
                    const SizedBox(width: 6.0),
                    Expanded(
                      child: _TrainButton(
                        key: const Key('btn_train_giant'),
                        label: 'Giant',
                        cost: '200g 6b',
                        enabled: kingdom.canTrain(SoldierType.giant),
                        onPressed: () => onTrain(SoldierType.giant),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      '$armyCount/${GameConstants.maxArmySize}',
                      key: const Key('controls_army_count'),
                      style: const TextStyle(
                        color: Color(0xFF7DD3FC),
                        fontSize: 11.0,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'Q $queueCount/${GameConstants.maxTrainingQueueSize}',
                      key: const Key('controls_queue_count'),
                      style: const TextStyle(
                        color: Color(0xFFFACC15),
                        fontSize: 10.0,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                flex: 3,
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: _OrderButton(
                        key: const Key('btn_order_attack'),
                        label: 'Attack',
                        active: kingdom.order == ArmyOrder.attack,
                        activeColor: const Color(0xFFDC2626),
                        onPressed: () => onOrder(ArmyOrder.attack),
                      ),
                    ),
                    const SizedBox(width: 6.0),
                    Expanded(
                      child: _OrderButton(
                        key: const Key('btn_order_defend'),
                        label: 'Defend',
                        active: kingdom.order == ArmyOrder.defend,
                        activeColor: const Color(0xFF0284C7),
                        onPressed: () => onOrder(ArmyOrder.defend),
                      ),
                    ),
                    const SizedBox(width: 6.0),
                    Expanded(
                      child: _OrderButton(
                        key: const Key('btn_order_retreat'),
                        label: 'Retreat',
                        active: kingdom.order == ArmyOrder.retreat,
                        activeColor: const Color(0xFFD97706),
                        onPressed: () => onOrder(ArmyOrder.retreat),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TrainButton extends StatelessWidget {
  const _TrainButton({
    super.key,
    required this.label,
    required this.cost,
    required this.enabled,
    required this.onPressed,
  });

  final String label;
  final String cost;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: ControlsOverlay._minButtonHeight,
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF1E3A5F),
          disabledBackgroundColor: const Color(0xFF1E293B),
          foregroundColor: Colors.white,
          disabledForegroundColor: const Color(0xFF64748B),
          padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 2.0),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8.0)),
        ),
        onPressed: enabled ? onPressed : null,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12.0, fontWeight: FontWeight.w700),
            ),
            Text(
              cost,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 10.0, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
    );
  }
}

class _OrderButton extends StatelessWidget {
  const _OrderButton({
    super.key,
    required this.label,
    required this.active,
    required this.activeColor,
    required this.onPressed,
  });

  final String label;
  final bool active;
  final Color activeColor;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: ControlsOverlay._minButtonHeight,
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: active ? activeColor : const Color(0xFF334155),
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 2.0),
          side: active ? const BorderSide(color: Colors.white, width: 1.5) : BorderSide.none,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8.0)),
        ),
        onPressed: onPressed,
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12.0, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}
