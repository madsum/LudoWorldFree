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

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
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
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // Left Group: Profile Avatar with Level Star + Settings + Mail
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                GestureDetector(
                  onTap: onProfilePressed,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const LinearGradient(
                            colors: [Color(0xFFFFEA00), Color(0xFFFF8F00)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          border: Border.all(color: Colors.white, width: 1.5),
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.gold.withValues(alpha: 0.5),
                              blurRadius: 8,
                            ),
                          ],
                        ),
                        child: CircleAvatar(
                          radius: 19,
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
                              colors: [Color(0xFFFFD700), Color(0xFFFF8F00)],
                            ),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.white, width: 1),
                            boxShadow: const [
                              BoxShadow(color: Colors.black45, blurRadius: 4),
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

                const SizedBox(width: 8),

                // Settings Gear Button
                IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  icon: const Icon(Icons.settings_rounded,
                      color: Colors.white, size: 22),
                  onPressed: onSettingsPressed,
                ),

                const SizedBox(width: 6),

                // Mail inbox with unread announcement count.
                Stack(
                  children: [
                    IconButton(
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      icon: const Icon(Icons.mark_as_unread_rounded,
                          color: Color(0xFFFFD700), size: 22),
                      onPressed: onInboxPressed,
                    ),
                    if (unreadAnnouncementCount > 0)
                      Positioned(
                        right: -7,
                        top: -8,
                        child: Container(
                          constraints: const BoxConstraints(
                              minWidth: 18, minHeight: 18),
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF7BE8FF), Color(0xFF1678FF)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.white, width: 1.2),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0xAA1689FF),
                                blurRadius: 8,
                                spreadRadius: 1,
                              ),
                            ],
                          ),
                          child: Text(
                            unreadAnnouncementCount > 9
                                ? '9+'
                                : '$unreadAnnouncementCount',
                            style: GoogleFonts.poppins(
                              color: Colors.white,
                              fontSize: 9,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),

            const SizedBox(width: 4),

            // Prominent feedback shortcut, kept compact for narrow phones.
            Builder(builder: (context) {
              final compact = MediaQuery.sizeOf(context).width < 390;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: onFeedbackPressed,
                      borderRadius: BorderRadius.circular(9),
                      child: Container(
                        height: 30,
                        padding: EdgeInsets.symmetric(
                            horizontal: compact ? 6 : 9),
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
                            const Icon(Icons.chat_bubble_rounded,
                                color: Color(0xFF17213C), size: 13),
                            const SizedBox(width: 4),
                            Text(
                              'FEEDBACK',
                              style: GoogleFonts.poppins(
                                color: const Color(0xFF17213C),
                                fontSize: compact ? 8 : 9,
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
            }),

            const SizedBox(width: 4),

            // Right Group: Diamond Counter, Coin Counter, Shop Button
            Flexible(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Diamond Counter Pill
                  Flexible(
                    child: _LobbyCurrencyPill(
                      icon: Icons.diamond_rounded,
                      iconColor: const Color(0xFF00E5FF),
                      value: '$diamonds',
                      onAdd: onShopPressed,
                    ),
                  ),

                  const SizedBox(width: 5),

                  // Coin Counter Pill
                  Flexible(
                    child: _LobbyCurrencyPill(
                      key: coinWalletKey,
                      icon: Icons.monetization_on_rounded,
                      iconColor: const Color(0xFFFFD700),
                      value: '$coins',
                      onAdd: onShopPressed,
                    ),
                  ),

                  const SizedBox(width: 5),

                  // Shopping Cart Button
                  GestureDetector(
                    onTap: onShopPressed,
                    child: Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFFFFEA00), Color(0xFFFF8F00)],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        ),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.white, width: 1),
                        boxShadow: const [
                          BoxShadow(color: Colors.black45, blurRadius: 4),
                        ],
                      ),
                      child: const Icon(Icons.shopping_cart_rounded,
                          color: Colors.black87, size: 17),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LobbyCurrencyPill extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String value;
  final VoidCallback onAdd;

  const _LobbyCurrencyPill({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.value,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 26,
      padding: const EdgeInsets.only(left: 4, right: 2),
      decoration: BoxDecoration(
        color: const Color(0xFF070F26),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: const Color(0xFF1E3A8A), width: 1.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: iconColor, size: 15),
          const SizedBox(width: 3),
          Flexible(
            child: Text(
              _compactWalletValue(value),
              style: GoogleFonts.poppins(
                fontSize: 11.5,
                fontWeight: FontWeight.w900,
                color: Colors.white,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 3),
          GestureDetector(
            onTap: onAdd,
            child: Container(
              width: 16,
              height: 16,
              decoration: const BoxDecoration(
                color: Color(0xFF00E676),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.add, color: Colors.white, size: 12),
            ),
          ),
        ],
      ),
    );
  }
}
