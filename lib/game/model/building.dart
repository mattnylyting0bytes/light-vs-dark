import 'game_constants.dart';
import 'kingdom_side.dart';

/// The four building types present in each kingdom (workers live in the castle).
enum BuildingType { castle, mine, farm, bakery }

/// Represents a kingdom building on the 2D battlefield.
///
/// Only castles can take damage or be destroyed.
class Building {
  Building({
    required this.id,
    required this.side,
    required this.type,
    required this.x,
    required this.maxHealth,
  }) : _health = maxHealth {
    if (id.isEmpty) {
      throw ArgumentError.value(id, 'id', 'Must not be empty');
    }
    GameConstants.validateNonNegativeFinite(x, 'x');
    GameConstants.validateNonNegativeFinite(maxHealth, 'maxHealth');
  }

  final String id;
  final KingdomSide side;
  final BuildingType type;
  final double x;
  final double maxHealth;
  double _health;

  double get health => _health;

  bool get isDestructible => type == BuildingType.castle;

  bool get isDestroyed => isDestructible && _health <= 0.0;

  void takeDamage(double amount) {
    GameConstants.validateNonNegativeFinite(amount, 'amount');
    if (!isDestructible || isDestroyed) {
      return;
    }
    _health = (_health - amount).clamp(0.0, maxHealth);
  }

  /// Directly sets castle health from an authoritative host snapshot.
  void setHealth(double value) {
    GameConstants.validateNonNegativeFinite(value, 'value');
    if (!isDestructible) {
      return;
    }
    _health = value.clamp(0.0, maxHealth);
  }
}
