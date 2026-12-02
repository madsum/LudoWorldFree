import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../../core/constants/app_constants.dart';

Future<void> showPlayerFeedbackDialog(
  BuildContext context, {
  required String playerId,
  required String playerName,
  required ValueChanged<String> onRepliesRead,
  int unreadFeedbackReplyCount = 0,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: const Color(0xFF0D1B3E),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _PlayerFeedbackSheet(
      playerId: playerId,
      playerName: playerName,
      onRepliesRead: onRepliesRead,
      unreadFeedbackReplyCount: unreadFeedbackReplyCount,
    ),
  );
}

class _PlayerFeedbackSheet extends StatefulWidget {
  const _PlayerFeedbackSheet({
    required this.playerId,
    required this.playerName,
    required this.onRepliesRead,
    required this.unreadFeedbackReplyCount,
  });

  final String playerId;
  final String playerName;
  final ValueChanged<String> onRepliesRead;
  final int unreadFeedbackReplyCount;

  @override
  State<_PlayerFeedbackSheet> createState() => _PlayerFeedbackSheetState();
}

class _PlayerFeedbackSheetState extends State<_PlayerFeedbackSheet> {
  static const _categories = <String>[
    'Bug Report',
    'Feature Request',
    'Payment/Coins',
    'General',
  ];

  final _formKey = GlobalKey<FormState>();
  final _messageController = TextEditingController();
  final _replyController = TextEditingController();
  late final Dio _dio;
  String _category = 'General';
  bool _sending = false;
  bool _loadingConversations = false;
  bool _loadingThread = false;
  bool _threadRefreshInFlight = false;
  bool _sendingReply = false;
  late bool _showReplies;
  String? _selectedFeedbackId;
  String? _error;
  String? _success;
  List<Map<String, dynamic>> _tickets = const [];
  List<Map<String, dynamic>> _thread = const [];
  Timer? _threadPollTimer;

  @override
  void initState() {
    super.initState();
    _showReplies = widget.unreadFeedbackReplyCount > 0;
    _loadingConversations = _showReplies;
    _dio = Dio(BaseOptions(
      baseUrl: AppConstants.defaultApiBaseUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 10),
    ));
    if (_showReplies) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_openReplies(openUnread: true));
      });
    }
  }

  @override
  void dispose() {
    _messageController.dispose();
    _replyController.dispose();
    _threadPollTimer?.cancel();
    _dio.close();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_sending || !_formKey.currentState!.validate()) return;
    if (AppConstants.gameClientKey.isEmpty) {
      setState(
          () => _error = 'Feedback is not configured for this game build.');
      return;
    }

    setState(() {
      _sending = true;
      _error = null;
      _success = null;
    });
    try {
      final platform =
          defaultTargetPlatform == TargetPlatform.iOS ? 'iOS' : 'Android';
      final response = await _dio.post<Map<String, dynamic>>(
        '/feedback',
        data: {
          'playerId': widget.playerId,
          'playerName': widget.playerName.trim().isEmpty
              ? 'Ludo Player'
              : widget.playerName.trim(),
          'platform': platform,
          'appVersion': AppConstants.appVersion,
          'category': _category,
          'message': _messageController.text.trim(),
        },
        options: Options(headers: {
          'x-game-client-key': AppConstants.gameClientKey,
        }),
      );
      if (!mounted) return;
      _messageController.clear();
      final feedbackId = response.data?['id']?.toString();
      setState(() {
        _success = 'Thanks! Your feedback was sent to the Ludo team.';
        _showReplies = true;
      });
      await _loadConversations(preferredFeedbackId: feedbackId);
    } on DioException catch (error) {
      if (!mounted) return;
      final statusCode = error.response?.statusCode;
      final response = error.response?.data;
      final responseMessage = response is Map
          ? (response['message'] ?? response['detail'] ?? response['error'])
              ?.toString()
          : null;
      setState(() {
        _error = statusCode == 429
            ? 'You’ve sent several messages recently. Please try again later.'
            : responseMessage ??
                'Could not send feedback. Check your connection and try again.';
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not send feedback. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _loadConversations({
    String? preferredFeedbackId,
    bool openUnread = false,
  }) async {
    if (AppConstants.gameClientKey.isEmpty) {
      if (mounted) setState(() => _loadingConversations = false);
      return;
    }
    if (mounted) setState(() => _loadingConversations = true);
    try {
      final response = await _dio.get<List<dynamic>>(
        '/feedback/mine',
        queryParameters: {'playerId': widget.playerId},
        options: Options(headers: {
          'x-game-client-key': AppConstants.gameClientKey,
        }),
      );
      if (!mounted) return;
      final tickets = (response.data ?? const <dynamic>[])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList(growable: false);
      setState(() => _tickets = tickets);
      if (tickets.isEmpty) {
        _threadPollTimer?.cancel();
        setState(() {
          _selectedFeedbackId = null;
          _thread = const [];
        });
        return;
      }
      final wantedId = preferredFeedbackId ?? _selectedFeedbackId;
      Map<String, dynamic>? selected;
      if (wantedId != null) {
        selected = tickets.cast<Map<String, dynamic>?>().firstWhere(
              (ticket) => ticket?['feedbackId']?.toString() == wantedId,
              orElse: () => null,
            );
      } else if (openUnread) {
        selected = tickets.cast<Map<String, dynamic>?>().firstWhere(
              (ticket) => ticket?['hasUnreadReply'] == true,
              orElse: () => null,
            );
      }
      if (selected == null) {
        _threadPollTimer?.cancel();
        setState(() {
          _selectedFeedbackId = null;
          _thread = const [];
        });
        return;
      }
      await _selectConversation(selected);
    } on DioException catch (error) {
      if (mounted && error.response?.statusCode != 404) {
        setState(() => _error = 'Could not load your conversations right now.');
      }
    } finally {
      if (mounted) setState(() => _loadingConversations = false);
    }
  }

  Future<void> _openReplies({bool openUnread = false}) async {
    setState(() {
      _showReplies = true;
      _error = null;
      _loadingConversations = true;
    });
    await _loadConversations(openUnread: openUnread);
  }

  Future<void> _selectConversation(Map<String, dynamic> ticket) async {
    final feedbackId = ticket['feedbackId']?.toString();
    if (feedbackId == null || feedbackId.isEmpty) return;
    _threadPollTimer?.cancel();
    setState(() {
      _selectedFeedbackId = feedbackId;
      _loadingThread = true;
      _thread = const [];
      _error = null;
    });
    try {
      final response = await _dio.get<List<dynamic>>(
        '/feedback/$feedbackId/messages',
        queryParameters: {'playerId': widget.playerId},
        options: Options(headers: {
          'x-game-client-key': AppConstants.gameClientKey,
        }),
      );
      if (!mounted) return;
      final messages = (response.data ?? const <dynamic>[])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList(growable: false);
      setState(() => _thread = messages);
      if (ticket['hasUnreadReply'] == true) {
        await _dio.post<void>(
          '/feedback/replies/read',
          data: {
            'playerId': widget.playerId,
            'feedbackIds': [feedbackId]
          },
          options: Options(headers: {
            'x-game-client-key': AppConstants.gameClientKey,
          }),
        );
        if (!mounted) return;
        setState(() {
          _tickets = _tickets
              .map((item) => item['feedbackId'] == feedbackId
                  ? {...item, 'hasUnreadReply': false}
                  : item)
              .toList(growable: false);
        });
        widget.onRepliesRead(feedbackId);
      }
      _threadPollTimer = Timer.periodic(const Duration(seconds: 6), (_) {
        unawaited(_refreshSelectedThread(feedbackId));
      });
    } on DioException catch (error) {
      if (mounted) {
        setState(() => _error = error.response?.statusCode == 429
            ? 'Please wait a moment before trying again.'
            : 'Could not load this conversation. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _loadingThread = false);
    }
  }

  Future<void> _refreshSelectedThread(String feedbackId) async {
    if (!mounted ||
        _selectedFeedbackId != feedbackId ||
        _loadingThread ||
        _threadRefreshInFlight) return;
    _threadRefreshInFlight = true;
    try {
      final response = await _dio.get<List<dynamic>>(
        '/feedback/$feedbackId/messages',
        queryParameters: {'playerId': widget.playerId},
        options: Options(headers: {
          'x-game-client-key': AppConstants.gameClientKey,
        }),
      );
      if (!mounted || _selectedFeedbackId != feedbackId) return;
      final messages = (response.data ?? const <dynamic>[])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList(growable: false);
      if (messages.length != _thread.length) {
        final oldIds = _thread.map((item) => item['id']).toSet();
        final gotAdminMessage = messages.any((item) =>
            item['sender'] == 'ADMIN' && !oldIds.contains(item['id']));
        setState(() => _thread = messages);
        if (gotAdminMessage) {
          await _dio.post<void>(
            '/feedback/replies/read',
            data: {
              'playerId': widget.playerId,
              'feedbackIds': [feedbackId]
            },
            options: Options(headers: {
              'x-game-client-key': AppConstants.gameClientKey,
            }),
          );
          if (!mounted) return;
          setState(() {
            _tickets = _tickets
                .map((ticket) => ticket['feedbackId'] == feedbackId
                    ? {...ticket, 'hasUnreadReply': false}
                    : ticket)
                .toList(growable: false);
          });
          widget.onRepliesRead(feedbackId);
        }
      }
    } on DioException catch (error) {
      debugPrint('[FeedbackThread] Refresh failed: ${error.message}');
    } finally {
      _threadRefreshInFlight = false;
    }
  }

  void _backToConversations() {
    _threadPollTimer?.cancel();
    setState(() => _selectedFeedbackId = null);
  }

  Future<void> _sendPlayerReply() async {
    final feedbackId = _selectedFeedbackId;
    final message = _replyController.text.trim();
    if (feedbackId == null || message.isEmpty || _sendingReply) return;
    setState(() {
      _sendingReply = true;
      _error = null;
    });
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/feedback/$feedbackId/messages',
        data: {'playerId': widget.playerId, 'message': message},
        options: Options(headers: {
          'x-game-client-key': AppConstants.gameClientKey,
        }),
      );
      if (!mounted) return;
      _replyController.clear();
      if (response.data != null) {
        setState(() => _thread = [..._thread, response.data!]);
      }
      await _refreshSelectedThread(feedbackId);
      if (mounted) {
        setState(() {
          _tickets = _tickets
              .map((ticket) => ticket['feedbackId'] == feedbackId
                  ? {
                      ...ticket,
                      'status': 'unread',
                      'updatedAt': DateTime.now().toUtc().toIso8601String()
                    }
                  : ticket)
              .toList(growable: false);
        });
      }
    } on DioException catch (error) {
      if (mounted) {
        setState(() => _error = error.response?.statusCode == 429
            ? 'Please wait before sending another message.'
            : 'Could not send your reply. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _sendingReply = false);
    }
  }

  String _formatDate(dynamic value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    if (parsed == null) return '';
    final local = parsed.toLocal();
    final date = '${local.day.toString().padLeft(2, '0')}/'
        '${local.month.toString().padLeft(2, '0')}/${local.year}';
    final time = '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
    return '$date · $time';
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final navigationInset = MediaQuery.viewPaddingOf(context).bottom;
    final bottomPadding = bottomInset > navigationInset
        ? bottomInset
        : navigationInset;
    return Padding(
      // Bottom sheets don't automatically stay above Android's system
      // navigation area. Keep the composer and send button inside the safe
      // viewport, while still lifting the sheet above the keyboard when open.
      padding: EdgeInsets.only(bottom: bottomPadding),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.78,
        minChildSize: 0.55,
        maxChildSize: 0.94,
        builder: (context, scrollController) => Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white30,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 15, 12, 12),
              child: Row(
                children: [
                  const Icon(Icons.forum_rounded,
                      color: Color(0xFFFFC928), size: 23),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Player Feedback',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'Tell us how we can improve your game.',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.68),
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon:
                        const Icon(Icons.close_rounded, color: Colors.white70),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Row(
                children: [
                  _tabButton('Send feedback', !_showReplies,
                      () => setState(() => _showReplies = false)),
                  const SizedBox(width: 8),
                  _tabButton('My conversations', _showReplies, _openReplies),
                ],
              ),
            ),
            const SizedBox(height: 9),
            Expanded(
              child: _showReplies
                  ? _buildReplies(scrollController)
                  : _buildForm(scrollController),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tabButton(String title, bool selected, VoidCallback onTap) {
    return Expanded(
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          foregroundColor: selected ? const Color(0xFFFFD35A) : Colors.white70,
          backgroundColor:
              selected ? const Color(0xFF26334F) : Colors.transparent,
          side: BorderSide(
            color: selected ? const Color(0xFFFFC928) : Colors.white24,
          ),
          padding: const EdgeInsets.symmetric(vertical: 10),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      ),
    );
  }

  Widget _buildForm(ScrollController scrollController) {
    return Form(
      key: _formKey,
      child: ListView(
        controller: scrollController,
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 22),
        children: [
          const Text('Category',
              style: TextStyle(color: Colors.white70, fontSize: 12)),
          const SizedBox(height: 7),
          DropdownButtonFormField<String>(
            value: _category,
            dropdownColor: const Color(0xFF14264A),
            style: const TextStyle(color: Colors.white, fontSize: 13),
            decoration: _inputDecoration(),
            items: _categories
                .map((value) => DropdownMenuItem(
                      value: value,
                      child: Text(value),
                    ))
                .toList(growable: false),
            onChanged: _sending
                ? null
                : (value) {
                    if (value != null) setState(() => _category = value);
                  },
          ),
          const SizedBox(height: 15),
          TextFormField(
            controller: _messageController,
            enabled: !_sending,
            minLines: 5,
            maxLines: 8,
            maxLength: 2000,
            textCapitalization: TextCapitalization.sentences,
            style: const TextStyle(color: Colors.white, fontSize: 13),
            decoration: _inputDecoration(
              hintText:
                  'Describe a bug, suggest a feature, or ask us a question…',
              alignLabelWithHint: true,
            ),
            validator: (value) {
              final message = value?.trim() ?? '';
              if (message.length < 3)
                return 'Please enter at least 3 characters.';
              if (message.length > 2000)
                return 'Keep your message under 2,000 characters.';
              return null;
            },
          ),
          if (_error != null) _statusMessage(_error!, isError: true),
          if (_success != null) _statusMessage(_success!, isError: false),
          const SizedBox(height: 9),
          SizedBox(
            height: 48,
            child: FilledButton.icon(
              onPressed: _sending ? null : _submit,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFFFC928),
                foregroundColor: const Color(0xFF17213C),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: _sending
                  ? const SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.send_rounded, size: 18),
              label: Text(
                _sending ? 'Sending…' : 'Send feedback',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Your message is sent privately to the Ludo support team.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.52),
              fontSize: 10,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReplies(ScrollController scrollController) {
    if (_loadingConversations) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_selectedFeedbackId != null) {
      final selected = _tickets.firstWhere(
        (ticket) => ticket['feedbackId']?.toString() == _selectedFeedbackId,
        orElse: () => const <String, dynamic>{},
      );
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
            child: Row(
              children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: _backToConversations,
                  icon: const Icon(Icons.arrow_back_rounded,
                      color: Colors.white70),
                ),
                Expanded(
                  child: Text(
                    selected['category']?.toString() ?? 'Feedback conversation',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
          if (_loadingThread)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else if (_thread.isEmpty)
            const Expanded(
              child: Center(
                child: Text('No messages in this conversation yet.',
                    style: TextStyle(color: Colors.white70)),
              ),
            )
          else
            Expanded(
              child: ListView.builder(
                controller: scrollController,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                itemCount: _thread.length,
                itemBuilder: (context, index) {
                  final item = _thread[index];
                  final isPlayer = item['sender'] == 'PLAYER';
                  return Align(
                    alignment:
                        isPlayer ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.sizeOf(context).width * 0.76,
                      ),
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isPlayer
                            ? const Color(0xFF174E73)
                            : const Color(0xFF17294A),
                        border: Border.all(
                          color: isPlayer
                              ? const Color(0xFF35BDEB).withValues(alpha: 0.45)
                              : Colors.white12,
                        ),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                isPlayer
                                    ? Icons.person_rounded
                                    : Icons.support_agent_rounded,
                                size: 14,
                                color: isPlayer
                                    ? const Color(0xFF63D8FF)
                                    : const Color(0xFFFFCF47),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                isPlayer ? 'You' : 'Ludo Support',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                _formatDate(item['createdAt']),
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.55),
                                  fontSize: 9,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 7),
                          Text(
                            item['message']?.toString() ?? '',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          if (_error != null) _statusMessage(_error!, isError: true),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: _replyController,
                    minLines: 1,
                    maxLines: 4,
                    maxLength: 2000,
                    enabled: !_sendingReply,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                    decoration: _inputDecoration(
                      hintText: 'Write a reply…',
                    ).copyWith(counterText: ''),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: _sendingReply ? null : _sendPlayerReply,
                  style: IconButton.styleFrom(
                    backgroundColor: const Color(0xFF1689FF),
                    foregroundColor: Colors.white,
                  ),
                  icon: _sendingReply
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send_rounded, size: 18),
                ),
              ],
            ),
          ),
        ],
      );
    }
    if (_tickets.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.forum_rounded,
                  color: Color(0xFFFFC928), size: 38),
              const SizedBox(height: 10),
              const Text('No conversations yet',
                  style: TextStyle(color: Colors.white, fontSize: 15)),
              const SizedBox(height: 5),
              Text(
                'Send feedback and continue the conversation with Ludo Support here.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.62),
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return ListView.separated(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
      itemCount: _tickets.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final ticket = _tickets[index];
        final unread = ticket['hasUnreadReply'] == true;
        return InkWell(
          onTap: () => unawaited(_selectConversation(ticket)),
          borderRadius: BorderRadius.circular(13),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF14264A),
              border: Border.all(
                  color: unread ? const Color(0xFF299BFF) : Colors.white12),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Row(
              children: [
                const Icon(Icons.forum_rounded,
                    color: Color(0xFFFFC928), size: 20),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              ticket['category']?.toString() ?? 'Feedback',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800),
                            ),
                          ),
                          Text(
                            _formatDate(ticket['updatedAt']),
                            style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.55),
                                fontSize: 9),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        ticket['message']?.toString() ?? '',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.72),
                            fontSize: 11),
                      ),
                      if (unread) ...[
                        const SizedBox(height: 6),
                        const Text('NEW REPLY',
                            style: TextStyle(
                                color: Color(0xFF71D8FF),
                                fontSize: 9,
                                fontWeight: FontWeight.w900)),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 5),
                const Icon(Icons.chevron_right_rounded, color: Colors.white54),
              ],
            ),
          ),
        );
      },
    );
  }

  InputDecoration _inputDecoration({
    String? hintText,
    bool alignLabelWithHint = false,
  }) =>
      InputDecoration(
        hintText: hintText,
        hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.38)),
        alignLabelWithHint: alignLabelWithHint,
        filled: true,
        fillColor: const Color(0xFF08152F),
        counterStyle: TextStyle(color: Colors.white.withValues(alpha: 0.55)),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(11),
          borderSide: const BorderSide(color: Colors.white24),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(11),
          borderSide: const BorderSide(color: Color(0xFFFFC928), width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(11),
          borderSide: const BorderSide(color: Colors.redAccent),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(11),
          borderSide: const BorderSide(color: Colors.redAccent, width: 1.5),
        ),
      );

  Widget _statusMessage(String message, {required bool isError}) {
    final color = isError ? Colors.redAccent : const Color(0xFF66D9A8);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(isError ? Icons.error_outline : Icons.check_circle_outline,
              color: color, size: 16),
          const SizedBox(width: 7),
          Expanded(
            child: Text(message,
                style: TextStyle(color: color, fontSize: 11, height: 1.3)),
          ),
        ],
      ),
    );
  }
}
