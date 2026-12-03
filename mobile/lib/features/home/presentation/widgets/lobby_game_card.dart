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
  final double iconSize;
  final double densityScale;

  const LobbyGameCard({
    super.key,
    required this.title,
    this.playerCount,
    required this.cardType,
    required this.onTap,
    this.iconSize = 48,
    this.densityScale = 1,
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
        width: iconSize,
        height: iconSize,
        cacheWidth: (iconSize * 2).round(),
        cacheHeight: (iconSize * 2).round(),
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
        borderRadius: BorderRadius.circular(16 * densityScale),
        border: Border.all(
          color: const Color(0xFF00E5FF),
          width: 2.5 * densityScale,
        ),
        boxShadow: [
          BoxShadow(
            color: Color(0xFF00838F),
            blurRadius: 8 * densityScale,
            offset: Offset(0, 4 * densityScale),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14 * densityScale),
          onTap: () {
            MenuClickSound.play(context);
            onTap();
          },
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 4 * densityScale,
              vertical: 6 * densityScale,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Top Graphic
                _buildCardTopGraphic(),

                SizedBox(height: 5 * densityScale),

                // Main Title Text
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    title.toUpperCase(),
                    style: GoogleFonts.poppins(
                      fontSize: 15 * densityScale,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      letterSpacing: 0.8 * densityScale,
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
                  SizedBox(height: 3 * densityScale),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6 * densityScale,
                          height: 6 * densityScale,
                          decoration: const BoxDecoration(
                            color: Color(0xFF00E676),
                            shape: BoxShape.circle,
                          ),
                        ),
                        SizedBox(width: 3 * densityScale),
                        Text(
                          'Players: $playerCount',
                          style: GoogleFonts.poppins(
                            fontSize: 9.5 * densityScale,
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
