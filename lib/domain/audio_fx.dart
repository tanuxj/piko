import 'package:flutter/foundation.dart';

/// One adjustable value of an audio effect. Keys match the native engine (`AudioFx.kt`).
class AudioParam {
  const AudioParam(
    this.key,
    this.label,
    this.min,
    this.max,
    this.def,
    this.unit, {
    this.decimals = 0,
  });
  final String key, label, unit;
  final double min, max, def;
  final int decimals;
}

class AudioSection {
  const AudioSection(this.id, this.label, this.params);
  final String id, label;
  final List<AudioParam> params;
}

/// Sections that exist when present in the JSON and are removed to turn the effect off.
const audioSections = <AudioSection>[
  AudioSection('eq', 'Equaliser', [
    AudioParam('low', 'Bass · 120 Hz', -15, 15, 0, ' dB'),
    AudioParam('lowMid', 'Low mid · 450 Hz', -15, 15, 0, ' dB'),
    AudioParam('highMid', 'Presence · 2.5 kHz', -15, 15, 0, ' dB'),
    AudioParam('high', 'Treble · 8 kHz', -15, 15, 0, ' dB'),
  ]),
  AudioSection('denoise', 'Noise reduction', [
    AudioParam('amount', 'Strength', 0, 1, .5, '', decimals: 2),
  ]),
  AudioSection('hum', 'Hum remover', [
    AudioParam('freq', 'Mains frequency', 40, 70, 50, ' Hz'),
    AudioParam('depth', 'Depth', 0, 40, 24, ' dB'),
  ]),
  AudioSection('gate', 'Noise gate', [
    AudioParam('thr', 'Threshold', -80, 0, -50, ' dB'),
  ]),
  AudioSection('comp', 'Compressor', [
    AudioParam('thr', 'Threshold', -60, 0, -20, ' dB'),
    AudioParam('ratio', 'Ratio', 1, 20, 3, ':1', decimals: 1),
    AudioParam('att', 'Attack', 1, 200, 10, ' ms'),
    AudioParam('rel', 'Release', 10, 2000, 150, ' ms'),
    AudioParam('makeup', 'Make-up gain', 0, 24, 3, ' dB'),
  ]),
  AudioSection('limiter', 'Limiter', [
    AudioParam('ceil', 'Ceiling', -24, 0, -1, ' dB'),
  ]),
  AudioSection('chorus', 'Chorus', [
    AudioParam('rate', 'Rate', .1, 5, .8, ' Hz', decimals: 1),
    AudioParam('depth', 'Depth', 0, 1, .5, '', decimals: 2),
    AudioParam('mix', 'Mix', 0, 1, .4, '', decimals: 2),
  ]),
  AudioSection('echo', 'Echo', [
    AudioParam('ms', 'Delay', 20, 1500, 320, ' ms'),
    AudioParam('fb', 'Repeats', 0, .9, .35, '', decimals: 2),
    AudioParam('mix', 'Mix', 0, 1, .3, '', decimals: 2),
  ]),
  AudioSection('reverb', 'Reverb', [
    AudioParam('size', 'Room size', 0, 1, .5, '', decimals: 2),
    AudioParam('mix', 'Mix', 0, 1, .25, '', decimals: 2),
  ]),
];

AudioSection audioSection(String id) =>
    audioSections.firstWhere((s) => s.id == id);

/// A per-source audio effect chain (original audio, music, voice or the master bus).
/// An effect is on when its section is present. A default chain is not written to the project.
@immutable
class AudioFx {
  const AudioFx({
    this.pan = 0,
    this.pitch = 0,
    this.highPass = 0,
    this.lowPass = 0,
    this.sections = const {},
  });

  /// -1 (left) .. 1 (right).
  final double pan;

  /// Semitones, -12..12. Duration is unchanged.
  final double pitch;

  /// Cut-off in Hz; 0 is off.
  final double highPass, lowPass;
  final Map<String, Map<String, double>> sections;

  bool get isDefault =>
      pan == 0 &&
      pitch == 0 &&
      highPass == 0 &&
      lowPass == 0 &&
      sections.isEmpty;
  bool has(String id) => sections.containsKey(id);

  /// Current value of a parameter (or its default when the section is off).
  double value(String section, String key) =>
      sections[section]?[key] ??
      audioSection(section).params.firstWhere((p) => p.key == key).def;

  AudioFx copyWith({
    double? pan,
    double? pitch,
    double? highPass,
    double? lowPass,
  }) => AudioFx(
    pan: pan ?? this.pan,
    pitch: pitch ?? this.pitch,
    highPass: highPass ?? this.highPass,
    lowPass: lowPass ?? this.lowPass,
    sections: sections,
  );

  AudioFx withSection(String id, Map<String, double>? values) {
    final next = {...sections};
    if (values == null) {
      next.remove(id);
    } else {
      next[id] = values;
    }
    return AudioFx(
      pan: pan,
      pitch: pitch,
      highPass: highPass,
      lowPass: lowPass,
      sections: next,
    );
  }

  AudioFx withSectionOn(String id) =>
      withSection(id, {for (final p in audioSection(id).params) p.key: p.def});

  AudioFx withValue(String id, String key, double v) => withSection(id, {
    ...(sections[id] ??
        {for (final p in audioSection(id).params) p.key: p.def}),
    key: v,
  });

  void validate() {
    bool ok(double v, double lo, double hi) => v.isFinite && v >= lo && v <= hi;
    if (!ok(pan, -1, 1) ||
        !ok(pitch, -12, 12) ||
        !ok(highPass, 0, 2000) ||
        !ok(lowPass, 0, 20000)) {
      throw const FormatException('Invalid audio effect settings.');
    }
    for (final e in sections.entries) {
      final s = audioSections.where((s) => s.id == e.key).firstOrNull;
      if (s == null) throw FormatException('Unknown audio effect: ${e.key}');
      for (final p in s.params) {
        final v = e.value[p.key];
        if (v == null || !ok(v, p.min, p.max)) {
          throw FormatException('Invalid ${s.label} ${p.label}.');
        }
      }
    }
  }

  Map<String, Object?> toJson() => {
    if (pan != 0) 'pan': pan,
    if (pitch != 0) 'pitch': pitch,
    if (highPass != 0) 'hp': highPass,
    if (lowPass != 0) 'lp': lowPass,
    for (final e in sections.entries) e.key: e.value,
  };

  factory AudioFx.fromJson(Object? json) {
    if (json is! Map) return const AudioFx();
    double n(String k) => (json[k] as num?)?.toDouble() ?? 0;
    final sections = <String, Map<String, double>>{};
    for (final s in audioSections) {
      final v = json[s.id];
      if (v is Map) {
        sections[s.id] = {
          for (final p in s.params)
            p.key: (v[p.key] as num?)?.toDouble() ?? p.def,
        };
      }
    }
    return AudioFx(
      pan: n('pan'),
      pitch: n('pitch'),
      highPass: n('hp'),
      lowPass: n('lp'),
      sections: sections,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AudioFx &&
      other.pan == pan &&
      other.pitch == pitch &&
      other.highPass == highPass &&
      other.lowPass == lowPass &&
      mapEquals(
        {for (final e in sections.entries) e.key: e.value.toString()},
        {for (final e in other.sections.entries) e.key: e.value.toString()},
      );

  @override
  int get hashCode =>
      Object.hash(pan, pitch, highPass, lowPass, sections.length);
}

class AudioPreset {
  const AudioPreset(this.id, this.label, this.group, this.fx);
  final String id, label, group;
  final AudioFx fx;
}

const audioFadeCurves = <(String, String)>[
  ('linear', 'Linear'),
  ('equalPower', 'Equal power'),
  ('log', 'Slow start'),
  ('sCurve', 'S-curve'),
];

const voiceChangerGroup = 'Voice changer';

/// Preset groups in the order the panel lists them.
const cleanupGroup = 'Fix audio';
const audioPresetGroups = [
  cleanupGroup,
  'Voice',
  voiceChangerGroup,
  'Music',
  'Space',
];

/// Starting points. Every preset is plain effect settings you can edit afterwards.
final audioPresets = <AudioPreset>[
  AudioPreset(
    'denoise',
    'Reduce noise',
    cleanupGroup,
    AudioFx(
      highPass: 80,
      sections: {
        'denoise': {'amount': .5},
      },
    ),
  ),
  AudioPreset(
    'denoiseStrong',
    'Heavy noise',
    cleanupGroup,
    AudioFx(
      highPass: 100,
      sections: {
        'denoise': {'amount': .9},
        'comp': {'thr': -22, 'ratio': 3, 'att': 10, 'rel': 150, 'makeup': 4},
      },
    ),
  ),
  AudioPreset(
    'hum50',
    'Hum 50 Hz',
    cleanupGroup,
    AudioFx(
      sections: {
        'hum': {'freq': 50, 'depth': 28},
      },
    ),
  ),
  AudioPreset(
    'hum60',
    'Hum 60 Hz',
    cleanupGroup,
    AudioFx(
      sections: {
        'hum': {'freq': 60, 'depth': 28},
      },
    ),
  ),
  AudioPreset(
    'wind',
    'Wind rumble',
    cleanupGroup,
    AudioFx(
      highPass: 160,
      sections: {
        'eq': {'low': -4, 'lowMid': 0, 'highMid': 0, 'high': 0},
      },
    ),
  ),
  AudioPreset(
    'voiceClean',
    'Clean voice',
    'Voice',
    AudioFx(
      highPass: 90,
      sections: {
        'eq': {'low': 0, 'lowMid': -2, 'highMid': 3, 'high': 2},
        'gate': {'thr': -50},
        'comp': {'thr': -18, 'ratio': 3, 'att': 10, 'rel': 120, 'makeup': 4},
      },
    ),
  ),
  AudioPreset(
    'podcast',
    'Podcast',
    'Voice',
    AudioFx(
      highPass: 80,
      sections: {
        'eq': {'low': 2, 'lowMid': 0, 'highMid': 2, 'high': 1},
        'comp': {'thr': -20, 'ratio': 3, 'att': 15, 'rel': 200, 'makeup': 5},
        'limiter': {'ceil': -1},
      },
    ),
  ),
  AudioPreset(
    'radio',
    'Radio',
    'Voice',
    AudioFx(
      highPass: 300,
      lowPass: 3400,
      sections: {
        'eq': {'low': 0, 'lowMid': 0, 'highMid': 4, 'high': 0},
        'comp': {'thr': -24, 'ratio': 4, 'att': 5, 'rel': 100, 'makeup': 6},
      },
    ),
  ),
  AudioPreset(
    'telephone',
    'Telephone',
    'Voice',
    AudioFx(
      highPass: 400,
      lowPass: 3000,
      sections: {
        'eq': {'low': 0, 'lowMid': 0, 'highMid': 6, 'high': 0},
      },
    ),
  ),
  AudioPreset('deep', 'Deep voice', 'Voice', const AudioFx(pitch: -4)),
  AudioPreset('high', 'High voice', 'Voice', const AudioFx(pitch: 5)),

  // Voice changer: character voices built only from the effects above.
  AudioPreset(
    'chipmunk',
    'Chipmunk',
    voiceChangerGroup,
    AudioFx(
      pitch: 9,
      highPass: 200,
      sections: {
        'eq': {'low': -4, 'lowMid': 0, 'highMid': 3, 'high': 3},
      },
    ),
  ),
  AudioPreset(
    'helium',
    'Helium',
    voiceChangerGroup,
    AudioFx(
      pitch: 12,
      highPass: 250,
      sections: {
        'eq': {'low': -6, 'lowMid': -2, 'highMid': 4, 'high': 4},
      },
    ),
  ),
  AudioPreset(
    'child',
    'Child',
    voiceChangerGroup,
    AudioFx(
      pitch: 6,
      highPass: 150,
      sections: {
        'eq': {'low': -3, 'lowMid': 0, 'highMid': 2, 'high': 3},
      },
    ),
  ),
  AudioPreset(
    'giant',
    'Giant',
    voiceChangerGroup,
    AudioFx(
      pitch: -8,
      lowPass: 5000,
      sections: {
        'eq': {'low': 6, 'lowMid': 2, 'highMid': -2, 'high': -4},
        'reverb': {'size': .35, 'mix': .15},
      },
    ),
  ),
  AudioPreset(
    'demon',
    'Demon',
    voiceChangerGroup,
    AudioFx(
      pitch: -6,
      sections: {
        'eq': {'low': 5, 'lowMid': 0, 'highMid': 2, 'high': -3},
        'echo': {'ms': 90, 'fb': .4, 'mix': .3},
        'reverb': {'size': .7, 'mix': .35},
      },
    ),
  ),
  AudioPreset(
    'robot',
    'Robot',
    voiceChangerGroup,
    AudioFx(
      pitch: -2,
      highPass: 150,
      sections: {
        // A very short, strong echo is a comb filter: the metallic ring.
        'echo': {'ms': 22, 'fb': .75, 'mix': .6},
        'eq': {'low': -2, 'lowMid': 0, 'highMid': 4, 'high': 0},
      },
    ),
  ),
  AudioPreset(
    'alien',
    'Alien',
    voiceChangerGroup,
    AudioFx(
      pitch: 4,
      sections: {
        'chorus': {'rate': 3.5, 'depth': 1, 'mix': .65},
        'echo': {'ms': 60, 'fb': .4, 'mix': .3},
      },
    ),
  ),
  AudioPreset(
    'ghost',
    'Ghost',
    voiceChangerGroup,
    AudioFx(
      pitch: 1,
      highPass: 220,
      sections: {
        'echo': {'ms': 420, 'fb': .5, 'mix': .4},
        'reverb': {'size': .9, 'mix': .55},
      },
    ),
  ),
  AudioPreset(
    'megaphone',
    'Megaphone',
    voiceChangerGroup,
    AudioFx(
      highPass: 500,
      lowPass: 3500,
      sections: {
        'eq': {'low': 0, 'lowMid': 0, 'highMid': 8, 'high': 0},
        'comp': {'thr': -35, 'ratio': 20, 'att': 1, 'rel': 60, 'makeup': 12},
        'limiter': {'ceil': -2},
      },
    ),
  ),
  AudioPreset(
    'underwater',
    'Underwater',
    voiceChangerGroup,
    AudioFx(
      lowPass: 800,
      sections: {
        'eq': {'low': 3, 'lowMid': 0, 'highMid': -6, 'high': -10},
        'chorus': {'rate': .5, 'depth': .8, 'mix': .6},
      },
    ),
  ),
  AudioPreset(
    'bass',
    'Bass boost',
    'Music',
    AudioFx(
      sections: {
        'eq': {'low': 9, 'lowMid': 2, 'highMid': 0, 'high': 0},
      },
    ),
  ),
  AudioPreset(
    'bright',
    'Bright',
    'Music',
    AudioFx(
      sections: {
        'eq': {'low': 0, 'lowMid': 0, 'highMid': 3, 'high': 6},
      },
    ),
  ),
  AudioPreset(
    'warm',
    'Warm',
    'Music',
    AudioFx(
      sections: {
        'eq': {'low': 4, 'lowMid': 1, 'highMid': 0, 'high': -3},
      },
    ),
  ),
  AudioPreset(
    'muffled',
    'Muffled',
    'Music',
    AudioFx(
      lowPass: 1200,
      sections: {
        'eq': {'low': 0, 'lowMid': 0, 'highMid': 0, 'high': -6},
      },
    ),
  ),
  AudioPreset(
    'loud',
    'Loud and safe',
    'Music',
    AudioFx(
      sections: {
        'comp': {'thr': -18, 'ratio': 4, 'att': 20, 'rel': 200, 'makeup': 6},
        'limiter': {'ceil': -1},
      },
    ),
  ),
  AudioPreset(
    'room',
    'Small room',
    'Space',
    AudioFx(
      sections: {
        'reverb': {'size': .3, 'mix': .2},
      },
    ),
  ),
  AudioPreset(
    'hall',
    'Big hall',
    'Space',
    AudioFx(
      sections: {
        'reverb': {'size': .9, 'mix': .45},
      },
    ),
  ),
  AudioPreset(
    'echo',
    'Echo',
    'Space',
    AudioFx(
      sections: {
        'echo': {'ms': 320, 'fb': .4, 'mix': .35},
      },
    ),
  ),
  AudioPreset(
    'wide',
    'Chorus',
    'Space',
    AudioFx(
      sections: {
        'chorus': {'rate': .8, 'depth': .5, 'mix': .4},
      },
    ),
  ),
];
