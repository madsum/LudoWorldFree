import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:vibration/vibration.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/audio/game_audio_service.dart';
import '../../../core/utils/top_notice.dart';
import '../../../core/ads/ad_mob_consent_service.dart';
import '../../../core/ads/interstitial_ad_service.dart';
import '../../../core/network/websocket_service.dart';
import '../../../core/network/api_client.dart';
import '../../../core/storage/secure_storage_service.dart';
import '../../auth/presentation/controllers/auth_controller.dart';
import '../../../shared/widgets/banner_ad_widget.dart';
import '../domain/models/game_state.dart';
import '../domain/game_engine.dart';
import '../domain/models/game_mode.dart';
import '../domain/models/ludo_color.dart';
import '../domain/models/player_model.dart';
import 'services/voice_call_service.dart';
import 'controllers/game_controller.dart';
import 'bell_alert_targets.dart';
import 'player_board_positioning.dart';
import 'widgets/exit_game_dialog.dart';
import 'widgets/emoji_picker_dialog.dart';
import 'widgets/action_emoji_data.dart';
import 'widgets/ludo_board_widget.dart';
import 'widgets/mjolnir_icon.dart';
import 'widgets/online_chat_panel.dart';
import '../../home/presentation/widgets/incoming_buddy_request_dialog.dart';
import '../../home/presentation/widgets/incoming_voice_call_dialog.dart';
import 'widgets/player_info_card.dart';
import 'widgets/victory_dialog.dart';
import '../../../shared/widgets/music_volume_sheet.dart';

const IconData addIcCallSharp =
    IconData(0xe750, fontFamily: 'MaterialIcons');

class GameScreen extends ConsumerStatefulWidget {
  const GameScreen({super.key});

  @override
  ConsumerState<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends ConsumerState<GameScreen>
    with WidgetsBindingObserver {
  bool _hasTriggeredGameOverAd = false;
  bool _hasPlayedGameResultSound = false;
  bool _firstKillResultDialogShowing = false;
  bool _readyToShowVictoryDialog = false;
  StreamSubscription<Map<String, dynamic>>? _onlineSubscription;
  void Function()? _removeOnlineStateListener;
  String? _lastOnlineTurnPlayerId;
  GameNotifier? _onlineGameNotifier;
  final Set<String> _reportedDailyGoalGameIds = {};
  final ValueNotifier<List<OnlineChatMessage>> _chatMessages =
      ValueNotifier<List<OnlineChatMessage>>(<OnlineChatMessage>[]);
  OnlineChatMessage? _latestChatMessage;
  Timer? _chatBubbleTimer;
  Timer? _pawnWalkingSoundTimer;
  String? _typingPlayerId;
  Timer? _typingIndicatorTimer;
  Timer? _bellAlertTimer;
  DateTime? _appWentInactiveAt;
  Timer? _bellAlertCooldownTimer;
  Timer? _stopTimerRequestTimeoutTimer;
  DateTime? _bellAlertAllowedAt;
  bool _bellAlertSelectionShowing = false;
  Timer? _buddyRequestPollTimer;
  bool _buddyRequestPollInFlight = false;
  bool _buddyRequestDialogShowing = false;
  bool _stopTimerRequestDialogShowing = false;
  bool _requesterStopTimerDialogShowing = false;
  final Set<String> _seenStopTimerRequestIds = <String>{};
  final Set<String> _votedOnStopTimerRequestIds = <String>{};
  bool _stopTimerRequestPending = false;
  bool _stopTimerRequestAcknowledged = false;
  String? _pendingStopTimerResultMessage;
  final Set<String> _seenBuddyRequestIds = <String>{};
  final List<Map<String, dynamic>> _pendingBuddyRequests = [];
  bool _onlineStateSyncQueued = false;
  LudoColor? _bellAlertedPlayerColor;
  bool _rematchPending = false;
  bool _restartingForRematch = false;
  int _rematchAcceptedCount = 0;
  int _rematchPlayerCount = 0;
  final Set<String> _shownRematchDialogs = <String>{};
  final Set<String> _startedRematchRounds = <String>{};
  final Set<String> _disconnectedOnlinePlayerIds = <String>{};
  final Set<String> _existingBuddyOrRequestPlayerIds = <String>{};
  final Set<String> _buddyPlayerIds = <String>{};
  final Map<String, String> _outgoingBuddyRequests = <String, String>{};
  final Set<String> _buddyRequestInteractionsInFlight = <String>{};
  final Map<String, GlobalKey> _playerCardKeys = <String, GlobalKey>{};
  final GlobalKey _tutorialBackKey = GlobalKey(debugLabel: 'tutorial-back');
  final GlobalKey _tutorialMuteMusicKey =
      GlobalKey(debugLabel: 'tutorial-mute-music');
  final GlobalKey _tutorialVolumeKey = GlobalKey(debugLabel: 'tutorial-volume');
  final GlobalKey _tutorialTimerKey = GlobalKey(debugLabel: 'tutorial-timer');
  final GlobalKey _tutorialPlayFastKey =
      GlobalKey(debugLabel: 'tutorial-play-fast');
  final GlobalKey _tutorialGameMusicKey =
      GlobalKey(debugLabel: 'tutorial-game-music');
  final GlobalKey _tutorialSoundEffectsKey =
      GlobalKey(debugLabel: 'tutorial-sound-effects');
  final GlobalKey _tutorialChatKey = GlobalKey(debugLabel: 'tutorial-chat');
  final GlobalKey _tutorialEmojiKey = GlobalKey(debugLabel: 'tutorial-emoji');
  final GlobalKey _tutorialBuddyKey = GlobalKey(debugLabel: 'tutorial-buddy');
  List<_GameControlTutorialStep> _gameTutorialSteps = const [];
  int _gameTutorialStepIndex = 0;
  bool _gameTutorialShowing = false;
  final Set<OverlayEntry> _emojiFlights = <OverlayEntry>{};
  DateTime? _lastActionEmojiSentAt;
  final Map<LudoColor, GlobalKey> _actionHomeKeys = <LudoColor, GlobalKey>{
    for (final color in LudoColor.values)
      color: GlobalKey(debugLabel: 'action-home-${color.name}'),
  };
  late final VoiceCallService _voiceCallService;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_showGameControlTutorialIfNeeded());
    });
    unawaited(ref.read(gameAudioServiceProvider).playGameMusic());
    _voiceCallService = ref.read(voiceCallServiceProvider);
    final gameNotifier = ref.read(gameControllerProvider.notifier);
    if (gameNotifier.isOnlineMode) {
      _onlineGameNotifier = gameNotifier;
      final localPlayerId = gameNotifier.onlineLocalPlayerId;
      if (localPlayerId != null) {
        unawaited(_voiceCallService.connect(localPlayerId));
        unawaited(_loadBuddyRelationships(localPlayerId));
      }
      unawaited(Future<void>.delayed(
        const Duration(seconds: 1),
        _pollIncomingBuddyRequests,
      ));
      _buddyRequestPollTimer = Timer.periodic(
        const Duration(seconds: 4),
        (_) => unawaited(_pollIncomingBuddyRequests()),
      );
      final webSocketService = ref.read(webSocketServiceProvider);
      _onlineSubscription = webSocketService.messageStream.listen((message) {
        if ((message['type'] == 'game_state' &&
                message['state'] is Map &&
                message['playerId'] != gameNotifier.onlineLocalPlayerId) ||
            (message['type'] == 'game_state_sync' && message['state'] is Map)) {
          final revision = message['revision'];
          gameNotifier.applyRemoteGameState(
            Map<String, dynamic>.from(message['state'] as Map),
            revision: revision is num ? revision.toInt() : null,
            force: message['type'] == 'game_state_sync',
          );
        } else if (message['type'] == 'chat' &&
            message['playerId'] is String &&
            message['text'] is String) {
          final sentAt = message['sentAt'];
          final chat = OnlineChatMessage(
            playerId: message['playerId'] as String,
            text: message['text'] as String,
            sentAt: sentAt is num
                ? DateTime.fromMillisecondsSinceEpoch(sentAt.toInt())
                : DateTime.now(),
          );
          final updated = [..._chatMessages.value, chat];
          if (updated.length > 80) updated.removeRange(0, updated.length - 80);
          _chatMessages.value = updated;
          _latestChatMessage = chat;
          _chatBubbleTimer?.cancel();
          _chatBubbleTimer = Timer(const Duration(seconds: 6), () {
            if (!mounted) return;
            setState(() {
              _latestChatMessage = null;
            });
          });
          if (mounted) setState(() {});
        } else if (message['type'] == 'emoji_reaction' &&
            message['playerId'] is String &&
            message['emoji'] is String &&
            message['targetPlayerId'] is String) {
          final senderId = message['playerId'] as String;
          final targetPlayerId = message['targetPlayerId'] as String;
          final localId = gameNotifier.onlineLocalPlayerId;
          final players = gameNotifier.currentState.players;
          if (localId != null &&
              players.any((player) => player.id == senderId) &&
              players.any((player) => player.id == targetPlayerId)) {
            _playEmojiReaction(
              senderId,
              targetPlayerId,
              message['emoji'] as String,
            );
          }
        } else if (message['type'] == 'chat_typing' &&
            message['playerId'] is String &&
            message['playerId'] != gameNotifier.onlineLocalPlayerId) {
          final playerId = message['playerId'] as String;
          final isTyping = message['isTyping'] == true;
          _typingIndicatorTimer?.cancel();
          if (isTyping) {
            _typingPlayerId = playerId;
            _typingIndicatorTimer = Timer(const Duration(seconds: 3), () {
              if (!mounted || _typingPlayerId != playerId) return;
              setState(() => _typingPlayerId = null);
            });
          } else if (_typingPlayerId == playerId) {
            _typingPlayerId = null;
          }
          if (mounted) setState(() {});
        } else if (message['type'] == 'dice_timer_stop_request_sent') {
          _showDiceTimerRequestSentDialog();
        } else if (message['type'] == 'dice_timer_stop_requested') {
          unawaited(_showIncomingDiceTimerStopRequest(message, gameNotifier));
        } else if (message['type'] == 'dice_timer_vote_update') {
          _handleDiceTimerVoteUpdate(message, gameNotifier);
        } else if (message['type'] == 'error' &&
            message['code'] == 'DICE_TIMER_VOTE_REJECTED' &&
            mounted) {
          _showVoiceCallMessage(message['message']?.toString() ??
              'This vote is no longer active.');
        } else if (message['type'] == 'error' &&
            message['code'] == 'ACTION_EMOJI_COOLDOWN' &&
            mounted) {
          final retryAfter = (message['retryAfterSeconds'] as num?)?.toInt();
          final waitSeconds = retryAfter ?? 30;
          _lastActionEmojiSentAt = DateTime.now().subtract(
            Duration(seconds: 30 - waitSeconds),
          );
          TopNotice.show(
            context,
            'You can send another action emoji in $waitSeconds seconds.',
          );
        } else if (message['type'] == 'bell_alert') {
          unawaited(_handleBellAlert(message));
        } else if (message['type'] == 'bell_alert_sent') {
          // The broadcast bell_alert event plays the play-fast sound for all
          // players, including the sender.
        } else if (message['type'] == 'error' &&
            message['code'] == 'BELL_ALERT_COOLDOWN' &&
            mounted) {
          final retryAfter = (message['retryAfterSeconds'] as num?)?.toInt();
          final waitSeconds = retryAfter ?? 40;
          _startBellAlertCooldown(Duration(seconds: waitSeconds));
          TopNotice.show(
            context,
            'Play-fast is cooling down. Try again in $waitSeconds seconds.',
          );
        } else if (message['type'] == 'rematch_update') {
          unawaited(_handleRematchUpdate(message));
        } else if (message['type'] == 'error' &&
            message['code'] == 'REMATCH_REJECTED' &&
            mounted) {
          setState(() => _rematchPending = false);
          final reason = message['message']?.toString().trim();
          TopNotice.show(
            context,
            reason == null || reason.isEmpty
                ? 'The replay request could not be completed.'
                : reason,
          );
        } else if (message['type'] == 'error' &&
            (message['code'] == 'DICE_TIMER_REQUEST_UNAVAILABLE' ||
                message['code'] == 'DICE_TIMER_REQUEST_FAILED' ||
                message['code'] == 'DICE_TIMER_REQUEST_PENDING' ||
                message['code'] == 'DICE_TIMER_RESPONSE_FAILED') &&
            mounted) {
          _stopTimerRequestPending = false;
          _stopTimerRequestTimeoutTimer?.cancel();
          _showVoiceCallMessage(message['message']?.toString() ??
              'No other player is connected to receive this request.');
        } else if (message['type'] == 'player_left' ||
            message['type'] == 'player_disconnected' ||
            message['type'] == 'connection_lost') {
          if (message['type'] != 'player_left') {
            gameNotifier.pauseTurnTimer();
          }
          final disconnectedPlayerId = message['type'] == 'connection_lost'
              ? null
              : _resolveDisconnectedPlayerId(
                  message['playerId']?.toString(),
                  gameNotifier,
                );
          if (disconnectedPlayerId != null &&
              disconnectedPlayerId != gameNotifier.onlineLocalPlayerId) {
            if (mounted) {
              setState(
                  () => _disconnectedOnlinePlayerIds.add(disconnectedPlayerId));
            }
            if (message['type'] == 'player_left') {
              // Apply the exit immediately as a local fallback. The server
              // state update normally arrives first; forfeitPlayer is
              // idempotent when that authoritative update already landed.
              gameNotifier.forfeitPlayer(disconnectedPlayerId);
            }
          }
          if (!mounted) return;
        } else if (message['type'] == 'connection_restored') {
          final restoredPlayerId = _resolveDisconnectedPlayerId(
            message['playerId']?.toString(),
            gameNotifier,
          );
          if (mounted && restoredPlayerId != null) {
            setState(
                () => _disconnectedOnlinePlayerIds.remove(restoredPlayerId));
          }
          gameNotifier.resumeTurnTimer();
          webSocketService.requestCurrentGameState();
        } else if (message['type'] == 'connection_failed' && mounted) {
          gameNotifier.pauseTurnTimer();
        } else if (message['type'] == 'match_finished' && mounted) {
          final finishedRoomId = message['roomId']?.toString();
          if (webSocketService.isRoomSwitchInProgress) return;
          if (finishedRoomId != null &&
              finishedRoomId != webSocketService.roomId) {
            return;
          }
          if (finishedRoomId != null &&
              finishedRoomId != gameNotifier.onlineRoomId) {
            return;
          }
          final leavingPlayerId = message['playerId']?.toString();
          if (message['reason'] == 'opponent_left' &&
              leavingPlayerId != null &&
              leavingPlayerId != gameNotifier.onlineLocalPlayerId) {
            gameNotifier.forfeitDisconnectedOpponent(leavingPlayerId);
            return;
          }
          unawaited(ref.read(gameAudioServiceProvider).stopAllAudio());
          unawaited(ref.read(webSocketServiceProvider).leaveRoom());
          gameNotifier.clearOnlineMatch();
          Future<void>.delayed(const Duration(seconds: 25), () {
            if (mounted && gameNotifier.onlineRoomId == null) {
              unawaited(_returnHomeToLobby());
            }
          });
        }
      });
      webSocketService.requestCurrentGameState();
      final initialState = ref.read(gameControllerProvider);
      _lastOnlineTurnPlayerId =
          initialState.players.isEmpty ? null : initialState.currentPlayer.id;
      _removeOnlineStateListener = gameNotifier.addListener((next) {
        final previousTurnPlayerId = _lastOnlineTurnPlayerId;
        _lastOnlineTurnPlayerId =
            next.players.isEmpty ? null : next.currentPlayer.id;
        if (gameNotifier.isApplyingRemoteState ||
            _restartingForRematch ||
            !gameNotifier.isOnlineMode ||
            (next.players.length != 2 && next.players.length != 4)) {
          return;
        }
        final localPlayerId = gameNotifier.onlineLocalPlayerId;
        final localPlayerForfeited = next.isGameOver &&
            next.players.any(
                (player) => player.id == localPlayerId && player.isEliminated);
        if (localPlayerForfeited ||
            previousTurnPlayerId == localPlayerId ||
            next.currentPlayer.id == localPlayerId) {
          if (_onlineStateSyncQueued) return;
          _onlineStateSyncQueued = true;
          // The turn change and next roll-opportunity increment are emitted
          // as consecutive states; sync only after the state settles.
          scheduleMicrotask(() {
            _onlineStateSyncQueued = false;
            if (!mounted || !gameNotifier.isOnlineMode) return;
            webSocketService.sendGameState(
              gameNotifier.toOnlineWireJson(ref.read(gameControllerProvider)),
            );
          });
        }
      });
      if ((initialState.players.length == 2 ||
              initialState.players.length == 4) &&
          initialState.currentPlayer.id == gameNotifier.onlineLocalPlayerId) {
        webSocketService
            .sendGameState(gameNotifier.toOnlineWireJson(initialState));
      }
    }

    // Preload Fullscreen Interstitial Ad
    Future.microtask(() {
      ref.read(interstitialAdServiceProvider).preloadAd();
    });

    ref.listenManual<GameState>(
      gameControllerProvider,
      (previous, next) {
        if (previous != null) {
          final audio = ref.read(gameAudioServiceProvider);
          final rolledThreeSixes = previous.consecutiveSixes == 2 &&
              next.consecutiveSixes == 0 &&
              next.lastRolledDiceValue == 6;
          final completedRoll = previous.turnPhase == GameTurnPhase.animating &&
              next.turnPhase != GameTurnPhase.animating &&
              !next.isDiceRolling;
          final rolledSix = completedRoll &&
              next.lastRolledDiceValue == 6 &&
              (next.consecutiveSixes > previous.consecutiveSixes ||
                  rolledThreeSixes);
          if (rolledThreeSixes) {
            audio.playEffect('audio/three-6.mp3');
          } else if (next.isDiceRolling && !previous.isDiceRolling) {
            audio.playEffect('audio/dice-rolling.mp3');
          } else if (rolledSix) {
            audio.playEffect('audio/6-rolled.mp3');
          } else if (next.turnPhase != GameTurnPhase.rollDice &&
              next.turnPhase != GameTurnPhase.animating &&
              next.lastRolledDiceValue != null &&
              next.lastRolledDiceValue != previous.lastRolledDiceValue) {
            audio.playEffect(next.lastRolledDiceValue == 6
                ? 'audio/6-rolled.mp3'
                : 'audio/dice-rolling.mp3');
          }

          final move = next.lastMoveEvent;
          final previousMove = previous.lastMoveEvent;
          if (move != null &&
              (previousMove == null ||
                  move.timestamp.isAfter(previousMove.timestamp))) {
            _pawnWalkingSoundTimer?.cancel();
            final capture = next.lastCaptureEvent;
            final previousCapture = previous.lastCaptureEvent;
            final wasCaptured = capture != null &&
                (previousCapture == null ||
                    capture.timestamp.isAfter(previousCapture.timestamp));
            if (wasCaptured) {
              audio.playEffect('audio/pawn-killed.mp3');
            } else if (move.toStep == 56) {
              audio.playEffect('audio/pawn-home.mp3');
            } else {
              final globalTile = move.toStep >= 0 && move.toStep <= 50
                  ? (move.color.actualEntryTrackIndex + move.toStep) % 52
                  : null;
              if (globalTile != null &&
                  GameEngine.safeGlobalTiles.contains(globalTile)) {
                audio.playEffect('audio/pawn-safe-star.wav');
              } else {
                audio.playEffect('audio/pawn-walking.mp3');
                _pawnWalkingSoundTimer = Timer(
                  Duration(milliseconds: move.stepsCount * 130),
                  () => audio.stopEffect('audio/pawn-walking.mp3'),
                );
              }
            }
          }

          final previousMissedTurns = {
            for (final player in previous.players)
              player.id: player.missedTurns,
          };
          final hasMissedRoll = next.players.any(
            (player) =>
                player.missedTurns > (previousMissedTurns[player.id] ?? 0),
          );
          if (hasMissedRoll) {
            TopNotice.show(
              context,
              'You ran out of time!',
              foregroundColor: AppColors.gold,
              duration: const Duration(seconds: 2),
            );
          }
          final gameNotifier = ref.read(gameControllerProvider.notifier);
          final localPlayerId = gameNotifier.onlineLocalPlayerId;
          final newlyForfeitedOpponent = next.players.where((player) {
            final wasEliminated = previous.players
                .where((oldPlayer) => oldPlayer.id == player.id)
                .any((oldPlayer) => oldPlayer.isEliminated);
            return gameNotifier.isOnlineMode &&
                !next.isGameOver &&
                player.id != localPlayerId &&
                player.isEliminated &&
                !wasEliminated;
          }).firstOrNull;
          if (newlyForfeitedOpponent != null) {
            TopNotice.show(
              context,
              '${newlyForfeitedOpponent.name} forfeited the game.',
            );
          }
        }

        if (next.isGameOver && previous?.isGameOver != true) {
          unawaited(ref.read(gameAudioServiceProvider).stopAllAudio());
          final gameNotifier = ref.read(gameControllerProvider.notifier);
          if (gameNotifier.isOnlineMode &&
              next.winnerIds.contains(gameNotifier.onlineLocalPlayerId)) {
            unawaited(_refreshWalletAfterWin());
            if (next.gameMode != GameMode.firstKill) {
              TopNotice.show(
                context,
                'You won! Your online match reward is being added to your wallet.',
              );
            }
          }
          unawaited(_recordDailyGoalEvents(
            next,
            gameNotifier,
          ));
        } else if (!next.isGameOver && previous?.isGameOver == true) {
          unawaited(ref.read(gameAudioServiceProvider).playGameMusic());
        }

        // First-kill results require acknowledgement before showing the ad.
        if (next.isGameOver && !_hasTriggeredGameOverAd) {
          if (next.gameMode == GameMode.firstKill && !next.isExitForfeit) {
            if (!_firstKillResultDialogShowing) {
              unawaited(_showFirstKillResultDialog(next));
            }
          } else {
            _showGameOverAd();
          }
        }
      },
      fireImmediately: true,
    );

    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      ref.read(gameControllerProvider.notifier).resumeTurnTimer();
    } else {
      ref.read(gameControllerProvider.notifier).pauseTurnTimer();
    }
  }

  Future<void> _handleRematchUpdate(Map<String, dynamic> message) async {
    if (!mounted) return;
    final status = message['status'] as String?;
    final roundId = message['roundId'] as String?;
    final requesterId = message['requesterId'] as String?;
    final gameNotifier = ref.read(gameControllerProvider.notifier);
    final localPlayerId = gameNotifier.onlineLocalPlayerId;
    if (roundId == null || roundId.isEmpty || requesterId == null) return;
    final acceptedIds = (message['acceptedPlayerIds'] as List<dynamic>? ?? [])
        .whereType<String>()
        .toSet();
    final gameState = ref.read(gameControllerProvider);

    if (status == 'REQUESTED') {
      setState(() {
        _rematchPending = true;
        _rematchAcceptedCount = acceptedIds.length;
        _rematchPlayerCount = gameState.players.length;
      });
      if (requesterId == localPlayerId) {
        return;
      }
      if (!_shownRematchDialogs.add(roundId)) return;
      final requester = gameState.players
              .where((player) => player.id == requesterId)
              .map((player) => player.name)
              .firstOrNull ??
          'Another player';
      final accept = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Replay request'),
          content: Text('$requester wants to play another game. Join replay?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('No'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Yes'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      ref.read(webSocketServiceProvider).sendRematchResponse(
            roundId,
            accept == true,
          );
      return;
    }

    if (status == 'DECLINED') {
      setState(() => _rematchPending = false);
      if (requesterId == localPlayerId) {
        TopNotice.show(context, 'A player declined the replay.');
      }
      return;
    }

    if (status == 'ACCEPTED' && _startedRematchRounds.add(roundId)) {
      setState(() {
        _rematchPending = false;
        _hasTriggeredGameOverAd = false;
        _hasPlayedGameResultSound = false;
        _readyToShowVictoryDialog = false;
      });
      _restartingForRematch = true;
      try {
        gameNotifier.replayCurrentGame();
      } finally {
        _restartingForRematch = false;
      }
      final freshState = ref.read(gameControllerProvider);
      if (freshState.currentPlayer.id == localPlayerId) {
        ref
            .read(webSocketServiceProvider)
            .sendGameState(gameNotifier.toOnlineWireJson(freshState));
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycleState) {
    final gameNotifier = ref.read(gameControllerProvider.notifier);
    if (lifecycleState == AppLifecycleState.resumed) {
      final inactiveAt = _appWentInactiveAt;
      _appWentInactiveAt = null;
      if (inactiveAt != null &&
          DateTime.now().difference(inactiveAt) >=
              const Duration(seconds: 15)) {
        _remindLocalPlayerToPlayFast();
      }
      gameNotifier.resumeTurnTimer();
    } else {
      _appWentInactiveAt ??= DateTime.now();
      gameNotifier.pauseTurnTimer();
    }
  }

  void _remindLocalPlayerToPlayFast() {
    final gameState = ref.read(gameControllerProvider);
    final gameNotifier = ref.read(gameControllerProvider.notifier);
    final turnIndex = gameState.currentTurnIndex;
    if (!gameNotifier.isOnlineMode ||
        !gameState.turnTimerDisabled ||
        gameState.isGameOver ||
        turnIndex < 0 ||
        turnIndex >= gameState.players.length ||
        gameState.players[turnIndex].id != gameNotifier.onlineLocalPlayerId) {
      return;
    }
    _playBellAlertSound();
    unawaited(_vibrateForBellAlert());
    _showBellAlertText(gameState.players[turnIndex].color);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _buddyRequestPollTimer?.cancel();
    _chatBubbleTimer?.cancel();
    _pawnWalkingSoundTimer?.cancel();
    _typingIndicatorTimer?.cancel();
    _bellAlertTimer?.cancel();
    _bellAlertCooldownTimer?.cancel();
    _stopTimerRequestTimeoutTimer?.cancel();
    unawaited(ref.read(gameAudioServiceProvider).stopAllAudio());
    _chatMessages.dispose();
    for (final entry in _emojiFlights.toList()) {
      entry.remove();
      entry.dispose();
    }
    _emojiFlights.clear();
    _onlineSubscription?.cancel();
    _removeOnlineStateListener?.call();
    final gameNotifier = _onlineGameNotifier;
    _onlineGameNotifier = null;
    if (gameNotifier?.isOnlineMode == true) {
      final playerId = ref.read(authControllerProvider).user?.id;
      unawaited(ref.read(webSocketServiceProvider).leaveRoom());
      gameNotifier!.clearOnlineMatch();
      if (playerId != null) unawaited(_cancelOnlineMatch(playerId));
    }
    ref
        .read(gameControllerProvider.notifier)
        .pauseTurnTimer(updateGameState: false);
    super.dispose();
  }

  Future<void> _handleBellAlert(Map<String, dynamic> message) async {
    final gameState = ref.read(gameControllerProvider);
    final senderId = message['senderPlayerId']?.toString();
    final targetId = message['targetPlayerId']?.toString();
    final automatic = message['automatic'] == true;
    final localPlayerId =
        ref.read(gameControllerProvider.notifier).onlineLocalPlayerId;
    final sender = gameState.players.where((player) => player.id == senderId);
    final target = gameState.players.where((player) => player.id == targetId);
    if ((!automatic && sender.isEmpty) ||
        target.isEmpty ||
        targetId != localPlayerId ||
        !mounted) {
      return;
    }
    _playBellAlertSound();
    unawaited(_vibrateForBellAlert());
    _showBellAlertText(target.first.color);
  }

  void _showBellAlertText(LudoColor playerColor) {
    if (!mounted) return;
    setState(() => _bellAlertedPlayerColor = playerColor);
    _bellAlertTimer?.cancel();
    _bellAlertTimer = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _bellAlertedPlayerColor = null);
    });
  }

  Future<void> _vibrateForBellAlert() async {
    try {
      await Vibration.vibrate(pattern: [0, 300, 140, 300, 140, 500]);
    } catch (error) {
      debugPrint('Could not vibrate for the bell alert: $error');
      await HapticFeedback.vibrate();
    }
  }

  void _playBellAlertSound() {
    unawaited(ref
        .read(gameAudioServiceProvider)
        .playEffectAfterSettingsLoaded('audio/play-fast.mp3'));
  }

  Future<void> _openBellAlertTargetPicker() async {
    final cooldownRemaining = _bellAlertAllowedAt?.difference(DateTime.now());
    if (cooldownRemaining != null && cooldownRemaining > Duration.zero) {
      final seconds = (cooldownRemaining.inMilliseconds + 999) ~/ 1000;
      TopNotice.show(
        context,
        'Play-fast is cooling down. Try again in $seconds seconds.',
      );
      return;
    }
    final gameNotifier = ref.read(gameControllerProvider.notifier);
    final gameState = ref.read(gameControllerProvider);
    if (!gameNotifier.isOnlineMode ||
        gameState.isGameOver ||
        _bellAlertSelectionShowing) {
      return;
    }
    final targets = bellAlertTargets(
      players: gameState.players,
      localPlayerId: gameNotifier.onlineLocalPlayerId,
      disconnectedPlayerIds: _disconnectedOnlinePlayerIds,
    );
    if (targets.isEmpty) return;

    _bellAlertSelectionShowing = true;
    String? targetPlayerId;
    try {
      targetPlayerId = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Play fast'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 320),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: targets.length,
              itemBuilder: (context, index) {
                final player = targets[index];
                return ListTile(
                  key: ValueKey('play_fast_target_${player.id}'),
                  leading: CircleAvatar(
                    backgroundColor: player.displayColor.color,
                    radius: 14,
                  ),
                  title: Text(player.name),
                  onTap: () => Navigator.of(dialogContext).pop(player.id),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('CANCEL'),
            ),
          ],
        ),
      );
    } finally {
      _bellAlertSelectionShowing = false;
    }
    if (!mounted || targetPlayerId == null) return;

    if (!targets.any((player) => player.id == targetPlayerId)) return;
    final sent =
        ref.read(webSocketServiceProvider).sendBellAlert(targetPlayerId);
    if (!sent) {
      TopNotice.show(
          context, 'Reconnect to the game before nudging your buddy.');
      return;
    }
    _startBellAlertCooldown(const Duration(seconds: 40));
  }

  void _startBellAlertCooldown(Duration duration) {
    _bellAlertCooldownTimer?.cancel();
    _bellAlertAllowedAt = DateTime.now().add(duration);
    _bellAlertCooldownTimer = Timer(duration, () {
      _bellAlertAllowedAt = null;
      if (mounted) {
        TopNotice.show(context, 'Play-fast is ready to send again.');
      }
    });
  }

  String? _resolveDisconnectedPlayerId(
    String? messagePlayerId,
    GameNotifier gameNotifier,
  ) {
    if (messagePlayerId != null &&
        messagePlayerId.isNotEmpty &&
        messagePlayerId != 'null') {
      return messagePlayerId;
    }
    if (gameNotifier.currentState.players.length != 2) return null;
    return gameNotifier.currentState.players
        .where((player) => player.id != gameNotifier.onlineLocalPlayerId)
        .map((player) => player.id)
        .firstOrNull;
  }

  Future<void> _cancelOnlineMatch(String playerId) async {
    try {
      await ref.read(apiClientProvider).post(
            '/matchmaking/cancel',
            options: Options(headers: {'X-Player-ID': playerId}),
          );
    } catch (error) {
      debugPrint('Could not clear completed online match: $error');
    }
  }

  Future<bool> _loadBuddyRelationships(String playerId) async {
    try {
      final response = await ref.read(apiClientProvider).get(
            '/friends',
            options: Options(headers: {'X-Player-ID': playerId}),
          );
      final entries = response.data is Map ? response.data['entries'] : null;
      if (!mounted || entries is! List) return false;
      final pendingOutgoing = <String, String>{};
      final buddies = <String>{};
      for (final entry in entries.whereType<Map>()) {
        if (entry['status']?.toString() == 'ACCEPTED') {
          final id = entry['playerId']?.toString();
          if (id != null && id.isNotEmpty) buddies.add(id);
        }
        if (entry['direction']?.toString() == 'OUTGOING' &&
            entry['status']?.toString() == 'PENDING') {
          final id = entry['playerId']?.toString();
          if (id != null && id.isNotEmpty) pendingOutgoing[id] = 'PENDING';
        }
      }
      setState(() {
        _existingBuddyOrRequestPlayerIds
          ..clear()
          ..addAll(entries
              .whereType<Map>()
              .where((entry) {
                final status = entry['status']?.toString();
                return status == 'ACCEPTED' || status == 'PENDING';
              })
              .map((entry) => entry['playerId']?.toString() ?? '')
              .where((id) => id.isNotEmpty));
        _outgoingBuddyRequests
          ..clear()
          ..addAll(pendingOutgoing);
        _buddyPlayerIds
          ..clear()
          ..addAll(buddies);
      });
      return true;
    } catch (error) {
      debugPrint('Could not load buddy states for this match: $error');
      return false;
    }
  }

  Future<void> _sendBuddyRequest(String targetPlayerId) async {
    final gameNotifier = _onlineGameNotifier;
    final playerId = gameNotifier?.onlineLocalPlayerId;
    if (playerId == null ||
        targetPlayerId == playerId ||
        _buddyRequestInteractionsInFlight.isNotEmpty ||
        !_buddyRequestInteractionsInFlight.add(targetPlayerId)) {
      return;
    }

    try {
      // Refresh before opening the dialog so stale relationship state cannot
      // prompt for a request that is already accepted or pending.
      if (!await _loadBuddyRelationships(playerId) || !mounted) {
        if (mounted) {
          _showVoiceCallMessage('Could not check buddy status. Try again.');
        }
        return;
      }
      if (_buddyPlayerIds.contains(targetPlayerId)) {
        _showVoiceCallMessage('You are already buddies!');
        return;
      }
      if (_existingBuddyOrRequestPlayerIds.contains(targetPlayerId)) {
        _showVoiceCallMessage('Buddy request pending.');
        return;
      }

      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: AppColors.bgNavy,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: AppColors.gold, width: 1.5),
          ),
          content: const Text(
            'Would you like to send a buddy request?',
            style: TextStyle(color: Colors.white, height: 1.4),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text(
                'OK',
                style: TextStyle(
                  color: AppColors.gold,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;

      final response = await ref.read(apiClientProvider).post(
            '/friends/requests',
            data: {'playerId': targetPlayerId},
            options: Options(headers: {'X-Player-ID': playerId}),
          );
      final status =
          response.data is Map ? response.data['status']?.toString() : null;
      final alreadyBuddy =
          response.data is Map && response.data['alreadyBuddy'] == true;
      final alreadyPending = response.data is Map &&
          (response.data['alreadyPending'] == true ||
              response.data['pending'] == true);
      if (!mounted) return;
      setState(() => _existingBuddyOrRequestPlayerIds.add(targetPlayerId));
      if (status == 'ACCEPTED' || alreadyBuddy) {
        _outgoingBuddyRequests.remove(targetPlayerId);
        _buddyPlayerIds.add(targetPlayerId);
      } else if (alreadyPending) {
        _outgoingBuddyRequests[targetPlayerId] = 'PENDING';
      } else {
        _outgoingBuddyRequests[targetPlayerId] = 'PENDING';
      }
      _showVoiceCallMessage(
        alreadyBuddy || status == 'ACCEPTED'
            ? 'You are already buddies!'
            : alreadyPending
                ? 'Buddy request pending.'
                : 'Buddy request sent.',
      );
    } on DioException catch (error) {
      final message = error.response?.data is Map
          ? error.response?.data['message']?.toString()
          : null;
      if (!mounted) return;
      if (error.response?.statusCode == 409 ||
          _outgoingBuddyRequests.containsKey(targetPlayerId) ||
          _existingBuddyOrRequestPlayerIds.contains(targetPlayerId)) {
        _showVoiceCallMessage('Buddy request pending.');
      } else {
        _showVoiceCallMessage(
          message ?? 'Could not send the buddy request. Please try again.',
        );
      }
    } catch (error) {
      debugPrint('Could not send the buddy request: $error');
      if (mounted) {
        _showVoiceCallMessage(
          'Could not send the buddy request. Please try again.',
        );
      }
    } finally {
      _buddyRequestInteractionsInFlight.remove(targetPlayerId);
    }
  }

  Future<void> _pollIncomingBuddyRequests() async {
    final gameNotifier = _onlineGameNotifier;
    final playerId = gameNotifier?.onlineLocalPlayerId;
    if (_buddyRequestPollInFlight ||
        !mounted ||
        gameNotifier == null ||
        playerId == null ||
        !gameNotifier.isOnlineMode) {
      return;
    }
    _buddyRequestPollInFlight = true;
    try {
      await _pollOutgoingBuddyRequests(playerId);
      final response = await ref.read(apiClientProvider).get(
            '/friends/incoming-requests',
            options: Options(headers: {'X-Player-ID': playerId}),
          );
      final rawEntries = response.data is Map ? response.data['entries'] : null;
      if (rawEntries is List) {
        final activeIds = <String>{};
        for (final raw in rawEntries.whereType<Map>()) {
          final request = Map<String, dynamic>.from(raw);
          final requestId = request['id']?.toString();
          if (requestId != null) activeIds.add(requestId);
          if (requestId != null && _seenBuddyRequestIds.add(requestId)) {
            _pendingBuddyRequests.add(request);
          }
        }
        _pendingBuddyRequests.removeWhere(
          (request) => !activeIds.contains(request['id']?.toString()),
        );
      }
    } catch (_) {
      // Retry at the next poll without interrupting the online game.
    } finally {
      _buddyRequestPollInFlight = false;
    }
    _showNextIncomingBuddyRequest();
  }

  Future<void> _pollOutgoingBuddyRequests(String playerId) async {
    if (_outgoingBuddyRequests.isEmpty) return;
    try {
      final response = await ref.read(apiClientProvider).get(
            '/friends',
            options: Options(headers: {'X-Player-ID': playerId}),
          );
      final entries = response.data is Map ? response.data['entries'] : null;
      if (!mounted || entries is! List) return;

      final currentOutgoing = <String, String>{};
      for (final entry in entries.whereType<Map>()) {
        if (entry['direction']?.toString() != 'OUTGOING') continue;
        final id = entry['playerId']?.toString();
        final status = entry['status']?.toString();
        if (id != null && id.isNotEmpty && status != null) {
          currentOutgoing[id] = status;
        }
      }

      for (final request in _outgoingBuddyRequests.entries.toList()) {
        if (request.value != 'PENDING') continue;
        final status = currentOutgoing[request.key];
        if (status == 'ACCEPTED') {
          _outgoingBuddyRequests.remove(request.key);
        } else if (status == null) {
          _outgoingBuddyRequests.remove(request.key);
          final player = _onlineGameNotifier?.currentState.players
              .where((candidate) => candidate.id == request.key)
              .firstOrNull;
          _showVoiceCallMessage(
            'Your buddy request to ${player?.name ?? 'Player'} was declined.',
          );
        }
      }
    } catch (error) {
      debugPrint('Could not check outgoing buddy requests: $error');
    }
  }

  Future<void> _showNextIncomingBuddyRequest() async {
    final gameNotifier = _onlineGameNotifier;
    if (!mounted ||
        _buddyRequestDialogShowing ||
        _pendingBuddyRequests.isEmpty ||
        gameNotifier == null ||
        gameNotifier.currentState.isGameOver ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final request = _pendingBuddyRequests.removeAt(0);
    _buddyRequestDialogShowing = true;
    bool? accepted;
    try {
      accepted = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => IncomingBuddyRequestDialog(request: request),
      );
    } finally {
      _buddyRequestDialogShowing = false;
    }
    if (!mounted) return;
    if (accepted == true) {
      final name = request['displayName']?.toString() ?? 'Player';
      TopNotice.show(context, 'You and $name are buddies now.');
    }
    _showNextIncomingBuddyRequest();
  }

  Future<void> _recordDailyGoalEvents(
    GameState gameState,
    GameNotifier gameNotifier,
  ) async {
    final user = ref.read(authControllerProvider).user;
    final gameId = gameNotifier.currentGameId;
    if (user == null ||
        gameId.isEmpty ||
        !_reportedDailyGoalGameIds.add(gameId)) {
      return;
    }
    final events = <String>[
      gameNotifier.isOnlineMode ? 'ONLINE_GAME_COMPLETED' : 'GAME_COMPLETED',
    ];
    if (gameState.winnerIds.contains(user.id)) events.add('GAME_WON');
    final dio = ref.read(apiClientProvider);
    for (final eventType in events) {
      try {
        await dio.post(
          '/daily-goals/events',
          data: {
            'eventId': '${gameId}_${user.id}_$eventType',
            'eventType': eventType,
            'gameId': gameId,
          },
          options: Options(headers: {'X-Player-ID': user.id}),
        );
      } catch (error) {
        debugPrint('Daily goal progress could not be saved: $error');
      }
    }
  }

  Future<void> _showFirstKillResultDialog(GameState gameState) async {
    if (_firstKillResultDialogShowing || !mounted) return;
    _firstKillResultDialogShowing = true;
    final gameNotifier = ref.read(gameControllerProvider.notifier);
    final localPlayerId =
        gameNotifier.onlineLocalPlayerId ?? gameState.localPlayerId;
    final didLocalPlayerWin =
        localPlayerId != null && gameState.winnerIds.contains(localPlayerId);
    final winner = gameState.players
        .where((player) => gameState.winnerIds.contains(player.id))
        .firstOrNull;
    final message = didLocalPlayerWin
        ? 'Congratulations! You captured a pawn and won the game.'
        : localPlayerId != null
            ? 'Your opponent captured a pawn first. You lost the game.'
            : '${winner?.name ?? 'A player'} captured a pawn and won the game.';

    _playGameResultSound(gameState);
    bool? confirmed;
    try {
      confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => PopScope(
          canPop: false,
          child: AlertDialog(
            backgroundColor: AppColors.bgNavy,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: const BorderSide(color: AppColors.gold, width: 1.5),
            ),
            title: Text(
              didLocalPlayerWin ? 'YOU WON!' : 'GAME OVER',
              style: const TextStyle(
                color: AppColors.gold,
                fontWeight: FontWeight.w800,
              ),
            ),
            content: Text(
              message,
              style: const TextStyle(color: Colors.white, height: 1.4),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text(
                  'OK',
                  style: TextStyle(
                    color: AppColors.gold,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    } finally {
      _firstKillResultDialogShowing = false;
    }

    if (confirmed == true && mounted) _showGameOverAd();
  }

  void _showGameOverAd() {
    if (_hasTriggeredGameOverAd || !mounted) return;
    _hasTriggeredGameOverAd = true;
    Future.microtask(() async {
      final interstitialAdService = ref.read(interstitialAdServiceProvider);
      await interstitialAdService.showInterstitialAd(
        onAdClosed: () {
          if (mounted) {
            _playGameResultSound(ref.read(gameControllerProvider));
            setState(() {
              _readyToShowVictoryDialog = true;
            });
          }
        },
      );
    });
  }

  void _playGameResultSound(GameState gameState) {
    if (_hasPlayedGameResultSound) return;
    _hasPlayedGameResultSound = true;
    final localPlayerId = ref
            .read(gameControllerProvider.notifier)
            .onlineLocalPlayerId ??
        gameState.localPlayerId;
    final localPlayerWon = localPlayerId == null ||
        gameState.winnerIds.contains(localPlayerId);
    ref.read(gameAudioServiceProvider).playEffect(
          localPlayerWon ? 'audio/game-win.wav' : 'audio/game-loss.wav',
        );
  }

  Future<void> _refreshWalletAfterWin() async {
    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (!mounted) return;
    await ref.read(authControllerProvider.notifier).refreshWalletFromBackend();
  }

  @override
  Widget build(BuildContext context) {
    final gameState = ref.watch(gameControllerProvider);
    final audioService = ref.watch(gameAudioServiceProvider);
    final gameNotifier = ref.read(gameControllerProvider.notifier);
    final voiceCallService = ref.watch(voiceCallServiceProvider);
    final voiceCall = voiceCallService.call;
    final botCount = gameState.players.where((player) => player.isBot).length;
    final isVsComputer =
        botCount > 0 && botCount == gameState.players.length - 1;
    final isTwoPlayerMode = gameState.players.length == 2;
    final isLocalTwoPlayerMode = !gameNotifier.isOnlineMode &&
        isTwoPlayerMode &&
        gameState.players.every((player) => !player.isBot);
    final localPlayerId = gameNotifier.onlineLocalPlayerId;
    final boardPositioning = PlayerBoardPositioning.forGame(
      gameState,
      localPlayerId: localPlayerId,
    );
    final twoPlayerDisplayOrder = boardPositioning.twoPlayerOrder;
    final boardQuarterTurns = boardPositioning.quarterTurns;
    final topLeftPlayer = boardPositioning.playerAtCorner(0);
    final topRightPlayer = boardPositioning.playerAtCorner(1);
    final bottomRightPlayer = boardPositioning.playerAtCorner(2);
    final bottomLeftPlayer = boardPositioning.playerAtCorner(3);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _confirmExitDialog(context);
      },
      child: Scaffold(
        backgroundColor: AppColors.bgDark,
        body: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment(0.82, -0.72),
                        radius: 1.35,
                        colors: [
                          Color(0xFF183D73),
                          Color(0xFF101B38),
                          AppColors.bgDark,
                        ],
                        stops: [0, 0.48, 1],
                      ),
                    ),
                  ),
                ),
              ),
              Column(
                children: [
                  if (!gameState.isGameOver)
                    BannerAdWidget(
                      consentService: ref.read(adMobConsentServiceProvider),
                    ),

                  if (!gameState.isGameOver) const SizedBox(height: 10),

                  if (!isTwoPlayerMode && !gameState.isGameOver)
                    _buildBackButtonRow(
                      context,
                      audioService,
                      showStopDiceTimer:
                          isVsComputer || gameNotifier.isOnlineMode,
                      diceTimerStopped: gameState.turnTimerDisabled,
                      onStopDiceTimer: _onStopDiceTimerPressed,
                      showPlayFastAlert:
                          gameNotifier.isOnlineMode && !gameState.isGameOver,
                      onPlayFastAlert: _openBellAlertTargetPicker,
                      showCallOptions: gameNotifier.isOnlineMode,
                      onVoiceCallPressed: () => _chooseVoiceCallTarget(
                        gameState.players,
                        gameNotifier,
                      ),
                      onVideoCallPressed: () => _chooseVoiceCallTarget(
                        gameState.players,
                        gameNotifier,
                        withVideo: true,
                      ),
                    ),

                  if (!isTwoPlayerMode)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 3,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          if (topLeftPlayer != null &&
                              !topLeftPlayer.isEliminated)
                            _chatAttachedToPlayerCard(
                              playerId: topLeftPlayer.id,
                              indicatorsAboveCard: true,
                              onBuddyRequest:
                                  _buddyRequestFor(topLeftPlayer.id),
                              card: PlayerInfoCard(
                                player: topLeftPlayer,
                                gameState: gameState,
                                isCurrentTurn: gameState.currentPlayer.id ==
                                    topLeftPlayer.id,
                                onRoll: () => gameNotifier.rollDice(),
                                compact: true,
                                onBuddyRequest:
                                    _buddyRequestFor(topLeftPlayer.id),
                                buddyRequestTutorialKey:
                                    _buddyTutorialKeyFor(topLeftPlayer.id),
                              ),
                            ),
                          if (topRightPlayer != null &&
                              !topRightPlayer.isEliminated)
                            _chatAttachedToPlayerCard(
                              playerId: topRightPlayer.id,
                              indicatorsAboveCard: true,
                              onBuddyRequest:
                                  _buddyRequestFor(topRightPlayer.id),
                              card: PlayerInfoCard(
                                player: topRightPlayer,
                                gameState: gameState,
                                isCurrentTurn: gameState.currentPlayer.id ==
                                    topRightPlayer.id,
                                onRoll: () => gameNotifier.rollDice(),
                                compact: true,
                                onBuddyRequest:
                                    _buddyRequestFor(topRightPlayer.id),
                                buddyRequestTutorialKey:
                                    _buddyTutorialKeyFor(topRightPlayer.id),
                              ),
                            ),
                        ],
                      ),
                    ),

                  if (isTwoPlayerMode && !gameState.isGameOver)
                    _buildBackButtonRow(
                      context,
                      audioService,
                      showStopDiceTimer:
                          isVsComputer || gameNotifier.isOnlineMode,
                      diceTimerStopped: gameState.turnTimerDisabled,
                      onStopDiceTimer: _onStopDiceTimerPressed,
                      showPlayFastAlert:
                          gameNotifier.isOnlineMode && !gameState.isGameOver,
                      onPlayFastAlert: _openBellAlertTargetPicker,
                      showCallOptions: gameNotifier.isOnlineMode,
                      onVoiceCallPressed: () => _chooseVoiceCallTarget(
                        gameState.players,
                        gameNotifier,
                      ),
                      onVideoCallPressed: () => _chooseVoiceCallTarget(
                        gameState.players,
                        gameNotifier,
                        withVideo: true,
                      ),
                    ),

                  // Main Interactive Ludo Board
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final boardSize = math.min(
                          constraints.maxWidth,
                          constraints.maxHeight,
                        );
                        if (!boardSize.isFinite || boardSize <= 0) {
                          return const SizedBox.shrink();
                        }
                        return Center(
                          child: SizedBox.square(
                            dimension: boardSize,
                            child: RotatedBox(
                              quarterTurns: boardQuarterTurns,
                              child: LudoBoardWidget(
                                gameState: gameState,
                                onPawnTap: (pawn) =>
                                    gameNotifier.movePawn(pawn),
                                orientationQuarterTurns: boardQuarterTurns,
                                compactFrame: !isTwoPlayerMode,
                                alertedPlayerColor: _bellAlertedPlayerColor,
                                existingBuddyOrRequestPlayerIds:
                                    _existingBuddyOrRequestPlayerIds,
                                actionHomeKeys: _actionHomeKeys,
                                onBuddyRequestTap: gameNotifier.isOnlineMode
                                    ? _sendBuddyRequest
                                    : null,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),

                  // Bottom Player Info Cards Row
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 3,
                    ),
                    child: isTwoPlayerMode
                        ? Row(
                            children: [
                              Expanded(
                                child: _chatAttachedToPlayerCard(
                                  playerId: twoPlayerDisplayOrder[0].id,
                                  showChatButton: true,
                                  onBuddyRequest: _buddyRequestFor(
                                      twoPlayerDisplayOrder[0].id),
                                  card: PlayerInfoCard(
                                    player: twoPlayerDisplayOrder[0],
                                    gameState: gameState,
                                    isCurrentTurn: gameState.currentPlayer.id ==
                                        twoPlayerDisplayOrder[0].id,
                                    onRoll: () => gameNotifier.rollDice(),
                                    twoPlayerLayout: true,
                                    showPlayerDot: isLocalTwoPlayerMode,
                                    showRollArrow: gameState.turnPhase ==
                                            GameTurnPhase.rollDice &&
                                        gameState.isTurnActiveForPlayer(
                                            twoPlayerDisplayOrder[0].id),
                                    rollArrowColor: gameNotifier.isOnlineMode &&
                                            twoPlayerDisplayOrder[0].id !=
                                                localPlayerId
                                        ? Colors.white
                                        : const Color(0xFF35F26B),
                                    rollArrowPointsUp: false,
                                    onBuddyRequest: _buddyRequestFor(
                                        twoPlayerDisplayOrder[0].id),
                                    buddyRequestTutorialKey:
                                        _buddyTutorialKeyFor(
                                            twoPlayerDisplayOrder[0].id),
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                ),
                                child: SharedDiceButton(
                                  gameState: gameState,
                                  onRoll: () => gameNotifier.rollDice(),
                                ),
                              ),
                              Expanded(
                                child: _chatAttachedToPlayerCard(
                                  playerId: twoPlayerDisplayOrder[1].id,
                                  onBuddyRequest: _buddyRequestFor(
                                    twoPlayerDisplayOrder[1].id,
                                  ),
                                  card: PlayerInfoCard(
                                    player: twoPlayerDisplayOrder[1],
                                    gameState: gameState,
                                    isCurrentTurn: gameState.currentPlayer.id ==
                                        twoPlayerDisplayOrder[1].id,
                                    onRoll: () => gameNotifier.rollDice(),
                                    twoPlayerLayout: true,
                                    showPlayerDot: isLocalTwoPlayerMode,
                                    showRollArrow: gameState.turnPhase ==
                                            GameTurnPhase.rollDice &&
                                        gameState.isTurnActiveForPlayer(
                                          twoPlayerDisplayOrder[1].id,
                                        ),
                                    rollArrowColor: gameNotifier.isOnlineMode &&
                                            twoPlayerDisplayOrder[1].id !=
                                                localPlayerId
                                        ? Colors.white
                                        : const Color(0xFF35F26B),
                                    onBuddyRequest: _buddyRequestFor(
                                      twoPlayerDisplayOrder[1].id,
                                    ),
                                    buddyRequestTutorialKey:
                                        _buddyTutorialKeyFor(
                                      twoPlayerDisplayOrder[1].id,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          )
                        : Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              if (bottomLeftPlayer != null)
                                if (!bottomLeftPlayer.isEliminated)
                                  _chatAttachedToPlayerCard(
                                    playerId: bottomLeftPlayer.id,
                                    showChatButton: true,
                                    indicatorsAboveCard: true,
                                    onBuddyRequest:
                                        _buddyRequestFor(bottomLeftPlayer.id),
                                    card: PlayerInfoCard(
                                      player: bottomLeftPlayer,
                                      gameState: gameState,
                                      isCurrentTurn:
                                          gameState.currentPlayer.id ==
                                              bottomLeftPlayer.id,
                                      onRoll: () => gameNotifier.rollDice(),
                                      compact: true,
                                      onBuddyRequest:
                                          _buddyRequestFor(bottomLeftPlayer.id),
                                      buddyRequestTutorialKey:
                                          _buddyTutorialKeyFor(
                                              bottomLeftPlayer.id),
                                    ),
                                  ),
                              if (bottomRightPlayer != null)
                                if (!bottomRightPlayer.isEliminated)
                                  _chatAttachedToPlayerCard(
                                    playerId: bottomRightPlayer.id,
                                    indicatorsAboveCard: true,
                                    onBuddyRequest:
                                        _buddyRequestFor(bottomRightPlayer.id),
                                    card: PlayerInfoCard(
                                      player: bottomRightPlayer,
                                      gameState: gameState,
                                      isCurrentTurn:
                                          gameState.currentPlayer.id ==
                                              bottomRightPlayer.id,
                                      onRoll: () => gameNotifier.rollDice(),
                                      compact: true,
                                      onBuddyRequest: _buddyRequestFor(
                                          bottomRightPlayer.id),
                                      buddyRequestTutorialKey:
                                          _buddyTutorialKeyFor(
                                              bottomRightPlayer.id),
                                    ),
                                  ),
                            ],
                          ),
                  ),

                  const SizedBox(height: 4),
                ],
              ),

              if (voiceCall != null && voiceCallService.isCallUiMinimized)
                Positioned(
                  right: 10,
                  bottom: 78,
                  child: MinimizedVoiceCallChip(
                    voiceCallService: voiceCallService,
                    onRestore: voiceCallService.restoreCallUi,
                  ),
                ),

              // Victory Dialog (Shows ONLY after the Fullscreen Interstitial Ad completes and is dismissed)
              if (gameState.isGameOver && _readyToShowVictoryDialog)
                Positioned.fill(
                  child: Stack(
                    children: [
                      const ModalBarrier(
                        dismissible: false,
                        color: Color(0x99000000),
                      ),
                      VictoryDialog(
                        gameState: gameState,
                        localPlayerId: gameNotifier.onlineLocalPlayerId ??
                            gameState.localPlayerId,
                        replayPending: _rematchPending,
                        replayPendingLabel: _rematchPlayerCount > 0
                            ? 'WAITING ($_rematchAcceptedCount/$_rematchPlayerCount)'
                            : 'WAITING FOR PLAYERS',
                        onPlayAgain: () {
                          if (gameNotifier.isOnlineMode) {
                            if (_rematchPending) return;
                            setState(() {
                              _rematchPending = true;
                              _rematchAcceptedCount = 1;
                              _rematchPlayerCount = gameState.players.length;
                            });
                            final sent = ref
                                .read(webSocketServiceProvider)
                                .requestRematch();
                            if (!sent) {
                              setState(() => _rematchPending = false);
                              TopNotice.show(
                                context,
                                'The game server is disconnected. Reconnect and try again.',
                              );
                            }
                            return;
                          }
                          setState(() {
                            _hasTriggeredGameOverAd = false;
                            _readyToShowVictoryDialog = false;
                          });
                          gameNotifier.replayCurrentGame();
                        },
                        onExitToLobby: () => unawaited(gameNotifier.isOnlineMode
                            ? _leaveOnlineGame()
                            : _returnHomeToLobby()),
                      ),
                    ],
                  ),
                ),

              if (_gameTutorialShowing && _gameTutorialSteps.isNotEmpty)
                Positioned.fill(
                  child: _GameControlTutorialOverlay(
                    step: _gameTutorialSteps[_gameTutorialStepIndex],
                    stepNumber: _gameTutorialStepIndex + 1,
                    stepCount: _gameTutorialSteps.length,
                    onPrevious: _gameTutorialStepIndex == 0
                        ? null
                        : () => setState(() => _gameTutorialStepIndex--),
                    onNext: () {
                      if (_gameTutorialStepIndex + 1 >=
                          _gameTutorialSteps.length) {
                        unawaited(_finishGameControlTutorial());
                      } else {
                        setState(() => _gameTutorialStepIndex++);
                      }
                    },
                    onSkip: () => unawaited(_finishGameControlTutorial()),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showGameControlTutorialIfNeeded() async {
    final gameNotifier = ref.read(gameControllerProvider.notifier);
    final isOnlineTwoPlayer = gameNotifier.isOnlineMode &&
        gameNotifier.currentState.players.length == 2;
    final storage = ref.read(secureStorageServiceProvider);
    final alreadyCompleted = isOnlineTwoPlayer
        ? await storage.hasCompletedOnlineTwoPlayerControlTutorial()
        : await storage.hasCompletedGameControlTutorial();
    if (alreadyCompleted || !mounted) return;
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;

    final allSteps = <_GameControlTutorialStep>[
      _GameControlTutorialStep(
        _tutorialBackKey,
        'Return to the game lobby and end the current game.',
      ),
      _GameControlTutorialStep(
        _tutorialMuteMusicKey,
        'Mute background music.',
      ),
      _GameControlTutorialStep(
        _tutorialVolumeKey,
        'Adjust the volume to your liking.',
      ),
      _GameControlTutorialStep(
        _tutorialTimerKey,
        "Ask player's permission to stop the dice timer for a chat friendly Ludo game.",
      ),
      _GameControlTutorialStep(
        _tutorialPlayFastKey,
        'Buzz another player to play fast.',
      ),
      _GameControlTutorialStep(
        _tutorialGameMusicKey,
        'Select suitable background music.',
      ),
      _GameControlTutorialStep(
        _tutorialSoundEffectsKey,
        'Mute all game sounds.',
      ),
      _GameControlTutorialStep(
        _tutorialChatKey,
        'Connect with friends through text, voice, or video chat!',
      ),
      _GameControlTutorialStep(_tutorialEmojiKey, 'React with an emoji.'),
      _GameControlTutorialStep(
        _tutorialBuddyKey,
        'Send a friend request to connect.',
      ),
    ];
    final availableSteps = isOnlineTwoPlayer
        ? allSteps
        : allSteps.where((step) => step.target.currentContext != null).toList();
    if (availableSteps.isEmpty) return;
    setState(() {
      _gameTutorialSteps = availableSteps;
      _gameTutorialStepIndex = 0;
      _gameTutorialShowing = true;
    });
  }

  Future<void> _finishGameControlTutorial() async {
    if (!_gameTutorialShowing) return;
    try {
      final gameNotifier = ref.read(gameControllerProvider.notifier);
      final storage = ref.read(secureStorageServiceProvider);
      if (gameNotifier.isOnlineMode &&
          gameNotifier.currentState.players.length == 2) {
        await storage.markOnlineTwoPlayerControlTutorialCompleted();
      } else {
        await storage.markGameControlTutorialCompleted();
      }
    } catch (error) {
      debugPrint('Could not save game tutorial status: $error');
    }
    if (!mounted) return;
    setState(() {
      _gameTutorialShowing = false;
      _gameTutorialSteps = const [];
      _gameTutorialStepIndex = 0;
    });
  }

  Widget _buildBackButtonRow(
    BuildContext context,
    GameAudioService audioService, {
    required bool showStopDiceTimer,
    required bool diceTimerStopped,
    required VoidCallback onStopDiceTimer,
    required bool showPlayFastAlert,
    required VoidCallback onPlayFastAlert,
    required bool showCallOptions,
    required VoidCallback onVoiceCallPressed,
    required VoidCallback onVideoCallPressed,
  }) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 2),
        child: SizedBox(
          height: 44,
          child: Row(
            children: [
              _CompactBackButton(
                key: _tutorialBackKey,
                onPressed: () => _confirmExitDialog(context),
              ),
              const Spacer(),
              _buildAudioButtons(
                context,
                audioService,
                showStopDiceTimer: showStopDiceTimer,
                diceTimerStopped: diceTimerStopped,
                onStopDiceTimer: onStopDiceTimer,
                showPlayFastAlert: showPlayFastAlert,
                onPlayFastAlert: onPlayFastAlert,
                showCallOptions: showCallOptions,
                onVoiceCallPressed: onVoiceCallPressed,
                onVideoCallPressed: onVideoCallPressed,
              ),
            ],
          ),
        ),
      );

  Widget _buildAudioButtons(
    BuildContext context,
    GameAudioService audioService, {
    required bool showStopDiceTimer,
    required bool diceTimerStopped,
    required VoidCallback onStopDiceTimer,
    required bool showPlayFastAlert,
    required VoidCallback onPlayFastAlert,
    required bool showCallOptions,
    required VoidCallback onVoiceCallPressed,
    required VoidCallback onVideoCallPressed,
  }) =>
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _FloatingAudioButton(
            key: _tutorialMuteMusicKey,
            tooltip: audioService.musicEnabled ? 'Mute music' : 'Enable music',
            icon: audioService.musicEnabled
                ? Icons.music_note_rounded
                : Icons.music_off_rounded,
            size: showCallOptions ? 34 : 40,
            isEnabled: audioService.musicEnabled,
            onPressed: () => audioService.setMusicEnabled(
              !audioService.musicEnabled,
            ),
          ),
          const SizedBox(width: 4),
          _FloatingAudioButton(
            key: _tutorialVolumeKey,
            tooltip: 'Music volume',
            icon: Icons.volume_up_rounded,
            iconAsset: 'assets/images/sound-control.webp',
            size: showCallOptions ? 34 : 40,
            isEnabled: true,
            onPressed: () =>
                unawaited(MusicVolumeSheet.show(context, audioService)),
          ),
          if (showStopDiceTimer) ...[
            const SizedBox(width: 4),
            _FloatingAudioButton(
              key: _tutorialTimerKey,
              tooltip: diceTimerStopped
                  ? 'Dice timer turned off'
                  : 'Turn off dice timer',
              icon: const IconData(0xe074, fontFamily: 'MaterialIcons'),
              iconColor: AppColors.gold,
              size: showCallOptions ? 34 : 40,
              isEnabled: !diceTimerStopped,
              onPressed: onStopDiceTimer,
            ),
          ],
          if (showPlayFastAlert) ...[
            const SizedBox(width: 4),
            _FloatingAudioButton(
              key: _tutorialPlayFastKey,
              tooltip: 'Play fast alert',
              icon: const IconData(0xe749, fontFamily: 'MaterialIcons'),
              size: showCallOptions ? 34 : 40,
              isEnabled: true,
              onPressed: onPlayFastAlert,
            ),
          ],
          const SizedBox(width: 4),
          _FloatingAudioButton(
            key: _tutorialGameMusicKey,
            tooltip: 'Gameplay music: ${audioService.gameMusicTrack.label}',
            icon: Icons.queue_music_rounded,
            size: showCallOptions ? 34 : 40,
            isEnabled: true,
            onPressed: () => _chooseGameMusic(context, audioService),
          ),
          const SizedBox(width: 4),
          _FloatingAudioButton(
            key: _tutorialSoundEffectsKey,
            tooltip: audioService.effectsEnabled
                ? 'Mute sound effects'
                : 'Enable sound effects',
            icon: audioService.effectsEnabled
                ? Icons.volume_up_rounded
                : Icons.volume_off_rounded,
            size: showCallOptions ? 34 : 40,
            isEnabled: audioService.effectsEnabled,
            onPressed: () => audioService.setEffectsEnabled(
              !audioService.effectsEnabled,
            ),
          ),
          if (showCallOptions) ...[
            const SizedBox(width: 2),
            _FloatingAudioButton(
              tooltip: 'Voice call a player',
              icon: addIcCallSharp,
              size: 34,
              isEnabled: true,
              onPressed: onVoiceCallPressed,
            ),
            const SizedBox(width: 2),
            _FloatingAudioButton(
              tooltip: 'Video call a buddy',
              icon: Icons.videocam_rounded,
              iconAsset: 'assets/images/video-call.webp',
              size: 34,
              isEnabled: true,
              onPressed: onVideoCallPressed,
            ),
          ],
        ],
      );

  Future<void> _chooseGameMusic(
    BuildContext context,
    GameAudioService audioService,
  ) async {
    final selectedTrack = await showModalBottomSheet<GameMusicTrack>(
      context: context,
      backgroundColor: const Color(0xFF102447),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.8,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'GAMEPLAY MUSIC',
                    style: GoogleFonts.poppins(
                      color: AppColors.gold,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                    ),
                  ),
                ),
              ),
              Flexible(
                fit: FlexFit.loose,
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: GameMusicTrack.values.length,
                  itemBuilder: (context, index) {
                    final track = GameMusicTrack.values[index];
                    return ListTile(
                      leading: Icon(
                        track == audioService.gameMusicTrack
                            ? Icons.radio_button_checked_rounded
                            : Icons.radio_button_off_rounded,
                        color: track == audioService.gameMusicTrack
                            ? AppColors.gold
                            : Colors.white54,
                      ),
                      title: Text(
                        track.label,
                        style: GoogleFonts.poppins(color: Colors.white),
                      ),
                      trailing: track == audioService.gameMusicTrack
                          ? const Icon(Icons.check_rounded,
                              color: AppColors.gold)
                          : null,
                      onTap: () => Navigator.of(sheetContext).pop(track),
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
    if (selectedTrack != null) {
      await audioService.setGameMusicTrack(selectedTrack);
    }
  }

  Widget _chatAttachedToPlayerCard({
    required Widget card,
    required String playerId,
    bool showChatButton = false,
    bool indicatorsAboveCard = false,
    bool showTurnArrow = true,
    VoidCallback? onBuddyRequest,
  }) {
    final gameNotifier = ref.read(gameControllerProvider.notifier);
    if (gameNotifier.currentState.isGameOver) {
      return card;
    }

    final isTyping = _typingPlayerId == playerId;
    final hasRecentMessage = _latestChatMessage?.playerId == playerId;
    final isOnlineMode = gameNotifier.isOnlineMode;
    if (gameNotifier.currentState.players.length == 4) {
      final gameState = gameNotifier.currentState;
      final isTurnActive = showTurnArrow &&
          gameState.turnPhase == GameTurnPhase.rollDice &&
          gameState.isTurnActiveForPlayer(playerId);
      final indicatorWidth = math.min(
        210.0,
        (MediaQuery.sizeOf(context).width - 32) / 2,
      );
      final playerCard = KeyedSubtree(
        key: _playerCardKeys.putIfAbsent(
          playerId,
          () => GlobalKey(debugLabel: 'player-card-$playerId'),
        ),
        child: onBuddyRequest == null
            ? card
            : Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (_) => onBuddyRequest(),
                child: card,
              ),
      );
      final indicators = SizedBox(
        width: indicatorWidth,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 44,
                  child: isTurnActive
                      ? _TurnRollArrow(
                          pointsDown: indicatorsAboveCard,
                          color: isOnlineMode &&
                                  playerId != gameNotifier.onlineLocalPlayerId
                              ? Colors.white
                              : const Color(0xFF35F26B),
                        )
                      : null,
                ),
                if (isOnlineMode &&
                    showChatButton &&
                    gameNotifier.onlineLocalPlayerId != null)
                  KeyedSubtree(
                    key: _tutorialChatKey,
                    child: OnlineChatButton(
                      compact: true,
                      onPressed: () => _openOnlineChat(context),
                    ),
                  ),
                if (isOnlineMode && isTyping)
                  const OnlineChatTypingIndicator(compact: true)
                else
                  const Spacer(),
                if (isOnlineMode &&
                    playerId != gameNotifier.onlineLocalPlayerId)
                  _emojiReactionButton(playerId),
              ],
            ),
            if (isOnlineMode && hasRecentMessage)
              IgnorePointer(
                child: OnlineChatMessageBubble(
                  text: _latestChatMessage!.text,
                  compact: true,
                ),
              ),
          ],
        ),
      );

      return Column(
        mainAxisSize: MainAxisSize.min,
        children: indicatorsAboveCard
            ? [indicators, playerCard]
            : [playerCard, indicators],
      );
    }

    if (!isOnlineMode) return card;

    if (gameNotifier.currentState.players.length == 2) {
      final localPlayerId = gameNotifier.onlineLocalPlayerId;
      final playerCard = KeyedSubtree(
        key: _playerCardKeys.putIfAbsent(
          playerId,
          () => GlobalKey(debugLabel: 'player-card-$playerId'),
        ),
        child: onBuddyRequest == null
            ? card
            : Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (_) => onBuddyRequest(),
                child: card,
              ),
      );
      final showOpponentTyping = _typingPlayerId != null &&
          _typingPlayerId != localPlayerId &&
          showChatButton;
      final showRecentChat = _latestChatMessage != null && showChatButton;
      final controls = ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 46),
        child: Row(
          mainAxisAlignment:
              showChatButton ? MainAxisAlignment.start : MainAxisAlignment.end,
          children: [
            if (showChatButton && localPlayerId != null) ...[
              KeyedSubtree(
                key: _tutorialChatKey,
                child: OnlineChatButton(
                  compact: true,
                  onPressed: () => _openOnlineChat(context),
                ),
              ),
              if (showOpponentTyping) ...[
                const SizedBox(width: 4),
                const OnlineChatTypingIndicator(compact: true),
              ],
            ],
            if (!showChatButton && playerId != localPlayerId)
              _emojiReactionButton(playerId),
          ],
        ),
      );

      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          controls,
          if (showRecentChat)
            IgnorePointer(
              child: OnlineChatMessageBubble(
                text: _latestChatMessage!.text,
                compact: true,
              ),
            ),
          playerCard,
        ],
      );
    }

    final playerCard = Stack(
      clipBehavior: Clip.none,
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              key: _playerCardKeys.putIfAbsent(
                playerId,
                () => GlobalKey(debugLabel: 'player-card-$playerId'),
              ),
              clipBehavior: Clip.none,
              children: [
                if (onBuddyRequest == null)
                  card
                else
                  Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: (_) => onBuddyRequest(),
                    child: card,
                  ),
              ],
            ),
          ],
        ),
        if (showChatButton && gameNotifier.onlineLocalPlayerId != null)
          Positioned(
            left: 0,
            bottom: 0,
            child: KeyedSubtree(
              key: _tutorialChatKey,
              child: OnlineChatButton(
                compact: true,
                onPressed: () => _openOnlineChat(context),
              ),
            ),
          ),
        if (isTyping)
          const Positioned(
            left: 0,
            bottom: -8,
            child: OnlineChatTypingIndicator(compact: true),
          )
        else if (hasRecentMessage)
          Positioned(
            left: showChatButton ? 52 : 0,
            right: 0,
            bottom: -14,
            child: IgnorePointer(
              child: OnlineChatMessageBubble(
                text: _latestChatMessage!.text,
                compact: true,
              ),
            ),
          ),
        if (playerId != gameNotifier.onlineLocalPlayerId)
          Positioned(
            bottom: 0,
            right: 0,
            child: Material(
              color: const Color(0xFF073D22),
              shape: const CircleBorder(),
              child: InkWell(
                onTap: () => _openEmojiPicker(playerId),
                customBorder: const CircleBorder(),
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: const Color(0xFF35F26B),
                      width: 2.5,
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0xAA24EA59),
                        blurRadius: 12,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.emoji_emotions_rounded,
                    color: Color(0xFF49F478),
                    size: 27,
                  ),
                ),
              ),
            ),
          ),
      ],
    );

    return playerCard;
  }

  Widget _emojiReactionButton(String playerId) => KeyedSubtree(
        key: playerId == _firstOnlineOpponentPlayerId()
            ? _tutorialEmojiKey
            : null,
        child: Material(
          color: const Color(0xFF073D22),
          shape: const CircleBorder(),
          child: InkWell(
            onTap: () => _openEmojiPicker(playerId),
            customBorder: const CircleBorder(),
            child: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: const Color(0xFF35F26B),
                  width: 2.5,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0xAA24EA59),
                    blurRadius: 12,
                    spreadRadius: 1,
                  ),
                ],
              ),
              child: const Icon(
                Icons.emoji_emotions_rounded,
                color: Color(0xFF49F478),
                size: 27,
              ),
            ),
          ),
        ),
      );

  VoidCallback? _buddyRequestFor(String playerId) {
    final gameNotifier = ref.read(gameControllerProvider.notifier);
    if (!gameNotifier.isOnlineMode ||
        playerId == gameNotifier.onlineLocalPlayerId ||
        gameNotifier.currentState.players
                .where((player) => player.id == playerId)
                .firstOrNull
                ?.isBot ==
            true) {
      return null;
    }
    return () => unawaited(_sendBuddyRequest(playerId));
  }

  String? _firstOnlineOpponentPlayerId() {
    final gameNotifier = ref.read(gameControllerProvider.notifier);
    final localPlayerId = gameNotifier.onlineLocalPlayerId;
    if (!gameNotifier.isOnlineMode || localPlayerId == null) return null;
    return gameNotifier.currentState.players
        .where((player) => player.id != localPlayerId)
        .firstOrNull
        ?.id;
  }

  Key? _buddyTutorialKeyFor(String playerId) =>
      playerId == _firstOnlineOpponentPlayerId() ? _tutorialBuddyKey : null;

  Future<void> _openEmojiPicker(String targetPlayerId) async {
    final emoji = await EmojiPickerDialog.show(context);
    if (emoji == null || !mounted) return;
    final localPlayerId = _onlineGameNotifier?.onlineLocalPlayerId;
    if (localPlayerId == null) return;
    if (ActionEmoji.fromWireValue(emoji) != null) {
      final now = DateTime.now();
      final lastSent = _lastActionEmojiSentAt;
      if (lastSent != null &&
          now.difference(lastSent) < const Duration(seconds: 30)) {
        final waitSeconds = 30 - now.difference(lastSent).inSeconds;
        TopNotice.show(
          context,
          'You can send another action emoji in $waitSeconds seconds.',
        );
        return;
      }
      _lastActionEmojiSentAt = now;
    }
    ref.read(webSocketServiceProvider).sendEmojiReaction(
          emoji: emoji,
          targetPlayerId: targetPlayerId,
        );
  }

  void _playEmojiReaction(String fromPlayerId, String toPlayerId, String emoji) {
    final action = ActionEmoji.fromWireValue(emoji);
    if (action == null) {
      _playEmojiFlight(fromPlayerId, toPlayerId, emoji);
      return;
    }
    ref.read(gameAudioServiceProvider).playEffect(
          'audio/action/${action.soundAsset}',
        );
    _playActionEmojiFlight(fromPlayerId, toPlayerId, action);
  }

  void _playEmojiFlight(String fromPlayerId, String toPlayerId, String emoji) {
    final fromContext = _playerCardKeys[fromPlayerId]?.currentContext;
    final toContext = _playerCardKeys[toPlayerId]?.currentContext;
    if (fromContext == null || toContext == null) return;
    final overlay = Overlay.of(context, rootOverlay: true);
    final overlayBox = overlay.context.findRenderObject() as RenderBox?;
    final fromBox = fromContext.findRenderObject() as RenderBox?;
    final toBox = toContext.findRenderObject() as RenderBox?;
    if (overlayBox == null || fromBox == null || toBox == null) return;

    final start = fromBox.localToGlobal(
      fromBox.size.center(Offset.zero),
      ancestor: overlayBox,
    );
    final end = toBox.localToGlobal(
      toBox.size.center(Offset.zero),
      ancestor: overlayBox,
    );
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => Positioned.fill(
        child: _EmojiFlightAnimation(
          emoji: emoji,
          start: start,
          end: end,
          onComplete: () {
            if (!_emojiFlights.remove(entry)) return;
            entry.remove();
            entry.dispose();
          },
        ),
      ),
    );
    _emojiFlights.add(entry);
    overlay.insert(entry);
  }

  void _playActionEmojiFlight(
    String fromPlayerId,
    String toPlayerId,
    ActionEmoji action,
  ) {
    final players = ref.read(gameControllerProvider).players;
    final fromPlayer =
        players.where((player) => player.id == fromPlayerId).firstOrNull;
    final toPlayer =
        players.where((player) => player.id == toPlayerId).firstOrNull;
    if (fromPlayer == null || toPlayer == null) return;
    final fromContext = _actionHomeKeys[fromPlayer.color]?.currentContext;
    final toContext = _actionHomeKeys[toPlayer.color]?.currentContext;
    if (fromContext == null || toContext == null) return;
    final overlay = Overlay.of(context, rootOverlay: true);
    final overlayBox = overlay.context.findRenderObject() as RenderBox?;
    final fromBox = fromContext.findRenderObject() as RenderBox?;
    final toBox = toContext.findRenderObject() as RenderBox?;
    if (overlayBox == null || fromBox == null || toBox == null) return;
    final start = fromBox.localToGlobal(
      fromBox.size.center(Offset.zero),
      ancestor: overlayBox,
    );
    final end = toBox.localToGlobal(
      toBox.size.center(Offset.zero),
      ancestor: overlayBox,
    );
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => Positioned.fill(
        child: _ActionEmojiFlightAnimation(
          action: action,
          start: start,
          end: end,
          onComplete: () {
            if (!_emojiFlights.remove(entry)) return;
            entry.remove();
            entry.dispose();
          },
        ),
      ),
    );
    _emojiFlights.add(entry);
    overlay.insert(entry);
  }

  void _openOnlineChat(BuildContext context) {
    final gameState = ref.read(gameControllerProvider);
    final gameNotifier = ref.read(gameControllerProvider.notifier);
    final playerId = gameNotifier.onlineLocalPlayerId;
    if (playerId == null || !gameNotifier.isOnlineMode) return;
    OnlineChatSheet.show(
      context,
      messages: _chatMessages,
      localPlayerId: playerId,
      playerNames: {
        for (final player in gameState.players) player.id: player.name
      },
      onSend: ref.read(webSocketServiceProvider).sendChatMessage,
      onTypingChanged: ref.read(webSocketServiceProvider).sendChatTyping,
      onVoiceCallPressed: () =>
          _chooseVoiceCallTarget(gameState.players, gameNotifier),
      onVideoCallPressed: () => _chooseVoiceCallTarget(
        gameState.players,
        gameNotifier,
        withVideo: true,
      ),
    );
  }

  void _onStopDiceTimerPressed() {
    final gameNotifier = ref.read(gameControllerProvider.notifier);
    if (gameNotifier.currentState.turnTimerDisabled) {
      TopNotice.show(context, 'Dice timer is already off for this game.');
      return;
    }
    if (gameNotifier.isOnlineMode) {
      unawaited(_requestDiceTimerStop());
    } else {
      unawaited(_confirmVsComputerDiceTimerStop(gameNotifier));
    }
  }

  Future<void> _confirmVsComputerDiceTimerStop(
    GameNotifier gameNotifier,
  ) async {
    if (gameNotifier.currentState.turnTimerDisabled) return;
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Turn off dice timer'),
        content: const Text(
          'Turn off the automatic dice timer for this game?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      gameNotifier.stopAutomaticRollTimer();
    }
  }

  Future<void> _requestDiceTimerStop() async {
    final gameNotifier = ref.read(gameControllerProvider.notifier);
    if (gameNotifier.currentState.turnTimerDisabled) return;
    if (_stopTimerRequestPending) {
      _showVoiceCallMessage('Waiting for the other players to respond.');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Turn off dice timer?'),
        content: const Text(
          'Ask the other players to approve turning off the dice timer?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    if (confirmed != true ||
        !mounted ||
        gameNotifier.currentState.turnTimerDisabled) {
      return;
    }
    final localPlayerId = gameNotifier.onlineLocalPlayerId;
    final localPlayer = gameNotifier.currentState.players
        .where((player) => player.id == localPlayerId);
    if (localPlayer.isEmpty) return;
    _stopTimerRequestPending = true;
    _stopTimerRequestAcknowledged = false;
    _pendingStopTimerResultMessage = null;
    final sent = ref
        .read(webSocketServiceProvider)
        .requestDiceTimerStop(localPlayer.first.name);
    if (!sent) {
      _stopTimerRequestPending = false;
      _stopTimerRequestTimeoutTimer?.cancel();
      _showVoiceCallMessage(
          'Could not send the dice timer stop request. Reconnecting…');
      return;
    }
    _stopTimerRequestTimeoutTimer?.cancel();
    _stopTimerRequestTimeoutTimer = Timer(const Duration(seconds: 60), () {
      if (!mounted || !_stopTimerRequestPending) return;
      _stopTimerRequestPending = false;
      _stopTimerRequestAcknowledged = false;
      _pendingStopTimerResultMessage = null;
      if (_requesterStopTimerDialogShowing) {
        _requesterStopTimerDialogShowing = false;
        unawaited(Navigator.of(context, rootNavigator: true).maybePop());
      }
      _showVoiceCallMessage('The timer vote expired. You can request again.');
    });
  }

  void _showDiceTimerRequestSentDialog() {
    if (!mounted || !_stopTimerRequestPending) return;
    _stopTimerRequestAcknowledged = true;
    final pendingResult = _pendingStopTimerResultMessage;
    if (pendingResult != null) {
      _stopTimerRequestTimeoutTimer?.cancel();
      _pendingStopTimerResultMessage = null;
      _stopTimerRequestPending = false;
      _showVoiceCallMessage(pendingResult);
      return;
    }
    if (_requesterStopTimerDialogShowing) return;
    _requesterStopTimerDialogShowing = true;
    unawaited(showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Request sent'),
        content: const Text(
          'Waiting for the other players to reach a voting majority.',
        ),
      ),
    ).whenComplete(() => _requesterStopTimerDialogShowing = false));
  }

  void _resolveStopTimerRequest(String message) {
    if (!_stopTimerRequestPending) return;
    if (!_requesterStopTimerDialogShowing) {
      if (!_stopTimerRequestAcknowledged) {
        _pendingStopTimerResultMessage = message;
        return;
      }
      _stopTimerRequestTimeoutTimer?.cancel();
      _stopTimerRequestPending = false;
      _showVoiceCallMessage(message);
      return;
    }

    _stopTimerRequestTimeoutTimer?.cancel();
    _stopTimerRequestPending = false;
    _requesterStopTimerDialogShowing = false;
    unawaited(Navigator.of(context, rootNavigator: true)
        .maybePop()
        .then((_) => _showVoiceCallMessage(message)));
  }

  void _handleDiceTimerVoteUpdate(
    Map<String, dynamic> message,
    GameNotifier gameNotifier,
  ) {
    if (!mounted) return;
    final requestId = message['requestId']?.toString();
    final status = message['status']?.toString();
    final approvals = (message['approveCount'] as num?)?.toInt() ?? 0;
    final denials = (message['denyCount'] as num?)?.toInt() ?? 0;
    final voterCount = (message['voterCount'] as num?)?.toInt() ?? 0;
    if (requestId == null || requestId.isEmpty || status == null) return;

    if (status == 'APPROVED') {
      gameNotifier.disableTurnTimerForFriendlyChat();
      if (message['requesterPlayerId']?.toString() ==
          gameNotifier.onlineLocalPlayerId) {
        _resolveStopTimerRequest(
            'The timer vote passed. The dice timer is off.');
      } else {
        TopNotice.show(
            context, 'The timer vote passed. The dice timer is off.');
      }
      return;
    }
    if (status == 'REJECTED') {
      final result =
          'The timer vote was rejected ($approvals approved, $denials declined).';
      if (message['requesterPlayerId']?.toString() ==
          gameNotifier.onlineLocalPlayerId) {
        _resolveStopTimerRequest(result);
      } else {
        TopNotice.show(context, result);
      }
      return;
    }
    TopNotice.show(
      context,
      'Timer vote: $approvals approved, $denials declined of $voterCount.',
    );
  }

  Future<void> _showIncomingDiceTimerStopRequest(
    Map<String, dynamic> message,
    GameNotifier gameNotifier,
  ) async {
    if (!mounted || _stopTimerRequestDialogShowing) return;
    final requestId = message['requestId']?.toString() ?? '';
    if (requestId.isEmpty ||
        _seenStopTimerRequestIds.contains(requestId) ||
        _votedOnStopTimerRequestIds.contains(requestId)) {
      return;
    }
    final requesterId = message['requesterPlayerId']?.toString();
    if (requesterId == gameNotifier.onlineLocalPlayerId) return;
    final eligibleVoterIds =
        (message['eligibleVoterIds'] as List<dynamic>? ?? const <dynamic>[])
            .map((id) => id.toString())
            .toSet();
    final localPlayerId = gameNotifier.onlineLocalPlayerId;
    if (localPlayerId == null || !eligibleVoterIds.contains(localPlayerId)) {
      return;
    }
    final expiresAt = (message['expiresAt'] as num?)?.toInt() ?? 0;
    if (expiresAt <= DateTime.now().millisecondsSinceEpoch) return;
    final approvals = (message['approveCount'] as num?)?.toInt() ?? 0;
    final denials = (message['denyCount'] as num?)?.toInt() ?? 0;
    final voterCount =
        (message['voterCount'] as num?)?.toInt() ?? eligibleVoterIds.length;
    final requesterIndex = gameNotifier.currentState.players
        .indexWhere((player) => player.id == requesterId);
    final playerLabel =
        requesterIndex < 0 ? 'Player' : 'Player ${requesterIndex + 1}';
    final requesterName = message['requesterName']?.toString() ?? 'Player';
    _stopTimerRequestDialogShowing = true;
    final dialogExpiryTimer = Timer(
      Duration(milliseconds: expiresAt - DateTime.now().millisecondsSinceEpoch),
      () {
        if (mounted && _stopTimerRequestDialogShowing) {
          unawaited(Navigator.of(context, rootNavigator: true).maybePop());
        }
      },
    );
    bool? accepted;
    try {
      accepted = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Dice timer stop request'),
          content: Text(
            '$playerLabel ($requesterName) requested to turn off the dice '
            'timer for this game. Vote with the other eligible players '
            '($voterCount voters; $approvals approved, $denials declined).',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('DECLINE'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('ACCEPT'),
            ),
          ],
        ),
      );
    } finally {
      dialogExpiryTimer.cancel();
      _stopTimerRequestDialogShowing = false;
    }
    if (!mounted || accepted == null) return;
    final sent = ref.read(webSocketServiceProvider).respondToDiceTimerStop(
          requestId: requestId,
          requesterPlayerId: requesterId ?? '',
          expiresAt: expiresAt,
          accept: accepted,
        );
    if (sent) {
      _seenStopTimerRequestIds.add(requestId);
      _votedOnStopTimerRequestIds.add(requestId);
    } else {
      _showVoiceCallMessage(
          'Could not send your vote. Reconnect and try again.');
    }
  }

  Future<void> _chooseVoiceCallTarget(
    List<PlayerModel> players,
    GameNotifier gameNotifier, {
    bool withVideo = false,
  }) async {
    final localPlayerId = gameNotifier.onlineLocalPlayerId;
    if (localPlayerId == null || !gameNotifier.isOnlineMode) return;
    if (ref.read(voiceCallServiceProvider).call != null) {
      _showVoiceCallMessage('Finish your current voice call first.');
      return;
    }
    final opponents = players
        .where((player) => !player.isBot && player.id != localPlayerId)
        .toList(growable: false);
    if (opponents.isEmpty) return;
    final target = await showDialog<PlayerModel>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(withVideo ? 'Video call a buddy' : 'Voice call a player'),
        children: [
          for (final player in opponents)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(player),
              child: Row(
                children: [
                  Icon(Icons.circle,
                      size: 10, color: player.displayColor.color),
                  const SizedBox(width: 10),
                  Expanded(child: Text(player.name)),
                ],
              ),
            ),
        ],
      ),
    );
    if (target == null || !mounted) return;

    if (withVideo) {
      try {
        final response = await ref.read(apiClientProvider).get(
              '/friends',
              options: Options(headers: {'X-Player-ID': localPlayerId}),
            );
        final entries = response.data is Map ? response.data['entries'] : null;
        final relationship = entries is List
            ? entries.whereType<Map>().cast<Map>().firstWhere(
                  (entry) => entry['playerId']?.toString() == target.id,
                  orElse: () => <String, dynamic>{},
                )
            : <String, dynamic>{};
        if (relationship['status'] != 'ACCEPTED') {
          _showVoiceCallMessage('Only buddies can make video calls.');
          return;
        }
      } catch (_) {
        _showVoiceCallMessage('Could not check buddy status. Try again.');
        return;
      }
    }

    try {
      await ref
          .read(voiceCallServiceProvider)
          .startCall(target.id, target.name, withVideo: withVideo);
    } catch (error) {
      _showVoiceCallMessage(error.toString().replaceFirst('Bad state: ', ''));
    }
  }

  void _showVoiceCallMessage(String message) {
    if (!mounted) return;
    TopNotice.show(context, message);
  }

  void _confirmExitDialog(BuildContext context) {
    ExitGameDialog.show(
      context,
      onYes: () {
        final gameNotifier = ref.read(gameControllerProvider.notifier);
        if (gameNotifier.isOnlineMode) {
          final forfeited = gameNotifier.forfeitHumanPlayer();
          if (forfeited && gameNotifier.currentState.players.length == 2) {
            return;
          }
          unawaited(_leaveOnlineGame());
          return;
        }
        final matchCompleted = gameNotifier.forfeitHumanPlayer();
        if (!matchCompleted) unawaited(_returnHomeToLobby());
      },
      onNo: () {},
    );
  }

  Future<void> _leaveOnlineGame() async {
    final gameNotifier = ref.read(gameControllerProvider.notifier);
    await ref.read(gameAudioServiceProvider).stopAllAudio();
    final localPlayerId = gameNotifier.onlineLocalPlayerId;
    if (gameNotifier.currentState.players.length == 4 &&
        localPlayerId != null &&
        gameNotifier.currentState.players.any(
            (player) => player.id == localPlayerId && player.isEliminated)) {
      ref.read(webSocketServiceProvider).sendGameState(
            gameNotifier.toOnlineWireJson(gameNotifier.currentState),
          );
    }
    await ref.read(webSocketServiceProvider).leaveRoom();
    final playerId = ref.read(authControllerProvider).user?.id;
    if (playerId != null) unawaited(_cancelOnlineMatch(playerId));
    gameNotifier.clearOnlineMatch();
    if (mounted) context.go('/home');
  }

  Future<void> _returnHomeToLobby() async {
    await ref.read(gameAudioServiceProvider).stopAllAudio();
    if (mounted) context.go('/home');
  }
}

class _TurnRollArrow extends StatefulWidget {
  final bool pointsDown;
  final Color color;

  const _TurnRollArrow({required this.pointsDown, required this.color});

  @override
  State<_TurnRollArrow> createState() => _TurnRollArrowState();
}

class _TurnRollArrowState extends State<_TurnRollArrow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color;
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, child) => Opacity(
        opacity: 0.25 + _pulse.value * 0.75,
        child: Transform.translate(
          offset: Offset(0, (widget.pointsDown ? 1 : -1) * _pulse.value * 4),
          child: child,
        ),
      ),
      child: Icon(
        widget.pointsDown
            ? Icons.arrow_downward_rounded
            : Icons.arrow_upward_rounded,
        color: color,
        size: 38,
        shadows: [
          Shadow(color: color, blurRadius: 12),
          Shadow(color: color.withValues(alpha: 0.7), blurRadius: 5),
        ],
      ),
    );
  }
}

class _EmojiFlightAnimation extends StatefulWidget {
  const _EmojiFlightAnimation({
    required this.emoji,
    required this.start,
    required this.end,
    required this.onComplete,
  });

  final String emoji;
  final Offset start;
  final Offset end;
  final VoidCallback onComplete;

  @override
  State<_EmojiFlightAnimation> createState() => _EmojiFlightAnimationState();
}

class _EmojiFlightAnimationState extends State<_EmojiFlightAnimation>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 3),
  );

  @override
  void initState() {
    super.initState();
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) widget.onComplete();
    });
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: SizedBox.expand(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              final t = Curves.easeInOutCubic.transform(_controller.value);
              final control = Offset(
                (widget.start.dx + widget.end.dx) / 2,
                (widget.start.dy + widget.end.dy) / 2 - 72,
              );
              final inverse = 1 - t;
              final point = Offset(
                inverse * inverse * widget.start.dx +
                    2 * inverse * t * control.dx +
                    t * t * widget.end.dx,
                inverse * inverse * widget.start.dy +
                    2 * inverse * t * control.dy +
                    t * t * widget.end.dy,
              );
              final scale = .72 + math.sin(t * math.pi) * .45;
              final opacity = (1.0 -
                  Curves.easeIn.transform(
                    ((t - .84) / .16).clamp(0.0, 1.0).toDouble(),
                  ));
              return Stack(
                children: [
                  Positioned(
                    left: point.dx - 34,
                    top: point.dy - 34,
                    child: Opacity(
                      opacity: opacity,
                      child: Transform.rotate(
                        angle: math.sin(t * math.pi * 2) * .12,
                        child: Transform.scale(
                          scale: scale,
                          child: widget.emoji == 'mjolnir'
                              ? const MjolnirIcon(size: 68)
                              : ShinyEmoji(
                                  emoji: widget.emoji,
                                  size: 58,
                                  extraShadows: const [
                                    Shadow(
                                      color: Color(0x88FFD54F),
                                      blurRadius: 8,
                                    ),
                                  ],
                                ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      );
}

class _ActionEmojiFlightAnimation extends StatefulWidget {
  const _ActionEmojiFlightAnimation({
    required this.action,
    required this.start,
    required this.end,
    required this.onComplete,
  });

  final ActionEmoji action;
  final Offset start;
  final Offset end;
  final VoidCallback onComplete;

  @override
  State<_ActionEmojiFlightAnimation> createState() =>
      _ActionEmojiFlightAnimationState();
}

class _ActionEmojiFlightAnimationState extends State<_ActionEmojiFlightAnimation>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1750),
  );

  @override
  void initState() {
    super.initState();
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) widget.onComplete();
    });
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: SizedBox.expand(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              final progress = _controller.value;
              final flightProgress =
                  Curves.easeInCubic.transform(
                (progress / 0.68).clamp(0.0, 1.0).toDouble(),
              );
              final control = Offset(
                (widget.start.dx + widget.end.dx) / 2,
                (widget.start.dy + widget.end.dy) / 2 - 88,
              );
              final inverse = 1 - flightProgress;
              final point = Offset(
                inverse * inverse * widget.start.dx +
                    2 * inverse * flightProgress * control.dx +
                    flightProgress * flightProgress * widget.end.dx,
                inverse * inverse * widget.start.dy +
                    2 * inverse * flightProgress * control.dy +
                    flightProgress * flightProgress * widget.end.dy,
              );
              final impactProgress = ((progress - 0.62) / 0.38)
                  .clamp(0.0, 1.0)
                  .toDouble();
              final direction = math.atan2(
                    widget.end.dy - widget.start.dy,
                    widget.end.dx - widget.start.dx,
                  ) +
                  math.pi / 2;
              return Stack(
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _ActionTrailPainter(
                        start: widget.start,
                        control: control,
                        point: point,
                        effect: widget.action.effect,
                        progress: flightProgress,
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                  if (progress < 0.70)
                    Positioned(
                      left: point.dx - 31,
                      top: point.dy - 31,
                      child: Opacity(
                        opacity: (1 - (flightProgress - 0.78).clamp(0, 1))
                            .toDouble(),
                        child: Transform.rotate(
                          angle: direction,
                          child: Image.asset(
                            'assets/images/action/${widget.action.imageAsset}',
                            width: 62,
                            height: 62,
                            fit: BoxFit.contain,
                            filterQuality: FilterQuality.high,
                          ),
                        ),
                      ),
                    ),
                  if (progress >= 0.62)
                    Positioned(
                      left: widget.end.dx - 68,
                      top: widget.end.dy - 68,
                      width: 136,
                      height: 136,
                      child: CustomPaint(
                        painter: _ActionImpactPainter(
                          effect: widget.action.effect,
                          progress: impactProgress,
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      );
}

class _ActionTrailPainter extends CustomPainter {
  const _ActionTrailPainter({
    required this.start,
    required this.control,
    required this.point,
    required this.effect,
    required this.progress,
  });

  final Offset start;
  final Offset control;
  final Offset point;
  final ActionEmojiEffect effect;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final color = switch (effect) {
      ActionEmojiEffect.fire || ActionEmojiEffect.explosion =>
        const Color(0xFFFF8A00),
      ActionEmojiEffect.gunshot => const Color(0xFFFFF176),
      ActionEmojiEffect.slash || ActionEmojiEffect.bite =>
        const Color(0xFFFF334B),
      ActionEmojiEffect.impact => const Color(0xFFFFD740),
    };
    final path = Path()
      ..moveTo(start.dx, start.dy)
      ..quadraticBezierTo(control.dx, control.dy, point.dx, point.dy);
    canvas.drawPath(
      path,
      Paint()
        ..color = color.withValues(
          alpha: (0.25 + 0.55 * progress).clamp(0.0, 1.0).toDouble(),
        )
        ..style = PaintingStyle.stroke
        ..strokeWidth = effect == ActionEmojiEffect.gunshot ? 3 : 5
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    if (effect == ActionEmojiEffect.gunshot) {
      canvas.drawCircle(
        start,
        7 * (1 - progress),
        Paint()
          ..color = const Color(0xFFFFF176).withValues(alpha: 1 - progress)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ActionTrailPainter oldDelegate) =>
      oldDelegate.point != point ||
      oldDelegate.progress != progress ||
      oldDelegate.effect != effect;
}

class _ActionImpactPainter extends CustomPainter {
  const _ActionImpactPainter({required this.effect, required this.progress});

  final ActionEmojiEffect effect;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || progress >= 1) return;
    final center = size.center(Offset.zero);
    final fade = 1 - progress;
    final radius = 15 + progress * 43;
    final isWarmEffect = effect == ActionEmojiEffect.fire ||
        effect == ActionEmojiEffect.explosion;
    final isRedEffect = effect == ActionEmojiEffect.slash ||
        effect == ActionEmojiEffect.bite;

    if (isWarmEffect) {
      final rect = Rect.fromCircle(center: center, radius: radius);
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xFFFFF59D).withValues(alpha: fade),
              const Color(0xFFFF8F00).withValues(alpha: fade * 0.88),
              const Color(0xFFE53935).withValues(alpha: fade * 0.36),
              Colors.transparent,
            ],
            stops: const [0, 0.38, 0.72, 1],
          ).createShader(rect),
      );
    }

    final burstColor = isRedEffect
        ? const Color(0xFFFF2948)
        : effect == ActionEmojiEffect.gunshot
            ? const Color(0xFFFFF176)
            : const Color(0xFFFFD740);
    final rayPaint = Paint()
      ..color = burstColor.withValues(alpha: fade)
      ..strokeWidth = isRedEffect ? 4 : 3.2
      ..strokeCap = StrokeCap.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.2);
    for (var ray = 0; ray < 10; ray++) {
      final angle = ray * math.pi / 5 + progress * 0.4;
      final inner = radius * 0.48;
      final outer = radius * (0.88 + 0.18 * math.sin(ray.toDouble()));
      canvas.drawLine(
        center + Offset(math.cos(angle) * inner, math.sin(angle) * inner),
        center + Offset(math.cos(angle) * outer, math.sin(angle) * outer),
        rayPaint,
      );
    }

    if (effect == ActionEmojiEffect.fire) {
      for (var flame = 0; flame < 5; flame++) {
        final x = center.dx + (flame - 2) * radius * 0.23;
        final flameHeight = radius * (0.55 + (flame % 2) * 0.2);
        final flameRect = Rect.fromCenter(
          center: Offset(x, center.dy - flameHeight * 0.12),
          width: radius * 0.3,
          height: flameHeight,
        );
        canvas.drawOval(
          flameRect,
          Paint()
            ..color = (flame.isEven
                    ? const Color(0xFFFF5722)
                    : const Color(0xFFFFC107))
                .withValues(alpha: fade * 0.88),
        );
      }
    } else if (isRedEffect) {
      canvas.drawCircle(
        center,
        radius * 0.28,
        Paint()..color = const Color(0xFFFF1744).withValues(alpha: fade * 0.5),
      );
      for (var drop = 0; drop < 4; drop++) {
        final angle = drop * math.pi / 2 + 0.4;
        canvas.drawCircle(
          center + Offset(math.cos(angle), math.sin(angle)) * radius * 0.45,
          3 + (drop % 2) * 2,
          Paint()..color = const Color(0xFFD50032).withValues(alpha: fade),
        );
      }
    } else {
      canvas.drawCircle(
        center,
        radius * 0.17,
        Paint()
          ..color = Colors.white.withValues(alpha: fade)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ActionImpactPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.effect != effect;
}

class _GameControlTutorialStep {
  const _GameControlTutorialStep(this.target, this.message);

  final GlobalKey target;
  final String message;
}

class _GameControlTutorialOverlay extends StatelessWidget {
  const _GameControlTutorialOverlay({
    required this.step,
    required this.stepNumber,
    required this.stepCount,
    required this.onPrevious,
    required this.onNext,
    required this.onSkip,
  });

  final _GameControlTutorialStep step;
  final int stepNumber;
  final int stepCount;
  final VoidCallback? onPrevious;
  final VoidCallback onNext;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final overlayObject = context.findRenderObject();
          final targetObject = step.target.currentContext?.findRenderObject();
          Rect? targetRect;
          if (overlayObject is RenderBox && targetObject is RenderBox) {
            final overlayOrigin = overlayObject.localToGlobal(Offset.zero);
            targetRect =
                (targetObject.localToGlobal(Offset.zero) & targetObject.size)
                    .shift(-overlayOrigin)
                    .inflate(7);
          }
          final showPopupAbove = targetRect != null &&
              targetRect.center.dy > constraints.maxHeight * 0.56;

          return Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {},
                  child: CustomPaint(
                    painter: _GameTutorialHighlightPainter(targetRect),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
              Positioned(
                left: 16,
                right: 16,
                top: showPopupAbove ? 18 : null,
                bottom: showPopupAbove ? null : 18,
                child: Material(
                  color: const Color(0xFF102447),
                  elevation: 18,
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(17, 15, 17, 12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: AppColors.gold, width: 1.5),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'GAME GUIDE',
                                style: GoogleFonts.poppins(
                                  color: AppColors.gold,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.8,
                                ),
                              ),
                            ),
                            Text(
                              '$stepNumber / $stepCount',
                              style: GoogleFonts.poppins(
                                color: Colors.white70,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          step.message,
                          style: GoogleFonts.poppins(
                            color: Colors.white,
                            fontSize: 14,
                            height: 1.35,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            TextButton(
                              onPressed: onSkip,
                              style: TextButton.styleFrom(
                                foregroundColor: Colors.white70,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                ),
                              ),
                              child: const Text('Skip tutorial'),
                            ),
                            const Spacer(),
                            if (onPrevious != null)
                              TextButton(
                                onPressed: onPrevious,
                                style: TextButton.styleFrom(
                                  foregroundColor: Colors.white,
                                ),
                                child: const Text('Previous'),
                              ),
                            FilledButton(
                              onPressed: onNext,
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.gold,
                                foregroundColor: AppColors.bgNavy,
                              ),
                              child: Text(
                                stepNumber == stepCount ? 'Done' : 'Next',
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      );
}

class _GameTutorialHighlightPainter extends CustomPainter {
  const _GameTutorialHighlightPainter(this.targetRect);

  final Rect? targetRect;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.saveLayer(Offset.zero & size, Paint());
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xD9000715),
    );
    if (targetRect != null) {
      final highlight = RRect.fromRectAndRadius(
        targetRect!,
        const Radius.circular(14),
      );
      canvas.drawRRect(
        highlight,
        Paint()..blendMode = BlendMode.clear,
      );
    }
    canvas.restore();
    if (targetRect != null) {
      final highlight = RRect.fromRectAndRadius(
        targetRect!,
        const Radius.circular(14),
      );
      canvas.drawRRect(
        highlight,
        Paint()
          ..color = AppColors.gold.withValues(alpha: 0.28)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 9
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
      );
      canvas.drawRRect(
        highlight,
        Paint()
          ..color = AppColors.gold
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GameTutorialHighlightPainter oldDelegate) =>
      oldDelegate.targetRect != targetRect;
}

class _CompactBackButton extends StatelessWidget {
  const _CompactBackButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Leave match',
      child: Material(
        color: AppColors.bgNavy.withValues(alpha: 0.92),
        elevation: 4,
        shape: const CircleBorder(
          side: BorderSide(color: AppColors.gold, width: 1),
        ),
        child: SizedBox(
          width: 32,
          height: 32,
          child: IconButton(
            onPressed: onPressed,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 32, height: 32),
            splashRadius: 16,
            icon: const Icon(
              Icons.arrow_back_rounded,
              color: AppColors.gold,
              size: 19,
            ),
          ),
        ),
      ),
    );
  }
}

class _FloatingAudioButton extends StatelessWidget {
  const _FloatingAudioButton({
    super.key,
    required this.tooltip,
    required this.icon,
    this.iconAsset,
    this.iconColor,
    this.size = 40,
    required this.isEnabled,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final String? iconAsset;
  final Color? iconColor;
  final double size;
  final bool isEnabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: Material(
          color: AppColors.bgNavy.withValues(alpha: 0.94),
          elevation: 5,
          shape: const CircleBorder(
            side: BorderSide(color: AppColors.gold, width: 1),
          ),
          child: SizedBox(
            width: size,
            height: size,
            child: IconButton(
              onPressed: onPressed,
              padding: EdgeInsets.zero,
              constraints: BoxConstraints.tightFor(width: size, height: size),
              splashRadius: size / 2,
              icon: iconAsset == null
                  ? Icon(
                      icon,
                      color: iconColor ??
                          (isEnabled ? AppColors.gold : Colors.white54),
                      size: size * 0.5,
                    )
                  : Image.asset(
                      iconAsset!,
                      width: size * 0.52,
                      height: size * 0.52,
                      fit: BoxFit.contain,
                      color: iconColor ??
                          (isEnabled ? AppColors.gold : Colors.white54),
                      colorBlendMode: BlendMode.srcIn,
                    ),
            ),
          ),
        ),
      );
}
