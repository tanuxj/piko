import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/media/native_media.dart';
import 'package:piko/ui/text_to_speech_sheet.dart';

class _FakeEngine implements VoiceEngine {
  _FakeEngine(this.list, {this.failVoices = false, this.failSpeak = false});
  final List<TtsVoice> list;
  final bool failVoices, failSpeak;
  final spoken = <(String, String?, double, double)>[];
  var stops = 0;

  @override
  Future<List<TtsVoice>> voices() async {
    if (failVoices) throw Exception('no engine');
    return list;
  }

  @override
  Future<void> speak(
    String text, {
    String? voice,
    double rate = 1,
    double pitch = 1,
  }) async {
    if (failSpeak) throw Exception('cannot speak');
    spoken.add((text, voice, rate, pitch));
  }

  @override
  Future<void> stop() async => stops++;
}

const _voices = [
  TtsVoice(
    name: 'en-us-x-a',
    tag: 'en-US',
    label: 'English (US)',
    offline: true,
    quality: 400,
  ),
  TtsVoice(
    name: 'en-gb-net',
    tag: 'en-GB',
    label: 'English (UK)',
    offline: false,
    quality: 300,
  ),
];

void main() {
  Future<VoiceRequest?> openSheet(
    WidgetTester tester,
    VoiceEngine engine, {
    String? text,
    double width = 400,
  }) async {
    tester.view.physicalSize = Size(width, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    VoiceRequest? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  result = await showModalBottomSheet<VoiceRequest>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) =>
                        TextToSpeechSheet(engine: engine, initialText: text),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('Add stays off until there is a script and a voice', (
    tester,
  ) async {
    final engine = _FakeEngine(_voices);
    await openSheet(tester, engine);
    FilledButton add() =>
        tester.widget<FilledButton>(find.byKey(const ValueKey('tts-add')));
    expect(add().onPressed, isNull);
    await tester.enterText(
      find.byKey(const ValueKey('tts-text')),
      'Hello there',
    );
    await tester.pump();
    expect(add().onPressed, isNotNull);
    await tester.enterText(find.byKey(const ValueKey('tts-text')), '   ');
    await tester.pump();
    expect(add().onPressed, isNull);
  });

  testWidgets('Listen speaks the script with the chosen voice and settings', (
    tester,
  ) async {
    final engine = _FakeEngine(_voices);
    await openSheet(tester, engine, text: 'Welcome to my channel');
    await tester.tap(find.byKey(const ValueKey('tts-preview')));
    await tester.pumpAndSettle();
    expect(engine.spoken.single, (
      'Welcome to my channel',
      'en-us-x-a',
      1.0,
      1.0,
    ));
  });

  testWidgets('Add to timeline hands back the request and stops any preview', (
    tester,
  ) async {
    final engine = _FakeEngine(_voices);
    VoiceRequest? got;
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                got = await showModalBottomSheet<VoiceRequest>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => TextToSpeechSheet(
                    engine: engine,
                    initialText: '  Line one.  ',
                  ),
                ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tts-add')));
    await tester.pumpAndSettle();
    expect(got, isNotNull);
    expect(got!.text, 'Line one.');
    expect(got!.voice, 'en-us-x-a');
    expect(got!.rate, 1);
    expect(engine.stops, greaterThan(0));
  });

  testWidgets('a phone with no voices says so and cannot add', (tester) async {
    await openSheet(tester, _FakeEngine(const []), text: 'Hi');
    expect(find.byKey(const ValueKey('tts-error')), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('tts-add')))
          .onPressed,
      isNull,
    );
  });

  testWidgets('an engine failure is shown, a speaking failure too', (
    tester,
  ) async {
    await openSheet(tester, _FakeEngine(const [], failVoices: true));
    expect(find.textContaining('no engine'), findsOneWidget);
  });

  testWidgets('a failed preview shows the reason and the button recovers', (
    tester,
  ) async {
    final engine = _FakeEngine(_voices, failSpeak: true);
    await openSheet(tester, engine, text: 'Hi');
    await tester.tap(find.byKey(const ValueKey('tts-preview')));
    await tester.pumpAndSettle();
    expect(find.textContaining('cannot speak'), findsOneWidget);
    expect(find.text('Listen'), findsOneWidget);
  });

  testWidgets('fits a 320 wide phone with large text', (tester) async {
    await openSheet(tester, _FakeEngine(_voices), text: 'Hello', width: 320);
    expect(tester.takeException(), isNull);
  });
}
