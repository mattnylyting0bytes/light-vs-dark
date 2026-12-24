import 'package:flutter_test/flutter_test.dart';
import 'package:lightvsdark/game/model/battlefield_state.dart';
import 'package:lightvsdark/game/model/game_constants.dart';
import 'package:lightvsdark/game/model/kingdom_side.dart';

void main() {
  group('BattlefieldState', () {
    test('initializes both kingdoms, elapsedTime, and cameraX', () {
      final BattlefieldState state = BattlefieldState.initial();

      expect(state.light.side, KingdomSide.light);
      expect(state.dark.side, KingdomSide.dark);
      expect(state.elapsedTime, 0.0);
      expect(state.cameraX, 0.0);
    });

    test('update advances elapsedTime and updates both kingdoms identically', () {
      final BattlefieldState state = BattlefieldState.initial();
      state.update(5.0);

      expect(state.elapsedTime, 5.0);
      expect(state.light.gold, 120);
      expect(state.light.wheat, 0);
      expect(state.light.bread, 9);
      expect(state.dark.gold, 120);
      expect(state.dark.wheat, 0);
      expect(state.dark.bread, 9);
    });

    test('moveCamera clamps within [0, worldWidth - viewportWidth]', () {
      final BattlefieldState state = BattlefieldState.initial();
      const double viewportWidth = 800.0;
      const double maxCameraX = GameConstants.worldWidth - viewportWidth;

      state.moveCamera(-200.0, viewportWidth);
      expect(state.cameraX, 0.0);

      state.moveCamera(500.0, viewportWidth);
      expect(state.cameraX, 500.0);

      state.moveCamera(5000.0, viewportWidth);
      expect(state.cameraX, maxCameraX);

      state.moveCamera(-200.0, viewportWidth);
      expect(state.cameraX, maxCameraX - 200.0);
    });

    test('moveCamera clamps to 0 when viewportWidth >= worldWidth', () {
      final BattlefieldState state = BattlefieldState.initial();
      state.moveCamera(300.0, GameConstants.worldWidth);
      expect(state.cameraX, 0.0);

      state.moveCamera(300.0, GameConstants.worldWidth + 400.0);
      expect(state.cameraX, 0.0);
    });

    test('rejects invalid update and moveCamera inputs', () {
      final BattlefieldState state = BattlefieldState.initial();
      expect(() => state.update(-1.0), throwsArgumentError);
      expect(() => state.update(double.nan), throwsArgumentError);
      expect(() => state.moveCamera(double.nan, 800.0), throwsArgumentError);
      expect(() => state.moveCamera(10.0, 0.0), throwsArgumentError);
      expect(() => state.moveCamera(10.0, -100.0), throwsArgumentError);
    });
  });
}
