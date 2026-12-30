import 'dart:convert';
import 'dart:io';

import '../domain/project.dart';
import 'edit_plan.dart';

/// What a planner may know about a project. Deliberately no file names, paths
/// or media: only the shape of the edit.
class ProjectDigest {
  const ProjectDigest({
    required this.clipCount,
    required this.durationMs,
    required this.titleCount,
    required this.joinCount,
    required this.hasMusic,
    required this.frame,
  });
  final int clipCount, durationMs, titleCount, joinCount;
  final bool hasMusic;
  final String frame;

  factory ProjectDigest.of(PikoProject p) => ProjectDigest(
    clipCount: p.clips.length,
    durationMs: p.durationMs,
    titleCount: p.clips.where((c) => c.title != null).length,
    joinCount: p.transitions.length,
    hasMusic: p.audioClips.isNotEmpty,
    frame: p.frame.name,
  );

  Map<String, Object?> toJson() => {
    'clipCount': clipCount,
    'durationMs': durationMs,
    'titleCount': titleCount,
    'joinCount': joinCount,
    'hasMusic': hasMusic,
    'frame': frame,
  };
}

abstract class EditPlanner {
  Future<EditPlan> plan(String prompt, ProjectDigest project);
}

/// A deterministic, offline interpreter for common requests. It never guesses:
/// a request it cannot map returns an empty plan with a hint.
class RuleBasedPlanner implements EditPlanner {
  const RuleBasedPlanner();

  static const examples = [
    'Make this more cinematic',
    'Make transitions faster',
    'Use a warm aesthetic',
    'Make the text look professional',
    'Sync cuts to the music',
    'Replace the intro',
    'Make it minimal',
    'Create a more engaging opening',
    'Make this a travel edit',
  ];

  static final _cinematic = RegExp(r'cinematic|film look|movie|filmic');
  static final _faster = RegExp(
    r'(faster|quicker|snappier|snappy|speed up|shorter)\b.*\btransition|\btransitions?\b.*\b(faster|quicker|snappier|snappy|shorter)',
  );
  static final _slower = RegExp(
    r'(slower|smoother|longer|softer)\b.*\btransition|\btransitions?\b.*\b(slower|smoother|longer|softer)',
  );
  static final _warm = RegExp(r'\bwarm|aesthetic|cozy|cosy|golden');
  static final _professional = RegExp(
    r'professional|polished|corporate|clean text|text.*(look|style).*(better|clean)',
  );
  static final _beat = RegExp(r'\bsync\b|\bbeat|music|rhythm');
  static final _intro = RegExp(r'(replace|new|redo|change).*intro');
  static final _minimal = RegExp(r'minimal|minimalist|simple|stripped|plain');
  static final _opening = RegExp(
    r'(engaging|strong|better|catchy|punchy|hook).*(opening|start|intro|hook)|\bhook\b',
  );
  static final _travel = RegExp(r'travel|trip|vacation|holiday|adventure');
  static final _moody = RegExp(r'moody|dark|dramatic|noir');
  static final _energetic = RegExp(
    r'energetic|upbeat|hype|fast.?paced|high.?energy',
  );

  @override
  Future<EditPlan> plan(String prompt, ProjectDigest project) async {
    final text = prompt.toLowerCase().trim();
    if (text.isEmpty) {
      throw const FormatException('Say what you would like changed.');
    }
    if (text.length > 300) {
      throw const FormatException('Keep the request under 300 characters.');
    }
    final ops = <EditOp>[];
    final why = <String>[];
    void add(String reason, List<EditOp> more) {
      why.add(reason);
      ops.addAll(more);
    }

    if (_cinematic.hasMatch(text)) {
      add('cinematic', const [
        LookOp(
          look: FilterLook.tealOrange,
          amount: .7,
          grain: .12,
          vignette: .35,
          contrast: .1,
        ),
        TransitionsOp(kind: TransitionKind.dissolve, durationMs: 700),
        TitleStyleOp(
          font: TitleFont.serif,
          animIn: TitleAnimation.softReveal,
          animOut: TitleAnimation.fade,
          shadow: .3,
        ),
      ]);
    }
    if (_warm.hasMatch(text)) {
      add('warm aesthetic', const [
        LookOp(
          look: FilterLook.warm,
          amount: .8,
          grain: .08,
          vignette: .2,
          warmth: .15,
          saturation: -.05,
        ),
        TitleStyleOp(
          font: TitleFont.medium,
          animIn: TitleAnimation.fade,
          animOut: TitleAnimation.fade,
        ),
      ]);
    }
    if (_moody.hasMatch(text)) {
      add('moody', const [
        LookOp(
          look: FilterLook.fade,
          amount: .6,
          grain: .2,
          vignette: .5,
          contrast: .15,
        ),
      ]);
    }
    if (_travel.hasMatch(text)) {
      add('travel', const [
        LookOp(look: FilterLook.vivid, amount: .6, warmth: .1, vignette: .15),
        TransitionsOp(kind: TransitionKind.push, durationMs: 450),
        TitleStyleOp(
          font: TitleFont.condensed,
          animIn: TitleAnimation.slideUp,
          animOut: TitleAnimation.fade,
          shadow: .25,
        ),
      ]);
    }
    if (_energetic.hasMatch(text)) {
      add('energetic', const [
        LookOp(look: FilterLook.vivid, amount: .5),
        TransitionsOp(kind: TransitionKind.whipPan, durationMs: 250),
      ]);
    }
    if (_faster.hasMatch(text)) {
      add('faster transitions', const [TransitionsOp(scale: .5)]);
    }
    if (_slower.hasMatch(text)) {
      add('slower transitions', const [TransitionsOp(scale: 1.6)]);
    }
    if (_professional.hasMatch(text)) {
      add('professional text', const [
        TitleStyleOp(
          font: TitleFont.medium,
          weight: 600,
          shadow: .25,
          strokeWidth: 0,
          letterSpacing: .02,
          animIn: TitleAnimation.slideUp,
          animOut: TitleAnimation.fade,
          animInMs: 500,
        ),
      ]);
    }
    if (_intro.hasMatch(text)) {
      add('new intro', const [
        IntroOp(animIn: TitleAnimation.kinetic, joinKind: TransitionKind.zoom),
      ]);
    } else if (_opening.hasMatch(text)) {
      add('engaging opening', const [
        IntroOp(
          animIn: TitleAnimation.kinetic,
          joinKind: TransitionKind.whipPan,
        ),
      ]);
    }
    if (_minimal.hasMatch(text)) {
      add('minimal', const [
        ClearEffectsOp(),
        TransitionsOp(kind: TransitionKind.dissolve, durationMs: 300),
        TitleStyleOp(
          font: TitleFont.sans,
          weight: 400,
          shadow: 0,
          strokeWidth: 0,
          animIn: TitleAnimation.fade,
          animOut: TitleAnimation.fade,
        ),
      ]);
    }
    if (_beat.hasMatch(text)) {
      if (!project.hasMusic) {
        why.add('sync (needs music first)');
      } else {
        add('sync to music', const [BeatSyncOp()]);
      }
    }
    if (ops.isEmpty) {
      return EditPlan(
        summary: why.isNotEmpty
            ? 'Add music first, then I can sync the cuts to the beat.'
            : "I couldn't turn that into edits yet. Try: ${examples.take(3).map((e) => '"$e"').join(', ')}.",
        ops: const [],
      );
    }
    final capped = ops.length > EditPlan.maxOps
        ? ops.sublist(0, EditPlan.maxOps)
        : ops;
    return EditPlan(summary: 'Planned: ${why.join(', ')}.', ops: capped);
  }
}

typedef PlanTransport = Future<String> Function(
  Uri url,
  Map<String, String> headers,
  String body,
);

Future<String> _post(Uri url, Map<String, String> headers, String body) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final request = await client
        .postUrl(url)
        .timeout(const Duration(seconds: 15));
    headers.forEach(request.headers.set);
    request.add(utf8.encode(body));
    final response = await request.close().timeout(const Duration(seconds: 60));
    final text = await response
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 60));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('The AI service answered ${response.statusCode}.');
    }
    return text;
  } finally {
    client.close(force: true);
  }
}

/// Asks a model YOU choose to plan the edit. The endpoint and key are typed in
/// by the person, kept in memory only, never stored and never part of the app.
/// The reply is untrusted: it must be a strict EditPlan or it is rejected whole.
class RemoteEditPlanner implements EditPlanner {
  RemoteEditPlanner({
    required this.endpoint,
    required String apiKey,
    PlanTransport? transport,
  }) : _apiKey = apiKey,
       _transport = transport ?? _post {
    final local = endpoint.host == 'localhost' || endpoint.host == '127.0.0.1';
    if (!(endpoint.isScheme('https') || (local && endpoint.isScheme('http')))) {
      throw const FormatException('The AI endpoint must use https.');
    }
    if (apiKey.trim().isEmpty && !local) {
      throw const FormatException('Enter your API key.');
    }
  }
  final Uri endpoint;
  final String _apiKey;
  final PlanTransport _transport;
  static const maxResponseChars = 20000;

  static const allowedOps =
      'look{look,amount,grain,vignette,blur,warmth,contrast,saturation} transitions{kind,direction,durationMs,scale} '
      'titleStyle{font,weight,shadow,strokeWidth,animIn,animOut,animInMs,letterSpacing} intro{text,animIn,joinKind} clearEffects beatSync';

  @override
  Future<EditPlan> plan(String prompt, ProjectDigest project) async {
    if (prompt.trim().isEmpty || prompt.length > 300) {
      throw const FormatException('Keep the request under 300 characters.');
    }
    final body = jsonEncode({
      'instruction': prompt.trim(),
      'project': project.toJson(),
      'reply':
          'JSON only: {"summary": string, "ops": [...]} using only: $allowedOps',
      'enums': {
        'look': FilterLook.values.map((e) => e.name).toList(),
        'transitionKind': TransitionKind.values.map((e) => e.name).toList(),
        'font': TitleFont.values.map((e) => e.name).toList(),
        'animation': TitleAnimation.values.map((e) => e.name).toList(),
      },
    });
    final headers = {
      'content-type': 'application/json',
      if (_apiKey.trim().isNotEmpty)
        'authorization': 'Bearer ${_apiKey.trim()}',
    };
    final raw = await _transport(endpoint, headers, body);
    if (raw.length > maxResponseChars) {
      throw const FormatException('The AI reply was too long.');
    }
    final decoded = jsonDecode(raw);
    final planJson = decoded is Map && decoded['plan'] is Map
        ? decoded['plan']
        : decoded;
    return EditPlan.fromJson(planJson);
  }
}
