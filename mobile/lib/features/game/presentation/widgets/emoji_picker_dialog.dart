import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'mjolnir_icon.dart';

class EmojiPickerDialog extends StatelessWidget {
  const EmojiPickerDialog({super.key});

  static const emojis = <String>[
    '😀',
    '😂',
    '😎',
    '😡',
    '😭',
    '👑',
    '💣',
    '🎲',
    '👍',
    '🌵',
    '🤔',
    '😮',
    '❤️',
    '😘',
    '💋',
    '🔪',
    'mjolnir',
    '🎉',
    '🥳',
    '😴',
    '👏',
  ];

  static Future<String?> show(BuildContext context) => showDialog<String>(
        context: context,
        builder: (context) => const EmojiPickerDialog(),
      );

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.sizeOf(context).height;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 24),
      child: Container(
        constraints:
            BoxConstraints(maxWidth: 560, maxHeight: screenHeight * .74),
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xFF218DF4),
              Color(0xFF1465D7),
              Color(0xFF1049AA),
              Color(0xFF102F78),
            ],
          ),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: const Color(0xFFFFD45A), width: 2),
          boxShadow: const [
            BoxShadow(
              color: Color(0x99000000),
              blurRadius: 28,
              spreadRadius: 3,
              offset: Offset(0, 8),
            ),
            BoxShadow(
              color: Color(0x8872C9FF),
              blurRadius: 24,
              spreadRadius: 2,
            ),
            BoxShadow(
              color: Color(0x66FFD45A),
              blurRadius: 12,
              spreadRadius: 1,
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 220,
              padding: const EdgeInsets.symmetric(vertical: 7),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFFFFA23A),
                    Color(0xFFFF542D),
                    Color(0xFFE20E32),
                  ],
                ),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: const Color(0xFFFFB55A), width: 2),
                boxShadow: const [
                  BoxShadow(color: Color(0x88FFB53D), blurRadius: 15),
                  BoxShadow(
                    color: Colors.black45,
                    blurRadius: 8,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: Text(
                'Emoji',
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(
                  color: Colors.white,
                  fontSize: 23,
                  fontWeight: FontWeight.w800,
                  shadows: const [
                    Shadow(color: Color(0xAA7D1700), blurRadius: 4),
                    Shadow(color: Color(0x88FFFFFF), blurRadius: 1),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Flexible(
              fit: FlexFit.loose,
              child: GridView.builder(
                shrinkWrap: true,
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.only(bottom: 4),
                itemCount: emojis.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 5,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                  childAspectRatio: .86,
                ),
                itemBuilder: (context, index) => _EmojiTile(
                  emoji: emojis[index],
                  onTap: () => Navigator.of(context).pop(emojis[index]),
                ),
              ),
            ),
            TextButton.icon(
              onPressed: () => Navigator.of(context).pop(),
              style: TextButton.styleFrom(
                backgroundColor: const Color(0xFF0875D9),
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
                side: const BorderSide(color: Color(0xFFFFD45A), width: 1.5),
                shape: const StadiumBorder(),
                shadowColor: const Color(0xFF66CFFF),
                elevation: 8,
              ),
              icon: const Icon(Icons.close_rounded, size: 18),
              label: Text(
                'CLOSE',
                style: GoogleFonts.poppins(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.5,
                  shadows: const [
                    Shadow(color: Color(0xCC064B9C), blurRadius: 5),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmojiTile extends StatelessWidget {
  const _EmojiTile({required this.emoji, required this.onTap});

  final String emoji;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(13),
          child: Ink(
            decoration: BoxDecoration(
              gradient: const RadialGradient(
                center: Alignment(-0.35, -0.72),
                radius: 1.45,
                colors: [
                  Color(0xFF8AE8FF),
                  Color(0xFF39AFFF),
                  Color(0xFF1378E4),
                  Color(0xFF0753B1),
                ],
              ),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: const Color(0xFFFFDF76), width: 2),
              boxShadow: const [
                BoxShadow(
                  color: Color(0xAA000000),
                  blurRadius: 6,
                  offset: Offset(0, 3),
                ),
                BoxShadow(
                  color: Color(0x8876D5FF),
                  blurRadius: 16,
                  spreadRadius: 2,
                ),
                BoxShadow(
                  color: Color(0x66FFD45A),
                  blurRadius: 8,
                ),
              ],
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned(
                  top: 9,
                  left: 11,
                  child: IgnorePointer(
                    child: Container(
                      width: 34,
                      height: 10,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.42),
                        borderRadius: BorderRadius.circular(8),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.white.withValues(alpha: 0.38),
                            blurRadius: 10,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (emoji == 'mjolnir')
                  const MjolnirIcon(size: 44)
                else
                  Text(
                    emoji,
                    style: const TextStyle(
                      fontSize: 41,
                      shadows: [
                        Shadow(color: Color(0xDDFFFFFF), blurRadius: 10),
                        Shadow(color: Color(0xAAFFD54F), blurRadius: 16),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
}
