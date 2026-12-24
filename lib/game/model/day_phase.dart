import 'game_constants.dart';
import 'kingdom_side.dart';

/// Current time-of-day phase on the battlefield.
enum DayPhase { day, night }

/// Animation states supported by every unit sprite.
enum UnitAnimationState { idle, walk, attack, fall }

/// All sound events required by the game documentation.
enum GameSound { train, hit, order, phaseChange, victory, defeat }

/// Identifies which sprite to render for a dying [FallingUnit].
enum FallingUnitKind { workerMiner, workerFarmer, workerBaker, swordsman, archer, giant }

/// Transient visual entry for a unit playing its fall animation after dying.
class FallingUnit {
  FallingUnit({
    required this.side,
    required this.kind,
    required this.x,
    this.duration = GameConstants.fallAnimationDurationSeconds,
  }) {
    GameConstants.validateNonNegativeFinite(x, 'x');
    if (!duration.isFinite || duration <= 0.0) {
      throw ArgumentError.value(duration, 'duration', 'Must be finite and > 0');
    }
  }

  final KingdomSide side;
  final FallingUnitKind kind;
  final double x;
  final double duration;
  double elapsed = 0.0;

  bool get isFinished => elapsed + GameConstants.timingEpsilon >= duration;

  double get progress => (elapsed / duration).clamp(0.0, 1.0);
}
