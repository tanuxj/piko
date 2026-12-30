import 'keyframes.dart';

enum PresetGroup {
  entry('Entry'),
  exit('Exit'),
  loop('Continuous'),
  camera('Camera');

  const PresetGroup(this.label);
  final String label;
}

class AnimPreset {
  const AnimPreset(this.id, this.label, this.group);
  final String id, label;
  final PresetGroup group;
}

const motionPresets = <AnimPreset>[
  AnimPreset('fadeIn', 'Fade in', PresetGroup.entry),
  AnimPreset('slideIn', 'Slide in', PresetGroup.entry),
  AnimPreset('popIn', 'Pop in', PresetGroup.entry),
  AnimPreset('scaleUp', 'Scale up', PresetGroup.entry),
  AnimPreset('rotateIn', 'Rotate in', PresetGroup.entry),
  AnimPreset('bounceIn', 'Bounce in', PresetGroup.entry),
  AnimPreset('fadeOut', 'Fade out', PresetGroup.exit),
  AnimPreset('slideOut', 'Slide out', PresetGroup.exit),
  AnimPreset('scaleDown', 'Scale down', PresetGroup.exit),
  AnimPreset('rotateOut', 'Rotate out', PresetGroup.exit),
  AnimPreset('floating', 'Floating', PresetGroup.loop),
  AnimPreset('pulsing', 'Pulsing', PresetGroup.loop),
  AnimPreset('breathing', 'Breathing', PresetGroup.loop),
  AnimPreset('shaking', 'Shaking', PresetGroup.loop),
  AnimPreset('wobble', 'Wobble', PresetGroup.loop),
  AnimPreset('drift', 'Camera drift', PresetGroup.loop),
  AnimPreset('slowZoomIn', 'Slow zoom in', PresetGroup.camera),
  AnimPreset('slowZoomOut', 'Slow zoom out', PresetGroup.camera),
  AnimPreset('panLeft', 'Pan', PresetGroup.camera),
  AnimPreset('tilt', 'Tilt', PresetGroup.camera),
  AnimPreset('kenBurns', 'Ken Burns', PresetGroup.camera),
  AnimPreset('dolly', 'Dolly zoom', PresetGroup.camera),
];

/// Editable keyframes for a preset over the source window [inMs]..[outMs].
/// [intensity] 0..1 scales the movement; [durationMs] is the entry/exit length.
/// The result replaces the touched properties only.
Map<String, List<Keyframe>> presetTracks(
  String id,
  int inMs,
  int outMs, {
  double intensity = 1,
  int durationMs = 600,
}) {
  final span = outMs - inMs;
  if (span < 100) return const {};
  final d = durationMs.clamp(100, span ~/ 2 < 100 ? 100 : span ~/ 2);
  final k = intensity.clamp(0.0, 1.0);
  double mix(double neutral, double target) => neutral + (target - neutral) * k;
  List<Keyframe> entry(double from, double to, Interp i) => [
    Keyframe(inMs, from, interp: i),
    Keyframe(inMs + d, to),
  ];
  List<Keyframe> exit(double from, double to, Interp i) => [
    Keyframe(outMs - d, from, interp: i),
    Keyframe(outMs, to),
  ];
  // Oscillation: alternate between low/high every [period] ms across the clip.
  List<Keyframe> wave(
    double lo,
    double hi,
    int period, {
    Interp i = Interp.easeInOut,
  }) {
    final keys = <Keyframe>[];
    var t = inMs, high = false;
    while (t < outMs) {
      keys.add(Keyframe(t, high ? hi : lo, interp: i));
      t += period;
      high = !high;
      if (keys.length >= ClipAnim.maxKeysPerTrack - 1) break;
    }
    keys.add(Keyframe(outMs, high ? hi : lo));
    return keys;
  }

  switch (id) {
    case 'fadeIn':
      return {'opacity': entry(mix(1, 0), 1, Interp.easeOut)};
    case 'slideIn':
      return {'x': entry(mix(0, -1), 0, Interp.easeOut)};
    case 'popIn':
      return {
        'scale': entry(mix(1, .4), 1, Interp.overshoot),
        'opacity': [
          Keyframe(inMs, mix(1, 0), interp: Interp.easeOut),
          Keyframe(inMs + d ~/ 3, 1),
        ],
      };
    case 'scaleUp':
      return {'scale': entry(mix(1, .3), 1, Interp.easeOut)};
    case 'rotateIn':
      return {
        'rotation': entry(mix(0, -90), 0, Interp.easeOut),
        'opacity': [
          Keyframe(inMs, mix(1, 0), interp: Interp.easeOut),
          Keyframe(inMs + d, 1),
        ],
      };
    case 'bounceIn':
      return {'y': entry(mix(0, -1), 0, Interp.bounce)};
    case 'fadeOut':
      return {'opacity': exit(1, mix(1, 0), Interp.easeIn)};
    case 'slideOut':
      return {'x': exit(0, mix(0, 1), Interp.easeIn)};
    case 'scaleDown':
      return {'scale': exit(1, mix(1, .3), Interp.easeIn)};
    case 'rotateOut':
      return {
        'rotation': exit(0, mix(0, 90), Interp.easeIn),
        'opacity': exit(1, mix(1, 0), Interp.easeIn),
      };
    case 'floating':
      return {'y': wave(mix(0, -.03), mix(0, .03), 1200)};
    case 'pulsing':
      return {'scale': wave(1, mix(1, 1.1), 500)};
    case 'breathing':
      return {'scale': wave(1, mix(1, 1.05), 2000, i: Interp.smooth)};
    case 'shaking':
      return {'x': wave(mix(0, -.02), mix(0, .02), 90, i: Interp.linear)};
    case 'wobble':
      return {'rotation': wave(mix(0, -4), mix(0, 4), 450)};
    case 'drift':
      return {
        'x': wave(mix(0, -.025), mix(0, .025), 3000, i: Interp.smooth),
        'y': wave(mix(0, .015), mix(0, -.015), 2400, i: Interp.smooth),
        'scale': [Keyframe(inMs, 1.08), Keyframe(outMs, 1.08)],
      };
    case 'slowZoomIn':
      return {
        'scale': [
          Keyframe(inMs, 1, interp: Interp.easeInOut),
          Keyframe(outMs, mix(1, 1.25)),
        ],
      };
    case 'slowZoomOut':
      return {
        'scale': [
          Keyframe(inMs, mix(1, 1.25), interp: Interp.easeInOut),
          Keyframe(outMs, 1),
        ],
      };
    case 'panLeft':
      return {
        'scale': [Keyframe(inMs, 1.2), Keyframe(outMs, 1.2)],
        'x': [
          Keyframe(inMs, mix(0, .1), interp: Interp.easeInOut),
          Keyframe(outMs, mix(0, -.1)),
        ],
      };
    case 'tilt':
      return {
        'scale': [Keyframe(inMs, 1.2), Keyframe(outMs, 1.2)],
        'y': [
          Keyframe(inMs, mix(0, .1), interp: Interp.easeInOut),
          Keyframe(outMs, mix(0, -.1)),
        ],
      };
    case 'kenBurns':
      return {
        'scale': [
          Keyframe(inMs, 1.05, interp: Interp.smooth),
          Keyframe(outMs, mix(1.05, 1.3)),
        ],
        'x': [
          Keyframe(inMs, mix(0, .05), interp: Interp.smooth),
          Keyframe(outMs, mix(0, -.08)),
        ],
        'y': [
          Keyframe(inMs, mix(0, -.03), interp: Interp.smooth),
          Keyframe(outMs, mix(0, .05)),
        ],
      };
    case 'dolly':
      return {
        'scale': [
          Keyframe(inMs, 1, interp: Interp.easeIn),
          Keyframe(outMs, mix(1, 1.5)),
        ],
      };
  }
  throw ArgumentError('Unknown preset: $id');
}
