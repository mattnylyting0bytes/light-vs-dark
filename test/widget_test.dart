import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightvsdark/game/audio/sound_service.dart';
import 'package:lightvsdark/game/model/army_order.dart';
import 'package:lightvsdark/game/model/battlefield_state.dart';
import 'package:lightvsdark/game/model/day_phase.dart';
import 'package:lightvsdark/game/net/online_match_controller.dart';
import 'package:lightvsdark/game/net/online_room_backend.dart';
import 'package:lightvsdark/game/update/app_update_models.dart';
import 'package:lightvsdark/game/update/app_update_service.dart';
import 'package:lightvsdark/main.dart';

void main() {
  testWidgets('renders initial HUD values without settling infinite loop',
      (WidgetTester tester) async {
    final BattlefieldState state = BattlefieldState.initial();
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(LightVsDarkApp(state: state));
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const Key('hud_gold')), findsOneWidget);
    expect(find.byKey(const Key('hud_wheat')), findsOneWidget);
    expect(find.byKey(const Key('hud_bread')), findsOneWidget);
    expect(find.text('100'), findsOneWidget);
    expect(find.text('0'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    expect(find.text('1000/1000'), findsNWidgets(2));
    expect(find.text('Day 01:30'), findsOneWidget);
  });

  testWidgets('horizontal drag pans battlefield camera right and clamps left',
      (WidgetTester tester) async {
    final BattlefieldState state = BattlefieldState.initial();
    tester.view.physicalSize = const Size(800, 450);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(LightVsDarkApp(state: state));
    await tester.pump(const Duration(milliseconds: 50));

    expect(state.cameraX, 0.0);

    await tester.drag(
      find.byKey(const Key('battlefield_drag_surface')),
      const Offset(-250.0, 0.0),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(state.cameraX, greaterThan(0.0));

    await tester.drag(
      find.byKey(const Key('battlefield_drag_surface')),
      const Offset(2000.0, 0.0),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(state.cameraX, 0.0);
  });

  for (final Size screenSize in <Size>[const Size(800, 450), const Size(1280, 720)]) {
    testWidgets('all 6 bottom buttons are at least 48 dp tall on $screenSize',
        (WidgetTester tester) async {
      final BattlefieldState state = BattlefieldState.initial();
      tester.view.physicalSize = screenSize;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(LightVsDarkApp(state: state));
      await tester.pump(const Duration(milliseconds: 50));

      const List<Key> buttonKeys = <Key>[
        Key('btn_train_swordsman'),
        Key('btn_train_archer'),
        Key('btn_train_giant'),
        Key('btn_order_attack'),
        Key('btn_order_defend'),
        Key('btn_order_retreat'),
      ];

      for (final Key key in buttonKeys) {
        final Finder finder = find.byKey(key);
        expect(finder, findsOneWidget);
        expect(tester.getSize(finder).height, greaterThanOrEqualTo(48.0));
      }
    });
  }

  testWidgets('training and order buttons mutate state and play sounds',
      (WidgetTester tester) async {
    final BattlefieldState state = BattlefieldState.initial();
    final NoopSoundService soundService = NoopSoundService();
    tester.view.physicalSize = const Size(800, 450);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(LightVsDarkApp(state: state, soundService: soundService));
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.byKey(const Key('btn_train_swordsman')));
    await tester.pump(const Duration(milliseconds: 120));
    expect(state.light.gold, 50);
    expect(state.light.bread, 4);
    expect(state.light.trainingQueue.length, 1);
    expect(soundService.playedSounds, contains(GameSound.train));

    await tester.tap(find.byKey(const Key('btn_order_attack')));
    await tester.pump(const Duration(milliseconds: 120));
    expect(state.light.order, ArmyOrder.attack);
    expect(soundService.playedSounds, contains(GameSound.order));

    await tester.tap(find.byKey(const Key('btn_order_retreat')));
    await tester.pump(const Duration(milliseconds: 20));
    expect(state.light.order, ArmyOrder.retreat);

    await tester.tap(find.byKey(const Key('btn_order_defend')));
    await tester.pump(const Duration(milliseconds: 20));
    expect(state.light.order, ArmyOrder.defend);
  });

  testWidgets('HUD updates Day to Night and toggles mute cleanly',
      (WidgetTester tester) async {
    final BattlefieldState state = BattlefieldState.initial();
    final NoopSoundService soundService = NoopSoundService();
    tester.view.physicalSize = const Size(800, 450);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(LightVsDarkApp(state: state, soundService: soundService));
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Day 01:30'), findsOneWidget);

    state.update(90.0);
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.text('Night 01:30'), findsOneWidget);

    expect(soundService.isMuted, isFalse);
    await tester.tap(find.byKey(const Key('btn_toggle_mute')));
    await tester.pump(const Duration(milliseconds: 50));
    expect(soundService.isMuted, isTrue);

    await tester.tap(find.byKey(const Key('btn_toggle_mute')));
    await tester.pump(const Duration(milliseconds: 50));
    expect(soundService.isMuted, isFalse);
  });

  testWidgets('match over overlay appears on castle defeat and Play Again resets',
      (WidgetTester tester) async {
    final BattlefieldState state = BattlefieldState.initial();
    tester.view.physicalSize = const Size(800, 450);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(LightVsDarkApp(state: state));
    await tester.pump(const Duration(milliseconds: 50));

    state.dark.castle.takeDamage(1000.0);
    state.update(0.125);
    await tester.pump(const Duration(milliseconds: 120));

    expect(find.byKey(const Key('match_over_overlay')), findsOneWidget);
    expect(find.text('Victory!'), findsOneWidget);
    expect(find.byKey(const Key('btn_play_again')), findsOneWidget);

    await tester.tap(find.byKey(const Key('btn_play_again')));
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const Key('match_over_overlay')), findsNothing);
    expect(find.text('100'), findsOneWidget);
    expect(find.text('1000/1000'), findsNWidgets(2));
  });

  testWidgets('lobby renders Practice, Create Room, and Join Room buttons >= 48 dp',
      (WidgetTester tester) async {
    final InMemoryRoomBackend backend = InMemoryRoomBackend();
    tester.view.physicalSize = const Size(800, 450);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(backend.dispose);

    await tester.pumpWidget(LightVsDarkApp(roomBackend: backend));
    await tester.pump(const Duration(milliseconds: 50));

    for (final Key key in <Key>[
      const Key('btn_play_practice'),
      const Key('btn_create_room'),
      const Key('btn_join_room'),
    ]) {
      final Finder finder = find.byKey(key);
      expect(finder, findsOneWidget);
      expect(tester.getSize(finder).height, greaterThanOrEqualTo(48.0));
    }
  });

  testWidgets('lobby opens practice mode when tapping Practice vs Bot',
      (WidgetTester tester) async {
    final InMemoryRoomBackend backend = InMemoryRoomBackend();
    tester.view.physicalSize = const Size(800, 450);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(backend.dispose);

    await tester.pumpWidget(LightVsDarkApp(roomBackend: backend));
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.byKey(const Key('btn_play_practice')));
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const Key('hud_gold')), findsOneWidget);
    expect(find.byKey(const Key('btn_train_swordsman')), findsOneWidget);
  });

  testWidgets('lobby rejects invalid room code with clear error banner',
      (WidgetTester tester) async {
    final InMemoryRoomBackend backend = InMemoryRoomBackend();
    tester.view.physicalSize = const Size(800, 450);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(backend.dispose);

    await tester.pumpWidget(LightVsDarkApp(roomBackend: backend));
    await tester.pump(const Duration(milliseconds: 50));

    await tester.enterText(find.byKey(const Key('input_room_code')), '12');
    await tester.tap(find.byKey(const Key('btn_join_room')));
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const Key('lobby_error')), findsOneWidget);
  });

  testWidgets('lobby creates room, displays 6-char code, and starts match when guest joins',
      (WidgetTester tester) async {
    final InMemoryRoomBackend backend = InMemoryRoomBackend();
    tester.view.physicalSize = const Size(800, 450);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() => unawaited(backend.dispose()));

    await tester.pumpWidget(LightVsDarkApp(roomBackend: backend));
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.byKey(const Key('btn_create_room')));
    await tester.pump(const Duration(milliseconds: 100));

    final Finder codeFinder = find.byKey(const Key('lobby_room_code'));
    expect(codeFinder, findsOneWidget);
    final String code = tester.widget<Text>(codeFinder).data!;
    expect(code.length, 6);

    final OnlineMatchController guest = await OnlineMatchController.joinRoom(
      backend: backend,
      roomCode: code,
    );
    await tester.pump(const Duration(milliseconds: 100));

    // Host automatically transitions into the live battlefield.
    expect(find.byKey(const Key('hud_gold')), findsOneWidget);
    expect(find.byKey(const Key('btn_train_swordsman')), findsOneWidget);

    unawaited(guest.dispose());
    await tester.pump(const Duration(milliseconds: 50));
  });

  testWidgets('match over overlay offers both Play Again and Home buttons >= 48 dp',
      (WidgetTester tester) async {
    final BattlefieldState state = BattlefieldState.initial();
    bool wentHome = false;
    tester.view.physicalSize = const Size(800, 450);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: BattlefieldScreen(
          state: state,
          onExitToLobby: () => wentHome = true,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));

    state.dark.castle.takeDamage(1000.0);
    state.update(0.125);
    await tester.pump(const Duration(milliseconds: 120));

    final Finder playAgain = find.byKey(const Key('btn_play_again'));
    final Finder goHome = find.byKey(const Key('btn_go_home'));
    expect(playAgain, findsOneWidget);
    expect(goHome, findsOneWidget);
    expect(tester.getSize(playAgain).height, greaterThanOrEqualTo(48.0));
    expect(tester.getSize(goHome).height, greaterThanOrEqualTo(48.0));

    await tester.tap(goHome);
    await tester.pump(const Duration(milliseconds: 50));
    expect(wentHome, isTrue);
  });

  testWidgets('lobby shows Update button when newer release exists and triggers download',
      (WidgetTester tester) async {
    final InMemoryRoomBackend backend = InMemoryRoomBackend();
    final _FakeUpdateService updater = _FakeUpdateService(
      availableUpdate: ReleaseUpdateInfo(
        version: SemanticVersion.tryParse('1.0.2')!,
        tagName: 'v1.0.2',
        apkUrl: 'https://github.com/mattnylyting0bytes/light-vs-dark/releases/download/v1.0.2/app-release.apk',
        apkName: 'app-release.apk',
        apkSizeBytes: 50000000,
        releaseNotes: 'Test update',
      ),
    );
    tester.view.physicalSize = const Size(800, 450);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() => unawaited(backend.dispose()));

    await tester.pumpWidget(LightVsDarkApp(roomBackend: backend, updateService: updater));
    await tester.pump(const Duration(milliseconds: 50));

    final Finder updateBtn = find.byKey(const Key('btn_download_update'));
    expect(updateBtn, findsOneWidget);
    expect(find.text('Update v1.0.2'), findsOneWidget);
    expect(tester.getSize(updateBtn).height, greaterThanOrEqualTo(48.0));

    await tester.tap(updateBtn);
    await tester.pump(const Duration(milliseconds: 50));
    expect(updater.downloadCalls, 1);
  });

  testWidgets('lobby shows Check Updates button when already up to date',
      (WidgetTester tester) async {
    final InMemoryRoomBackend backend = InMemoryRoomBackend();
    final _FakeUpdateService updater = _FakeUpdateService();
    tester.view.physicalSize = const Size(800, 450);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() => unawaited(backend.dispose()));

    await tester.pumpWidget(LightVsDarkApp(roomBackend: backend, updateService: updater));
    await tester.pump(const Duration(milliseconds: 50));

    final Finder checkBtn = find.byKey(const Key('btn_check_update'));
    expect(checkBtn, findsOneWidget);
    expect(tester.getSize(checkBtn).height, greaterThanOrEqualTo(48.0));

    final int checksBefore = updater.checkCalls;
    await tester.tap(checkBtn);
    await tester.pump(const Duration(milliseconds: 50));
    expect(updater.checkCalls, checksBefore + 1);
  });
}

class _FakeUpdateService implements AppUpdateService {
  _FakeUpdateService({this.availableUpdate});

  final ReleaseUpdateInfo? availableUpdate;
  int checkCalls = 0;
  int downloadCalls = 0;

  @override
  Future<String> getCurrentVersion() async => '1.0.1';

  @override
  Future<UpdateCheckResult> checkForUpdate() async {
    checkCalls++;
    if (availableUpdate != null) {
      return UpdateCheckResult(
        status: UpdateCheckStatus.updateAvailable,
        currentVersion: '1.0.1',
        update: availableUpdate,
      );
    }
    return const UpdateCheckResult(
      status: UpdateCheckStatus.upToDate,
      currentVersion: '1.0.1',
    );
  }

  @override
  Future<InstallLaunchResult> downloadAndInstall(
    ReleaseUpdateInfo release, {
    required void Function(double progress) onProgress,
  }) async {
    downloadCalls++;
    onProgress(0.5);
    onProgress(1.0);
    return InstallLaunchResult.launched;
  }
}
