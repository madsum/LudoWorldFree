import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/storage/secure_storage_service.dart';

class FeatureTutorialScreen extends ConsumerStatefulWidget {
  const FeatureTutorialScreen({super.key});

  @override
  ConsumerState<FeatureTutorialScreen> createState() =>
      _FeatureTutorialScreenState();
}

class _FeatureTutorialScreenState extends ConsumerState<FeatureTutorialScreen> {
  static const _slides = <_FeatureSlide>[
    _FeatureSlide(
      title: 'Online Multiplayer',
      description:
          'Jump into 2-player or 4-player games and meet players from around the world.',
      image: 'assets/images/online-game.webp',
      icon: Icons.public_rounded,
      imageFit: BoxFit.contain,
    ),
    _FeatureSlide(
      title: 'Private Games',
      description:
          'Create a private room for 2 or 4 players, then share its invite with your friends.',
      image: 'assets/images/friends-n-family.webp',
      icon: Icons.lock_rounded,
      imageFit: BoxFit.contain,
    ),
    _FeatureSlide(
      title: 'Find New Buddies',
      description:
          'Send a buddy request from a player card during an online match. Accept requests to grow your Friends list.',
      image: 'assets/images/buddy-add.png',
      icon: Icons.person_add_alt_1_rounded,
      imageFit: BoxFit.contain,
    ),
    _FeatureSlide(
      title: 'Text Chat',
      description:
          'Open the chat button by the player cards to message everyone in your online match.',
      image: 'assets/images/tutorial_chat_controls.jpeg',
      icon: Icons.chat_bubble_rounded,
      imageFit: BoxFit.cover,
      screenshot: true,
    ),
    _FeatureSlide(
      title: 'Audio Calls',
      description:
          'Start an in-game audio call with another player and talk while you play.',
      icon: Icons.call_rounded,
    ),
    _FeatureSlide(
      title: 'Video Calls',
      description:
          'Use video calling to see and talk with another player during your game.',
      icon: Icons.video_call_rounded,
    ),
    _FeatureSlide(
      title: 'Friendly Gameplay',
      description:
          'Want more time to chat? Ask the other players to pause the dice timer for a relaxed match.',
      image: 'assets/images/tutorial_game_toolbar.jpeg',
      icon: Icons.people_alt_rounded,
      imageFit: BoxFit.cover,
      screenshot: true,
    ),
    _FeatureSlide(
      title: 'Dice Timer Voting',
      description:
          'Tap the timer request control during an online game. The other players vote, and the timer stops if the request passes.',
      image: 'assets/images/tutorial_game_toolbar.jpeg',
      icon: Icons.how_to_vote_rounded,
      imageFit: BoxFit.cover,
      screenshot: true,
    ),
    _FeatureSlide(
      title: 'Talk to the Ludo Team',
      description:
          'Open the feedback shortcut in the lobby to report a bug, suggest a feature, or send a message to the admin team.',
      icon: Icons.support_agent_rounded,
    ),
    _FeatureSlide(
      title: 'Free to Play',
      description:
          'Play for free. A limited number of ads help cover the servers and keep the game running.',
      icon: Icons.favorite_rounded,
    ),
  ];

  int _page = 0;
  bool _saving = false;
  bool _allowPop = false;

  Future<void> _finish() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(secureStorageServiceProvider)
          .markFeatureTutorialCompleted();
    } catch (_) {
      // Continue into the app if secure storage is temporarily unavailable.
    }
    if (!mounted) return;
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.pop();
    });
  }

  void _next() {
    if (_page < _slides.length) {
      setState(() => _page++);
    } else {
      _finish();
    }
  }

  void _previous() {
    if (_page > 0) setState(() => _page--);
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final isWelcome = _page == 0;
    final isLast = _page == _slides.length;
    final slide = isWelcome ? null : _slides[_page - 1];

    return PopScope(
      canPop: _allowPop,
      child: Scaffold(
        backgroundColor: AppColors.bgNavy,
        body: SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              size.width < 380 ? 18 : 24,
              12,
              size.width < 380 ? 18 : 24,
              18,
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Image.asset(
                      'assets/images/ludo_logo_circle.png',
                      width: 35,
                      height: 35,
                      errorBuilder: (_, __, ___) => const Icon(
                        Icons.casino_rounded,
                        color: AppColors.gold,
                        size: 32,
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        'LUDO WORLD FREE',
                        style: GoogleFonts.poppins(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.1,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _finish,
                      child: Text(
                        "Skip Tutorial",
                        style: GoogleFonts.poppins(
                          color: Colors.white70,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text(
                      isWelcome ? 'WELCOME' : '${_page} / ${_slides.length}',
                      style: GoogleFonts.poppins(
                        color: AppColors.gold,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: LinearProgressIndicator(
                          minHeight: 5,
                          value: isWelcome ? 0 : _page / _slides.length,
                          backgroundColor: Colors.white12,
                          valueColor:
                              const AlwaysStoppedAnimation(AppColors.gold),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 320),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0.06, 0),
                          end: Offset.zero,
                        ).animate(animation),
                        child: child,
                      ),
                    ),
                    child: isWelcome
                        ? _buildWelcome(size)
                        : _buildFeature(slide!, size),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (_page > 0)
                      OutlinedButton.icon(
                        onPressed: _previous,
                        icon: const Icon(Icons.arrow_back_rounded, size: 18),
                        label: const Text('Previous'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white24),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 13,
                          ),
                        ),
                      )
                    else
                      const SizedBox(width: 1),
                    const Spacer(),
                    FilledButton.icon(
                      onPressed: _saving ? null : (isLast ? _finish : _next),
                      icon: Icon(
                        isLast
                            ? Icons.play_arrow_rounded
                            : Icons.arrow_forward_rounded,
                      ),
                      label: Text(isLast
                          ? "Let's Play!"
                          : isWelcome
                              ? 'Get Started'
                              : 'Next'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.gold,
                        foregroundColor: AppColors.bgNavy,
                        textStyle: GoogleFonts.poppins(
                          fontWeight: FontWeight.w800,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWelcome(Size size) => _TutorialPageBody(
        key: const ValueKey('tutorial-welcome'),
        title: 'Welcome to Ludo World Free',
        description:
            'Play Ludo, meet new buddies, and stay connected. Here is a quick tour of the ways to play and connect.',
        icon: Icons.casino_rounded,
        image: 'assets/images/online-game.webp',
        imageFit: BoxFit.contain,
        imageHeight: (size.height * 0.30).clamp(170, 260).toDouble(),
      );

  Widget _buildFeature(_FeatureSlide slide, Size size) => _TutorialPageBody(
        key: ValueKey('tutorial-${slide.title}'),
        title: slide.title,
        description: slide.description,
        icon: slide.icon,
        image: slide.image,
        imageFit: slide.imageFit,
        screenshot: slide.screenshot,
        imageHeight: (size.height * (slide.screenshot ? 0.28 : 0.30))
            .clamp(slide.screenshot ? 155 : 170, slide.screenshot ? 235 : 255)
            .toDouble(),
      );
}

class _TutorialPageBody extends StatelessWidget {
  const _TutorialPageBody({
    super.key,
    required this.title,
    required this.description,
    required this.icon,
    this.image,
    this.imageFit = BoxFit.contain,
    this.screenshot = false,
    required this.imageHeight,
  });

  final String title;
  final String description;
  final IconData icon;
  final String? image;
  final BoxFit imageFit;
  final bool screenshot;
  final double imageHeight;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        key: key,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  height: imageHeight,
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: 6, bottom: 20),
                  padding: EdgeInsets.all(screenshot ? 6 : 12),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        const Color(0xFF16345C),
                        AppColors.bgNavy.withValues(alpha: 0.92),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                        color: AppColors.gold.withValues(alpha: 0.55)),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black26,
                        blurRadius: 22,
                        offset: Offset(0, 10),
                      ),
                    ],
                  ),
                  child: image == null
                      ? _FeatureIconArt(icon: icon)
                      : ClipRRect(
                          borderRadius: BorderRadius.circular(17),
                          child: Image.asset(
                            image!,
                            fit: imageFit,
                            alignment: Alignment.center,
                            errorBuilder: (_, __, ___) =>
                                _FeatureIconArt(icon: icon),
                          ),
                        ),
                ),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.poppins(
                    color: Colors.white,
                    fontSize: 25,
                    height: 1.15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  description,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.poppins(
                    color: Colors.white70,
                    fontSize: 15,
                    height: 1.55,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

class _FeatureIconArt extends StatelessWidget {
  const _FeatureIconArt({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) => Center(
        child: Container(
          width: 132,
          height: 132,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(
              colors: [Color(0xFFFFE082), Color(0xFFFFB300)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.gold.withValues(alpha: 0.3),
                blurRadius: 28,
                spreadRadius: 3,
              ),
            ],
          ),
          child: Icon(icon, size: 66, color: AppColors.bgNavy),
        ),
      );
}

class _FeatureSlide {
  const _FeatureSlide({
    required this.title,
    required this.description,
    required this.icon,
    this.image,
    this.imageFit = BoxFit.contain,
    this.screenshot = false,
  });

  final String title;
  final String description;
  final IconData icon;
  final String? image;
  final BoxFit imageFit;
  final bool screenshot;
}
