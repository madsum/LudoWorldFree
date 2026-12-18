enum ActionEmojiEffect { fire, explosion, gunshot, slash, impact, bite }

class ActionEmoji {
  const ActionEmoji({
    required this.id,
    required this.label,
    required this.imageAsset,
    required this.soundAsset,
    required this.effect,
  });

  final String id;
  final String label;
  final String imageAsset;
  final String soundAsset;
  final ActionEmojiEffect effect;

  String get wireValue => 'action:$id';

  static const List<ActionEmoji> all = <ActionEmoji>[
    ActionEmoji(
      id: 'rocket',
      label: 'Rocket',
      imageAsset: 'rocket.webp',
      soundAsset: 'rocket.m4a',
      effect: ActionEmojiEffect.explosion,
    ),
    ActionEmoji(
      id: 'missile',
      label: 'Missile',
      imageAsset: 'rocket.webp',
      soundAsset: 'missile.m4a',
      effect: ActionEmojiEffect.explosion,
    ),
    ActionEmoji(
      id: 'bomb',
      label: 'Bomb',
      imageAsset: 'bomb.webp',
      soundAsset: 'bomb_explosion.m4a',
      effect: ActionEmojiEffect.explosion,
    ),
    ActionEmoji(
      id: 'dynamide-fire',
      label: 'Dynamite',
      imageAsset: 'dynamide-fire.webp',
      soundAsset: 'dynamid.mp3',
      effect: ActionEmojiEffect.fire,
    ),
    ActionEmoji(
      id: 'grenade-fire',
      label: 'Grenade',
      imageAsset: 'grenade-fire.webp',
      soundAsset: 'grenade.mp3',
      effect: ActionEmojiEffect.explosion,
    ),
    ActionEmoji(
      id: 'rpg',
      label: 'RPG',
      imageAsset: 'rpg.webp',
      soundAsset: 'rpg.m4a',
      effect: ActionEmojiEffect.explosion,
    ),
    ActionEmoji(
      id: 'ak47-gun',
      label: 'AK-47',
      imageAsset: 'ak47-gun.webp',
      soundAsset: 'ak47.m4a',
      effect: ActionEmojiEffect.gunshot,
    ),
    ActionEmoji(
      id: 'belgium-gun',
      label: 'Belgium Gun',
      imageAsset: 'belgium-gun.webp',
      soundAsset: 'belgium-gun.m4a',
      effect: ActionEmojiEffect.gunshot,
    ),
    ActionEmoji(
      id: 'china-gun',
      label: 'China Gun',
      imageAsset: 'china-gun.webp',
      soundAsset: 'china-gun.m4a',
      effect: ActionEmojiEffect.gunshot,
    ),
    ActionEmoji(
      id: 'xm7-gun',
      label: 'XM7',
      imageAsset: 'XM7-gun.webp',
      soundAsset: 'xm7.m4a',
      effect: ActionEmojiEffect.gunshot,
    ),
    ActionEmoji(
      id: 'sauer-gun',
      label: 'Sauer Gun',
      imageAsset: 'sauer-gun.webp',
      soundAsset: 'm4a1.m4a',
      effect: ActionEmojiEffect.gunshot,
    ),
    ActionEmoji(
      id: 'revolver',
      label: 'Revolver',
      imageAsset: 'revolver.webp',
      soundAsset: 'revolver.m4a',
      effect: ActionEmojiEffect.gunshot,
    ),
    ActionEmoji(
      id: 'knife',
      label: 'Knife',
      imageAsset: 'knife.webp',
      soundAsset: 'knife.m4a',
      effect: ActionEmojiEffect.slash,
    ),
    ActionEmoji(
      id: 'sword',
      label: 'Sword',
      imageAsset: 'sword.webp',
      soundAsset: 'sword.m4a',
      effect: ActionEmojiEffect.slash,
    ),
    ActionEmoji(
      id: 'bite',
      label: 'Bite',
      imageAsset: 'bite.webp',
      soundAsset: 'dracula_bite.m4a',
      effect: ActionEmojiEffect.bite,
    ),
    ActionEmoji(
      id: 'flying-kick',
      label: 'Flying Kick',
      imageAsset: 'flying-kick.webp',
      soundAsset: 'flying_kick.m4a',
      effect: ActionEmojiEffect.impact,
    ),
    ActionEmoji(
      id: 'hammer',
      label: 'Hammer',
      imageAsset: 'hammer.webp',
      soundAsset: 'hammer.m4a',
      effect: ActionEmojiEffect.impact,
    ),
    ActionEmoji(
      id: 'kick',
      label: 'Kick',
      imageAsset: 'kick.webp',
      soundAsset: 'kick.m4a',
      effect: ActionEmojiEffect.impact,
    ),
    ActionEmoji(
      id: 'punch',
      label: 'Punch',
      imageAsset: 'punch.webp',
      soundAsset: 'punch.m4a',
      effect: ActionEmojiEffect.impact,
    ),
    ActionEmoji(
      id: 'pinch',
      label: 'Pinch',
      imageAsset: 'pinch.webp',
      soundAsset: 'scratching.mp3',
      effect: ActionEmojiEffect.impact,
    ),
    ActionEmoji(
      id: 'scrach',
      label: 'Scratch',
      imageAsset: 'scrach.webp',
      soundAsset: 'scratching.mp3',
      effect: ActionEmojiEffect.slash,
    ),
    ActionEmoji(
      id: 'slap',
      label: 'Slap',
      imageAsset: 'slap.webp',
      soundAsset: 'slap.m4a',
      effect: ActionEmojiEffect.impact,
    ),
  ];

  static final Map<String, ActionEmoji> byWireValue = <String, ActionEmoji>{
    for (final action in all) action.wireValue: action,
  };

  static ActionEmoji? fromWireValue(String value) => byWireValue[value];
}
