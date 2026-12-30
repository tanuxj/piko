import 'dart:io';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../templates/template_models.dart';

/// Draws a template exactly as its definition describes it: slot timing,
/// slow motion, dissolves, color grade and titles. Where the user already
/// chose media it shows their pictures; otherwise tasteful placeholder scenes.
/// Nothing here is a pre-rendered video.
class TemplateReel extends StatelessWidget {
  const TemplateReel({
    super.key,
    required this.def,
    required this.progress,
    this.thumbnails = const {},
    this.onlySlot,
    this.showLabels = false,
    this.radius = 18,
  });
  final TemplateDef def;

  /// 0..1 across the whole reel (or across [onlySlot] when set).
  final double progress;

  /// Slot index → picture file, for slots the user has filled.
  final Map<int, String> thumbnails;
  final int? onlySlot;
  final bool showLabels;
  final double radius;

  /// Start time of every slot, in ms.
  static List<int> starts(TemplateDef def) {
    var t = 0;
    return [
      for (final s in def.slots)
        () {
          final at = t;
          t += s.durationMs;
          return at;
        }(),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final starts = TemplateReel.starts(def);
    final total = def.durationMs;
    final timeMs = onlySlot == null
        ? (progress.clamp(0, 1) * (total - 1)).round()
        : starts[onlySlot!] +
              (progress.clamp(0, 1) * (def.slots[onlySlot!].durationMs - 1))
                  .round();
    var index = 0;
    for (var i = 0; i < starts.length; i++) {
      if (timeMs >= starts[i]) index = i;
    }
    final slot = def.slots[index];
    final local = timeMs - starts[index];
    final overlap = def.overlapMs;
    // The next scene fades in over the last [overlap] ms of this slot.
    final remaining = slot.durationMs - local;
    final next =
        index + 1 < def.slotCount &&
            overlap > 0 &&
            remaining < overlap &&
            onlySlot == null
        ? index + 1
        : null;
    final mix = next == null ? 0.0 : 1 - remaining / overlap;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: ColoredBox(
        color: Color(def.palette[0]),
        child: Stack(
          fit: StackFit.expand,
          children: [
            _scene(index, local, slot),
            if (next != null)
              Opacity(
                opacity: mix.clamp(0, 1),
                child: _scene(
                  next,
                  max(0, overlap - remaining),
                  def.slots[next],
                ),
              ),
            if (showLabels)
              Positioned(
                left: 10,
                top: 10,
                child: _Chip('${index + 1}/${def.slotCount} · ${slot.label}'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _scene(int i, int localMs, TemplateSlot slot) {
    final t = (localMs / slot.durationMs).clamp(0.0, 1.0);
    final (zoom, dx, dy) = _motion(slot.motion, t);
    final path = thumbnails[i];
    final base = path != null
        ? Image.file(
            File(path),
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => _Placeholder(def: def, index: i),
          )
        : _Placeholder(def: def, index: i);
    final tint = def.grade.color;
    // A light tint stands in for the grade so the mood reads at a glance.
    final warm = tint.warmth;
    final tintColor = Color.fromARGB(
      (40 * (warm.abs() + tint.contrast.abs()).clamp(0, 1)).round(),
      warm >= 0 ? 255 : 70,
      warm >= 0 ? 160 : 130,
      warm >= 0 ? 60 : 255,
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        Transform.translate(
          offset: Offset(dx * 40, dy * 40),
          child: Transform.scale(scale: zoom, child: base),
        ),
        ColoredBox(color: tintColor),
        if (slot.text case final text?) _title(text, localMs, slot),
      ],
    );
  }

  (double, double, double) _motion(SlotMotion m, double t) => switch (m) {
    SlotMotion.none => (1.0, 0.0, 0.0),
    SlotMotion.pushIn => (1 + .12 * t, 0.0, 0.0),
    SlotMotion.pullOut => (1.12 - .12 * t, 0.0, 0.0),
    SlotMotion.panLeft => (1.12, .05 - .1 * t, 0.0),
    SlotMotion.panRight => (1.12, -.05 + .1 * t, 0.0),
    SlotMotion.driftUp => (1.12, 0.0, .05 - .1 * t),
  };

  Widget _title(TemplateText text, int localMs, TemplateSlot slot) {
    final start = text.delayMs;
    final end = start + (text.holdMs ?? slot.durationMs - start);
    if (localMs < start || localMs >= end) return const SizedBox.shrink();
    final fade = min(1.0, (localMs - start) / 250);
    return Align(
      alignment: Alignment(0, text.y * 2 - 1),
      child: Opacity(
        opacity: fade,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Container(
              padding: text.background
                  ? const EdgeInsets.symmetric(horizontal: 10, vertical: 4)
                  : null,
              color: text.background ? const Color(0xB8000000) : null,
              child: Text(
                text.text,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: text.size / 3.2,
                  fontWeight: text.bold ? FontWeight.w800 : FontWeight.w400,
                  color: Color(text.color.argb),
                  shadows: text.background
                      ? null
                      : const [Shadow(blurRadius: 8, color: Color(0x99000000))],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.label);
  final String label;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: const Color(0x99000000),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      label,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 10,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

/// A calm, original stand-in for footage: layered shapes in the template's palette.
class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.def, required this.index});
  final TemplateDef def;
  final int index;
  @override
  Widget build(BuildContext context) {
    final p = def.palette.map(Color.new).toList();
    final a = Color.lerp(p[0], p[1], .25 + .5 * ((index * 37) % 10) / 10)!;
    final b = Color.lerp(p[1], p[2], .2 + .5 * ((index * 53) % 10) / 10)!;
    final rotate = (index % 4) * .6;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment(-1 + rotate / 2, -1),
          end: Alignment(1, 1 - rotate / 3),
          colors: [a, b],
        ),
      ),
      child: CustomPaint(painter: _Shapes(index, p[2])),
    );
  }
}

class _Shapes extends CustomPainter {
  _Shapes(this.index, this.light);
  final int index;
  final Color light;
  @override
  void paint(Canvas canvas, Size size) {
    final r = Random(index * 7919 + 13);
    for (var i = 0; i < 3; i++) {
      final paint = Paint()..color = light.withValues(alpha: .08 + .06 * i);
      canvas.drawCircle(
        Offset(
          size.width * (.2 + .6 * r.nextDouble()),
          size.height * (.2 + .5 * r.nextDouble()),
        ),
        size.shortestSide * (.18 + .25 * r.nextDouble()),
        paint,
      );
    }
    final horizon = Paint()..color = light.withValues(alpha: .1);
    canvas.drawRect(
      Rect.fromLTWH(
        0,
        size.height * (.62 + .08 * r.nextDouble()),
        size.width,
        size.height,
      ),
      horizon,
    );
  }

  @override
  bool shouldRepaint(_Shapes old) => old.index != index || old.light != light;
}

/// Plays a [TemplateReel] on a loop (or once) with its true timing.
class PlayingReel extends StatefulWidget {
  const PlayingReel({
    super.key,
    required this.def,
    this.playing = true,
    this.loop = true,
    this.thumbnails = const {},
    this.onlySlot,
    this.showLabels = false,
    this.radius = 18,
    this.onProgress,
  });
  final TemplateDef def;
  final bool playing, loop, showLabels;
  final Map<int, String> thumbnails;
  final int? onlySlot;
  final double radius;
  final ValueChanged<double>? onProgress;
  @override
  State<PlayingReel> createState() => _PlayingReelState();
}

class _PlayingReelState extends State<PlayingReel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  Duration get _length => Duration(
    milliseconds: widget.onlySlot == null
        ? widget.def.durationMs
        : widget.def.slots[widget.onlySlot!].durationMs,
  );

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: _length);
    _c.addListener(() => widget.onProgress?.call(_c.value));
    _sync();
  }

  @override
  void didUpdateWidget(PlayingReel old) {
    super.didUpdateWidget(old);
    if (old.def.id != widget.def.id || old.onlySlot != widget.onlySlot) {
      _c.duration = _length;
      _c.value = 0;
    }
    _sync();
  }

  void _sync() {
    if (widget.playing) {
      if (!_c.isAnimating) {
        widget.loop
            ? _c.repeat()
            : _c.forward(from: _c.value >= 1 ? 0 : _c.value);
      }
    } else {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, _) => TemplateReel(
      def: widget.def,
      progress: _c.value,
      thumbnails: widget.thumbnails,
      onlySlot: widget.onlySlot,
      showLabels: widget.showLabels,
      radius: widget.radius,
    ),
  );
}
