import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'action_emoji_data.dart';
import 'mjolnir_icon.dart';
import 'unicode_emoji_data.dart';

class EmojiPickerDialog extends StatefulWidget {
  const EmojiPickerDialog({super.key});

  static const categories = <String>[
    'Arcade',
    'Smileys & Emotion',
    'Symbols',
    'Flags',
    'People & Body',
    'Animals & Nature',
    'Food & Drink',
    'Travel & Places',
    'Activities',
    'Objects',
    'Component',
  ];

  static Future<String?> show(BuildContext context) => showDialog<String>(
        context: context,
        builder: (context) => const EmojiPickerDialog(),
      );

  @override
  State<EmojiPickerDialog> createState() => _EmojiPickerDialogState();
}

class _EmojiPickerDialogState extends State<EmojiPickerDialog> {
  int _categoryIndex = 0;

  void _showPreviousCategory() {
    if (_categoryIndex == 0) return;
    setState(() => _categoryIndex--);
  }

  void _showNextCategory() {
    if (_categoryIndex >= EmojiPickerDialog.categories.length - 1) return;
    setState(() => _categoryIndex++);
  }

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.sizeOf(context).height;
    final category = EmojiPickerDialog.categories[_categoryIndex];
    final emojis = category == 'Arcade'
        ? ActionEmoji.all.map((action) => action.wireValue).toList()
        : unicodeEmojiByCategory[category]!;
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
              Color(0xFF102454),
              Color(0xFF091536),
              Color(0xFF050C21),
              Color(0xFF030714),
            ],
          ),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: const Color(0xFFFFD84D), width: 2.2),
          boxShadow: const [
            BoxShadow(
              color: Color(0xCC000000),
              blurRadius: 28,
              spreadRadius: 4,
              offset: Offset(0, 10),
            ),
            BoxShadow(
              color: Color(0x553BA7FF),
              blurRadius: 22,
              spreadRadius: 1,
            ),
            BoxShadow(
              color: Color(0x55FFD84D),
              blurRadius: 14,
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: double.infinity,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xFFFFA938),
                    Color(0xFFFF5528),
                    Color(0xFFD60D2E),
                  ],
                ),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: const Color(0xFFFFDC73), width: 2),
                boxShadow: const [
                  BoxShadow(color: Color(0x77FFB53D), blurRadius: 14),
                  BoxShadow(
                    color: Color(0xAA000000),
                    blurRadius: 8,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: 18,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.white.withValues(alpha: 0.34),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          vertical: 7, horizontal: 12),
                      child: Text(
                        category,
                        textAlign: TextAlign.center,
                        style: GoogleFonts.poppins(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          shadows: const [
                            Shadow(
                              color: Color(0xCC5E0900),
                              blurRadius: 4,
                              offset: Offset(0, 2),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Flexible(
              fit: FlexFit.loose,
              child: GridView.builder(
                key: ValueKey(category),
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
            Row(
              children: [
                _categoryButton(
                  icon: Icons.arrow_back_rounded,
                  label: 'BACK',
                  enabled: _categoryIndex > 0,
                  onPressed: _showPreviousCategory,
                ),
                Expanded(
                  child: Text(
                    '${_categoryIndex + 1} / ${EmojiPickerDialog.categories.length}',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.poppins(
                      color: const Color(0xFFFFE57F),
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                _categoryButton(
                  icon: Icons.arrow_forward_rounded,
                  label: 'NEXT',
                  enabled:
                      _categoryIndex < EmojiPickerDialog.categories.length - 1,
                  onPressed: _showNextCategory,
                ),
              ],
            ),
            const SizedBox(height: 4),
            TextButton.icon(
              onPressed: () => Navigator.of(context).pop(),
              style: TextButton.styleFrom(
                backgroundColor: const Color(0xFF0A2E72),
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
                side: const BorderSide(color: Color(0xFFFFD84D), width: 1.8),
                shape: const StadiumBorder(),
                shadowColor: const Color(0xFF3CA8FF),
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
                    Shadow(
                      color: Color(0xCC000000),
                      blurRadius: 4,
                      offset: Offset(0, 1),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _categoryButton({
    required IconData icon,
    required String label,
    required bool enabled,
    required VoidCallback onPressed,
  }) => TextButton.icon(
        onPressed: enabled ? onPressed : null,
        style: TextButton.styleFrom(
          foregroundColor: Colors.white,
          disabledForegroundColor: Colors.white30,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          shape: const StadiumBorder(),
        ),
        icon: Icon(icon, size: 18),
        label: Text(
          label,
          style: GoogleFonts.poppins(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: .5,
          ),
        ),
      );
}

/// Renders an emoji at 100% opacity with boosted contrast/saturation and crisp
/// dark edge separation so it stays vivid and sharp rather than washed-out.
class ShinyEmoji extends StatelessWidget {
  const ShinyEmoji({
    super.key,
    required this.emoji,
    required this.size,
    this.extraShadows = const <Shadow>[],
  });

  final String emoji;
  final double size;
  final List<Shadow> extraShadows;

  // Saturation 1.22 (Rec.709) + contrast 1.12 + slight black-point anchor (-10)
  // keeps dark outlines deep while making bright colors pop crisply.
  static const List<double> _vividColorMatrix = <double>[
    1.3140, -0.1762, -0.0178, 0, -10,
    -0.0524, 1.1902, -0.0178, 0, -10,
    -0.0524, -0.1762, 1.3486, 0, -10,
    0, 0, 0, 1, 0,
  ];

  @override
  Widget build(BuildContext context) {
    if (emoji == 'mjolnir') {
      return MjolnirIcon(size: size);
    }
    return ColorFiltered(
      colorFilter: const ColorFilter.matrix(_vividColorMatrix),
      child: Text(
        emoji,
        textAlign: TextAlign.center,
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          // Explicit opaque white prevents inheriting ThemeData.bodyMedium's
          // Colors.white60 alpha, which otherwise washes out color emojis.
          color: const Color(0xFFFFFFFF),
          fontSize: size,
          height: 1.0,
          shadows: [
            const Shadow(
              color: Color(0xEB000000),
              blurRadius: 4,
              offset: Offset(0, 2),
            ),
            const Shadow(
              color: Color(0x99000000),
              blurRadius: 1,
              offset: Offset(0, 1),
            ),
            ...extraShadows,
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
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          boxShadow: const [
            BoxShadow(
              color: Color(0xAA000000),
              blurRadius: 6,
              offset: Offset(0, 3),
            ),
            BoxShadow(
              color: Color(0x38FFD84D),
              blurRadius: 7,
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: Ink(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF13295C),
                  Color(0xFF091536),
                  Color(0xFF04091B),
                ],
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFFFD952), width: 1.8),
            ),
            child: InkWell(
              onTap: onTap,
              splashColor: const Color(0x44FFD952),
              highlightColor: const Color(0x22FFFFFF),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final emojiSize = (constraints.biggest.shortestSide * 0.72)
                      .clamp(34.0, 56.0);
                  final action = ActionEmoji.fromWireValue(emoji);
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      const IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: RadialGradient(
                              center: Alignment(0, 0.05),
                              radius: 0.74,
                              colors: [
                                Color(0x42267BFF),
                                Color(0x141546A6),
                                Color(0x0004091B),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: 22,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.white.withValues(alpha: 0.24),
                                  Colors.white.withValues(alpha: 0.05),
                                  Colors.transparent,
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        top: 0,
                        left: 6,
                        right: 6,
                        height: 1.2,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  Colors.transparent,
                                  Colors.white.withValues(alpha: 0.72),
                                  Colors.transparent,
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: action == null
                              ? FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: ShinyEmoji(
                                    emoji: emoji,
                                    size: emojiSize,
                                  ),
                                )
                              : Image.asset(
                                  'assets/images/action/${action.imageAsset}',
                                  width: emojiSize * 1.25,
                                  height: emojiSize * 1.25,
                                  fit: BoxFit.contain,
                                  filterQuality: FilterQuality.high,
                                  errorBuilder: (context, error, stackTrace) =>
                                      Icon(
                                    Icons.sports_martial_arts_rounded,
                                    color: Colors.amberAccent,
                                    size: emojiSize,
                                  ),
                                ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );
}
