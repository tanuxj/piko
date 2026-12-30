import 'dart:math';

import '../domain/project.dart';

/// One whitelisted change an AI (or the built-in interpreter) may ask for.
/// Plans are plain data: they can be shown to the person, validated, and then
/// applied as ONE undo step. Nothing here can touch files, media or the network.
sealed class EditOp {
  const EditOp();
  String get describe;
  void validate();
  Map<String, Object?> toJson();

  static EditOp fromJson(Object? raw) {
    if (raw is! Map) {
      throw const FormatException('Each edit must be an object.');
    }
    final j = Map<String, dynamic>.from(raw);
    T pick<T extends Enum>(List<T> values, String key) {
      final v = values.asNameMap()[j[key]];
      if (v == null) throw FormatException('Unknown $key.');
      return v;
    }

    T? maybe<T extends Enum>(List<T> values, String key) =>
        j[key] == null ? null : pick(values, key);
    double? d(String k) => (j[k] as num?)?.toDouble();
    int? i(String k) => (j[k] as num?)?.toInt();
    final op = switch (j['op']) {
      'look' => LookOp(
        look: pick(FilterLook.values, 'look'),
        amount: d('amount') ?? 1,
        grain: d('grain'),
        vignette: d('vignette'),
        blur: d('blur'),
        warmth: d('warmth'),
        contrast: d('contrast'),
        saturation: d('saturation'),
      ),
      'transitions' => TransitionsOp(
        kind: maybe(TransitionKind.values, 'kind'),
        direction: maybe(TransitionDirection.values, 'direction'),
        durationMs: i('durationMs'),
        scale: d('scale'),
      ),
      'titleStyle' => TitleStyleOp(
        font: maybe(TitleFont.values, 'font'),
        weight: i('weight'),
        shadow: d('shadow'),
        strokeWidth: d('strokeWidth'),
        animIn: maybe(TitleAnimation.values, 'animIn'),
        animOut: maybe(TitleAnimation.values, 'animOut'),
        animInMs: i('animInMs'),
        letterSpacing: d('letterSpacing'),
      ),
      'intro' => IntroOp(
        text: j['text'] as String?,
        animIn:
            maybe(TitleAnimation.values, 'animIn') ?? TitleAnimation.kinetic,
        joinKind: maybe(TransitionKind.values, 'joinKind'),
      ),
      'clearEffects' => const ClearEffectsOp(),
      'beatSync' => const BeatSyncOp(),
      _ => throw const FormatException('Unknown edit type.'),
    };
    op.validate();
    return op;
  }
}

class LookOp extends EditOp {
  const LookOp({
    required this.look,
    this.amount = 1,
    this.grain,
    this.vignette,
    this.blur,
    this.warmth,
    this.contrast,
    this.saturation,
  });
  final FilterLook look;
  final double amount;
  final double? grain, vignette, blur, warmth, contrast, saturation;
  @override
  String get describe =>
      'Colour look: ${look.label}${grain != null && grain! > 0 ? ', film grain' : ''}${vignette != null && vignette! > 0 ? ', vignette' : ''}';
  @override
  void validate() {
    for (final v in [amount, grain, vignette, blur]) {
      if (v != null && (!v.isFinite || v < 0 || v > 1)) {
        throw const FormatException('Look strength must be 0 to 1.');
      }
    }
    for (final v in [warmth, contrast, saturation]) {
      if (v != null && (!v.isFinite || v < -1 || v > 1)) {
        throw const FormatException('Colour tweak must be -1 to 1.');
      }
    }
  }

  @override
  Map<String, Object?> toJson() => {
    'op': 'look',
    'look': look.name,
    'amount': amount,
    if (grain != null) 'grain': grain,
    if (vignette != null) 'vignette': vignette,
    if (blur != null) 'blur': blur,
    if (warmth != null) 'warmth': warmth,
    if (contrast != null) 'contrast': contrast,
    if (saturation != null) 'saturation': saturation,
  };
}

class TransitionsOp extends EditOp {
  const TransitionsOp({this.kind, this.direction, this.durationMs, this.scale});
  final TransitionKind? kind;
  final TransitionDirection? direction;

  /// Sets every join to this length (creating joins where there are cuts).
  final int? durationMs;

  /// Multiplies the lengths of existing joins; cuts stay cuts.
  final double? scale;
  @override
  String get describe {
    final parts = [
      if (kind != null) kind!.label,
      if (durationMs != null) '${durationMs}ms',
      if (scale != null) scale! < 1 ? 'faster' : 'slower',
    ];
    return 'Transitions: ${parts.isEmpty ? 'unchanged' : parts.join(', ')}';
  }

  @override
  void validate() {
    if (durationMs != null &&
        (durationMs! < 100 || durationMs! > VideoTransition.maxDurationMs)) {
      throw const FormatException('Transition length must be 100 to 2000 ms.');
    }
    if (scale != null && (!scale!.isFinite || scale! < .1 || scale! > 4)) {
      throw const FormatException('Transition speed change is out of range.');
    }
    if (kind == null && durationMs == null && scale == null) {
      throw const FormatException(
        'A transitions edit needs something to change.',
      );
    }
  }

  @override
  Map<String, Object?> toJson() => {
    'op': 'transitions',
    if (kind != null) 'kind': kind!.name,
    if (direction != null) 'direction': direction!.name,
    if (durationMs != null) 'durationMs': durationMs,
    if (scale != null) 'scale': scale,
  };
}

class TitleStyleOp extends EditOp {
  const TitleStyleOp({
    this.font,
    this.weight,
    this.shadow,
    this.strokeWidth,
    this.animIn,
    this.animOut,
    this.animInMs,
    this.letterSpacing,
  });
  final TitleFont? font;
  final int? weight, animInMs;
  final double? shadow, strokeWidth, letterSpacing;
  final TitleAnimation? animIn, animOut;
  @override
  String get describe =>
      'Text style: ${[if (font != null) font!.label, if (animIn != null) '${animIn!.label} in', if (shadow != null) 'shadow'].join(', ')}';
  @override
  void validate() {
    // Reuse the model's own limits so the plan can never produce an invalid look.
    TitleLook(
      font: font ?? TitleFont.sans,
      weight: weight,
      letterSpacing: letterSpacing ?? 0,
      strokeWidth: strokeWidth ?? 0,
      shadow: shadow ?? 0,
      animInMs: animInMs ?? 500,
      animIn: animIn ?? TitleAnimation.none,
      animOut: animOut ?? TitleAnimation.none,
    ).validate();
    if (animOut != null && animOut != TitleAnimation.none && animOut!.inOnly) {
      throw const FormatException(
        'That animation can only be used to come in.',
      );
    }
  }

  @override
  Map<String, Object?> toJson() => {
    'op': 'titleStyle',
    if (font != null) 'font': font!.name,
    if (weight != null) 'weight': weight,
    if (shadow != null) 'shadow': shadow,
    if (strokeWidth != null) 'strokeWidth': strokeWidth,
    if (animIn != null) 'animIn': animIn!.name,
    if (animOut != null) 'animOut': animOut!.name,
    if (animInMs != null) 'animInMs': animInMs,
    if (letterSpacing != null) 'letterSpacing': letterSpacing,
  };
}

class IntroOp extends EditOp {
  const IntroOp({
    this.text,
    this.animIn = TitleAnimation.kinetic,
    this.joinKind,
  });
  final String? text;
  final TitleAnimation animIn;
  final TransitionKind? joinKind;
  @override
  String get describe =>
      'Opening: animated title${joinKind == null ? '' : ', ${joinKind!.label} into the next clip'}';
  @override
  void validate() {
    if (text != null &&
        (text!.trim().isEmpty ||
            text!.length > 120 ||
            text!.split('\n').length > 3)) {
      throw const FormatException('Intro text must be 1 to 120 characters.');
    }
  }

  @override
  Map<String, Object?> toJson() => {
    'op': 'intro',
    if (text != null) 'text': text,
    'animIn': animIn.name,
    if (joinKind != null) 'joinKind': joinKind!.name,
  };
}

class ClearEffectsOp extends EditOp {
  const ClearEffectsOp();
  @override
  String get describe => 'Remove filters, grain, vignette and blur';
  @override
  void validate() {}
  @override
  Map<String, Object?> toJson() => {'op': 'clearEffects'};
}

/// Needs the music's waveform, so the editor performs it after the plan is applied.
class BeatSyncOp extends EditOp {
  const BeatSyncOp();
  @override
  String get describe => 'Snap cuts to the beat of your music';
  @override
  void validate() {}
  @override
  Map<String, Object?> toJson() => {'op': 'beatSync'};
}

class EditPlan {
  EditPlan({required this.summary, required List<EditOp> ops})
    : ops = List.unmodifiable(ops) {
    if (this.ops.length > maxOps) {
      throw const FormatException('That plan has too many steps.');
    }
    for (final op in this.ops) {
      op.validate();
    }
  }
  static const maxOps = 12;
  final String summary;
  final List<EditOp> ops;
  bool get isEmpty => ops.isEmpty;
  bool get wantsBeatSync => ops.any((o) => o is BeatSyncOp);

  Map<String, Object?> toJson() => {
    'summary': summary,
    'ops': ops.map((o) => o.toJson()).toList(),
  };

  /// Strict: anything outside the whitelist rejects the whole plan.
  factory EditPlan.fromJson(Object? raw) {
    if (raw is! Map) throw const FormatException('The plan must be an object.');
    final ops = raw['ops'];
    if (ops is! List) {
      throw const FormatException('The plan needs a list of edits.');
    }
    final summary = raw['summary'];
    return EditPlan(
      summary: summary is String
          ? summary.substring(0, min(summary.length, 200))
          : 'AI edit',
      ops: [for (final o in ops) EditOp.fromJson(o)],
    );
  }
}

/// Applies a plan to a project and returns the new one. Pure: no I/O, so the
/// editor can commit the result as a single undo step.
class EditPlanExecutor {
  static PikoProject apply(PikoProject project, EditPlan plan) {
    var current = project;
    for (final op in plan.ops) {
      current = switch (op) {
        LookOp() => _look(current, op),
        TransitionsOp() => _transitions(current, op),
        TitleStyleOp() => _titles(current, op),
        IntroOp() => _intro(current, op),
        ClearEffectsOp() => _clear(current),
        BeatSyncOp() => current,
      };
    }
    return current;
  }

  static PikoProject _look(PikoProject p, LookOp op) => p.copyWith(
    clips: [
      for (final c in p.clips)
        c.copyWith(
          fx: c.fx.copyWith(
            look: op.look,
            lookAmount: op.amount,
            grain: op.grain,
            vignette: op.vignette,
            blur: op.blur,
          ),
          // Tweaks are SET, not added, so asking for the same look twice is a no-op.
          color: (op.warmth ?? op.contrast ?? op.saturation) == null
              ? null
              : c.color.copyWith(
                  warmth: op.warmth,
                  contrast: op.contrast,
                  saturation: op.saturation,
                ),
        ),
    ],
  );

  static PikoProject _transitions(PikoProject p, TransitionsOp op) {
    if (p.clips.length < 2) return p;
    final joins = <VideoTransition>[];
    for (var i = 0; i + 1 < p.clips.length; i++) {
      final from = p.clips[i], to = p.clips[i + 1];
      if (to.gapBeforeMs > 0) continue;
      final old = p.transitionAfter(from.id);
      int? length = old?.durationMs;
      if (op.durationMs != null) {
        length = op.durationMs;
      } else if (op.scale != null && length != null) {
        length = (length * op.scale!)
            .round()
            .clamp(100, VideoTransition.maxDurationMs)
            .toInt();
      } else if (op.kind != null && length == null) {
        continue; // a kind alone does not turn a cut into a blend
      }
      if (length == null) continue;
      joins.add(
        VideoTransition(
          fromClipId: from.id,
          toClipId: to.id,
          durationMs: length,
          kind: op.kind ?? old?.kind ?? TransitionKind.dissolve,
          direction: op.direction ?? old?.direction ?? TransitionDirection.left,
        ),
      );
    }
    return p.copyWith(transitions: joins);
  }

  static PikoProject _titles(PikoProject p, TitleStyleOp op) => p.copyWith(
    clips: [
      for (final c in p.clips)
        if (c.title == null)
          c
        else
          c.copyWith(
            title: c.title!.copyWith(
              look: c.title!.look.copyWith(
                font: op.font,
                weight: op.weight,
                shadow: op.shadow,
                strokeWidth: op.strokeWidth,
                animIn: op.animIn,
                animOut: op.animOut,
                animInMs: op.animInMs,
                letterSpacing: op.letterSpacing,
              ),
            ),
          ),
    ],
  );

  static PikoProject _intro(PikoProject p, IntroOp op) {
    if (p.clips.isEmpty) return p;
    final first = p.clips.first;
    final old = first.title;
    final int end = min<int>(
      first.sourceOutMs,
      first.sourceInMs + max<int>(1500, min<int>(3000, first.sourceDurationMs)),
    );
    final title =
        (old ??
                ClipTitle(
                  text: (op.text ?? p.name).trim(),
                  sourceInMs: first.sourceInMs,
                  sourceOutMs: end,
                  size: 64,
                  y: 0.0,
                  bold: true,
                ))
            .copyWith(
              text: op.text?.trim(),
              look: (old?.look ?? const TitleLook()).copyWith(
                animIn: op.animIn,
                animInMs: 800,
              ),
            );
    final clips = [first.copyWith(title: title), ...p.clips.skip(1)];
    if (op.joinKind == null ||
        p.clips.length < 2 ||
        p.clips[1].gapBeforeMs > 0) {
      return p.copyWith(clips: clips);
    }
    final before = p.transitionAfter(first.id);
    final join = VideoTransition(
      fromClipId: first.id,
      toClipId: p.clips[1].id,
      durationMs: before?.durationMs ?? 400,
      kind: op.joinKind!,
      direction: before?.direction ?? TransitionDirection.left,
    );
    return p.copyWith(
      clips: clips,
      transitions: [
        for (final t in p.transitions)
          if (t.fromClipId != first.id) t,
        join,
      ],
    );
  }

  static PikoProject _clear(PikoProject p) => p.copyWith(
    clips: [for (final c in p.clips) c.copyWith(fx: const ClipFx())],
  );
}
