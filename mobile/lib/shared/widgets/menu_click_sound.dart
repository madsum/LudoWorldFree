import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/game_audio_service.dart';

abstract final class MenuClickSound {
  static void play(BuildContext context) {
    ProviderScope.containerOf(context)
        .read(gameAudioServiceProvider)
        .playEffect('audio/tap.mp3');
  }
}
