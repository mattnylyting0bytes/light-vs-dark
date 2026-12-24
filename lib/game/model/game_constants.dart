/// Shared simulation and layout constants for Light vs Dark.
abstract final class GameConstants {
  static const double worldWidth = 2400.0;
  static const double worldHeight = 450.0;
  static const double viewportWidth = 800.0;
  static const double viewportHeight = 450.0;
  static const double groundY = 350.0;

  static const int startingGold = 100;
  static const int startingWheat = 0;
  static const int startingBread = 5;

  static const double castleMaxHealth = 1000.0;
  static const double workerMaxHealth = 30.0;

  static const double productionIntervalSeconds = 5.0;
  static const double workerRespawnSeconds = 20.0;
  static const double phaseDurationSeconds = 90.0;
  static const double phaseBonusMultiplier = 1.25;
  static const double phaseTransitionBlendSeconds = 4.0;
  static const double fallAnimationDurationSeconds = 0.6;

  static const int minerGoldPerCycle = 10;
  static const int farmerWheatPerCycle = 2;
  static const int bakerWheatInput = 1;
  static const int bakerBreadOutput = 1;

  static const double workerWalkSpeed = 70.0;

  static const int maxArmySize = 20;
  static const int maxTrainingQueueSize = 5;
  static const double attackIntervalSeconds = 1.0;
  static const double attackVisualDurationSeconds = 0.25;
  static const double castleSafeRadius = 24.0;
  static const double lightDefendX = 840.0;
  static const double darkDefendX = worldWidth - lightDefendX;
  static const double archerDefendBackOffset = 40.0;
  static const double defendEngageRadius = 180.0;
  static const double botDecisionIntervalSeconds = 1.5;

  static const double onlineSyncIntervalSeconds = 0.2; // 5 Hz
  static const double disconnectPauseSeconds = 30.0;
  static const double guestInterpolationRate = 10.0;

  /// Exact 1/8 s in IEEE 754 binary float for accurate economy, training, and combat timing.
  static const double maxSimulationSubstep = 0.125;
  static const double timingEpsilon = 1e-9;

  /// Validates that a duration/delta value is finite and non-negative.
  static void validateNonNegativeFinite(double value, String name) {
    if (!value.isFinite || value < 0.0) {
      throw ArgumentError.value(value, name, 'Must be finite and >= 0');
    }
  }
}
