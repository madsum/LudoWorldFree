import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/constants/app_colors.dart';

String _compactWalletValue(String value) {
  final amount = int.tryParse(value);
  if (amount == null || amount < 1000) return value;
  if (amount >= 1000000) {
    final millions = amount / 1000000;
    return '${millions.toStringAsFixed(millions % 1 == 0 ? 0 : 1)}M';
  }
  final thousands = amount / 1000;
  return '${thousands.toStringAsFixed(thousands % 1 == 0 ? 0 : 1)}K';
}

class LobbyHeaderBar extends StatelessWidget {
  final String playerName;
  final String? avatarUrl;
  final String countryFlag;
  final int diamonds;
  final int coins;
  final Key? coinWalletKey;
  final int level;
  final VoidCallback onProfilePressed;
  final VoidCallback onSettingsPressed;
  final VoidCallback onInboxPressed;
  final VoidCallback onFeedbackPressed;
  final int unreadFeedbackReplyCount;
  final int unreadAnnouncementCount;
  final VoidCallback onShopPressed;

  const LobbyHeaderBar({
    super.key,
    required this.playerName,
    this.avatarUrl,
    required this.countryFlag,
    required this.diamonds,
    required this.coins,
    this.coinWalletKey,
    this.level = 3,
    required this.onProfilePressed,
    required this.onSettingsPressed,
    required this.onInboxPressed,
    required this.onFeedbackPressed,
    this.unreadFeedbackReplyCount = 0,
    this.unreadAnnouncementCount = 0,
    required this.onShopPressed,
  });

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 430;
    final isAssetAvatar = avatarUrl != null &&
        (avatarUrl!.startsWith('assets/') || avatarUrl!.endsWith('.webp'));
    final isNetworkAvatar = avatarUrl != null && avatarUrl!.startsWith('http');

    Widget avatarImage;
    if (isAssetAvatar) {
      avatarImage = Image.asset(avatarUrl!, fit: BoxFit.cover);
    } else if (isNetworkAvatar) {
      avatarImage = Image.network(avatarUrl!, fit: BoxFit.cover);
    } else {
      avatarImage =
          const Icon(Icons.person_rounded, color: Colors.white, size: 22);
    }

    final feedbackShortcut = _buildFeedbackShortcut(compact);

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 2 : 8,
        vertical: compact ? 0 : 6,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFF0D1B3E),
        border: const Border(
          bottom: BorderSide(color: Color(0xFFFFD700), width: 1.8),
        ),
        boxShadow: const [
          BoxShadow(
            color: Colors.black87,
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final feedbackBelow = constraints.maxWidth < 350;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.start,
                  children: [
                    // Left Group: Profile Avatar with Level Star + Settings + Mail
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          key: const ValueKey('lobby-profile-action'),
                          width: 44,
                          height: 44,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: onProfilePressed,
                            child: Center(
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(2),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      gradient: const LinearGradient(
                                        colors: [
                                          Color(0xFFFFEA00),
                                          Color(0xFFFF8F00)
                                        ],
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                      ),
                                      border: Border.all(
                                          color: Colors.white, width: 1.5),
                                      boxShadow: [
                                        BoxShadow(
                                          color: AppColors.gold
                                              .withValues(alpha: 0.5),
                                          blurRadius: 8,
                                        ),
                                      ],
                                    ),
                                    child: CircleAvatar(
                                      radius: compact ? 14 : 19,
                                      backgroundColor: AppColors.bgCard,
                                      child: ClipOval(child: avatarImage),
                                    ),
                                  ),
                                  // Level Star Badge
                                  Positioned(
                                    left: -4,
                                    bottom: -4,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 4, vertical: 1),
                                      decoration: BoxDecoration(
                                        gradient: const LinearGradient(
                                          colors: [
                                            Color(0xFFFFD700),
                                            Color(0xFFFF8F00)
                                          ],
                                        ),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                            color: Colors.white, width: 1),
                                        boxShadow: const [
                                          BoxShadow(
                                              color: Colors.black45,
                                              blurRadius: 4),
                                        ],
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(Icons.star_rounded,
                                              color: Colors.white, size: 10),
                                          Text(
                                            '$level',
                                            style: GoogleFonts.poppins(
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w900,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        SizedBox(width: compact ? 2 : 4),
                        SizedBox(
                          key: const ValueKey('lobby-settings-action'),
                          width: 44,
                          height: 44,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: onSettingsPressed,
                            child: Center(
                              child: Icon(Icons.settings_rounded,
                                  color: Colors.white, size: compact ? 17 : 22),
                            ),
                          ),
                        ),
                        SizedBox(width: compact ? 2 : 4),
                        SizedBox(
                          key: const ValueKey('lobby-inbox-action'),
                          width: 44,
                          height: 44,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Positioned.fill(
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: onInboxPressed,
                                  child: Center(
                                    child: Icon(
                                      Icons.mark_as_unread_rounded,
                                      color: const Color(0xFFFFD700),
                                      size: compact ? 17 : 22,
                                    ),
                                  ),
                                ),
                              ),
                              if (unreadAnnouncementCount > 0)
                                Positioned(
                                  right: compact ? 8 : 6,
                                  top: compact ? 8 : 6,
                                  child: IgnorePointer(
                                    child: Container(
                                      constraints: BoxConstraints(
                                        minWidth: compact ? 14 : 18,
                                        minHeight: compact ? 14 : 18,
                                      ),
                                      padding: EdgeInsets.symmetric(
                                          horizontal: compact ? 3 : 4),
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        gradient: const LinearGradient(
                                          colors: [
                                            Color(0xFF7BE8FF),
                                            Color(0xFF1678FF)
                                          ],
                                          begin: Alignment.topLeft,
                                          end: Alignment.bottomRight,
                                        ),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                            color: Colors.white, width: 1.2),
                                      ),
                                      child: Text(
                                        unreadAnnouncementCount > 9
                                            ? '9+'
                                            : '$unreadAnnouncementCount',
                                        style: GoogleFonts.poppins(
                                          color: Colors.white,
                                          fontSize: compact ? 7 : 9,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),

                    if (!feedbackBelow) ...[
                      SizedBox(width: compact ? 2 : 4),
                      feedbackShortcut,
                    ],

                    const Spacer(),

                    // Right Group: Coin and Diamond Counters
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Coin Counter Pill
                        _LobbyCurrencyPill(
                          key: coinWalletKey,
                          icon: Icons.monetization_on_rounded,
                          iconColor: const Color(0xFFFFD700),
                          value: '$coins',
                          onAdd: onShopPressed,
                          compact: compact,
                        ),

                        SizedBox(width: compact ? 2 : 5),

                        // Diamond Counter Pill
                        _LobbyCurrencyPill(
                          key: const ValueKey('lobby-diamond-pill'),
                          icon: Icons.diamond_rounded,
                          iconColor: const Color(0xFF00E5FF),
                          value: '$diamonds',
                          onAdd: onShopPressed,
                          compact: compact,
                        ),
                      ],
                    ),
                  ],
                ),
                if (feedbackBelow)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: feedbackShortcut,
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildFeedbackShortcut(bool compact) => Stack(
        clipBehavior: Clip.none,
        children: [
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onFeedbackPressed,
              borderRadius: BorderRadius.circular(9),
              child: Container(
                height: compact ? 26 : 30,
                padding: EdgeInsets.symmetric(horizontal: compact ? 4 : 9),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFFFE15A), Color(0xFFFFA52B)],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: Colors.white, width: 1),
                  boxShadow: const [
                    BoxShadow(color: Colors.black45, blurRadius: 4),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.chat_bubble_rounded,
                        color: const Color(0xFF17213C),
                        size: compact ? 11 : 13),
                    SizedBox(width: compact ? 2 : 4),
                    Text(
                      'FEEDBACK',
                      style: GoogleFonts.poppins(
                        color: const Color(0xFF17213C),
                        fontSize: compact ? 7 : 9,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (unreadFeedbackReplyCount > 0)
            Positioned(
              right: -7,
              top: -8,
              child: Container(
                constraints: const BoxConstraints(minHeight: 20),
                padding: const EdgeInsets.symmetric(horizontal: 5),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF7BE8FF), Color(0xFF1678FF)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.white, width: 1.4),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0xAA1689FF),
                      blurRadius: 8,
                      spreadRadius: 1,
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.mark_email_unread_rounded,
                        color: Colors.white, size: 10),
                    const SizedBox(width: 2),
                    Text(
                      unreadFeedbackReplyCount > 9
                          ? '9+'
                          : '$unreadFeedbackReplyCount',
                      style: GoogleFonts.poppins(
                        color: Colors.white,
                        fontSize: 9,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
}

class _LobbyCurrencyPill extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String value;
  final VoidCallback onAdd;
  final bool compact;

  const _LobbyCurrencyPill({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.value,
    required this.onAdd,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: compact ? 78 : null,
      height: compact ? 24 : 26,
      padding: EdgeInsets.only(left: compact ? 4 : 4, right: 2),
      decoration: BoxDecoration(
        color: const Color(0xFF070F26),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: const Color(0xFF1E3A8A), width: 1.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: iconColor, size: compact ? 14 : 15),
          SizedBox(width: compact ? 2 : 3),
          if (compact)
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  _compactWalletValue(value),
                  maxLines: 1,
                  softWrap: false,
                  style: GoogleFonts.poppins(
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                  ),
                ),
              ),
            )
          else
            Text(
              _compactWalletValue(value),
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.poppins(
                fontSize: 11.5,
                fontWeight: FontWeight.w900,
                color: Colors.white,
              ),
            ),
          SizedBox(width: compact ? 2 : 3),
          GestureDetector(
            onTap: onAdd,
            child: Container(
              width: compact ? 15 : 16,
              height: compact ? 15 : 16,
              decoration: const BoxDecoration(
                color: Color(0xFF00E676),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.add,
                  color: Colors.white, size: compact ? 11 : 12),
            ),
          ),
        ],
      ),
    );
  }
}
