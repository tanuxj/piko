import 'dart:io';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../application/editor_controller.dart';
import '../domain/project.dart';
import '../domain/scopes.dart';
import 'kit.dart';
import 'studio_components.dart';
import 'scopes_panel.dart';
import 'theme.dart';

/// Checks a .cube file's structure before it is copied in. Returns an error or null.
String? validateCube(String text) {
  int? size;
  var rows = 0;
  for (final raw in text.split('\n')) {
    final line = raw.split('#').first.trim();
    if (line.isEmpty) continue;
    final parts = line.split(RegExp(r'\s+'));
    switch (parts.first) {
      case 'TITLE' || 'DOMAIN_MIN' || 'DOMAIN_MAX':
        break;
      case 'LUT_1D_SIZE':
        return 'Only 3D LUTs are supported.';
      case 'LUT_3D_SIZE':
        size = parts.length > 1 ? int.tryParse(parts[1]) : null;
        if (size == null || size < 2 || size > 65) return 'Invalid LUT size.';
      default:
        if (parts.length != 3 || parts.any((v) => double.tryParse(v) == null)) {
          return 'This is not a valid .cube file.';
        }
        rows++;
    }
  }
  if (size == null) return 'This is not a valid .cube file.';
  if (rows != size * size * size) {
    return 'The LUT has the wrong number of entries.';
  }
  return null;
}

/// RGB offsets for a puck at [dx],[dy] (unit disc) and back; rgb sum to zero.
const _wheelAngles = [0.0, 2 * pi / 3, 4 * pi / 3];
const _wheelRange = 0.5;
List<double> wheelFromPuck(double dx, double dy, double master) => [
  for (final a in _wheelAngles) _wheelRange * (dx * cos(a) + dy * sin(a)),
  master,
];
Offset puckFromWheel(List<double> w) {
  var x = 0.0, y = 0.0;
  for (var i = 0; i < 3; i++) {
    x += w[i] * cos(_wheelAngles[i]);
    y += w[i] * sin(_wheelAngles[i]);
  }
  return Offset(x * 2 / (3 * _wheelRange), y * 2 / (3 * _wheelRange));
}

class GradePanel extends StatefulWidget {
  const GradePanel({
    super.key,
    required this.editor,
    required this.clip,
    this.readScopes,
    this.graphSize = 168,
    this.sourceMs,
    this.onSeekSource,
  });
  final double graphSize;

  /// Moves the playhead to a time of the clip's source (a look key was tapped). Null: keys can't be tapped.
  final ValueChanged<int>? onSeekSource;

  /// The playhead in the clip's source time. When given and the clip has a grade, an Amount
  /// slider with a ◆ keys how much of the grade shows there.
  final int? sourceMs;
  final EditorController editor;

  /// Reads the preview's scopes. Null hides the Scopes tab (nothing to read from).
  final Future<ScopeData?> Function()? readScopes;
  final TimelineClip clip;
  @override
  State<GradePanel> createState() => _GradePanelState();
}

class _GradePanelState extends State<GradePanel> {
  int _tab = 0;
  int _channel = 0;
  int _wheelIndex = 0;
  int _hsl = 0;
  String? _error;

  /// Shown under the look keys when a key could not be added.
  String? _keyError;

  List<GradeKey> get _keys => widget.clip.gradeKeys;

  /// Where edits land while the clip has look keys: the playhead, or the first key when there is none.
  int? get _at => widget.sourceMs ?? (_keys.isEmpty ? null : _keys.first.ms);

  /// The grade being edited: the clip's one grade, or with look keys the key at the playhead (else
  /// the nearest one, which a change then copies to a new key at the playhead).
  ClipGrade get _g {
    final at = _at;
    return _keys.isEmpty || at == null
        ? widget.clip.grade
        : gradeNearest(_keys, at);
  }

  void _set(ClipGrade g) {
    final at = _at;
    if (_keys.isEmpty || at == null) {
      widget.editor.updateGrade(widget.clip.id, g);
    } else {
      _keyLook(at, g);
    }
  }

  void _keyLook(int at, ClipGrade g) {
    try {
      widget.editor.updateGradeKeys(widget.clip.id, withGradeKey(_keys, at, g));
      if (_keyError != null) setState(() => _keyError = null);
    } on ArgumentError catch (e) {
      setState(() => _keyError = '${e.message}');
    }
  }

  bool get _graded => _keys.isEmpty
      ? !widget.clip.grade.isDefault
      : _keys.any((k) => !k.grade.isDefault);

  /// The look keys: a strip of the clip with its keys and the playhead, ◆ to key or unkey the look
  /// at the playhead, and a way back to one look.
  Widget _lookKeys(int at) {
    final keys = _keys;
    final on = gradeKeyIndexAt(keys, at);
    final clip = widget.clip;
    void unkey(int i) {
      setState(() => _keyError = null);
      widget.editor.updateGradeKeys(
        clip.id,
        [...keys]..removeAt(i),
        rest: keys[i].grade,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Text(
              'Looks',
              style: TextStyle(color: pikoMuted, fontSize: 13),
            ),
            const SizedBox(width: sp8),
            Expanded(
              child: LookKeyStrip(
                key: const ValueKey('grade-key-strip'),
                inMs: clip.sourceInMs,
                outMs: clip.sourceOutMs,
                keys: [for (final k in keys) k.ms],
                at: at,
                onTapKey: widget.onSeekSource == null
                    ? null
                    : (i) => widget.onSeekSource!(keys[i].ms),
              ),
            ),
            if (keys.isNotEmpty)
              IconButton(
                key: const ValueKey('grade-keys-clear'),
                tooltip: 'Keep just this look for the whole clip',
                onPressed: () {
                  setState(() => _keyError = null);
                  widget.editor.updateGradeKeys(clip.id, const [], rest: _g);
                },
                icon: const Icon(Icons.layers_clear_outlined, color: pikoMuted),
              ),
            IconButton(
              key: const ValueKey('grade-key'),
              tooltip: on == null
                  ? 'Key this look at the playhead'
                  : 'Remove this look key',
              onPressed: () => on == null ? _keyLook(at, _g) : unkey(on),
              icon: Icon(
                on == null ? Icons.diamond_outlined : Icons.diamond_rounded,
                color: pikoLime,
              ),
            ),
          ],
        ),
        Text(
          _keyError ??
              (keys.isEmpty
                  ? 'Tap ◆ to key this look, then move the playhead and change the grade: the picture moves smoothly from one look to the next.'
                  : on != null
                  ? 'Changes set the look at this key.'
                  : 'Changes add a key here, starting from the nearest look.'),
          style: TextStyle(
            color: _keyError != null ? pikoDanger : pikoFaint,
            fontSize: 12,
          ),
        ),
        const SizedBox(height: sp8),
      ],
    );
  }

  Future<void> _pickLut() async {
    final picked = await FilePicker.pickFiles();
    final path = picked.isEmpty ? null : picked.first.path;
    if (path == null) return;
    try {
      if (!path.toLowerCase().endsWith('.cube')) {
        throw const FormatException('Choose a .cube LUT file.');
      }
      final text = await File(path).readAsString();
      final problem = validateCube(text);
      if (problem != null) throw FormatException(problem);
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory('${docs.path}/luts')..createSync(recursive: true);
      final target = File(
        '${dir.path}/${DateTime.now().microsecondsSinceEpoch}.cube',
      );
      await File(path).copy(target.path);
      if (!mounted) return;
      setState(() => _error = null);
      _set(
        _g.withLut(
          target.path,
          path
              .split(RegExp(r'[\\/]'))
              .last
              .replaceFirst(RegExp(r'\.cube$', caseSensitive: false), ''),
        ),
      );
    } on FormatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  /// Amount slider + ◆ for the keyed grade amount.
  Widget _amount(int at) {
    final anim = widget.clip.anim;
    const prop = 'grade.mix';
    final keyed = anim.animated(prop);
    final onKey = anim.indexAt(prop, at);
    final v = keyed
        ? anim.valueAt(prop, at.toDouble(), 1).clamp(0.0, 1.0)
        : 1.0;
    void key(double x) =>
        widget.editor.updateAnim(widget.clip.id, anim.withKey(prop, at, x));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: LabeledSlider(
                key: const ValueKey('grade-amount'),
                label: 'Amount',
                value: v.toDouble(),
                min: 0,
                max: 1,
                display: '${(v * 100).round()}%',
                onChanged: key,
              ),
            ),
            IconButton(
              key: const ValueKey('grade-amount-key'),
              tooltip: onKey == null
                  ? 'Keyframe the grade amount here'
                  : 'Remove this keyframe',
              onPressed: () => widget.editor.updateAnim(
                widget.clip.id,
                onKey == null
                    ? anim.withKey(prop, at, v.toDouble())
                    : anim.withTrack(
                        prop,
                        [...anim.keys(prop)]..removeAt(onKey),
                      ),
              ),
              icon: Icon(
                onKey == null ? Icons.diamond_outlined : Icons.diamond_rounded,
                color: pikoLime,
              ),
            ),
          ],
        ),
        Text(
          keyed
              ? 'Animated: the slider sets the amount at the playhead. Fine-tune the curve in Keyframes.'
              : 'Tap ◆ at two moments with different amounts to fade the grade in or out.',
          style: const TextStyle(color: pikoFaint, fontSize: 12),
        ),
        const SizedBox(height: sp8),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final g = _g;
    final at = widget.sourceMs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (at != null) _lookKeys(at),
        if (at != null && (_graded || widget.clip.anim.animated('grade.mix')))
          _amount(at),
        PikoCategoryTabs(
          labels: [
            'Wheels',
            'Curves',
            'HSL',
            'Light',
            'LUT',
            if (widget.readScopes != null) 'Scopes',
          ],
          selected: _tab,
          onSelected: (i) => setState(() => _tab = i),
        ),
        const SizedBox(height: sp12),
        if (_tab == 0)
          LayoutBuilder(
            builder: (context, box) {
              if (box.maxWidth >= 560) {
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _wheel('Lift', g.lift, (w) => _set(g.copyWith(lift: w))),
                    _wheel('Gamma', g.gamma, (w) => _set(g.copyWith(gamma: w))),
                    _wheel('Gain', g.gain, (w) => _set(g.copyWith(gain: w))),
                  ],
                );
              }
              final values = [g.lift, g.gamma, g.gain];
              final labels = ['Lift', 'Gamma', 'Gain'];
              return Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Center(
                          child: ColorWheel(
                            size: 144,
                            wheel: values[_wheelIndex],
                            onChanged: (w) => _set(switch (_wheelIndex) {
                              0 => g.copyWith(lift: w),
                              1 => g.copyWith(gamma: w),
                              _ => g.copyWith(gain: w),
                            }),
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      SizedBox(
                        width: 112,
                        child: Column(
                          children: [
                            for (final (i, label) in labels.indexed)
                              SizedBox(
                                height: 48,
                                width: double.infinity,
                                child: TextButton(
                                  onPressed: () =>
                                      setState(() => _wheelIndex = i),
                                  style: TextButton.styleFrom(
                                    foregroundColor: _wheelIndex == i
                                        ? pikoLime
                                        : pikoMuted,
                                    backgroundColor: _wheelIndex == i
                                        ? pikoSurface
                                        : Colors.transparent,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                  ),
                                  child: Text(label),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  LabeledSlider(
                    label: 'Luminance',
                    value: [g.lift, g.gamma, g.gain][_wheelIndex][3],
                    min: -1,
                    max: 1,
                    onChanged: (v) {
                      final w = [
                        ...[g.lift, g.gamma, g.gain][_wheelIndex],
                      ];
                      w[3] = v;
                      _set(switch (_wheelIndex) {
                        0 => g.copyWith(lift: w),
                        1 => g.copyWith(gamma: w),
                        _ => g.copyWith(gain: w),
                      });
                    },
                  ),
                ],
              );
            },
          ),
        if (_tab == 1) ...[
          ChipStrip(
            children: [
              for (final (i, label) in [
                'Master',
                'Red',
                'Green',
                'Blue',
              ].indexed)
                PickChip(
                  label: label,
                  selected: _channel == i,
                  onTap: () => setState(() => _channel = i),
                ),
            ],
          ),
          const SizedBox(height: sp8),
          Center(
            child: CurveEditor(
              size: widget.graphSize,
              key: ValueKey(_channel),
              points: [g.master, g.red, g.green, g.blue][_channel],
              color: [
                pikoText,
                const Color(0xFFFF6B6B),
                const Color(0xFF6BE675),
                const Color(0xFF6BA8FF),
              ][_channel],
              onChanged: (pts) => _set(switch (_channel) {
                0 => g.copyWith(master: pts),
                1 => g.copyWith(red: pts),
                2 => g.copyWith(green: pts),
                _ => g.copyWith(blue: pts),
              }),
            ),
          ),
        ],
        if (_tab == 2) ...[
          ChipStrip(
            children: [
              for (final (i, label) in [
                'Hue vs Sat',
                'Hue vs Hue',
                'Hue vs Lum',
                'Lum vs Sat',
              ].indexed)
                PickChip(
                  label: label,
                  selected: _hsl == i,
                  onTap: () => setState(() => _hsl = i),
                ),
            ],
          ),
          const SizedBox(height: sp8),
          Center(
            child: CurveEditor(
              size: widget.graphSize,
              key: ValueKey('hsl$_hsl'),
              points: [g.hueSat, g.hueHue, g.hueLum, g.lumSat][_hsl],
              color: pikoText,
              reset: flatCurve,
              wrap: _hsl < 3,
              backdrop: _hsl < 3 ? _hueSpectrum : _lumRamp,
              onChanged: (pts) => _set(switch (_hsl) {
                0 => g.copyWith(hueSat: pts),
                1 => g.copyWith(hueHue: pts),
                2 => g.copyWith(hueLum: pts),
                _ => g.copyWith(lumSat: pts),
              }),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              const [
                'Drag up to make a colour more vivid, down to mute it. The middle line leaves it alone.',
                'Drag up or down to turn a colour towards its neighbours on the wheel.',
                'Drag up to brighten a colour, down to darken it.',
                'Drag up to add colour to a brightness band, down to take it away.',
              ][_hsl],
              style: const TextStyle(color: pikoMuted, fontSize: 11),
            ),
          ),
        ],
        if (_tab == 3) ...[
          _slider('Shadows', g.shadows, (v) => _set(g.copyWith(shadows: v))),
          _slider(
            'Highlights',
            g.highlights,
            (v) => _set(g.copyWith(highlights: v)),
          ),
          _slider('Tint', g.tint, (v) => _set(g.copyWith(tint: v))),
          _slider('Vibrance', g.vibrance, (v) => _set(g.copyWith(vibrance: v))),
        ],
        if (_tab == 5 && widget.readScopes != null)
          ScopesView(read: widget.readScopes!),
        if (_tab == 4) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  g.lutName ?? 'No LUT loaded',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: g.lut == null ? pikoMuted : pikoText),
                ),
              ),
              TextButton.icon(
                onPressed: _pickLut,
                icon: const Icon(Icons.file_open_outlined, size: 18),
                label: const Text('Import .cube'),
              ),
              if (g.lut != null)
                IconButton(
                  tooltip: 'Remove LUT',
                  onPressed: () => _set(g.withLut(null, null)),
                  icon: const Icon(Icons.close_rounded),
                ),
            ],
          ),
          if (g.lut != null)
            LabeledSlider(
              label: 'Intensity',
              value: g.lutIntensity,
              min: 0,
              max: 1,
              display: '${(g.lutIntensity * 100).round()}%',
              onChanged: (v) => _set(g.copyWith(lutIntensity: v)),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: sp4),
              child: Text(
                _error!,
                style: const TextStyle(color: pikoDanger, fontSize: 13),
              ),
            ),
        ],
      ],
    );
  }

  Widget _slider(String label, double v, ValueChanged<double> on) =>
      LabeledSlider(
        label: label,
        value: v,
        min: -1,
        max: 1,
        display: (v * 100).round().toString(),
        onChanged: on,
      );

  Widget _wheel(String label, List<double> w, ValueChanged<List<double>> on) =>
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ColorWheel(wheel: w, onChanged: on),
          Text(label, style: const TextStyle(fontSize: 12, color: pikoMuted)),
          SizedBox(
            width: 100,
            child: Slider(
              value: w[3],
              min: -1,
              max: 1,
              onChanged: (v) => on([w[0], w[1], w[2], v]),
            ),
          ),
        ],
      );
}

/// Touch colour wheel: drag the puck towards a hue to push that colour in.
class ColorWheel extends StatelessWidget {
  const ColorWheel({
    super.key,
    required this.wheel,
    required this.onChanged,
    this.size = 96,
  });
  final List<double> wheel;
  final ValueChanged<List<double>> onChanged;
  final double size;

  void _drag(Offset local) {
    var d = (local - Offset(size / 2, size / 2)) / (size / 2);
    if (d.distance > 1) d = d / d.distance;
    onChanged(wheelFromPuck(d.dx, d.dy, wheel[3]));
  }

  @override
  Widget build(BuildContext context) {
    final puck = puckFromWheel(wheel);
    return Semantics(
      label: 'Colour wheel',
      child: GestureDetector(
        onPanStart: (d) => _drag(d.localPosition),
        onPanUpdate: (d) => _drag(d.localPosition),
        onDoubleTap: () => onChanged([0, 0, 0, wheel[3]]),
        child: CustomPaint(
          size: Size.square(size),
          painter: _WheelPainter(puck),
        ),
      ),
    );
  }
}

class _WheelPainter extends CustomPainter {
  _WheelPainter(this.puck);
  final Offset puck;
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = SweepGradient(
          colors: [
            for (var i = 0; i <= 6; i++)
              HSVColor.fromAHSV(1, (i * 60.0) % 360, .55, .85).toColor(),
          ],
        ).createShader(rect),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: [pikoElevated, pikoElevated.withValues(alpha: 0)],
        ).createShader(rect),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = pikoBorder,
    );
    final at = c + puck * r;
    canvas.drawCircle(at, 7, Paint()..color = pikoText);
    canvas.drawCircle(
      at,
      7,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = pikoBackground,
    );
  }

  @override
  bool shouldRepaint(_WheelPainter old) => old.puck != puck;
}

/// Tap to add a point, drag to move, long-press to remove. Endpoints keep x.
const _hueSpectrum = LinearGradient(
  colors: [
    Color(0x66FF0000),
    Color(0x66FFFF00),
    Color(0x6600FF00),
    Color(0x6600FFFF),
    Color(0x660000FF),
    Color(0x66FF00FF),
    Color(0x66FF0000),
  ],
);
const _lumRamp = LinearGradient(colors: [Color(0x66000000), Color(0x66FFFFFF)]);

class CurveEditor extends StatelessWidget {
  const CurveEditor({
    super.key,
    required this.points,
    required this.onChanged,
    required this.color,
    this.size = 168,
    this.reset = identityCurve,
    this.wrap = false,
    this.backdrop,
  });

  /// What a double tap restores; HSL curves reset to a flat line at one half.
  final List<CurvePoint> reset;

  /// Hue curves run around a circle, so moving one end moves the other with it.
  final bool wrap;

  /// A faint gradient behind the grid (the hue spectrum, or a brightness ramp).
  final Gradient? backdrop;
  final List<CurvePoint> points;
  final ValueChanged<List<CurvePoint>> onChanged;
  final Color color;
  final double size;
  static const _gap = 0.03;

  CurvePoint _toCurve(Offset o) => CurvePoint(
    (o.dx / size).clamp(0, 1).toDouble(),
    (1 - o.dy / size).clamp(0, 1).toDouble(),
  );

  int? _hit(Offset o) {
    int? best;
    var bestD = 22.0;
    for (var i = 0; i < points.length; i++) {
      final d =
          (Offset(points[i].x * size, (1 - points[i].y) * size) - o).distance;
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    return best;
  }

  void _move(int i, Offset o) {
    final next = [...points];
    final q = _toCurve(o);
    final lo = i == 0 ? 0.0 : points[i - 1].x + _gap;
    final hi = i == points.length - 1 ? 1.0 : points[i + 1].x - _gap;
    final x = (i == 0 || i == points.length - 1)
        ? points[i].x
        : q.x.clamp(lo, hi).toDouble();
    next[i] = CurvePoint(x, q.y);
    if (wrap && (i == 0 || i == points.length - 1)) {
      next[0] = CurvePoint(next[0].x, q.y);
      next[next.length - 1] = CurvePoint(next.last.x, q.y);
    }
    onChanged(next);
  }

  void _add(Offset o) {
    final q = _toCurve(o);
    if (points.length >= 16) return;
    if (points.any((p) => (p.x - q.x).abs() < _gap)) return;
    onChanged([...points, q]..sort((a, b) => a.x.compareTo(b.x)));
  }

  @override
  Widget build(BuildContext context) {
    var active = -1;
    return StatefulBuilder(
      builder: (context, setState) => GestureDetector(
        onTapUp: (d) {
          if (_hit(d.localPosition) == null) _add(d.localPosition);
        },
        onLongPressStart: (d) {
          final i = _hit(d.localPosition);
          if (i != null && i != 0 && i != points.length - 1) {
            onChanged([...points]..removeAt(i));
          }
        },
        onDoubleTap: () => onChanged(reset),
        onPanStart: (d) => active = _hit(d.localPosition) ?? -1,
        onPanUpdate: (d) {
          if (active >= 0) _move(active, d.localPosition);
        },
        onPanEnd: (_) => active = -1,
        child: CustomPaint(
          size: Size.square(size),
          painter: _CurvePainter(points, color, backdrop, reset == flatCurve),
        ),
      ),
    );
  }
}

class _CurvePainter extends CustomPainter {
  _CurvePainter(
    this.points,
    this.color, [
    this.backdrop,
    this.flatGuide = false,
  ]);
  final List<CurvePoint> points;
  final Color color;
  final Gradient? backdrop;
  final bool flatGuide;

  /// Monotone cubic interpolation matching the native bake.
  double _eval(double x) {
    final p = points;
    final n = p.length;
    if (x <= p.first.x) return p.first.y;
    if (x >= p.last.x) return p.last.y;
    final h = [for (var i = 0; i < n - 1; i++) p[i + 1].x - p[i].x];
    final d = [for (var i = 0; i < n - 1; i++) (p[i + 1].y - p[i].y) / h[i]];
    final m = List<double>.filled(n, 0);
    m[0] = d[0];
    m[n - 1] = d[n - 2];
    for (var i = 1; i < n - 1; i++) {
      m[i] = d[i - 1] * d[i] <= 0 ? 0 : (d[i - 1] + d[i]) / 2;
    }
    for (var i = 0; i < n - 1; i++) {
      if (d[i] == 0) {
        m[i] = 0;
        m[i + 1] = 0;
        continue;
      }
      final a = m[i] / d[i], b = m[i + 1] / d[i];
      final s = a * a + b * b;
      if (s > 9) {
        final t = 3 / sqrt(s);
        m[i] = t * a * d[i];
        m[i + 1] = t * b * d[i];
      }
    }
    var seg = 0;
    while (seg < n - 2 && x > p[seg + 1].x) {
      seg++;
    }
    final t = (x - p[seg].x) / h[seg], t2 = t * t, t3 = t2 * t;
    return ((2 * t3 - 3 * t2 + 1) * p[seg].y +
            (t3 - 2 * t2 + t) * h[seg] * m[seg] +
            (-2 * t3 + 3 * t2) * p[seg + 1].y +
            (t3 - t2) * h[seg] * m[seg + 1])
        .clamp(0, 1)
        .toDouble();
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(8)),
      Paint()..color = pikoElevated,
    );
    if (backdrop != null) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(8)),
        Paint()..shader = backdrop!.createShader(Offset.zero & size),
      );
    }
    final grid = Paint()..color = pikoBorder;
    for (var i = 1; i < 4; i++) {
      canvas.drawLine(
        Offset(size.width * i / 4, 0),
        Offset(size.width * i / 4, size.height),
        grid,
      );
      canvas.drawLine(
        Offset(0, size.height * i / 4),
        Offset(size.width, size.height * i / 4),
        grid,
      );
    }
    // The identity diagonal for RGB curves; a level middle line for HSL curves.
    canvas.drawLine(
      flatGuide ? Offset(0, size.height / 2) : Offset(0, size.height),
      flatGuide ? Offset(size.width, size.height / 2) : Offset(size.width, 0),
      grid..color = pikoFaint,
    );
    final path = Path();
    for (var i = 0; i <= 64; i++) {
      final x = i / 64;
      final o = Offset(x * size.width, (1 - _eval(x)) * size.height);
      i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = color,
    );
    for (final pt in points) {
      final o = Offset(pt.x * size.width, (1 - pt.y) * size.height);
      canvas.drawCircle(o, 6, Paint()..color = color);
      canvas.drawCircle(
        o,
        6,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = pikoBackground
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_CurvePainter old) =>
      old.points != points || old.color != color || old.backdrop != backdrop;
}

/// The clip as a thin bar with its look keys as diamonds and the playhead as a line. Tapping near a
/// key calls [onTapKey] with its index.
class LookKeyStrip extends StatelessWidget {
  const LookKeyStrip({
    super.key,
    required this.inMs,
    required this.outMs,
    required this.keys,
    required this.at,
    this.onTapKey,
  });
  final int inMs, outMs, at;
  final List<int> keys;
  final ValueChanged<int>? onTapKey;

  /// Where [ms] falls across a bar [width] wide (keys outside the used part sit at its ends).
  double xOf(int ms, double width) {
    final span = max(1, outMs - inMs);
    return ((ms - inMs) / span).clamp(0.0, 1.0) * (width - 16) + 8;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: onTapKey == null || keys.isEmpty
          ? null
          : (d) {
              var best = -1;
              var gap = 24.0;
              for (final (i, ms) in keys.indexed) {
                final g = (xOf(ms, box.maxWidth) - d.localPosition.dx).abs();
                if (g < gap) (best, gap) = (i, g);
              }
              if (best >= 0) onTapKey!(best);
            },
      child: CustomPaint(
        size: Size(box.maxWidth, 32),
        painter: _LookKeyPainter(this),
      ),
    ),
  );
}

class _LookKeyPainter extends CustomPainter {
  _LookKeyPainter(this.strip);
  final LookKeyStrip strip;

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.height / 2;
    canvas.drawRRect(
      RRect.fromLTRBR(8, mid - 2, size.width - 8, mid + 2, const Radius.circular(2)),
      Paint()..color = pikoBorder,
    );
    for (final (i, ms) in strip.keys.indexed) {
      final x = strip.xOf(ms, size.width);
      if (i > 0) {
        // The blend between two keys.
        canvas.drawRect(
          Rect.fromLTRB(strip.xOf(strip.keys[i - 1], size.width), mid - 2, x, mid + 2),
          Paint()..color = pikoLime.withValues(alpha: .35),
        );
      }
    }
    final playhead = strip.xOf(strip.at, size.width);
    canvas.drawLine(
      Offset(playhead, 4),
      Offset(playhead, size.height - 4),
      Paint()
        ..color = pikoText
        ..strokeWidth = 2,
    );
    for (final ms in strip.keys) {
      final x = strip.xOf(ms, size.width);
      final on = (ms - strip.at).abs() <= gradeKeyReach;
      final d = Path()
        ..moveTo(x, mid - 6)
        ..lineTo(x + 6, mid)
        ..lineTo(x, mid + 6)
        ..lineTo(x - 6, mid)
        ..close();
      canvas.drawPath(d, Paint()..color = on ? pikoLime : pikoSurface);
      canvas.drawPath(
        d,
        Paint()
          ..color = pikoLime
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(_LookKeyPainter old) =>
      old.strip.at != strip.at ||
      old.strip.inMs != strip.inMs ||
      old.strip.outMs != strip.outMs ||
      !_same(old.strip.keys, strip.keys);

  static bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
