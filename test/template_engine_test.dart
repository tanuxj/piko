import 'package:flutter_test/flutter_test.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/templates/template_catalog.dart';
import 'package:piko/templates/template_engine.dart';
import 'package:piko/templates/template_models.dart';

MediaAsset video(String id, {int w = 1920, int h = 1080, int ms = 20000}) =>
    MediaAsset(
      id: id,
      name: '$id.mp4',
      path: '/x/$id.mp4',
      durationMs: ms,
      width: w,
      height: h,
    );
MediaAsset photo(String id, {int w = 1000, int h = 1500}) => MediaAsset(
  id: id,
  name: '$id.png',
  path: '/x/$id.png',
  durationMs: MediaAsset.maxImageDurationMs,
  width: w,
  height: h,
  kind: MediaKind.image,
);

void main() {
  test('the catalog has 34 valid, unique templates covering every group', () {
    expect(templateCatalog.length, 34);
    expect(
      templateCatalog.map((t) => t.id).toSet().length,
      templateCatalog.length,
    );
    expect(
      templateCatalog.map((t) => t.name).toSet().length,
      templateCatalog.length,
    );
    for (final t in templateCatalog) {
      t.validate();
      expect(t.frame, ProjectFrame.portrait, reason: t.id);
      expect(
        t.durationMs,
        inInclusiveRange(8000, 20000),
        reason: '${t.id} ${t.durationMs}',
      );
    }
    for (final name in [
      'Cinematic Travel Film',
      'Movie Look',
      'Golden Hour Memories',
      'Dark Cinematic Story',
      'Film Grain Memories',
      'Cinematic Portraits',
      'Pinterest Aesthetic',
      'Minimal Memories',
      'Soft Life',
      'Daily Moments',
      'Photo Diary',
      'Scrapbook Memories',
      'Photo Dump',
      'Life Lately',
      '7 Days in My Life',
      'Monthly Recap',
      'Things I Love',
      'A Day in My Life',
      'Camera Roll Memories',
      'Weekend Recap',
      'Product Launch',
      'Brand Introduction',
      'New Collection',
      'Restaurant Showcase',
      'Real Estate Showcase',
      'Portfolio Reel',
      'Service Advertisement',
      'Customer Testimonial',
      'Quote of the Day',
      'Story in 15 Seconds',
      'Bold Typography',
      'Motivational Reel',
      'Podcast Highlights',
      'Talking Head Captions',
    ]) {
      expect(templateCatalog.any((t) => t.name == name), isTrue, reason: name);
    }
  });

  test(
    'definitions survive JSON, so imported templates need no editor change',
    () {
      for (final t in templateCatalog) {
        expect(
          TemplateDef.fromJson(t.toJson()).toJson(),
          t.toJson(),
          reason: t.id,
        );
      }
    },
  );

  test('every template instantiates into a valid project, with its timing', () {
    for (final t in templateCatalog) {
      final media = TemplateEngine.distribute([
        video('a'),
        video('b'),
        photo('c'),
      ], t.slotCount);
      final p = TemplateEngine.instantiate(t, media);
      p.validate();
      expect(p.clips.length, t.slotCount);
      expect(p.durationMs, closeTo(t.durationMs, 5), reason: t.id);
      expect(p.transitions.length, t.overlapMs > 0 ? t.slotCount - 1 : 0);
      expect(PikoProject.fromJson(p.toJson()).toJson(), p.toJson());
      expect(p.clips.first.color.toJson(), t.grade.color.toJson());
    }
  });

  test('each project is independent of the template and of other projects', () {
    final t = templateCatalog.first;
    final before = t.toJson().toString();
    final m = TemplateEngine.distribute([video('a')], t.slotCount);
    final p1 = TemplateEngine.instantiate(t, m),
        p2 = TemplateEngine.instantiate(t, m);
    expect(p1.id, isNot(p2.id));
    expect(p1.clips.first.id, isNot(p2.clips.first.id));
    expect(t.toJson().toString(), before);
  });

  test('cover crop fills the frame without stretching', () {
    final wide = TemplateEngine.coverCrop(1920, 1080, ProjectFrame.portrait);
    expect(wide.left + wide.right, closeTo(1 - (9 / 16) / (16 / 9), 1e-9));
    expect(wide.top + wide.bottom, 0);
    final tall = TemplateEngine.coverCrop(1000, 2400, ProjectFrame.portrait);
    expect(tall.top + tall.bottom, closeTo(1 - (1000 / 2400) / (9 / 16), 1e-9));
    final exact = TemplateEngine.coverCrop(1080, 1920, ProjectFrame.portrait);
    expect(exact.left + exact.right + exact.top + exact.bottom, 0);
    final focusRight = TemplateEngine.coverCrop(
      1920,
      1080,
      ProjectFrame.portrait,
      focus: 1,
    );
    expect(focusRight.left, greaterThan(focusRight.right));
    for (final f in [-1.0, 0.0, 1.0]) {
      for (final size in [
        [4000, 1000],
        [500, 3000],
        [1920, 1080],
      ]) {
        final c = TemplateEngine.coverCrop(
          size[0],
          size[1],
          ProjectFrame.portrait,
          focus: f,
        );
        for (final v in [c.left, c.right, c.top, c.bottom]) {
          expect(v, inInclusiveRange(0, .45));
        }
      }
    }
  });

  test('short media, photos and bad slots are handled, not crashed on', () {
    final t = templateCatalog.firstWhere((t) => t.id == 'photo-dump');
    final short = TemplateEngine.distribute([
      video('s', ms: 1500),
    ], t.slotCount);
    TemplateEngine.instantiate(t, short).validate();
    final photos = TemplateEngine.distribute([photo('p')], t.slotCount);
    final p = TemplateEngine.instantiate(t, photos);
    expect(p.clips.first.sourceInMs, 0);
    expect(
      () => TemplateEngine.instantiate(t, short.take(3).toList()),
      throwsA(isA<TemplateException>()),
    );
    final audio = MediaAsset(
      id: 'au',
      name: 'a.mp3',
      path: '/x/a.mp3',
      durationMs: 5000,
      width: 0,
      height: 0,
      kind: MediaKind.audio,
    );
    expect(
      () => TemplateEngine.instantiate(
        t,
        TemplateEngine.distribute([audio], t.slotCount),
      ),
      throwsA(isA<TemplateException>()),
    );
    expect(TemplateEngine.distribute(const [], 5), isEmpty);
  });

  test('titles stay inside their clips and motion matches the slot', () {
    final t = templateCatalog.firstWhere((t) => t.id == '7-days-in-my-life');
    final p = TemplateEngine.instantiate(
      t,
      TemplateEngine.distribute([video('a')], t.slotCount),
    );
    for (final c in p.clips) {
      expect(c.title, isNotNull);
      expect(c.title!.sourceInMs, greaterThanOrEqualTo(c.sourceInMs));
      expect(c.title!.sourceOutMs, lessThanOrEqualTo(c.sourceOutMs));
      expect(c.transform.motion, isNotNull);
    }
    expect(p.clips.first.title!.text, 'DAY 1');
  });
}
