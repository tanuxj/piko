import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:piko/domain/title_templates.dart';
import 'package:piko/media/font_import.dart';
import 'package:piko/domain/project.dart';

TitleLook look(
  String animIn, {
  String animOut = 'none',
  int inMs = 500,
  int outMs = 400,
}) => TitleLook(
  animIn: TitleAnimation.values.byName(animIn),
  animOut: TitleAnimation.values.byName(animOut),
  easing: TitleEasing.linear,
  animInMs: inMs,
  animOutMs: outMs,
);

void main() {
  test('poses match the native implementation at fixed times', () {
    expect(TitlePose.at(look('fade'), 0, 2000).alpha, 0);
    expect(TitlePose.at(look('fade'), 250, 2000).alpha, closeTo(.5, 1e-9));
    expect(TitlePose.at(look('fade'), 1000, 2000).alpha, 1);
    expect(TitlePose.at(look('slideUp'), 0, 2000).dy, closeTo(.12, 1e-9));
    final out = look('none', animOut: 'fade');
    expect(TitlePose.at(out, 1800, 2000).alpha, closeTo(.5, 1e-9));
    expect(TitlePose.at(out, 2000, 2000).alpha, 0);
    expect(
      TitlePose.at(look('typewriter'), 250, 2000).reveal,
      closeTo(.5, 1e-9),
    );
    expect(
      TitlePose.at(look('tracking'), 0, 2000).tracking,
      closeTo(.35, 1e-9),
    );
    expect(TitleEasing.easeIn.apply(.5), closeTo(.125, 1e-9));
    expect(TitleEasing.easeOut.apply(.5), closeTo(.875, 1e-9));
    for (final e in TitleEasing.values) {
      expect(e.apply(0), closeTo(0, 1e-9), reason: e.name);
      expect(e.apply(1), closeTo(1, 1e-3), reason: e.name);
    }
    expect(TitleEasing.overshoot.apply(.8), greaterThan(1));
    expect(TitlePose.shown(0, 13), 0);
    expect(TitlePose.shown(.01, 13), 1);
    expect(TitlePose.shown(1, 13), 13);
  });

  test('short titles stay within 0..1 alpha even with long animations', () {
    final l = look('fade', animOut: 'fade', inMs: 3000, outMs: 3000);
    for (var t = 0; t < 1000; t += 50) {
      expect(TitlePose.at(l, t, 1000).alpha, inInclusiveRange(0, 1));
    }
  });

  test('looks validate, round-trip and tolerate old projects', () {
    const custom = TitleLook(
      font: TitleFont.serif,
      weight: 800,
      letterSpacing: .1,
      lineSpacing: 1.3,
      colorArgb: 0xFFAA3300,
      strokeWidth: 3,
      shadow: .5,
      animIn: TitleAnimation.kinetic,
      animOut: TitleAnimation.fade,
    );
    custom.validate();
    expect(TitleLook.fromJson(custom.toJson()).toJson(), custom.toJson());
    expect(TitleLook.fromJson(null).isDefault, isTrue);
    expect(TitleLook.fromJson({'font': 'unknown'}).font, TitleFont.sans);
    for (final bad in [
      const TitleLook(weight: 450),
      const TitleLook(letterSpacing: 2),
      const TitleLook(lineSpacing: .2),
      const TitleLook(strokeWidth: 50),
      const TitleLook(animInMs: 99999),
      const TitleLook(shadow: 2),
    ]) {
      expect(bad.validate, throwsFormatException);
    }
    final title = ClipTitle(
      text: 'Hi',
      sourceInMs: 0,
      sourceOutMs: 1000,
      look: custom,
    );
    expect(ClipTitle.fromJson(title.toJson()).look.toJson(), custom.toJson());
    final old = title.toJson()..remove('look');
    expect(ClipTitle.fromJson(old).look.isDefault, isTrue);
  });

  test(
    'finishing fields round-trip, validate and stay out of old projects',
    () {
      const rich = TitleLook(
        gradientArgb: 0xFFB8741A,
        gradientAngle: 45,
        stroke2Width: 4,
        stroke2Argb: 0xFF00FF00,
        glow: .8,
        glowArgb: 0xFFFF3DCB,
        boxArgb: 0xCC101820,
        fontFile: '/data/fonts/1.ttf',
        fontName: 'Test',
      );
      rich.validate();
      expect(TitleLook.fromJson(rich.toJson()).toJson(), rich.toJson());
      expect(rich.hasFinish, isTrue);
      expect(const TitleLook().toJson().keys, isNot(contains('gradientArgb')));
      expect(const TitleLook().toJson().keys, isNot(contains('fontFile')));
      for (final bad in [
        const TitleLook(fontFile: '/x/evil.exe'),
        const TitleLook(gradientAngle: 500),
        const TitleLook(glow: 3),
        const TitleLook(stroke2Width: 40),
        const TitleLook(boxArgb: -1),
      ]) {
        expect(bad.validate, throwsFormatException);
      }
      expect(rich.copyWith(clearGradient: true).gradientArgb, isNull);
      expect(rich.copyWith(clearFontFile: true).fontName, isNull);
    },
  );

  test(
    'every title template is valid and keeps the words and an imported font',
    () {
      expect(
        titleTemplates.map((t) => t.id).toSet().length,
        titleTemplates.length,
      );
      const base = ClipTitle(
        text: 'Hello',
        sourceInMs: 0,
        sourceOutMs: 2000,
        x: .2,
        y: -.3,
        look: TitleLook(fontFile: '/data/fonts/1.ttf', fontName: 'Mine'),
      );
      for (final t in titleTemplates) {
        final out = t.applyTo(base);
        out.validate(5000);
        expect(
          (out.text, out.sourceInMs, out.sourceOutMs, out.x, out.y),
          ('Hello', 0, 2000, .2, -.3),
          reason: t.id,
        );
        expect(out.look.fontFile, '/data/fonts/1.ttf', reason: t.id);
      }
      final plain = titleTemplates.first.applyTo(
        const ClipTitle(text: 'A', sourceInMs: 0, sourceOutMs: 1000),
      );
      expect(plain.look.fontFile, isNull);
    },
  );

  test('font files are recognised by their header', () {
    Uint8List font(List<int> head) => Uint8List(2048)..setAll(0, head);
    expect(validateFontBytes(font([0, 1, 0, 0])), isNull);
    expect(validateFontBytes(font('OTTO'.codeUnits)), isNull);
    expect(validateFontBytes(font('ttcf'.codeUnits)), contains('collections'));
    expect(validateFontBytes(font('wOFF'.codeUnits)), contains('Web fonts'));
    expect(
      validateFontBytes(font('MZ\x90\x00'.codeUnits)),
      contains('does not look'),
    );
    expect(validateFontBytes(Uint8List(10)), contains('too small'));
    expect(
      fontDisplayName('/a/b/Playfair-Display_Bold.ttf'),
      'Playfair Display Bold',
    );
  });
}
