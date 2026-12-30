import 'dart:math' as math;

enum OverlayEffect {
  none('Instant'),
  fade('Fade'),
  slide('Slide'),
  zoom('Zoom');

  const OverlayEffect(this.label);
  final String label;
}

enum OverlayEdge { left, right, top, bottom }

/// Requested bookends are retained when the visible placement becomes shorter.
class OverlayAnimation {
  const OverlayAnimation({
    this.enter = OverlayEffect.none,
    this.exit = OverlayEffect.none,
    this.enterMs = 500,
    this.exitMs = 500,
    this.enterEdge = OverlayEdge.left,
    this.exitEdge = OverlayEdge.right,
  });
  static const maxDurationMs = 10000;
  final OverlayEffect enter, exit;
  final int enterMs, exitMs;
  final OverlayEdge enterEdge, exitEdge;
  @override
  bool operator ==(Object other) =>
      other is OverlayAnimation &&
      enter == other.enter &&
      exit == other.exit &&
      enterMs == other.enterMs &&
      exitMs == other.exitMs &&
      enterEdge == other.enterEdge &&
      exitEdge == other.exitEdge;
  @override
  int get hashCode =>
      Object.hash(enter, exit, enterMs, exitMs, enterEdge, exitEdge);
  bool get enabled =>
      (enter != OverlayEffect.none && enterMs > 0) ||
      (exit != OverlayEffect.none && exitMs > 0);
  String get label => !enabled
      ? 'Instant'
      : '${enter == OverlayEffect.none || enterMs == 0 ? 'Instant entrance' : '${enter.label} in'} / '
            '${exit == OverlayEffect.none || exitMs == 0 ? 'instant exit' : '${exit.label} out'}';
  void validate() {
    if ([enterMs, exitMs].any((v) => v < 0 || v > maxDurationMs)) {
      throw const FormatException(
        'Overlay animation durations must be from 0 to 10 seconds.',
      );
    }
  }

  ({int enterUs, int exitUs}) effective(int visibleUs) {
    final a = enter == OverlayEffect.none ? 0 : enterMs * 1000;
    final b = exit == OverlayEffect.none ? 0 : exitMs * 1000;
    final length = math.max(0, visibleUs);
    if (a + b <= length) return (enterUs: a, exitUs: b);
    final fitted = length * a ~/ (a + b);
    return (enterUs: fitted, exitUs: length - fitted);
  }

  OverlayAnimation copyWith({
    OverlayEffect? enter,
    OverlayEffect? exit,
    int? enterMs,
    int? exitMs,
    OverlayEdge? enterEdge,
    OverlayEdge? exitEdge,
  }) => OverlayAnimation(
    enter: enter ?? this.enter,
    exit: exit ?? this.exit,
    enterMs: enterMs ?? this.enterMs,
    exitMs: exitMs ?? this.exitMs,
    enterEdge: enterEdge ?? this.enterEdge,
    exitEdge: exitEdge ?? this.exitEdge,
  );
  Map<String, Object?> toJson() => {
    'enter': enter.name,
    'exit': exit.name,
    'enterMs': enterMs,
    'exitMs': exitMs,
    'enterEdge': enterEdge.name,
    'exitEdge': exitEdge.name,
  };
  factory OverlayAnimation.fromJson(Object? value) {
    if (value == null) return const OverlayAnimation();
    if (value is! Map) {
      throw const FormatException('Invalid overlay animation.');
    }
    final result = OverlayAnimation(
      enter: OverlayEffect.values.byName(value['enter'] as String),
      exit: OverlayEffect.values.byName(value['exit'] as String),
      enterMs: value['enterMs'] as int,
      exitMs: value['exitMs'] as int,
      enterEdge: OverlayEdge.values.byName(value['enterEdge'] as String),
      exitEdge: OverlayEdge.values.byName(value['exitEdge'] as String),
    );
    result.validate();
    return result;
  }

  /// Stateless composition-time sampling also supports backward paused seeks.
  OverlayPose sample({
    required int timeUs,
    required int startUs,
    required int visibleUs,
    required double x,
    required double y,
    required double width,
    required double height,
    double opacity = 1,
    bool positioning = false,
  }) {
    final local = timeUs - startUs;
    if (local < 0 || local >= visibleUs) {
      return OverlayPose(x, y, width, height, 0);
    }
    if (positioning) return OverlayPose(x, y, width, height, opacity);
    final fit = effective(visibleUs);
    var effect = OverlayEffect.none, edge = enterEdge;
    var amount = 0.0;
    if (fit.enterUs > 0 && local < fit.enterUs) {
      effect = enter;
      edge = enterEdge;
      amount = 1 - local / fit.enterUs;
    } else if (fit.exitUs > 0 && local >= visibleUs - fit.exitUs) {
      effect = exit;
      edge = exitEdge;
      amount = (local - (visibleUs - fit.exitUs)) / fit.exitUs;
    }
    final eased = amount * amount * (3 - 2 * amount);
    if (effect == OverlayEffect.fade) {
      return OverlayPose(x, y, width, height, opacity * (1 - amount));
    }
    if (effect == OverlayEffect.zoom) {
      final scale = 1 - .8 * eased;
      return OverlayPose(
        x + width * (1 - scale) / 2,
        y + height * (1 - scale) / 2,
        width * scale,
        height * scale,
        opacity * (1 - amount),
      );
    }
    if (effect == OverlayEffect.slide) {
      switch (edge) {
        case OverlayEdge.left:
          x += (-width - x) * eased;
        case OverlayEdge.right:
          x += (1 - x) * eased;
        case OverlayEdge.top:
          y += (-height - y) * eased;
        case OverlayEdge.bottom:
          y += (1 - y) * eased;
      }
    }
    return OverlayPose(x, y, width, height, opacity);
  }
}

class OverlayPose {
  const OverlayPose(this.x, this.y, this.width, this.height, this.alpha);
  final double x, y, width, height, alpha;
  double get centerX => 2 * (x + width / 2) - 1;
  double get centerY => 1 - 2 * (y + height / 2);
  double get backgroundX => centerX.clamp(-1, 1);
  double get backgroundY => centerY.clamp(-1, 1);
  // An edge anchor lets a fully off-screen rectangle obey Media3's [-1,1] contract.
  double get anchorX => ((backgroundX - centerX) / width).clamp(-1, 1);
  double get anchorY => ((backgroundY - centerY) / height).clamp(-1, 1);
}
