import '../domain/project.dart';

enum TemplateCategory {
  forYou('For You'),
  trending('Trending'),
  cinematic('Cinematic'),
  aesthetic('Aesthetic'),
  travel('Travel'),
  lifestyle('Lifestyle'),
  fashion('Fashion'),
  photography('Photography'),
  food('Food'),
  fitness('Fitness'),
  business('Business'),
  productShowcase('Product Showcase'),
  personalBranding('Personal Branding'),
  motivational('Motivational'),
  vlogs('Vlogs'),
  storytelling('Storytelling'),
  minimal('Minimal'),
  typography('Typography'),
  transitions('Transitions'),
  beforeAfter('Before & After');

  const TemplateCategory(this.label);
  final String label;
}

/// Professional looks, each expressed in the editor's own color controls so a
/// user can keep adjusting them after the template is applied.
enum GradePreset {
  natural('Natural', ClipColor()),
  warmCinematic(
    'Warm cinematic',
    ClipColor(exposure: -.05, contrast: .25, saturation: .1, warmth: .45),
  ),
  coolCinematic(
    'Cool cinematic',
    ClipColor(exposure: -.1, contrast: .3, saturation: -.05, warmth: -.4),
  ),
  vintageFilm(
    'Vintage film',
    ClipColor(exposure: .05, contrast: .15, saturation: -.3, warmth: .3),
  ),
  moody(
    'Moody',
    ClipColor(exposure: -.35, contrast: .4, saturation: -.2, warmth: -.1),
  ),
  softPastel(
    'Soft pastel',
    ClipColor(exposure: .25, contrast: -.25, saturation: -.15, warmth: .1),
  ),
  highContrast(
    'High contrast',
    ClipColor(exposure: 0, contrast: .6, saturation: .2, warmth: 0),
  ),
  filmInspired(
    'Film-inspired',
    ClipColor(exposure: -.05, contrast: .2, saturation: -.1, warmth: .2),
  );

  const GradePreset(this.label, this.color);
  final String label;
  final ClipColor color;
}

enum SlotMotion {
  none('Still'),
  pushIn('Slow push in'),
  pullOut('Slow pull out'),
  panLeft('Pan left'),
  panRight('Pan right'),
  driftUp('Drift up');

  const SlotMotion(this.label);
  final String label;
}

enum TemplateTransition {
  cut('Cut'),
  dissolve('Cross dissolve');

  const TemplateTransition(this.label);
  final String label;
}

class TemplateText {
  const TemplateText(
    this.text, {
    this.size = 56,
    this.color = TitleColor.white,
    this.y = .72,
    this.bold = true,
    this.background = false,
    this.delayMs = 150,
    this.holdMs,
    this.look = const TitleLook(),
  });
  final String text;
  final double size, y;
  final TitleColor color;
  final bool bold, background;
  final int delayMs;
  final int? holdMs;
  final TitleLook look;

  void validate() {
    if (text.trim().isEmpty ||
        text.length > 120 ||
        text.split('\n').length > 3 ||
        size < 24 ||
        size > 108 ||
        y < -1 ||
        y > 1 ||
        delayMs < 0 ||
        (holdMs != null && holdMs! < 200)) {
      throw const FormatException('Invalid template text.');
    }
    look.validate();
  }

  Map<String, Object?> toJson() => {
    'text': text,
    'size': size,
    'color': color.name,
    'y': y,
    'bold': bold,
    'background': background,
    'delayMs': delayMs,
    'holdMs': holdMs,
    'look': look.toJson(),
  };
  factory TemplateText.fromJson(Map<String, dynamic> j) => TemplateText(
    j['text'] as String,
    size: (j['size'] as num).toDouble(),
    color: TitleColor.values.byName(j['color'] as String),
    y: (j['y'] as num).toDouble(),
    bold: j['bold'] as bool,
    background: j['background'] as bool,
    delayMs: j['delayMs'] as int,
    holdMs: j['holdMs'] as int?,
    look: TitleLook.fromJson(
      j['look'] == null ? null : Map<String, dynamic>.from(j['look'] as Map),
    ),
  );
}

/// One place for the user's media. Timing is the on-screen time of the slot.
class TemplateSlot {
  const TemplateSlot({
    required this.label,
    required this.durationMs,
    this.motion = SlotMotion.pushIn,
    this.text,
  });
  final String label;
  final int durationMs;
  final SlotMotion motion;
  final TemplateText? text;

  void validate() {
    if (label.trim().isEmpty || durationMs < 400 || durationMs > 15000) {
      throw const FormatException('Invalid template slot.');
    }
    text?.validate();
  }

  Map<String, Object?> toJson() => {
    'label': label,
    'durationMs': durationMs,
    'motion': motion.name,
    'text': text?.toJson(),
  };
  factory TemplateSlot.fromJson(Map<String, dynamic> j) => TemplateSlot(
    label: j['label'] as String,
    durationMs: j['durationMs'] as int,
    motion: SlotMotion.values.byName(j['motion'] as String),
    text: j['text'] == null
        ? null
        : TemplateText.fromJson(Map<String, dynamic>.from(j['text'] as Map)),
  );
}

/// A reusable, immutable description of an edit. It is turned into an
/// independent [PikoProject] when chosen, so editing a project never changes it.
class TemplateDef {
  const TemplateDef({
    required this.id,
    required this.name,
    required this.description,
    required this.category,
    required this.slots,
    this.tags = const {},
    this.premium = false,
    this.trending = false,
    this.grade = GradePreset.natural,
    this.transition = TemplateTransition.cut,
    this.transitionMs = 0,
    this.transitionKind = TransitionKind.dissolve,
    this.transitionDir = TransitionDirection.left,
    this.palette = const [0xFF1B1B1F, 0xFF6C6CF0, 0xFFF2F0EA],
    this.bpm,
    this.musicNote = 'No music included. Add your own in the editor.',
    this.frame = ProjectFrame.portrait,
    this.fps = 30,
    this.letterbox = false,
    this.captionsHint = false,
    this.version = 1,
  });
  final String id, name, description, musicNote;
  final TemplateCategory category;
  final Set<TemplateCategory> tags;
  final List<TemplateSlot> slots;
  final bool premium, trending, letterbox, captionsHint;
  final GradePreset grade;
  final TemplateTransition transition;
  final int transitionMs;
  final TransitionKind transitionKind;
  final TransitionDirection transitionDir;
  final List<int> palette;
  final int? bpm;
  final ProjectFrame frame;
  final int fps, version;

  int get slotCount => slots.length;
  int get overlapMs => transition == TemplateTransition.cut ? 0 : transitionMs;

  /// Each slot keeps its full time on screen: dissolves overlap neighbouring
  /// footage (the engine pads clips), so they do not shorten the reel.
  int get durationMs => slots.fold<int>(0, (a, s) => a + s.durationMs);
  bool inCategory(TemplateCategory c) =>
      c == TemplateCategory.forYou ||
      (c == TemplateCategory.trending
          ? trending
          : category == c || tags.contains(c));

  void validate() {
    if (!RegExp(r'^[a-z0-9-]{3,60}$').hasMatch(id) ||
        name.trim().isEmpty ||
        slots.isEmpty ||
        slots.length > 30 ||
        palette.length != 3 ||
        transitionMs < 0 ||
        transitionMs > VideoTransition.maxDurationMs ||
        (transition != TemplateTransition.cut && transitionMs < 100) ||
        fps < 24 ||
        fps > 60) {
      throw FormatException('Invalid template "$id".');
    }
    for (final s in slots) {
      s.validate();
      // A dissolve must fit inside the shortest neighbouring slot.
      if (s.durationMs <= overlapMs * 2 &&
          transition != TemplateTransition.cut) {
        throw FormatException('Slot too short for transition in "$id".');
      }
    }
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'version': version,
    'name': name,
    'description': description,
    'category': category.name,
    'tags': tags.map((t) => t.name).toList(),
    'premium': premium,
    'trending': trending,
    'grade': grade.name,
    'transition': transition.name,
    'transitionMs': transitionMs,
    if (transitionKind != TransitionKind.dissolve)
      'transitionKind': transitionKind.name,
    if (transitionDir != TransitionDirection.left)
      'transitionDir': transitionDir.name,
    'palette': palette,
    'bpm': bpm,
    'musicNote': musicNote,
    'frame': frame.name,
    'fps': fps,
    'letterbox': letterbox,
    'captionsHint': captionsHint,
    'slots': slots.map((s) => s.toJson()).toList(),
  };
  factory TemplateDef.fromJson(Map<String, dynamic> j) => TemplateDef(
    id: j['id'] as String,
    version: j['version'] as int,
    name: j['name'] as String,
    description: j['description'] as String,
    category: TemplateCategory.values.byName(j['category'] as String),
    tags: {
      for (final t in j['tags'] as List)
        TemplateCategory.values.byName(t as String),
    },
    premium: j['premium'] as bool,
    trending: j['trending'] as bool,
    grade: GradePreset.values.byName(j['grade'] as String),
    transition: TemplateTransition.values.byName(j['transition'] as String),
    transitionMs: j['transitionMs'] as int,
    transitionKind:
        TransitionKind.values.asNameMap()[j['transitionKind']] ??
        TransitionKind.dissolve,
    transitionDir:
        TransitionDirection.values.asNameMap()[j['transitionDir']] ??
        TransitionDirection.left,
    palette: [for (final c in j['palette'] as List) c as int],
    bpm: j['bpm'] as int?,
    musicNote: j['musicNote'] as String,
    frame: ProjectFrame.values.byName(j['frame'] as String),
    fps: j['fps'] as int,
    letterbox: j['letterbox'] as bool,
    captionsHint: j['captionsHint'] as bool,
    slots: [
      for (final s in j['slots'] as List)
        TemplateSlot.fromJson(Map<String, dynamic>.from(s as Map)),
    ],
  );
}
