import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/audio/game_audio_service.dart';
import '../../core/constants/app_colors.dart';

class MusicVolumeSheet {
  static Future<void> show(
    BuildContext context,
    GameAudioService audio,
  ) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF102447),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => StatefulBuilder(
        builder: (_, setState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'MUSIC VOLUME',
                  style: GoogleFonts.poppins(
                    color: AppColors.gold,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Icon(Icons.volume_down_rounded,
                        color: Colors.white70),
                    Expanded(
                      child: Slider(
                        value: audio.musicVolume,
                        min: 0,
                        max: 1,
                        divisions: 20,
                        activeColor: AppColors.gold,
                        inactiveColor: Colors.white24,
                        onChanged: (volume) {
                          setState(() {});
                          unawaited(audio.setMusicVolume(volume));
                        },
                      ),
                    ),
                    const Icon(Icons.volume_up_rounded,
                        color: Colors.white70),
                  ],
                ),
                Text(
                  '${(audio.musicVolume * 100).round()}%',
                  style: GoogleFonts.poppins(
                    color: Colors.white70,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
