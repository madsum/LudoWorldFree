import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../../core/constants/app_constants.dart';

Future<void> showPlayerFeedbackDialog(
  BuildContext context, {
  required String playerId,
  required String playerName,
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
    ),
  );
}

class _PlayerFeedbackSheet extends StatefulWidget {
  const _PlayerFeedbackSheet({
    required this.playerId,
    required this.playerName,
  });

  final String playerId;
  final String playerName;

  @override
  State<_PlayerFeedbackSheet> createState() =>
      _PlayerFeedbackSheetState();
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
  late final Dio _dio;
  String _category = 'General';
  bool _sending = false;
  bool _loadingReplies = true;
  bool _replyLoadInFlight = false;
  bool _showReplies = false;
  String? _error;
  String? _success;
  List<Map<String, dynamic>> _replies = const [];

  @override
  void initState() {
    super.initState();
    _dio = Dio(BaseOptions(
      baseUrl: AppConstants.defaultApiBaseUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 10),
    ));
    unawaited(_loadReplies());
  }

  @override
  void dispose() {
    _messageController.dispose();
    _dio.close();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_sending || !_formKey.currentState!.validate()) return;
    if (AppConstants.gameClientKey.isEmpty) {
      setState(() => _error = 'Feedback is not configured for this game build.');
      return;
    }

    setState(() {
      _sending = true;
      _error = null;
      _success = null;
    });
    try {
      final platform = defaultTargetPlatform == TargetPlatform.iOS
          ? 'iOS'
          : 'Android';
      await _dio.post(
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
      setState(() => _success = 'Thanks! Your feedback was sent to the Ludo team.');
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

  Future<void> _loadReplies() async {
    if (_replyLoadInFlight) return;
    if (AppConstants.gameClientKey.isEmpty) {
      if (mounted) setState(() => _loadingReplies = false);
      return;
    }
    _replyLoadInFlight = true;
    if (mounted) setState(() => _loadingReplies = true);
    try {
      final response = await _dio.get<List<dynamic>>(
        '/feedback/replies',
        queryParameters: {'playerId': widget.playerId},
        options: Options(headers: {
          'x-game-client-key': AppConstants.gameClientKey,
        }),
      );
      if (!mounted) return;
      setState(() {
        _replies = (response.data ?? const <dynamic>[])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList(growable: false);
      });
    } on DioException catch (error) {
      if (mounted && error.response?.statusCode != 404) {
        setState(() => _error = 'Could not load replies right now.');
      }
    } finally {
      _replyLoadInFlight = false;
      if (mounted) setState(() => _loadingReplies = false);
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
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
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
                    icon: const Icon(Icons.close_rounded, color: Colors.white70),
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
                  _tabButton('Admin replies', _showReplies, () {
                    setState(() => _showReplies = true);
                    unawaited(_loadReplies());
                  }),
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
          backgroundColor: selected ? const Color(0xFF26334F) : Colors.transparent,
          side: BorderSide(
            color: selected ? const Color(0xFFFFC928) : Colors.white24,
          ),
          padding: const EdgeInsets.symmetric(vertical: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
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
              hintText: 'Describe a bug, suggest a feature, or ask us a question…',
              alignLabelWithHint: true,
            ),
            validator: (value) {
              final message = value?.trim() ?? '';
              if (message.length < 3) return 'Please enter at least 3 characters.';
              if (message.length > 2000) return 'Keep your message under 2,000 characters.';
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
    if (_loadingReplies) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_replies.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.mark_chat_unread_rounded,
                  color: Color(0xFFFFC928), size: 38),
              const SizedBox(height: 10),
              const Text('No replies yet',
                  style: TextStyle(color: Colors.white, fontSize: 15)),
              const SizedBox(height: 5),
              Text(
                'When our team replies to your feedback, you’ll find it here.',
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
      itemCount: _replies.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final reply = _replies[index];
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF14264A),
            border: Border.all(color: Colors.white12),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.support_agent_rounded,
                      color: Color(0xFFFFC928), size: 17),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text('Reply from Ludo Support',
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.w700)),
                  ),
                  Text(
                    _formatDate(reply['updatedAt']),
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.55),
                      fontSize: 9,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                reply['message']?.toString() ?? '',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
            ],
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
        contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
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
