/// Filter looks. Each is a colour mapping applied through a 3D lookup table
/// natively; [amount] blends between the original and the look.
enum LookGroup {
  classic('Classic'),
  social('Social'),
  cinematic('Cinematic'),
  creative('Creative');

  const LookGroup(this.label);
  final String label;
}

enum FilterLook {
  none('None', LookGroup.classic),
  mono('Mono', LookGroup.classic),
  noir('Noir', LookGroup.classic),
  sepia('Sepia', LookGroup.classic),
  warm('Warm', LookGroup.classic),
  cool('Cool', LookGroup.classic),
  tealOrange('Teal & Orange', LookGroup.cinematic),
  fade('Faded', LookGroup.classic),
  vivid('Vivid', LookGroup.classic),
  vintage('Vintage', LookGroup.classic),
  clarendon('Clarendon', LookGroup.social),
  gingham('Gingham', LookGroup.social),
  juno('Juno', LookGroup.social),
  lark('Lark', LookGroup.social),
  ludwig('Ludwig', LookGroup.social),
  reyes('Reyes', LookGroup.social),
  valencia('Valencia', LookGroup.social),
  moon('Moon', LookGroup.social),
  slumber('Slumber', LookGroup.social),
  crema('Crema', LookGroup.social),
  aden('Aden', LookGroup.social),
  perpetua('Perpetua', LookGroup.social),
  cyberpunk('Cyberpunk', LookGroup.cinematic),
  goldenHour('Golden hour', LookGroup.cinematic),
  bleach('Bleach bypass', LookGroup.cinematic),
  matte('Matte', LookGroup.cinematic),
  moody('Moody', LookGroup.cinematic),
  kodak('Kodak', LookGroup.cinematic),
  fujiGreen('Fuji green', LookGroup.cinematic),
  noirBlue('Blue noir', LookGroup.cinematic),
  drama('Drama', LookGroup.cinematic),
  hdr('HDR', LookGroup.cinematic),
  pastel('Pastel', LookGroup.creative),
  neon('Neon', LookGroup.creative),
  crossProcess('Cross process', LookGroup.creative),
  arctic('Arctic', LookGroup.creative),
  dream('Dream', LookGroup.creative),
  retro70('Retro 70s', LookGroup.creative),
  sunset('Sunset', LookGroup.creative),
  lofi('Lo-fi', LookGroup.creative);

  const FilterLook(this.label, this.group);
  final String label;
  final LookGroup group;
}

/// Look-and-feel effects for one clip. Defaults change nothing, and are left
/// out of the JSON so older projects and tests are unaffected.
class ClipFx {
  const ClipFx({
    this.look = FilterLook.none,
    this.lookAmount = 1,
    this.grain = 0,
    this.vignette = 0,
    this.blur = 0,
  });
  final FilterLook look;
  final double lookAmount, grain, vignette, blur;

  bool get isDefault =>
      look == FilterLook.none && grain == 0 && vignette == 0 && blur == 0;
  bool get hasLook => look != FilterLook.none && lookAmount > 0;

  void validate() {
    if ([
      lookAmount,
      grain,
      vignette,
      blur,
    ].any((v) => !v.isFinite || v < 0 || v > 1)) {
      throw const FormatException('Invalid clip effects.');
    }
  }

  ClipFx copyWith({
    FilterLook? look,
    double? lookAmount,
    double? grain,
    double? vignette,
    double? blur,
  }) => ClipFx(
    look: look ?? this.look,
    lookAmount: lookAmount ?? this.lookAmount,
    grain: grain ?? this.grain,
    vignette: vignette ?? this.vignette,
    blur: blur ?? this.blur,
  );

  Map<String, Object?> toJson() => {
    'look': look.name,
    'lookAmount': lookAmount,
    'grain': grain,
    'vignette': vignette,
    'blur': blur,
  };

  factory ClipFx.fromJson(Object? json) {
    if (json is! Map) return const ClipFx();
    double d(String k, double fallback) =>
        (json[k] as num?)?.toDouble() ?? fallback;
    return ClipFx(
      look: FilterLook.values.asNameMap()[json['look']] ?? FilterLook.none,
      lookAmount: d('lookAmount', 1),
      grain: d('grain', 0),
      vignette: d('vignette', 0),
      blur: d('blur', 0),
    );
  }
}
