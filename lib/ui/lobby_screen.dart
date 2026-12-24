import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../game/audio/sound_service.dart';
import '../game/net/firebase_room_backend.dart';
import '../game/net/online_match_controller.dart';
import '../game/net/online_protocol.dart';
import '../game/net/online_room_backend.dart';
import '../game/update/app_update_models.dart';
import '../game/update/app_update_service.dart';
import '../main.dart';

/// Landscape title, online room lobby, and in-app updater screen.
class LobbyScreen extends StatefulWidget {
  const LobbyScreen({
    super.key,
    this.roomBackend,
    this.soundService,
    this.updateService,
    this.enableAudio = false,
    this.enableUpdater = false,
  });

  final OnlineRoomBackend? roomBackend;
  final SoundService? soundService;
  final AppUpdateService? updateService;
  final bool enableAudio;
  final bool enableUpdater;

  @override
  State<LobbyScreen> createState() => _LobbyScreenState();
}

class _LobbyScreenState extends State<LobbyScreen> {
  late final OnlineRoomBackend _backend;
  late final AppUpdateService _updateService;
  final TextEditingController _codeController = TextEditingController();

  OnlineMatchController? _controller;
  bool _inPracticeMatch = false;
  bool _isBusy = false;
  String? _errorMessage;

  String _appVersion = AppUpdateConfig.fallbackAppVersion;
  ReleaseUpdateInfo? _availableUpdate;
  bool _checkingUpdate = false;
  bool _downloadingUpdate = false;
  double _downloadProgress = 0.0;
  String? _updateStatusMessage;

  @override
  void initState() {
    super.initState();
    _backend = widget.roomBackend ?? FirebaseRoomBackend();
    if (widget.updateService != null) {
      _updateService = widget.updateService!;
    } else if (widget.enableUpdater) {
      _updateService = GitHubAppUpdateService();
    } else {
      _updateService = NoopAppUpdateService();
    }
    unawaited(_loadVersionAndAutoCheck());
  }

  Future<void> _loadVersionAndAutoCheck() async {
    final String version = await _updateService.getCurrentVersion();
    if (!mounted) {
      return;
    }
    setState(() {
      _appVersion = version;
    });
    await _checkForUpdates(silentOnError: true);
  }

  Future<void> _checkForUpdates({required bool silentOnError}) async {
    if (_checkingUpdate || _downloadingUpdate) {
      return;
    }
    setState(() {
      _checkingUpdate = true;
      if (!silentOnError) {
        _errorMessage = null;
        _updateStatusMessage = 'Checking updates...';
      }
    });

    final UpdateCheckResult result = await _updateService.checkForUpdate();
    if (!mounted) {
      return;
    }

    setState(() {
      _checkingUpdate = false;
      _appVersion = result.currentVersion;
      if (result.status == UpdateCheckStatus.updateAvailable && result.update != null) {
        _availableUpdate = result.update;
        _updateStatusMessage = 'Update v${result.update!.version} ready';
      } else if (result.status == UpdateCheckStatus.upToDate) {
        _availableUpdate = null;
        _updateStatusMessage = 'v${result.currentVersion} · Up to date';
      } else if (!silentOnError) {
        _errorMessage = result.errorMessage ?? 'Could not check for updates.';
        _updateStatusMessage = 'v${result.currentVersion}';
      } else {
        _updateStatusMessage = 'v${result.currentVersion}';
      }
    });
  }

  Future<void> _downloadAndInstallUpdate() async {
    final ReleaseUpdateInfo? update = _availableUpdate;
    if (update == null || _downloadingUpdate) {
      return;
    }

    setState(() {
      _downloadingUpdate = true;
      _downloadProgress = 0.0;
      _errorMessage = null;
      _updateStatusMessage = 'Downloading 0%...';
    });

    try {
      final InstallLaunchResult result = await _updateService.downloadAndInstall(
        update,
        onProgress: (double progress) {
          if (!mounted) {
            return;
          }
          final int pct = (progress * 100).round().clamp(0, 100);
          setState(() {
            _downloadProgress = progress;
            _updateStatusMessage = 'Downloading $pct%...';
          });
        },
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _downloadingUpdate = false;
        if (result == InstallLaunchResult.permissionRequired) {
          _errorMessage = "Allow 'Install unknown apps' in Settings, then tap Update again.";
          _updateStatusMessage = 'Permission needed';
        } else {
          _updateStatusMessage = 'Installer opened';
        }
      });
    } on AppUpdateException catch (error) {
      if (mounted) {
        setState(() {
          _downloadingUpdate = false;
          _errorMessage = error.message;
          _updateStatusMessage = 'Update failed';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _downloadingUpdate = false;
          _errorMessage = 'Update failed: $error';
          _updateStatusMessage = 'Update failed';
        });
      }
    }
  }

  @override
  void dispose() {
    _codeController.dispose();
    final OnlineMatchController? active = _controller;
    _controller = null;
    if (active != null) {
      unawaited(active.dispose());
    }
    super.dispose();
  }

  void _startPractice() {
    setState(() {
      _errorMessage = null;
      _inPracticeMatch = true;
    });
  }

  Future<void> _createRoom() async {
    if (_isBusy) {
      return;
    }
    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });

    try {
      final OnlineMatchController controller = await OnlineMatchController.createRoom(
        backend: _backend,
        onChanged: () {
          if (mounted) {
            setState(() {});
          }
        },
      );
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _isBusy = false;
      });
    } on OnlineConnectionException catch (error) {
      if (mounted) {
        setState(() {
          _errorMessage = error.message;
          _isBusy = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Could not create room: $error';
          _isBusy = false;
        });
      }
    }
  }

  Future<void> _joinRoom() async {
    if (_isBusy) {
      return;
    }
    final String? normalized = RoomCode.normalizeAndValidate(_codeController.text);
    if (normalized == null) {
      setState(() {
        _errorMessage = 'Enter a valid 6-character room code.';
      });
      return;
    }

    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });

    try {
      final OnlineMatchController controller = await OnlineMatchController.joinRoom(
        backend: _backend,
        roomCode: normalized,
        onChanged: () {
          if (mounted) {
            setState(() {});
          }
        },
      );
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _isBusy = false;
      });
    } on OnlineConnectionException catch (error) {
      if (mounted) {
        setState(() {
          _errorMessage = error.message;
          _isBusy = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Could not join room: $error';
          _isBusy = false;
        });
      }
    }
  }

  Future<void> _exitToLobby() async {
    final OnlineMatchController? active = _controller;
    setState(() {
      _controller = null;
      _inPracticeMatch = false;
      _errorMessage = null;
      _isBusy = false;
    });
    if (active != null) {
      await active.dispose();
    }
  }

  Future<void> _copyRoomCode(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Room code copied.'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_inPracticeMatch) {
      return BattlefieldScreen(
        soundService: widget.soundService,
        enableAudio: widget.enableAudio,
        onExitToLobby: _exitToLobby,
      );
    }

    final OnlineMatchController? controller = _controller;
    if (controller != null && !controller.isWaitingForOpponent) {
      return BattlefieldScreen(
        key: ValueKey<String>(controller.roomCode),
        onlineController: controller,
        soundService: widget.soundService,
        enableAudio: widget.enableAudio,
        onExitToLobby: _exitToLobby,
      );
    }

    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: <Color>[
              Color(0xFF0EA5E9),
              Color(0xFF1E293B),
              Color(0xFF4C1D95),
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(12.0),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600.0),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 22.0, vertical: 16.0),
                  decoration: BoxDecoration(
                    color: const Color(0xE60F172A),
                    borderRadius: BorderRadius.circular(16.0),
                    border: Border.all(color: const Color(0x55FFFFFF)),
                  ),
                  child: controller != null && controller.isWaitingForOpponent
                      ? _buildWaitingView(controller)
                      : _buildMainMenu(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMainMenu() {
    final ReleaseUpdateInfo? update = _availableUpdate;
    final String statusText = _updateStatusMessage ?? 'v$_appVersion';

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const Text(
          'Light vs Dark',
          style: TextStyle(
            color: Color(0xFFFACC15),
            fontSize: 26.0,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 12.0),
        Row(
          children: <Widget>[
            Expanded(
              child: SizedBox(
                height: 48.0,
                child: ElevatedButton(
                  key: const Key('btn_play_practice'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0284C7),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: _isBusy ? null : _startPractice,
                  child: const Text(
                    'Practice vs Bot',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12.0),
            Expanded(
              child: SizedBox(
                height: 48.0,
                child: ElevatedButton(
                  key: const Key('btn_create_room'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF7C3AED),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: _isBusy ? null : _createRoom,
                  child: const Text(
                    'Create Room',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10.0),
        Row(
          children: <Widget>[
            Expanded(
              flex: 2,
              child: SizedBox(
                height: 48.0,
                child: TextField(
                  key: const Key('input_room_code'),
                  controller: _codeController,
                  textCapitalization: TextCapitalization.characters,
                  maxLength: 6,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2.0,
                  ),
                  decoration: InputDecoration(
                    counterText: '',
                    hintText: 'Room Code',
                    hintStyle: const TextStyle(color: Color(0xFF94A3B8)),
                    filled: true,
                    fillColor: const Color(0xFF1E293B),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 10.0),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8.0),
                      borderSide: const BorderSide(color: Color(0x55FFFFFF)),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12.0),
            Expanded(
              child: SizedBox(
                height: 48.0,
                child: ElevatedButton(
                  key: const Key('btn_join_room'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: _isBusy ? null : _joinRoom,
                  child: const Text(
                    'Join Room',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10.0),
        Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    statusText,
                    key: const Key('lobby_update_status'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: update != null ? const Color(0xFF4ADE80) : const Color(0xFF94A3B8),
                      fontSize: 12.0,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (_downloadingUpdate) ...<Widget>[
                    const SizedBox(height: 4.0),
                    LinearProgressIndicator(
                      value: _downloadProgress > 0.0 ? _downloadProgress : null,
                      backgroundColor: const Color(0xFF334155),
                      valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF4ADE80)),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12.0),
            SizedBox(
              height: 48.0,
              child: update != null
                  ? ElevatedButton(
                      key: const Key('btn_download_update'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF16A34A),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 14.0),
                      ),
                      onPressed: _downloadingUpdate ? null : _downloadAndInstallUpdate,
                      child: Text(
                        _downloadingUpdate ? 'Downloading...' : 'Update v${update.version}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    )
                  : ElevatedButton(
                      key: const Key('btn_check_update'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF334155),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 14.0),
                      ),
                      onPressed: _checkingUpdate ? null : () => _checkForUpdates(silentOnError: false),
                      child: Text(
                        _checkingUpdate ? 'Checking...' : 'Check Updates',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
            ),
          ],
        ),
        if (_errorMessage != null) ...<Widget>[
          const SizedBox(height: 10.0),
          Container(
            key: const Key('lobby_error'),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 8.0),
            decoration: BoxDecoration(
              color: const Color(0x66DC2626),
              borderRadius: BorderRadius.circular(8.0),
              border: Border.all(color: const Color(0xFFF87171)),
            ),
            child: Text(
              _errorMessage!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 12.0),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildWaitingView(OnlineMatchController controller) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const Text(
          'Waiting for Friend',
          style: TextStyle(
            color: Color(0xFF7DD3FC),
            fontSize: 22.0,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 12.0),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 10.0),
          decoration: BoxDecoration(
            color: const Color(0xFF1E293B),
            borderRadius: BorderRadius.circular(10.0),
            border: Border.all(color: const Color(0xFFFACC15), width: 2.0),
          ),
          child: Text(
            controller.roomCode,
            key: const Key('lobby_room_code'),
            style: const TextStyle(
              color: Color(0xFFFACC15),
              fontSize: 28.0,
              fontWeight: FontWeight.w900,
              letterSpacing: 4.0,
            ),
          ),
        ),
        const SizedBox(height: 16.0),
        Row(
          children: <Widget>[
            Expanded(
              child: SizedBox(
                height: 48.0,
                child: ElevatedButton(
                  key: const Key('btn_copy_room_code'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0284C7),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => _copyRoomCode(controller.roomCode),
                  child: const Text('Copy Code', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ),
            const SizedBox(width: 12.0),
            Expanded(
              child: SizedBox(
                height: 48.0,
                child: ElevatedButton(
                  key: const Key('btn_cancel_room'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF475569),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: _exitToLobby,
                  child: const Text('Cancel', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
