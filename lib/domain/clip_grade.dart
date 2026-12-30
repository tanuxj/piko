/// Professional colour grade for one clip. The native side evaluates it per
/// pixel and bakes it into one 3D lookup table shared by preview and export.
/// Defaults are neutral and are left out of the JSON.
class CurvePoint {
  const CurvePoint(this.x, this.y);
  final double x, y;
  @override
  bool operator ==(Object other) =>
      other is CurvePoint && other.x == x && other.y == y;
  @override
  int get hashCode => Object.hash(x, y);
  List<double> toJson() => [x, y];
}

const identityCurve = [CurvePoint(0, 0), CurvePoint(1, 1)];

bool isIdentityCurve(List<CurvePoint> c) =>
    c.length == 2 && c[0] == identityCurve[0] && c[1] == identityCurve[1];

/// The neutral HSL curve: flat at one half, meaning "leave this colour alone".
const flatCurve = [CurvePoint(0, .5), CurvePoint(1, .5)];

bool isFlatCurve(List<CurvePoint> c) =>
    c.length == 2 && c[0] == flatCurve[0] && c[1] == flatCurve[1];

/// A colour wheel offset: red, green, blue and master, each -1..1.
typedef Wheel = List<double>;
const Wheel neutralWheel = [0, 0, 0, 0];

class ClipGrade {
  const ClipGrade({
    this.lift = neutralWheel,
    this.gamma = neutralWheel,
    this.gain = neutralWheel,
    this.shadows = 0,
    this.highlights = 0,
    this.tint = 0,
    this.vibrance = 0,
    this.master = identityCurve,
    this.red = identityCurve,
    this.green = identityCurve,
    this.blue = identityCurve,
    this.hueSat = flatCurve,
    this.hueHue = flatCurve,
    this.hueLum = flatCurve,
    this.lumSat = flatCurve,
    this.lut,
    this.lutName,
    this.lutIntensity = 1,
  });
  final Wheel lift, gamma, gain;
  final double shadows, highlights, tint, vibrance, lutIntensity;
  final List<CurvePoint> master, red, green, blue;

  /// HSL curves. Hue vs Sat / Hue / Lum run around the colour wheel, so their two ends
  /// are one value; Lum vs Sat runs from dark to bright. 0.5 means no change.
  final List<CurvePoint> hueSat, hueHue, hueLum, lumSat;

  /// Absolute path of an imported .cube file inside the app's storage.
  final String? lut;
  final String? lutName;

  bool get isDefault => toJson().isEmpty;

  void validate() {
    bool bad(num v) => !v.isFinite || v < -1 || v > 1;
    if ([lift, gamma, gain].any((w) => w.length != 4 || w.any(bad)) ||
        [shadows, highlights, tint, vibrance].any(bad) ||
        !lutIntensity.isFinite ||
        lutIntensity < 0 ||
        lutIntensity > 1) {
      throw const FormatException('Invalid colour grade.');
    }
    for (final c in [
      master,
      red,
      green,
      blue,
      hueSat,
      hueHue,
      hueLum,
      lumSat,
    ]) {
      if (c.length < 2 ||
          c.length > 16 ||
          c.any((p) => p.x < 0 || p.x > 1 || p.y < 0 || p.y > 1)) {
        throw const FormatException('Invalid curve.');
      }
      for (var i = 1; i < c.length; i++) {
        if (c[i].x - c[i - 1].x < 1e-3) {
          throw const FormatException('Curve points are too close.');
        }
      }
    }
  }

  ClipGrade copyWith({
    Wheel? lift,
    Wheel? gamma,
    Wheel? gain,
    double? shadows,
    double? highlights,
    double? tint,
    double? vibrance,
    List<CurvePoint>? master,
    List<CurvePoint>? red,
    List<CurvePoint>? green,
    List<CurvePoint>? blue,
    List<CurvePoint>? hueSat,
    List<CurvePoint>? hueHue,
    List<CurvePoint>? hueLum,
    List<CurvePoint>? lumSat,
    double? lutIntensity,
  }) => ClipGrade(
    lift: lift ?? this.lift,
    gamma: gamma ?? this.gamma,
    gain: gain ?? this.gain,
    shadows: shadows ?? this.shadows,
    highlights: highlights ?? this.highlights,
    tint: tint ?? this.tint,
    vibrance: vibrance ?? this.vibrance,
    master: master ?? this.master,
    red: red ?? this.red,
    green: green ?? this.green,
    blue: blue ?? this.blue,
    hueSat: hueSat ?? this.hueSat,
    hueHue: hueHue ?? this.hueHue,
    hueLum: hueLum ?? this.hueLum,
    lumSat: lumSat ?? this.lumSat,
    lut: lut,
    lutName: lutName,
    lutIntensity: lutIntensity ?? this.lutIntensity,
  );

  ClipGrade withLut(String? path, String? name) => ClipGrade(
    lift: lift,
    gamma: gamma,
    gain: gain,
    shadows: shadows,
    highlights: highlights,
    tint: tint,
    vibrance: vibrance,
    master: master,
    red: red,
    green: green,
    blue: blue,
    hueSat: hueSat,
    hueHue: hueHue,
    hueLum: hueLum,
    lumSat: lumSat,
    lut: path,
    lutName: name,
    lutIntensity: lutIntensity,
  );

  Map<String, Object?> toJson() {
    bool zero(Wheel w) => w.every((v) => v == 0);
    return {
      if (!zero(lift)) 'lift': lift,
      if (!zero(gamma)) 'gamma': gamma,
      if (!zero(gain)) 'gain': gain,
      if (shadows != 0) 'shadows': shadows,
      if (highlights != 0) 'highlights': highlights,
      if (tint != 0) 'tint': tint,
      if (vibrance != 0) 'vibrance': vibrance,
      if (!isIdentityCurve(master))
        'master': master.map((p) => p.toJson()).toList(),
      if (!isIdentityCurve(red)) 'red': red.map((p) => p.toJson()).toList(),
      if (!isIdentityCurve(green))
        'green': green.map((p) => p.toJson()).toList(),
      if (!isIdentityCurve(blue)) 'blue': blue.map((p) => p.toJson()).toList(),
      if (!isFlatCurve(hueSat))
        'hueSat': hueSat.map((p) => p.toJson()).toList(),
      if (!isFlatCurve(hueHue))
        'hueHue': hueHue.map((p) => p.toJson()).toList(),
      if (!isFlatCurve(hueLum))
        'hueLum': hueLum.map((p) => p.toJson()).toList(),
      if (!isFlatCurve(lumSat))
        'lumSat': lumSat.map((p) => p.toJson()).toList(),
      if (lut != null) 'lut': lut,
      if (lut != null && lutName != null) 'lutName': lutName,
      if (lut != null && lutIntensity != 1) 'lutIntensity': lutIntensity,
    };
  }

  factory ClipGrade.fromJson(Object? json) {
    if (json is! Map) return const ClipGrade();
    double d(String k) => (json[k] as num?)?.toDouble() ?? 0;
    Wheel w(String k) {
      final v = json[k];
      return v is List && v.length == 4
          ? v.map((e) => (e as num).toDouble()).toList()
          : neutralWheel;
    }

    List<CurvePoint> c(String k, [List<CurvePoint> fallback = identityCurve]) {
      final v = json[k];
      if (v is! List) return fallback;
      return v
          .map(
            (e) =>
                CurvePoint((e[0] as num).toDouble(), (e[1] as num).toDouble()),
          )
          .toList();
    }

    return ClipGrade(
      lift: w('lift'),
      gamma: w('gamma'),
      gain: w('gain'),
      shadows: d('shadows'),
      highlights: d('highlights'),
      tint: d('tint'),
      vibrance: d('vibrance'),
      master: c('master'),
      red: c('red'),
      green: c('green'),
      blue: c('blue'),
      hueSat: c('hueSat', flatCurve),
      hueHue: c('hueHue', flatCurve),
      hueLum: c('hueLum', flatCurve),
      lumSat: c('lumSat', flatCurve),
      lut: json['lut'] as String?,
      lutName: json['lutName'] as String?,
      lutIntensity: (json['lutIntensity'] as num?)?.toDouble() ?? 1,
    );
  }
}
