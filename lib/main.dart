import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'firebase_options.dart';
import 'game/audio/sound_service.dart';
import 'game/light_vs_dark_game.dart';
import 'game/model/army_order.dart';
import 'game/model/battlefield_state.dart';
import 'game/model/game_constants.dart';
import 'game/model/kingdom_side.dart';
import 'game/model/soldier.dart';
import 'game/net/online_match_controller.dart';
import 'game/net/online_room_backend.dart';
import 'game/update/app_update_service.dart';
import 'ui/controls_overlay.dart';
import 'ui/hud_overlay.dart';
import 'ui/lobby_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (error) {
    debugPrint('Firebase initialization failed: $error');
  }
  await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const LightVsDarkApp(enableAudio: true, enableUpdater: true));
}

/// Root widget for Light vs Dark.
class LightVsDarkApp extends StatelessWidget {
  const LightVsDarkApp({
    super.key,
    this.state,
    this.soundService,
    this.roomBackend,
    this.updateService,
    this.enableAudio = false,
    this.enableUpdater = false,
  });

  /// Optional injected state for deterministic widget testing (opens battlefield directly).
  final BattlefieldState? state;

  /// Optional injected sound service (tests pass [NoopSoundService]).
  final SoundService? soundService;

  /// Optional injected room backend (tests pass [InMemoryRoomBackend]).
  final OnlineRoomBackend? roomBackend;

  /// Optional injected update service (tests pass a fake [AppUpdateService]).
  final AppUpdateService? updateService;

  /// True in the real app entry so platform audio is skipped in widget tests.
  final bool enableAudio;

  /// True in the real app entry so GitHub API checks are skipped in widget tests.
  final bool enableUpdater;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Light vs Dark',
      debugShowCheckedModeBanner: false,
      home: state != null
          ? BattlefieldScreen(
              state: state,
              soundService: soundService,
              enableAudio: enableAudio,
            )
          : LobbyScreen(
              roomBackend: roomBackend,
              soundService: soundService,
              updateService: updateService,
              enableAudio: enableAudio,
              enableUpdater: enableUpdater,
            ),
    );
  }
}

/// Landscape battlefield view combining Flame canvas, camera drag, HUD, and controls.
class BattlefieldScreen extends StatefulWidget {
  const BattlefieldScreen({
    super.key,
    this.state,
    this.onlineController,
    this.soundService,
    this.enableAudio = false,
    this.onExitToLobby,
  });

  final BattlefieldState? state;
  final OnlineMatchController? onlineController;
  final SoundService? soundService;
  final bool enableAudio;
  final VoidCallback? onExitToLobby;

  @override
  State<BattlefieldScreen> createState() => _BattlefieldScreenState();
}

class _BattlefieldScreenState extends State<BattlefieldScreen> {
  late BattlefieldState _state;
  late final SoundService _soundService;
  late final bool _ownsSoundService;
  late LightVsDarkGame _game;
  late final ValueNotifier<int> _hudVersion;
  int _matchGeneration = 0;

  KingdomSide get _localSide => widget.onlineController?.localSide ?? KingdomSide.light;

  @override
  void initState() {
    super.initState();
    _hudVersion = ValueNotifier<int>(0);
    if (widget.soundService != null) {
      _soundService = widget.soundService!;
      _ownsSoundService = false;
    } else if (widget.enableAudio) {
      _soundService = AudioPlayersSoundService();
      _ownsSoundService = true;
    } else {
      _soundService = NoopSoundService();
      _ownsSoundService = true;
    }
    _state = widget.onlineController?.state ?? widget.state ?? BattlefieldState.withPracticeBot();
    _game = _createGame(_state);
  }

  LightVsDarkGame _createGame(BattlefieldState state) {
    return LightVsDarkGame(
      state: state,
      onlineController: widget.onlineController,
      soundService: _soundService,
      onStateUpdated: () {
        if (mounted) {
          _hudVersion.value++;
        }
      },
    );
  }

  void _handleTrain(SoldierType type) {
    if (_state.isMatchOver) {
      return;
    }
    final OnlineMatchController? online = widget.onlineController;
    if (online != null) {
      unawaited(online.sendTrain(type));
      _hudVersion.value++;
      return;
    }
    if (_state.trainUnit(KingdomSide.light, type)) {
      _hudVersion.value++;
    }
  }

  void _handleOrder(ArmyOrder order) {
    if (_state.isMatchOver) {
      return;
    }
    final OnlineMatchController? online = widget.onlineController;
    if (online != null) {
      unawaited(online.sendOrder(order));
      _hudVersion.value++;
      return;
    }
    _state.issueOrder(KingdomSide.light, order);
    _hudVersion.value++;
  }

  void _handleToggleMute() {
    _soundService.setMuted(!_soundService.isMuted);
    _hudVersion.value++;
  }

  void _restartMatch() {
    setState(() {
      _matchGeneration++;
      _state = BattlefieldState.withPracticeBot();
      _game = _createGame(_state);
      _hudVersion.value++;
    });
  }

  @override
  void dispose() {
    _hudVersion.dispose();
    if (_ownsSoundService) {
      _soundService.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double width =
              constraints.maxWidth > 0.0 ? constraints.maxWidth : GameConstants.viewportWidth;
          final double worldPerScreenPixel = GameConstants.viewportWidth / width;

          return Stack(
            fit: StackFit.expand,
            children: <Widget>[
              GestureDetector(
                key: const Key('battlefield_drag_surface'),
                behavior: HitTestBehavior.opaque,
                onHorizontalDragUpdate: (DragUpdateDetails details) {
                  _state.moveCamera(
                    -details.delta.dx * worldPerScreenPixel,
                    GameConstants.viewportWidth,
                  );
                },
                child: GameWidget<LightVsDarkGame>(
                  key: ValueKey<int>(_matchGeneration),
                  game: _game,
                ),
              ),
              ValueListenableBuilder<int>(
                valueListenable: _hudVersion,
                builder: (BuildContext context, int _, Widget? _) {
                  final OnlineMatchController? online = widget.onlineController;
                  final bool paused = online?.isPausedForDisconnect ?? false;

                  return Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      HudOverlay(
                        state: _state,
                        localSide: _localSide,
                        isMuted: _soundService.isMuted,
                        onToggleMute: _handleToggleMute,
                      ),
                      ControlsOverlay(
                        kingdom: _localSide == KingdomSide.light ? _state.light : _state.dark,
                        onTrain: _handleTrain,
                        onOrder: _handleOrder,
                      ),
                      if (paused && !_state.isMatchOver)
                        _DisconnectPauseOverlay(
                          remainingSeconds: online!.disconnectRemainingSeconds.ceil(),
                        ),
                      if (_state.isMatchOver)
                        _MatchOverOverlay(
                          winner: _state.winner!,
                          localSide: _localSide,
                          endedByDisconnect: online?.endedByDisconnect ?? false,
                          onPlayAgain: online == null ? _restartMatch : null,
                          onGoHome: widget.onExitToLobby,
                        ),
                    ],
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }
}

class _DisconnectPauseOverlay extends StatelessWidget {
  const _DisconnectPauseOverlay({required this.remainingSeconds});

  final int remainingSeconds;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      key: const Key('disconnect_pause_overlay'),
      color: const Color(0x99000000),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 28.0, vertical: 20.0),
          decoration: BoxDecoration(
            color: const Color(0xEE0F172A),
            borderRadius: BorderRadius.circular(14.0),
            border: Border.all(color: const Color(0xFFFACC15), width: 2.0),
          ),
          child: Text(
            'Opponent disconnected. Pausing (${remainingSeconds}s)...',
            style: const TextStyle(
              color: Color(0xFFFACC15),
              fontSize: 18.0,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class _MatchOverOverlay extends StatelessWidget {
  const _MatchOverOverlay({
    required this.winner,
    required this.localSide,
    required this.endedByDisconnect,
    this.onPlayAgain,
    this.onGoHome,
  });

  final KingdomSide winner;
  final KingdomSide localSide;
  final bool endedByDisconnect;
  final VoidCallback? onPlayAgain;
  final VoidCallback? onGoHome;

  @override
  Widget build(BuildContext context) {
    final bool victory = winner == localSide;

    return ColoredBox(
      key: const Key('match_over_overlay'),
      color: const Color(0x99000000),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 32.0, vertical: 24.0),
          decoration: BoxDecoration(
            color: const Color(0xEE0F172A),
            borderRadius: BorderRadius.circular(14.0),
            border: Border.all(
              color: victory ? const Color(0xFF38BDF8) : const Color(0xFFEF4444),
              width: 2.0,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                victory ? 'Victory!' : 'Defeat!',
                style: TextStyle(
                  color: victory ? const Color(0xFFFACC15) : const Color(0xFFF87171),
                  fontSize: 28.0,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (endedByDisconnect) ...<Widget>[
                const SizedBox(height: 6.0),
                const Text(
                  'Opponent disconnected',
                  style: TextStyle(color: Color(0xFFE2E8F0), fontSize: 13.0),
                ),
              ],
              const SizedBox(height: 16.0),
              Wrap(
                spacing: 12.0,
                runSpacing: 8.0,
                alignment: WrapAlignment.center,
                children: <Widget>[
                  if (onPlayAgain != null)
                    SizedBox(
                      height: 48.0,
                      child: ElevatedButton(
                        key: const Key('btn_play_again'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0284C7),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 24.0),
                        ),
                        onPressed: onPlayAgain,
                        child: const Text(
                          'Play Again',
                          style: TextStyle(fontSize: 15.0, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  if (onGoHome != null)
                    SizedBox(
                      height: 48.0,
                      child: ElevatedButton(
                        key: const Key('btn_go_home'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF475569),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 24.0),
                        ),
                        onPressed: onGoHome,
                        child: const Text(
                          'Home',
                          style: TextStyle(fontSize: 15.0, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
