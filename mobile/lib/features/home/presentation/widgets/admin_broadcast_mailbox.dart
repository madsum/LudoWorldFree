import 'package:flutter/material.dart';

import '../../../../core/network/admin_broadcast_service.dart';

Future<void> showAdminBroadcastMailbox(
  BuildContext context, {
  required String playerId,
  required AdminBroadcastService service,
  required ValueChanged<int> onUnreadCountChanged,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: const Color(0xFF0D1B3E),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _AdminBroadcastMailbox(
      playerId: playerId,
      service: service,
      onUnreadCountChanged: onUnreadCountChanged,
    ),
  );
}

class _AdminBroadcastMailbox extends StatefulWidget {
  const _AdminBroadcastMailbox({
    required this.playerId,
    required this.service,
    required this.onUnreadCountChanged,
  });

  final String playerId;
  final AdminBroadcastService service;
  final ValueChanged<int> onUnreadCountChanged;

  @override
  State<_AdminBroadcastMailbox> createState() => _AdminBroadcastMailboxState();
}

class _AdminBroadcastMailboxState extends State<_AdminBroadcastMailbox> {
  List<Map<String, dynamic>> _announcements = const [];
  Map<String, dynamic>? _selected;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await widget.service.syncAnnouncements(widget.playerId);
    final items = await widget.service.loadAnnouncementMailbox(widget.playerId);
    if (!mounted) return;
    setState(() {
      _announcements = items;
      _loading = false;
    });
    widget.onUnreadCountChanged(
      await widget.service.loadUnreadAnnouncementCount(widget.playerId),
    );
  }

  Future<void> _open(Map<String, dynamic> announcement) async {
    final id = announcement['id']?.toString();
    if (id != null && id.isNotEmpty) {
      await widget.service.markAnnouncementRead(widget.playerId, id);
    }
    final items = await widget.service.loadAnnouncementMailbox(widget.playerId);
    if (!mounted) return;
    setState(() {
      _selected = announcement;
      _announcements = items;
    });
    widget.onUnreadCountChanged(
      await widget.service.loadUnreadAnnouncementCount(widget.playerId),
    );
  }

  Future<void> _delete(Map<String, dynamic> announcement) async {
    final id = announcement['id']?.toString();
    if (id == null || id.isEmpty) return;
    await widget.service.deleteAnnouncement(widget.playerId, id);
    if (!mounted) return;
    setState(() {
      _announcements = _announcements
          .where((item) => item['id']?.toString() != id)
          .toList(growable: false);
      if (_selected?['id']?.toString() == id) _selected = null;
    });
    widget.onUnreadCountChanged(
      await widget.service.loadUnreadAnnouncementCount(widget.playerId),
    );
  }

  String _formatDate(dynamic value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    if (parsed == null) return '';
    final date = parsed.toLocal();
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/${date.year} · '
        '${date.hour.toString().padLeft(2, '0')}:'
        '${date.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.viewPaddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomPadding),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.78,
        child: Column(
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
              padding: const EdgeInsets.fromLTRB(18, 12, 12, 10),
              child: Row(
                children: [
                  const Icon(Icons.mark_email_unread_rounded,
                      color: Color(0xFFFFC928), size: 23),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _selected == null ? 'Mailbox' : 'Announcement',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          _selected == null
                              ? 'Game news and important notices.'
                              : 'Sent by Ludo World Free',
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
            Expanded(child: _buildContents()),
          ],
        ),
      ),
    );
  }

  Widget _buildContents() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final selected = _selected;
    if (selected != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 18, 8),
            child: Row(
              children: [
                IconButton(
                  onPressed: () => setState(() => _selected = null),
                  icon: const Icon(Icons.arrow_back_rounded,
                      color: Colors.white70),
                ),
                Expanded(
                  child: Text(
                    selected['category']?.toString() ?? 'Announcement',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: const Color(0xFF14264A),
                  border: Border.all(color: const Color(0xFFFFC928)),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      selected['title']?.toString() ?? 'Announcement',
                      style: const TextStyle(
                        color: Color(0xFFFFD35A),
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _formatDate(selected['createdAt']),
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.55),
                        fontSize: 10,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      selected['message']?.toString() ?? '',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    }
    if (_announcements.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.mark_email_read_rounded,
                  color: Color(0xFFFFC928), size: 40),
              const SizedBox(height: 10),
              const Text('Your mailbox is empty',
                  style: TextStyle(color: Colors.white, fontSize: 15)),
              const SizedBox(height: 5),
              Text(
                'Important game announcements will appear here.',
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
      padding: const EdgeInsets.fromLTRB(16, 5, 16, 20),
      itemCount: _announcements.length,
      separatorBuilder: (_, __) => const SizedBox(height: 9),
      itemBuilder: (context, index) {
        final announcement = _announcements[index];
        final unread = announcement['read'] != true;
        return InkWell(
          onTap: () => _open(announcement),
          borderRadius: BorderRadius.circular(13),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF14264A),
              border: Border.all(
                color: unread ? const Color(0xFF238EFF) : Colors.white12,
              ),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Row(
              children: [
                Icon(
                  unread
                      ? Icons.mark_email_unread_rounded
                      : Icons.drafts_rounded,
                  color: unread ? const Color(0xFF71D8FF) : Colors.white54,
                  size: 21,
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              announcement['title']?.toString() ??
                                  'Announcement',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _formatDate(announcement['createdAt']),
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.52),
                              fontSize: 9,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        announcement['message']?.toString() ?? '',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.72),
                          fontSize: 11,
                        ),
                      ),
                      if (unread) ...[
                        const SizedBox(height: 5),
                        const Text(
                          'NEW MESSAGE',
                          style: TextStyle(
                            color: Color(0xFF71D8FF),
                            fontSize: 9,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 5),
                IconButton(
                  tooltip: 'Delete from your mailbox',
                  onPressed: () => _delete(announcement),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.delete_outline_rounded,
                      color: Colors.white54, size: 19),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
