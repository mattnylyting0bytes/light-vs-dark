import 'package:flutter/material.dart';

import '../game/model/battlefield_state.dart';
import '../game/model/day_phase.dart';
import '../game/model/game_constants.dart';
import '../game/model/kingdom_side.dart';
import '../game/model/kingdom_state.dart';

/// Top HUD bar showing local resources, both castle HP bars, day/night timer, and mute toggle.
class HudOverlay extends StatelessWidget {
  const HudOverlay({
    super.key,
    required this.state,
    this.localSide = KingdomSide.light,
    this.isMuted = false,
    this.onToggleMute,
  });

  final BattlefieldState state;
  final KingdomSide localSide;
  final bool isMuted;
  final VoidCallback? onToggleMute;

  String _formatPhaseLabel() {
    final int remainingSeconds = state.phaseTimeRemaining
        .ceil()
        .clamp(0, GameConstants.phaseDurationSeconds.round());
    final int minutes = remainingSeconds ~/ 60;
    final int seconds = remainingSeconds % 60;
    final String mm = minutes.toString().padLeft(2, '0');
    final String ss = seconds.toString().padLeft(2, '0');
    final String label = state.phase == DayPhase.day ? 'Day' : 'Night';
    return '$label $mm:$ss';
  }

  @override
  Widget build(BuildContext context) {
    final bool isDay = state.phase == DayPhase.day;
    final KingdomState localKingdom =
        localSide == KingdomSide.light ? state.light : state.dark;
    final int lightHp = state.light.castle.health.round();
    final int lightMaxHp = state.light.castle.maxHealth.round();
    final int darkHp = state.dark.castle.health.round();
    final int darkMaxHp = state.dark.castle.maxHealth.round();

    return SafeArea(
      bottom: false,
      child: Align(
        alignment: Alignment.topCenter,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 6.0),
          padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 5.0),
          decoration: BoxDecoration(
            color: const Color(0xCC0F172A),
            borderRadius: BorderRadius.circular(10.0),
            border: Border.all(color: const Color(0x66FFFFFF)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      _StatChip(
                        key: const Key('hud_gold'),
                        label: 'Gold',
                        value: '${localKingdom.gold}',
                        color: const Color(0xFFFACC15),
                      ),
                      const SizedBox(width: 10.0),
                      _StatChip(
                        key: const Key('hud_wheat'),
                        label: 'Wheat',
                        value: '${localKingdom.wheat}',
                        color: const Color(0xFFD9F99D),
                      ),
                      const SizedBox(width: 10.0),
                      _StatChip(
                        key: const Key('hud_bread'),
                        label: 'Bread',
                        value: '${localKingdom.bread}',
                        color: const Color(0xFFFDBA74),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8.0),
              Container(
                key: const Key('hud_phase_timer'),
                padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 4.0),
                decoration: BoxDecoration(
                  color: isDay ? const Color(0xFF0284C7) : const Color(0xFF4C1D95),
                  borderRadius: BorderRadius.circular(6.0),
                  border: Border.all(
                    color: isDay ? const Color(0xFF7DD3FC) : const Color(0xFFC4B5FD),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      isDay ? Icons.wb_sunny : Icons.nightlight_round,
                      size: 13.0,
                      color: isDay ? const Color(0xFFFDE047) : const Color(0xFFE2E8F0),
                    ),
                    const SizedBox(width: 4.0),
                    Text(
                      _formatPhaseLabel(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12.0,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8.0),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      _StatChip(
                        key: const Key('hud_light_castle_hp'),
                        label: 'Light',
                        value: '$lightHp/$lightMaxHp',
                        color: const Color(0xFF7DD3FC),
                      ),
                      const SizedBox(width: 10.0),
                      _StatChip(
                        key: const Key('hud_dark_castle_hp'),
                        label: 'Dark',
                        value: '$darkHp/$darkMaxHp',
                        color: const Color(0xFFF87171),
                      ),
                      if (onToggleMute != null) ...<Widget>[
                        const SizedBox(width: 8.0),
                        InkWell(
                          key: const Key('btn_toggle_mute'),
                          onTap: onToggleMute,
                          borderRadius: BorderRadius.circular(6.0),
                          child: Container(
                            width: 26.0,
                            height: 26.0,
                            decoration: BoxDecoration(
                              color: const Color(0xFF1E293B),
                              borderRadius: BorderRadius.circular(6.0),
                              border: Border.all(color: const Color(0x44FFFFFF)),
                            ),
                            child: Icon(
                              isMuted ? Icons.volume_off : Icons.volume_up,
                              size: 15.0,
                              color: isMuted ? const Color(0xFF94A3B8) : Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({
    super.key,
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          '$label ',
          style: TextStyle(
            color: color,
            fontSize: 12.0,
            fontWeight: FontWeight.w600,
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13.0,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}
