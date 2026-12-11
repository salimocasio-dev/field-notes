// The shell's parts that need no screen: the addresses, the address switches, the cache rules, the scripted
// recogniser, the voice test's file.
import 'package:app/src/addresses.dart';
import 'package:app/src/content.dart';
import 'package:app/src/modules.dart';
import 'package:app/src/scripted_speech.dart';
import 'package:app/src/switches.dart';
import 'package:app/src/voice_test_data.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_speaking/feature_speaking.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

void main() {
  group('addresses', () {
    const routes = <AppRoute>[
      TabRoute('library'),
      TabRoute('words'),
      TabRoute('speak'),
      TabRoute('me'),
      ReviewRoute(),
      ReviewRoute(practice: true),
      LevelCheckRoute(),
      StageExamRoute(CheckLevel.a1),
      BookRoute('el-bizcocho'),
      CallRoute('casa'),
      CallRoute('casa', callId: 'casa_agua'),
      CallRoute('casa', callId: 'casa-2'),
      VoiceTestRoute(),
      LanguagesRoute(),
      PlansRoute(),
      ImportRoute(),
      AddWordRoute(),
      VideoRoute('dQw4w9WgXcQ'),
      VideoRoute(
        'dQw4w9WgXcQ',
        playlistId: 'PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U',
      ),
      VideosRoute(),
      PlaylistRoute('PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U'),
    ];
    test(
      'each route has one address, and the address gives the route back',
      () {
        final seen = <String>{};
        for (final r in routes) {
          final a = addressOf(r);
          expect(seen.add(a), isTrue, reason: a);
          expect(routeOf(Uri.parse(a)), r, reason: a);
        }
        expect(addressOf(const CallRoute('casa')), '/llamada/casa');
        expect(
          addressOf(const CallRoute('casa', callId: 'casa_agua')),
          '/llamada/casa?call=casa_agua',
        );
        expect(
          addressOf(const CallRoute('casa', callId: 'casa-2')),
          '/llamada/casa?call=casa-2',
        );
        expect(addressOf(const VoiceTestRoute()), '/prueba-voz');
        expect(addressOf(const LanguagesRoute()), '/idiomas');
        expect(addressOf(const PlansRoute()), '/planes');
        expect(addressOf(const ImportRoute()), '/importar');
        expect(addressOf(const AddWordRoute()), '/agregar');
        expect(addressOf(const VideosRoute()), '/videos');
        expect(
          addressOf(const VideoRoute('dQw4w9WgXcQ')),
          '/video/dQw4w9WgXcQ',
        );
        expect(
          addressOf(
            const VideoRoute(
              'dQw4w9WgXcQ',
              playlistId: 'PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U',
            ),
          ),
          '/video/dQw4w9WgXcQ?list=PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U',
        );
      },
    );
    test('the old story and place addresses open the Town', () {
      for (final a in [
        '/cuento/la-lluvia',
        '/cuento/la-lluvia?oir=1',
        '/lugar/casa',
      ]) {
        expect(routeOf(Uri.parse(a)), isNull, reason: a);
      }
      expect(addressOf(const StoryRoute('x')), townPath);
      expect(addressOf(const StoryRoute('x', listen: true)), townPath);
      expect(addressOf(const PlaceRoute('x')), townPath);
      expect(addressPatterns, isNot(contains('/cuento/:id')));
      expect(addressPatterns, isNot(contains('/lugar/:id')));
    });
    test('the centre tab is home, by either name', () {
      expect(addressOf(const TabRoute('map')), '/town');
      expect(addressOf(homeRoute), '/town');
      expect(routeOf(Uri.parse('/tab/map')), homeRoute);
      expect(routeOf(Uri.parse('/town')), homeRoute);
    });
    test('unrelated query parameters on /llamada/<placeId> are ignored', () {
      expect(
        routeOf(Uri.parse('/llamada/casa?other=1')),
        const CallRoute('casa'),
      );
      expect(
        routeOf(Uri.parse('/llamada/casa?call=casa_agua&other=1')),
        const CallRoute('casa', callId: 'casa_agua'),
      );
    });
    test('unrelated query parameters on /video/<videoId> are ignored', () {
      expect(
        routeOf(Uri.parse('/video/dQw4w9WgXcQ?t=30')),
        const VideoRoute('dQw4w9WgXcQ'),
      );
      expect(
        routeOf(
          Uri.parse(
            '/video/dQw4w9WgXcQ?list=PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U&index=2',
          ),
        ),
        const VideoRoute(
          'dQw4w9WgXcQ',
          playlistId: 'PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U',
        ),
      );
    });
    test('addressOf encodes special characters in callId safely', () {
      final encoded = addressOf(const CallRoute('casa', callId: 'bad&other=1'));
      expect(encoded, '/llamada/casa?call=bad%26other%3D1');
      expect(routeOf(Uri.parse(encoded)), isNull);
    });
    test('anything else names no route', () {
      for (final a in [
        '/',
        '',
        '/tab',
        '/tab/mapa',
        '/cuento',
        '/cuento/La-Lluvia',
        '/cuento/a/b',
        '/repaso/x',
        '/x',
        '/llamada/casa?call=',
        '/llamada/casa?call',
        '/llamada/casa?call=Casa_Agua',
        '/llamada/casa?call=_casa',
        '/llamada/casa?call=-casa',
        '/llamada/casa?call=casa/agua',
        '/llamada/casa?call=casa%20agua',
        '/llamada/casa?call=casa.agua',
        '/llamada/casa?call=a&call=b',
        '/llamada/Casa?call=casa_agua',
        '/video/short',
        '/video/dQw4w9WgXcQ/x',
        '/video/dQw4w9WgXcQ?list=',
        '/video/dQw4w9WgXcQ?list=PLshort',
        '/video/dQw4w9WgXcQ?list=PL%20bad%20list%20id',
        '/video/dQw4w9WgXcQ?list=PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U&list=PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U',
        '/videos/x',
      ]) {
        expect(routeOf(Uri.parse(a)), isNull, reason: a);
      }
    });
  });

  group('the address switches', () {
    test('none: nothing on', () {
      final s = AppSwitches.fromQuery(const {});
      expect(
        (s.callStub, s.stubClock, s.micStub, s.micOff),
        (false, 1, null, false),
      );
      expect(s.stubOptions, isEmpty);
    });
    test('as the old pages read them', () {
      final s = AppSwitches.fromQuery(const {
        'callstub': '1',
        'stub': 'manual,nofin',
        'clock': '20',
        'mic': 'stub:hola abuela/ola abuela|none|error:not-allowed',
      });
      expect(s.callStub, isTrue);
      expect(s.stubOptions, {'manual', 'nofin'});
      expect(s.stubClock, 20);
      expect(s.micStub, [
        'hola abuela/ola abuela',
        'none',
        'error:not-allowed',
      ]);
      expect(AppSwitches.fromQuery(const {'mic': 'off'}).micOff, isTrue);
      expect(AppSwitches.fromQuery(const {'callstub': '2'}).callStub, isFalse);
      expect(AppSwitches.fromQuery(const {'clock': 'x'}).stubClock, 1);
      expect(AppSwitches.fromQuery(const {'clock': '0'}).stubClock, 1);
    });
    test('N6: gates stub switches off when COQUI_BUILD != dev unless COQUI_TEST_SWITCHES=true', () {
      expect(testSwitchesAllowed(build: 'dev', forceEnabled: false), isTrue);
      expect(testSwitchesAllowed(build: '42', forceEnabled: false), isFalse);
      expect(testSwitchesAllowed(build: '42', forceEnabled: true), isTrue);

      final prod = AppSwitches.fromQuery(const {
        'callstub': '1',
        'stub': 'manual,nofin',
        'clock': '20',
        'mic': 'stub:hola|none',
      }, allowTestSwitches: false);
      expect(prod.callStub, isFalse);
      expect(prod.stubOptions, isEmpty);
      expect(prod.stubClock, 1);
      expect(prod.micStub, isNull);
      expect(prod.micOff, isFalse);

      final prodMicOff = AppSwitches.fromQuery(const {
        'mic': 'off',
      }, allowTestSwitches: false);
      expect(prodMicOff.micOff, isFalse);
    });
  });

  group('the content base and the cache rules', () {
    test(
      '../historia/ from the app, on the live site and on a local server',
      () {
        expect(
          contentBaseOf(
            Uri.parse('https://salimocasio-dev.github.io/field-notes/app/'),
          ).toString(),
          'https://salimocasio-dev.github.io/field-notes/historia/',
        );
        expect(
          contentBaseOf(Uri.parse('http://127.0.0.1:8123/field-notes/app/'))
              .toString(),
          'http://127.0.0.1:8123/field-notes/historia/',
        );
      },
    );
    test(
      'the split content tree is content/, beside historia/, never cached',
      () async {
        final app = Uri.parse(
          'https://salimocasio-dev.github.io/field-notes/app/',
        );
        final base = splitContentBaseOf(app);
        expect(
          base.toString(),
          'https://salimocasio-dev.github.io/field-notes/content/',
        );
        final asked = <String>[];
        final fetch = splitContentFetch(base, (url, {required noStore}) async {
          asked.add('$url${noStore ? ' no-store' : ''}');
          return '{}';
        });
        await fetch('games/x.json');
        await fetch('lines/es/words.json');
        expect(asked, [
          'https://salimocasio-dev.github.io/field-notes/content/games/x.json no-store',
          'https://salimocasio-dev.github.io/field-notes/content/lines/es/words.json no-store',
        ]);
      },
    );

    test('each file as the old pages ask for it', () {
      final base = Uri.parse('http://h/field-notes/historia/');
      String ask(String p) {
        final r = contentRequest(base, p);
        return '${r.url}${r.noStore ? ' no-store' : ''}';
      }

      expect(
        ask('audio/ready.json'),
        'http://h/field-notes/historia/audio/ready.json no-store',
      );
      expect(
        ask('audio/marcas.json'),
        'http://h/field-notes/historia/audio/marcas.json no-store',
      );
      expect(
        ask('datos/curso.json'),
        'http://h/field-notes/historia/datos/curso.json no-store',
      );
      expect(
        ask('cuentos/la-lluvia.json'),
        'http://h/field-notes/historia/cuentos/la-lluvia.json no-store',
      );
      expect(
        ask('libros/la-lluvia.json'),
        'http://h/field-notes/historia/libros/la-lluvia.json?v=39',
      );
      expect(
        bookImageUrl(base, 'img/la-lluvia-1.png'),
        'http://h/field-notes/historia/libros/img/la-lluvia-1.png?v=39',
      );
      // a clip: the catalog's url, resolved by the clip player against the base
      expect(
        base.resolve('audio/esta_casa.mp3?v=7').toString(),
        'http://h/field-notes/historia/audio/esta_casa.mp3?v=7',
      );
    });
  });

  testWidgets(
    'the scripted recogniser keeps the old stub\'s results and pace',
    (tester) async {
      final l = ScriptedSpeechListener([
        'hola abuela/ola abuela',
        'none',
        'error:not-allowed',
        '',
      ]);
      final got = <String>[];
      for (var i = 0; i < 5; i++) {
        final t = l.listen(locale: 'es-US', limit: const Duration(seconds: 6));
        var ended = false;
        t.speechEnd.then((_) => ended = true);
        t.result.then(
          (r) => got.add(
            '${r.alternatives.join('/')}|${r.error}|${r.msToSound}|$ended',
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(got, hasLength(i), reason: 'nothing before 100 ms');
        await tester.pump(const Duration(seconds: 1));
      }
      expect(got, [
        'hola abuela/ola abuela|null|120|true',
        '|no-speech|null|true',
        '|not-allowed|null|true',
        '|no-speech|null|true',
        '|no-speech|null|true',
      ]);
      final c = l.listen(locale: 'es-US', limit: const Duration(seconds: 6));
      String? err;
      c.result.then((r) => err = r.error);
      c.cancel();
      await tester.pump();
      expect(err, 'aborted');
      expect(
        await ScriptedSpeechListener(const [], off: true).available(),
        isFalse,
      );
      expect(await ScriptedSpeechListener(const []).available(), isTrue);
    },
  );

  test(
    'the voice test\'s file: twelve lines and the seven words around them',
    () {
      final v = VoiceTestData.parse(repoFile('historia/datos/prueba-voz.json'));
      expect(v.lines, hasLength(12));
      expect(v.lines.first.text, 'Hola, abuela');
      expect(
        [for (final t in v.lines.first.targets) t.word],
        ['hola', 'abuela'],
      );
      expect(v.lines[9].hint, 'tu nombre');
      expect(v.lines.last.targets.last.forms, ['tres', '3']);
      expect(v.labels.keys, VoiceTestData.labelNames);
      expect(v.labels['listening'], 'Escuchando…');
      expect(() => VoiceTestData.parse('{"lines": []}'), throwsFormatException);
    },
  );
  test('the voice test\'s content is the file, line for line, and the module has it only when the file was read', () {
    final file = VoiceTestData.parse(
      repoFile('historia/datos/prueba-voz.json'),
    );
    final content = voiceTestContent(file);
    expect(content.lines, hasLength(file.lines.length));
    for (var i = 0; i < file.lines.length; i++) {
      final a = file.lines[i], b = content.lines[i];
      expect(b.text, a.text, reason: 'line $i');
      expect(b.hint, a.hint, reason: 'line $i');
      expect(
        [for (final t in b.targets) (t.word, t.forms)],
        [for (final t in a.targets) (t.word, t.forms)],
        reason: 'line $i',
      );
    }
    expect({
      'listening': content.labels.listening,
      'processing': content.labels.processing,
      'unavailable': content.labels.unavailable,
      'again': content.labels.again,
      'mic': content.labels.mic,
      'next': content.labels.next,
      'progress': content.labels.progress,
    }, file.labels);
    expect(
      (speakingModule(voiceTest: file) as SpeakingModule).voiceTest,
      isNotNull,
    );
    expect((speakingModule() as SpeakingModule).voiceTest, isNull);
    expect((speakingModule() as SpeakingModule).shortCallsEnabled, isTrue);
  });

  group('module wiring', () {
    test(
      'coquiModules lists the seven modules and enables shortCallsEnabled',
      () {
        final modules = coquiModules(
          bookImageUrl: (path) => 'https://example.com/$path',
        );
        expect(modules, hasLength(7));
        expect(
          modules.whereType<SpeakingModule>().single.shortCallsEnabled,
          isTrue,
        );
      },
    );
  });
}
