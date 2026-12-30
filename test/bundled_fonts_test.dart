import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piko/media/bundled_fonts.dart';
import 'package:piko/media/font_import.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'every bundled font is a valid TrueType file with a unique id',
    () async {
      expect(bundledFonts.map((f) => f.id).toSet().length, bundledFonts.length);
      for (final f in bundledFonts) {
        final data = await rootBundle.load(f.asset);
        final bytes = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        expect(validateFontBytes(bytes), isNull, reason: f.label);
      }
    },
  );

  test('an installed font path maps back to its bundled font', () {
    final f = bundledFonts.first;
    expect(
      bundledFontFor('/data/user/0/app/files/fonts/bundled-${f.id}.ttf'),
      f,
    );
    expect(bundledFontFor('/data/user/0/app/files/fonts/123.ttf'), isNull);
    expect(bundledFontFor(null), isNull);
  });
}
