import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../shared/widgets/menu_click_sound.dart';

enum LobbyCardType {
  online,
  teamUp,
  friends,
  computer,
  passNPlay,
}

class LobbyGameCard extends StatelessWidget {
  final String title;
  final String? playerCount;
  final LobbyCardType cardType;
  final VoidCallback onTap;

  const LobbyGameCard({
    super.key,
    required this.title,
    this.playerCount,
    required this.cardType,
    required this.onTap,
  });

  Widget _buildCardTopGraphic() {
    final imagePath = switch (cardType) {
      LobbyCardType.online => 'assets/images/online-game.webp',
      LobbyCardType.teamUp => 'assets/images/team-up.webp',
      LobbyCardType.friends => 'assets/images/friends-n-family.webp',
      LobbyCardType.computer => 'assets/images/vs-computer.webp',
      LobbyCardType.passNPlay => 'assets/images/pass-n-play.webp',
    };

    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Image.asset(
        imagePath,
        width: 66,
        height: 66,
        cacheWidth: 256,
        cacheHeight: 256,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        excludeFromSemantics: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [
            Color(0xFFFFF59D),
            Color(0xFFFFE082),
            Color(0xFFFFCA28),
            Color(0xFFFFB300),
          ],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF00E5FF), width: 2.5),
        boxShadow: const [
          BoxShadow(
            color: Color(0xFF00838F),
            blurRadius: 8,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () {
            MenuClickSound.play(context);
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Top Graphic
                _buildCardTopGraphic(),

                const SizedBox(height: 6),

                // Main Title Text
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    title.toUpperCase(),
                    style: GoogleFonts.poppins(
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      letterSpacing: 0.8,
                      shadows: const [
                        Shadow(
                            color: Colors.black87,
                            blurRadius: 4,
                            offset: Offset(0, 2)),
                        Shadow(
                            color: Color(0xFF1565C0),
                            blurRadius: 2,
                            offset: Offset(0, 1)),
                      ],
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),

                // Live Player Count Badge
                if (playerCount != null) ...[
                  const SizedBox(height: 4),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: const BoxDecoration(
                            color: Color(0xFF00E676),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 3),
                        Text(
                          'Players: $playerCount',
                          style: GoogleFonts.poppins(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w900,
                            color: const Color(0xFF0D1B3E),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
