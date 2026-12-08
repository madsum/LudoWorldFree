import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/widgets.dart';

import '../storage/secure_storage_service.dart';

final gameAudioServiceProvider =
    ChangeNotifierProvider<GameAudioService>((ref) {
  return GameAudioService(ref.read(secureStorageServiceProvider));
});

enum GameMusicTrack {
  arcade('arcade', 'Arcade', 'audio/arcade-game-bg-sound.m4a'),
  intense('intense', 'Intense', 'audio/intense-game-bg-sound.m4a'),
  classic('classic', 'Classic', 'audio/classic--game-bg-sound.m4a'),
  ludoGroove('ludo-groove', 'Ludo Groove', 'audio/game-bg-sound.mp3'),
  luckyStars('lucky-stars', 'Lucky Stars', 'audio/game-bg-sound2.mp3'),
  royalRace('royal-race', 'Royal Race', 'audio/game-bg-sound3.mp3'),
  festival('festival', 'Festival', 'audio/game-bg-sound4.mp3'),
  victoryRoad('victory-road', 'Victory Road', 'audio/game-bg-sound5.mp3'),
  mysticJourney('mystic-journey', 'Mystic Journey', 'audio/game-bg-sound6.mp3'),
  goldenDice('golden-dice', 'Golden Dice', 'audio/game-bg-sound7.mp3');

  const GameMusicTrack(this.id, this.label, this.assetPath);

  final String id;
  final String label;
  final String assetPath;

  static GameMusicTrack? fromId(String? id) {
    for (final track in values) {
      if (track.id == id) return track;
    }
    return null;
  }
}

class GameAudioService extends ChangeNotifier with WidgetsBindingObserver {
  GameAudioService(this._storage) {
    WidgetsBinding.instance.addObserver(this);
    _settingsReady = _loadSavedAudioSettings();
  }

  final AudioPlayer _musicPlayer = AudioPlayer();
  final AudioPlayer _effectPlayer = AudioPlayer();
  final SecureStorageService _storage;
  final AudioContext _mixingAudioContext = AudioContext(
    android: const AudioContextAndroid(audioFocus: AndroidAudioFocus.none),
  );

  bool _musicEnabled = true;
  double _musicVolume = 0.3;
  bool _effectsEnabled = true;
  bool _playingGameMusic = false;
  bool _previewingGameMusic = false;
  bool _musicShouldBePlaying = false;
  bool _musicWatchdogRunning = false;
  bool _musicOperationPending = false;
  Duration? _lastMusicPosition;
  int _stalledMusicChecks = 0;
  String? _currentMusic;
  GameMusicTrack _gameMusicTrack = GameMusicTrack.royalRace;
  bool _disposed = false;
  int _musicRequestId = 0;
  int _effectRequestId = 0;
  int _gameMusicTrackRevision = 0;
  int _musicVolumeRevision = 0;
  String? _currentEffectAsset;
  Future<void> _musicQueue = Future<void>.value();
  Future<void> _effectQueue = Future<void>.value();
  Timer? _musicWatchdog;
  late final Future<void> _settingsReady;

  bool get musicEnabled => _musicEnabled;
  double get musicVolume => _musicVolume;
  bool get effectsEnabled => _effectsEnabled;
  GameMusicTrack get gameMusicTrack => _gameMusicTrack;
  bool get isPreviewingGameMusic => _previewingGameMusic;

  Future<void> playWaitingMusic() async {
    final requestId = ++_musicRequestId;
    await _settingsReady;
    if (requestId != _musicRequestId || _disposed || !_musicEnabled) return;
    _playingGameMusic = false;
    _previewingGameMusic = false;
    _musicShouldBePlaying = true;
    await _playMusic('audio/online-search-waiting.m4a');
  }

  Future<void> playGameMusic() async {
    await _settingsReady;
    if (_disposed) return;
    _previewingGameMusic = false;
    _playingGameMusic = true;
    _musicShouldBePlaying = true;
    await _playMusic(_gameMusicTrack.assetPath);
  }

  Future<void> previewGameMusic() async {
    await _settingsReady;
    if (_disposed || !_musicEnabled) return;
    _previewingGameMusic = true;
    _playingGameMusic = false;
    _musicShouldBePlaying = true;
    notifyListeners();
    await _playMusic(_gameMusicTrack.assetPath);
  }

  Future<void> stopGameMusicPreview() async {
    if (!_previewingGameMusic) return;
    await stopMusic();
  }

  Future<void> setGameMusicTrack(GameMusicTrack track) async {
    if (_gameMusicTrack == track) return;
    _gameMusicTrackRevision++;
    _gameMusicTrack = track;
    notifyListeners();
    try {
      await _storage.saveGameMusicTrack(track.id);
    } catch (error) {
      debugPrint('Could not save game music selection: $error');
    }
    if ((_playingGameMusic || _previewingGameMusic) && !_disposed) {
      await _playMusic(track.assetPath);
    }
  }

  Future<void> _loadSavedAudioSettings() async {
    try {
      final volumeRevision = _musicVolumeRevision;
      final savedValues = await Future.wait([
        _storage.getGameMusicTrack(),
        _storage.getMusicVolume(),
      ]);
      final savedTrackId = savedValues[0] as String?;
      final savedVolume = savedValues[1] as double?;
      final savedTrack = GameMusicTrack.fromId(savedTrackId);
      if (savedTrack != null && _gameMusicTrackRevision == 0 && !_disposed) {
        _gameMusicTrack = savedTrack;
      }
      if (savedVolume != null && volumeRevision == _musicVolumeRevision) {
        _musicVolume = savedVolume.clamp(0.0, 1.0).toDouble();
      }
      if (!_disposed) notifyListeners();
      if (_playingGameMusic && !_disposed) {
        await _playMusic(_gameMusicTrack.assetPath);
      }
    } catch (error) {
      debugPrint('Could not load saved music settings: $error');
    }
  }

  Future<void> _playMusic(String asset) {
    final requestId = ++_musicRequestId;
    _currentMusic = asset;
    _musicOperationPending = true;
    _lastMusicPosition = null;
    _stalledMusicChecks = 0;
    return _enqueueMusicOperation(() async {
      try {
        await _musicPlayer.stop();
        if (requestId != _musicRequestId || !_musicEnabled || _disposed) return;
        // Effects and music use separate native players. Without disabling
        // Android audio focus, an effect can permanently pause the music
        // player's MediaPlayer when the effect finishes.
        await _musicPlayer.setAudioContext(_mixingAudioContext);
        await _musicPlayer.setReleaseMode(ReleaseMode.loop);
        if (requestId != _musicRequestId || !_musicEnabled || _disposed) return;
        await _musicPlayer.setVolume(_musicVolume);
        if (requestId != _musicRequestId || !_musicEnabled || _disposed) return;
        await _musicPlayer.play(AssetSource(asset));
        if (requestId == _musicRequestId && _musicShouldBePlaying) {
          _startMusicWatchdog();
        }
      } catch (error) {
        debugPrint('Could not play music $asset: $error');
      } finally {
        if (requestId == _musicRequestId) _musicOperationPending = false;
      }
    });
  }

  void _startMusicWatchdog() {
    _musicWatchdog ??= Timer.periodic(const Duration(seconds: 1), (_) {
      unawaited(_checkMusicPlayback());
    });
  }

  Future<void> _checkMusicPlayback() async {
    if (_musicWatchdogRunning ||
        !_musicShouldBePlaying ||
        !_musicEnabled ||
        _disposed ||
        _musicOperationPending ||
        _currentMusic == null) {
      return;
    }
    _musicWatchdogRunning = true;
    try {
      final position = await _musicPlayer.getCurrentPosition();
      final duration = await _musicPlayer.getDuration();
      if (!_musicShouldBePlaying || !_musicEnabled || _disposed) return;

      if (position == null) {
        _stalledMusicChecks++;
      } else {
        final previousPosition = _lastMusicPosition;
        final loopedToStart = previousPosition != null &&
            duration != null &&
            previousPosition > duration - const Duration(seconds: 2) &&
            position < const Duration(seconds: 2);
        final advanced = previousPosition == null ||
            position > previousPosition + const Duration(milliseconds: 150) ||
            loopedToStart;
        _stalledMusicChecks = advanced ? 0 : _stalledMusicChecks + 1;
        _lastMusicPosition = position;
      }

      // The Android player can remain marked as "playing" after another
      // audio player steals focus and pauses its native MediaPlayer. Detect
      // that by checking that playback position continues to advance.
      if (_stalledMusicChecks >= 4) {
        final asset = _currentMusic;
        if (asset != null) await _playMusic(asset);
      }
    } catch (error) {
      debugPrint('Could not check music playback: $error');
    } finally {
      _musicWatchdogRunning = false;
    }
  }

  Future<void> _enqueueMusicOperation(Future<void> Function() operation) {
    final next = _musicQueue.then((_) => operation());
    _musicQueue = next.catchError((Object error) {
      debugPrint('Music player operation failed: $error');
    });
    return next;
  }

  Future<void> stopMusic() {
    final requestId = ++_musicRequestId;
    _playingGameMusic = false;
    _previewingGameMusic = false;
    _musicShouldBePlaying = false;
    _musicWatchdog?.cancel();
    _musicWatchdog = null;
    _lastMusicPosition = null;
    _stalledMusicChecks = 0;
    _currentMusic = null;
    if (!_disposed) notifyListeners();
    return _enqueueMusicOperation(() async {
      if (requestId != _musicRequestId) return;
      try {
        await _musicPlayer.stop();
      } catch (error) {
        debugPrint('Could not stop music: $error');
      }
    });
  }

  Future<void> pauseMusic() {
    final requestId = ++_musicRequestId;
    _musicShouldBePlaying = false;
    _musicWatchdog?.cancel();
    _musicWatchdog = null;
    _lastMusicPosition = null;
    _stalledMusicChecks = 0;
    return _enqueueMusicOperation(() async {
      if (requestId != _musicRequestId) return;
      try {
        await _musicPlayer.stop();
      } catch (error) {
        debugPrint('Could not stop background music: $error');
      }
    });
  }

  Future<void> stopAllAudio() async {
    await Future.wait([stopMusic(), _stopEffects()]);
  }

  Future<void> _stopEffects() async {
    final requestId = ++_effectRequestId;
    _currentEffectAsset = null;
    try {
      await _enqueueEffectOperation(() async {
        if (requestId != _effectRequestId) return;
        await _effectPlayer.stop();
      });
    } catch (error) {
      debugPrint('Could not stop sound effects: $error');
    }
  }

  Future<void> resumeMusic() async {
    if (!_musicEnabled || _currentMusic == null || _disposed) return;
    _musicShouldBePlaying = true;
    await _playMusic(_currentMusic!);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(resumeMusic());
    } else {
      unawaited(pauseMusic());
      unawaited(_stopEffects());
    }
  }

  Future<void> setMusicVolume(double volume) async {
    final nextVolume = volume.clamp(0.0, 1.0).toDouble();
    if ((_musicVolume - nextVolume).abs() < 0.001) return;
    _musicVolume = nextVolume;
    _musicVolumeRevision++;
    notifyListeners();
    try {
      await _storage.saveMusicVolume(nextVolume);
    } catch (error) {
      debugPrint('Could not save music volume: $error');
    }
    if (_disposed || _currentMusic == null) return;
    try {
      await _enqueueMusicOperation(() => _musicPlayer.setVolume(nextVolume));
    } catch (error) {
      debugPrint('Could not adjust music volume: $error');
    }
  }

  Future<void> setMusicEnabled(bool enabled) async {
    if (_musicEnabled == enabled) return;
    _musicEnabled = enabled;
    notifyListeners();
    if (enabled) {
      final asset = _currentMusic;
      if (asset != null) {
        _musicShouldBePlaying = true;
        await _playMusic(asset);
      }
    } else {
      await pauseMusic();
    }
  }

  Future<void> setEffectsEnabled(bool enabled) async {
    if (_effectsEnabled == enabled) return;
    _effectsEnabled = enabled;
    notifyListeners();
    if (!enabled) {
      _effectRequestId++;
      _currentEffectAsset = null;
      try {
        await _enqueueEffectOperation(() => _effectPlayer.stop());
      } catch (error) {
        debugPrint('Could not stop sound effects: $error');
      }
    }
  }

  void playEffect(String asset) {
    if (!_effectsEnabled || _disposed) return;
    final requestId = ++_effectRequestId;
    _currentEffectAsset = asset;
    unawaited(_enqueueEffectOperation(() async {
      try {
        await _effectPlayer.stop();
        if (requestId != _effectRequestId || !_effectsEnabled || _disposed) {
          return;
        }
        await _effectPlayer.setAudioContext(_mixingAudioContext);
        if (requestId != _effectRequestId || !_effectsEnabled || _disposed) {
          return;
        }
        await _effectPlayer.play(AssetSource(asset));
      } catch (error) {
        debugPrint('Could not play sound effect $asset: $error');
      }
    }));
  }

  Future<void> playEffectAfterSettingsLoaded(String asset) async {
    await _settingsReady;
    playEffect(asset);
  }

  void stopEffect(String asset) {
    if (_currentEffectAsset != asset) return;
    final requestId = ++_effectRequestId;
    _currentEffectAsset = null;
    unawaited(_enqueueEffectOperation(() async {
      if (requestId != _effectRequestId) return;
      try {
        await _effectPlayer.stop();
      } catch (error) {
        debugPrint('Could not stop sound effect $asset: $error');
      }
    }));
  }

  Future<void> _enqueueEffectOperation(Future<void> Function() operation) {
    final next = _effectQueue.then((_) => operation());
    _effectQueue = next.catchError((Object error) {
      debugPrint('Could not process sound effect: $error');
    });
    return next;
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _musicShouldBePlaying = false;
    _effectRequestId++;
    _currentEffectAsset = null;
    _musicWatchdog?.cancel();
    unawaited(_musicPlayer.dispose());
    unawaited(_effectPlayer.dispose());
    super.dispose();
  }
}
