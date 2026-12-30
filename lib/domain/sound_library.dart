/// Piko's bundled sound-effects library. Every file in `assets/sounds` was synthesised for Piko
/// (see `scripts/make_sound_effects.py` and `assets/sounds/LICENSE.txt`), so it is free to use anywhere.
class SoundEffect {
  const SoundEffect(this.id, this.label, this.category, this.durationMs);
  final String id, label, category;

  /// Length of the sound in milliseconds (approximate; the exact value is probed on import).
  final int durationMs;
  String get assetPath => 'assets/sounds/$id.m4a';
}

const soundCategories = ['Whoosh', 'Impact', 'Pop & UI', 'Funny', 'Ambience'];

const soundEffects = <SoundEffect>[
  SoundEffect('whoosh', 'Whoosh', 'Whoosh', 900),
  SoundEffect('swoosh', 'Swoosh', 'Whoosh', 450),
  SoundEffect('swipe', 'Swipe', 'Whoosh', 300),
  SoundEffect('riser', 'Riser', 'Whoosh', 2200),
  SoundEffect('downer', 'Downer', 'Whoosh', 1800),
  SoundEffect('reverse_crash', 'Reverse crash', 'Whoosh', 1600),
  SoundEffect('glitch', 'Glitch', 'Whoosh', 600),
  SoundEffect('zap', 'Zap', 'Whoosh', 400),
  SoundEffect('boom', 'Boom', 'Impact', 3100),
  SoundEffect('hit', 'Hit', 'Impact', 550),
  SoundEffect('punch', 'Punch', 'Impact', 300),
  SoundEffect('slam', 'Slam', 'Impact', 1000),
  SoundEffect('bass_drop', 'Bass drop', 'Impact', 2000),
  SoundEffect('cinematic_hit', 'Cinematic hit', 'Impact', 4000),
  SoundEffect('cymbal', 'Cymbal crash', 'Impact', 2400),
  SoundEffect('explosion', 'Explosion', 'Impact', 2600),
  SoundEffect('pop', 'Pop', 'Pop & UI', 180),
  SoundEffect('click', 'Click', 'Pop & UI', 60),
  SoundEffect('tap', 'Tap', 'Pop & UI', 100),
  SoundEffect('bubble', 'Bubble', 'Pop & UI', 250),
  SoundEffect('switch', 'Switch', 'Pop & UI', 140),
  SoundEffect('ding', 'Ding', 'Pop & UI', 1400),
  SoundEffect('notification', 'Notification', 'Pop & UI', 1030),
  SoundEffect('success', 'Success', 'Pop & UI', 980),
  SoundEffect('error', 'Error', 'Pop & UI', 450),
  SoundEffect('coin', 'Coin', 'Pop & UI', 520),
  SoundEffect('level_up', 'Level up', 'Pop & UI', 1500),
  SoundEffect('shutter', 'Camera shutter', 'Pop & UI', 140),
  SoundEffect('sparkle', 'Sparkle', 'Pop & UI', 1400),
  SoundEffect('magic', 'Magic chime', 'Pop & UI', 1480),
  SoundEffect('boing', 'Boing', 'Funny', 900),
  SoundEffect('whistle_up', 'Slide whistle up', 'Funny', 900),
  SoundEffect('whistle_down', 'Slide whistle down', 'Funny', 1000),
  SoundEffect('cartoon_fall', 'Cartoon fall', 'Funny', 1780),
  SoundEffect('sad_trombone', 'Sad trombone', 'Funny', 2770),
  SoundEffect('drumroll', 'Drum roll', 'Funny', 2200),
  SoundEffect('rimshot', 'Rimshot', 'Funny', 1020),
  SoundEffect('tada', 'Ta-da', 'Funny', 1500),
  SoundEffect('squeak', 'Squeak', 'Funny', 220),
  SoundEffect('honk', 'Honk', 'Funny', 500),
  SoundEffect('record_scratch', 'Record scratch', 'Funny', 700),
  SoundEffect('heartbeat', 'Heartbeat', 'Ambience', 3000),
  SoundEffect('clock_tick', 'Clock tick', 'Ambience', 3000),
  SoundEffect('wind', 'Wind', 'Ambience', 4000),
  SoundEffect('rain', 'Rain', 'Ambience', 4000),
  SoundEffect('applause', 'Applause', 'Ambience', 4000),
  SoundEffect('crowd_cheer', 'Crowd cheer', 'Ambience', 3500),
];

Iterable<SoundEffect> soundsIn(String category) =>
    soundEffects.where((s) => s.category == category);
