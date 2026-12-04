// The Town as home: the first run, the six parts and the three ways back from them, the browser's history, the
// language menu, failures, narrow phones and the Town's clip base.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app/src/app.dart';
import 'package:app/src/content.dart';
import 'package:app/src/scoped_clip_player.dart';
import 'package:app/src/shell.dart';
import 'package:app/src/town_runtime.dart';
import 'package:app/src/wording.dart';
import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'support/browser_history.dart';
import 'support/harness.dart';
import 'support/held_speech.dart';

const _creator = ValueKey<String>('town_character_creator_screen');
const _creatorConfirm = ValueKey<String>('town_character_creator_confirm');
const _creatorBack = ValueKey<String>('town_character_creator_back');
const _room = ValueKey<String>('town_home_entry_screen');
const _roomReview = ValueKey<String>('town_a1_due_review_button');
const _roomMic = ValueKey<String>('town_room_mic_button');

/// A Spanish save whose welcome is done and with one word of the Town (`item_chair`) due to be said.
Map<String, String> _chairToSay() {
  // one try on record: the word is open for speaking
  Map<String, Object?> skill({required int etapa, required int due}) => {
    'etapa': etapa,
    'paso': 1,
    'seguidas': 0,
    'fallos': 0,
    'gap': 1,
    'due': due,
    'aciertos': <int>[],
    'ultima': 0,
    'aparcada': 0,
    'marca': 0,
    'n': 1,
    'bien': 1,
  };
  return {
    PalabrasStore.sharedStorageKey: jsonEncode({'v': 1, 'idioma': 'es'}),
    PalabrasStore.storageKeyFor('es'): jsonEncode({
      'palabras': {
        'item_chair': {
          'w': 'item_chair',
          'primera': seedNow - 86400000,
          'oida': 3,
          'ear': skill(etapa: 3, due: seedNow + 86400000),
          'mouth': skill(etapa: 1, due: seedNow - 2000),
        },
      },
      'dias': <String, Object?>{},
      'cuentos': <String, Object?>{},
      'ajustes': {'min': 30, 'todo': 0, 'bienvenida': 1, 'habla': 1},
      'minutos': 0,
      'v': 1,
    }),
  };
}

const _tabParts = ['library', 'words', 'speak', 'me'];
const _parts = ['library', 'words', 'review', 'speak', 'videos', 'me'];

/// The app's address now.
String _address(WidgetTester tester) =>
    GoRouter.of(tester.element(find.byType(Stack, skipOffstage: false).last))
        .routeInformationProvider
        .value
        .uri
        .toString();

String _languageOf(TestApp app) =>
    (jsonDecode(app.sharedStored!) as Map<String, dynamic>)['idioma'] as String;

bool _on(Finder finder) => finder.evaluate().isNotEmpty;

Future<void> _townReady(TestApp app) async {
  await app.until(() => _on(find.byKey(TownHostKeys.screen)), what: 'the Town');
  await app.settle(rounds: 5);
}

Future<void> _open(
  TestApp app, {
  String? stored,
  Map<String, String>? initialStorage,
  String? location,
  Size size = const Size(412, 915),
}) async {
  await app.open(
    stored: stored,
    initialStorage: initialStorage,
    location: location,
    legacyShell: false,
    size: size,
  );
  await app.settle(rounds: 5);
}

Future<void> _tapShown(TestApp app, Finder finder) async {
  await app.tester.ensureVisible(finder);
  await app.tester.pump();
  await app.tap(finder);
  await app.settle(rounds: 5);
}

Future<void> _makeCharacter(TestApp app) async {
  await _tapShown(app, find.byKey(_creatorConfirm));
  await app.until(() => _on(find.byKey(_room)), what: 'the room');
}

/// Whether the part [id] shows.
Finder _partShown(String id) => switch (id) {
  'review' => findShellRoute(const ReviewRoute()),
  'videos' => findShellRoute(const VideosRoute()),
  _ => findShellTab(id),
};

Future<void> _openPart(TestApp app, String id) async {
  await app.tap(find.byKey(TownHostKeys.part(id)));
  await app.until(() => _on(_partShown(id)), what: 'the part $id');
  await app.settle(rounds: 5);
}

Future<void> _land(TestApp app) async {
  await app.settle(rounds: 10);
  await app.advance(1000);
  await app.settle(rounds: 5);
}

Future<void> _chooseLanguage(TestApp app, String code) async {
  await app.tap(find.byKey(TownHostKeys.languageButton));
  await app.settle(rounds: 5);
  await app.tap(find.byKey(TownHostKeys.languageOption(code)));
  await app.settle(rounds: 5);
  await _townReady(app);
}

Future<void> _drop(TestApp app) async {
  await app.tester.pumpWidget(const SizedBox.shrink());
  await app.tester.pump();
}

/// Records the platform channel's `SystemNavigator.pop` calls.
List<String> _systemPops(WidgetTester tester) {
  final pops = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'SystemNavigator.pop') pops.add(call.method);
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return pops;
}

void _expectNoOldPills() {
  for (final word in ['Classic', 'Bench']) {
    expect(
      find.textContaining(word, skipOffstage: false),
      findsNothing,
      reason: word,
    );
  }
}

String _townFile(String path) => repoFile('content/town/$path');

void main() {
  testWidgets(
    'a first launch is the welcome over the Town, then the creator, then the room, with nothing of historia/ fetched',
    (tester) async {
      final app = TestApp(tester);
      await _open(app);
      await _townReady(app);

      expect(find.byKey(const ValueKey('welcome-step-0')), findsOneWidget);
      expect(find.byKey(_creator), findsOneWidget);
      expect(find.byKey(TownHostKeys.bar), findsOneWidget);
      _expectNoOldPills();

      await app.tap(find.byKey(const Key('welcome-next-button')));
      await app.tap(find.byKey(const Key('welcome-next-button')));
      await app.tap(find.byKey(const Key('welcome-new-button')));
      await app.advance(1000);
      expect(
        find.byKey(const Key('welcome-new-button')).hitTestable(),
        findsNothing,
      );

      await _makeCharacter(app);
      expect(find.byKey(_room), findsOneWidget);
      expect(app.fetched, isEmpty);
      expect(find.byType(NocheTabBar), findsNothing);
      _expectNoOldPills();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'each part opens from the Town bar and comes back by the phone, the browser and the centre disc, the Town unchanged',
    (tester) async {
      final app = TestApp(tester);
      final history = FakeBrowserHistory(tester);
      app.historyBack = history.back;
      await _open(app, stored: seed('curso'));
      await _townReady(app);
      await _makeCharacter(app);
      expect(history.stack, ['/town']);
      expect(app.fetched, isEmpty);

      final room = tester.element(find.byKey(_room));
      final packFetches = app.townFetched
          .where((p) => p == 'es/manifest.json')
          .length;

      void expectTown(String reason) {
        expect(find.byKey(TownHostKeys.bar), findsOneWidget, reason: reason);
        expect(history.stack, ['/town'], reason: reason);
        expect(tester.element(find.byKey(_room)), same(room), reason: reason);
        expect(find.byType(NocheTabBar), findsNothing, reason: reason);
        expect(tester.takeException(), isNull, reason: reason);
      }

      for (final id in _parts) {
        await _openPart(app, id);
        expect(history.stack, hasLength(2), reason: id);
        expect(find.byKey(TownHostKeys.bar), findsNothing, reason: id);

        // the phone's back
        expect(await tester.binding.handlePopRoute(), isTrue, reason: id);
        await _land(app);
        expectTown('$id, the phone\'s back');

        // the browser's back
        await _openPart(app, id);
        history.back();
        await _land(app);
        expectTown('$id, the browser\'s back');

        // the centre disc, which the tabs show
        if (_tabParts.contains(id)) {
          await _openPart(app, id);
          final disc = find.byKey(NocheTabBar.itemKey(NocheTabs.map));
          expect(
            tester
                .widget<NocheTabBar>(find.byType(NocheTabBar))
                .tabNames[NocheTabs.map],
            'Pueblo',
          );
          await app.tap(disc);
          await _land(app);
          expectTown('$id, the centre disc');
        }
      }
      expect(app.haptics.ticks, greaterThanOrEqualTo(_parts.length));
      expect(
        app.townFetched.where((p) => p == 'es/manifest.json').length,
        packFetches,
      );
    },
  );

  testWidgets(
    'a part opened after another is switched in place: back from the second is the Town',
    (tester) async {
      final app = TestApp(tester);
      final history = FakeBrowserHistory(tester);
      app.historyBack = history.back;
      await _open(app, stored: seed('curso'));
      await _townReady(app);
      await _makeCharacter(app);

      await _openPart(app, 'words');
      await app.openTab('me');
      await app.openTab('library');
      expect(history.stack, ['/town', '/tab/library']);
      history.back();
      await _land(app);
      expect(history.stack, ['/town']);
      expect(find.byKey(_room), findsOneWidget);
    },
  );

  testWidgets(
    'the history after a lesson: home from a lesson of a part, and a part from a lesson of the Town',
    (tester) async {
      final app = TestApp(tester);
      final history = FakeBrowserHistory(tester);
      app.historyBack = history.back;
      await _open(app, stored: seed('curso'));
      await _townReady(app);
      await _makeCharacter(app);

      // a lesson from a part opened from the Town, then home
      await _openPart(app, 'words');
      await app.go(const ReviewRoute());
      expect(history.stack, ['/town', '/tab/words', '/repaso']);
      app.services.nav.go(const TabRoute('map'));
      await _land(app);
      expect(history.stack, ['/town']);
      expect(find.byKey(_room), findsOneWidget);

      // a lesson from the Town, left for Palabras
      await _openPart(app, 'review');
      expect(history.stack, ['/town', '/repaso']);
      app.services.nav.go(const TabRoute('words'));
      await _land(app);
      expect(history.stack, ['/town', '/tab/words']);
      expect(findShellTab('words'), findsOneWidget);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await _land(app);
      expect(history.stack, ['/town']);
      expect(find.byKey(_room), findsOneWidget);
      expect(findShellRoute(const ReviewRoute()), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a sheet open on a part is closed by the browser\'s back to the Town, and the part opens again without it',
    (tester) async {
      final app = TestApp(tester);
      final history = FakeBrowserHistory(tester);
      app.historyBack = history.back;
      await _open(app, stored: seed('curso'));
      await _townReady(app);
      await _makeCharacter(app);
      final field = find.byType(TextField, skipOffstage: false);
      expect(field, findsNothing);

      await _openPart(app, 'words');
      await app.tap(find.text('+ Add a word or goal'));
      await app.advance(1000);
      await app.settle(rounds: 5);
      expect(field, findsOneWidget);
      expect(history.stack, ['/town', '/tab/words']);

      history.back();
      await _land(app);
      expect(history.stack, ['/town']);
      expect(field, findsNothing);
      expect(find.byKey(_room), findsOneWidget);
      expect(
        find.byKey(TownHostKeys.part('words')).hitTestable(),
        findsOneWidget,
      );
      // the app's own page is still there
      expect(find.byKey(TownHostKeys.bar), findsOneWidget);
      expect(tester.takeException(), isNull);

      await _openPart(app, 'words');
      expect(field, findsNothing);
      expect(find.text('+ Add a word or goal').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  // the room's own microphone, on its own review button: only the recogniser is
  // the test's, and it answers after he has left, cancelled or not
  testWidgets(
    'a listening started in a room ends when a part opens: nothing graded, nothing played, the mic ready again',
    (tester) async {
      final speech = HeldSpeech();
      final players = <FakeClipPlayer>[];
      final app = TestApp(tester)
        ..speechListener = speech
        ..townClipPlayer = (packCode, lookup) {
          players.add(FakeClipPlayer());
          return players.last;
        };
      await _open(app, initialStorage: _chairToSay());
      await _townReady(app);
      await _makeCharacter(app);

      NocheMicState micState() =>
          tester.widget<NocheMic>(find.byKey(_roomMic)).state;
      await _tapShown(app, find.byKey(_roomReview));
      await tester.ensureVisible(find.byKey(_roomMic));
      await app.tap(find.byKey(_roomMic));
      expect(speech.turns, hasLength(1));
      expect(micState(), NocheMicState.listening);

      final saved = app.storedFor('es');
      final played = players.single.played.length;
      await _openPart(app, 'words');
      expect(speech.turns.single.cancelled, 1);

      // the word he said arrives now, under Palabras
      speech.turns.single.heard(['silla']);
      await app.advance(2000);
      await app.settle(rounds: 5);
      expect(app.storedFor('es'), saved);
      expect(players.single.played, hasLength(played));

      expect(await tester.binding.handlePopRoute(), isTrue);
      await _land(app);
      await tester.ensureVisible(find.byKey(_roomMic));
      await app.settle(rounds: 5);
      expect(micState(), NocheMicState.ready);
      expect(app.storedFor('es'), saved);

      // and it listens again, graded as before
      await app.tap(find.byKey(_roomMic));
      expect(speech.turns, hasLength(2));
      speech.turns.last.heard(['silla']);
      await app.advance(1000);
      await app.settle(rounds: 5);
      expect(app.storedFor('es'), isNot(saved));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'the phone\'s back at the Town leaves the app with a part, or a failed one, kept behind it',
    (tester) async {
      final app = TestApp(tester);
      await _open(app, stored: seed('curso'));
      await _townReady(app);
      await _makeCharacter(app);
      await _openPart(app, 'words');
      expect(await tester.binding.handlePopRoute(), isTrue);
      await _land(app);
      expect(find.byType(AppShell, skipOffstage: false), findsOneWidget);
      expect(await tester.binding.handlePopRoute(), isFalse);
      await _drop(app);

      final offline = TestApp(tester)..offline = true;
      offline.townFetch = (path) async => _townFile(path);
      await _open(offline, stored: seed('curso'));
      await _townReady(offline);
      await _makeCharacter(offline);
      await offline.tap(find.byKey(TownHostKeys.part('library')));
      await offline.until(
        () => _on(find.byKey(LoadFailed.screenKey)),
        what: 'the failed course',
      );
      expect(await tester.binding.handlePopRoute(), isTrue);
      await _land(offline);
      expect(
        find.byKey(LoadFailed.screenKey, skipOffstage: false),
        findsOneWidget,
      );
      expect(await tester.binding.handlePopRoute(), isFalse);
    },
  );

  testWidgets(
    'a language changed on the Town after the parts failed to load: a part then opens in the new language',
    (tester) async {
      // only historia/ is unreachable: the Spanish parts fail, a Town pack loads
      final app = TestApp(tester)..offline = true;
      app.townFetch = (path) async => _townFile(path);
      await _open(app, stored: seed('curso'));
      await _townReady(app);

      await app.tap(find.byKey(TownHostKeys.part('library')));
      await app.until(
        () => _on(find.byKey(LoadFailed.screenKey)),
        what: 'the failed Spanish course',
      );
      await app.tap(find.byKey(LoadFailed.homeKey));
      await _land(app);

      await _chooseLanguage(app, 'fr');
      await _land(app);
      await _openPart(app, 'library');
      expect(find.byKey(LoadFailed.screenKey), findsNothing);
      expect(
        tester.widget<NocheTabBar>(find.byType(NocheTabBar)).languageCode,
        'fr',
      );
      expect(app.services.course.language.code, 'fr');
      expect(_languageOf(app), 'fr');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a lesson left behind is dropped when the Town shows, so nothing goes on under it',
    (tester) async {
      final app = TestApp(tester);
      final history = FakeBrowserHistory(tester);
      app.historyBack = history.back;
      await _open(app, stored: seed('curso'));
      await _townReady(app);
      await _makeCharacter(app);

      // a story is a page of the shell's own navigator: with the motion on it
      // would slide out, under a layer whose tickers are stopped
      await _openPart(app, 'words');
      await app.go(const StoryRoute('la-familia'));
      expect(findShellRoute(const StoryRoute('la-familia')), findsOneWidget);
      app.services.nav.go(const TabRoute('town'));
      await _land(app);
      expect(
        find.byKey(
          ShellKeys.route(const StoryRoute('la-familia')),
          skipOffstage: false,
        ),
        findsNothing,
      );
      expect(find.byKey(_room), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'on the first run nothing leaves the app by back; after the character is made the phone\'s back at the Town does',
    (tester) async {
      final app = TestApp(tester);
      await _open(app);
      await _townReady(app);
      final pops = _systemPops(tester);

      // under the welcome
      expect(await tester.binding.handlePopRoute(), isTrue);
      await app.tap(find.byKey(const Key('welcome-next-button')));
      await app.tap(find.byKey(const Key('welcome-next-button')));
      await app.tap(find.byKey(const Key('welcome-new-button')));
      await app.advance(1000);

      // on the creator, and by the creator's own back button if it shows one
      expect(await tester.binding.handlePopRoute(), isTrue);
      if (_on(find.byKey(_creatorBack))) {
        await _tapShown(app, find.byKey(_creatorBack));
      }
      expect(find.byKey(_creator), findsOneWidget);
      expect(pops, isEmpty);

      await _makeCharacter(app);
      expect(await tester.binding.handlePopRoute(), isFalse);
    },
  );

  testWidgets(
    'the welcome\'s "I understand some Spanish" opens the level check, and its X returns to the Town',
    (tester) async {
      final app = TestApp(tester);
      final history = FakeBrowserHistory(tester);
      app.historyBack = history.back;
      await _open(app);
      await _townReady(app);

      await app.tap(find.byKey(const Key('welcome-next-button')));
      await app.tap(find.byKey(const Key('welcome-next-button')));
      await app.tap(find.byKey(const Key('welcome-some-button')));
      await app.until(
        () => _on(findShellRoute(const LevelCheckRoute())),
        what: 'the level check',
      );
      await app.settle(rounds: 5);
      expect(history.stack, ['/town', '/nivel']);

      await app.tap(
        find.byWidgetPredicate(
          (w) => w is NocheIcon && w.data == NocheIcons.close,
        ),
      );
      await _land(app);
      expect(history.stack, ['/town']);
      expect(find.byKey(_creator), findsOneWidget);
      expect(find.byKey(const Key('welcome-some-button')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'an address that names nothing, or a lesson no module answers, opens the Town',
    (tester) async {
      for (final at in [
        '/x',
        '/tab/nope',
        '/tab/town',
        '/dev/town-bench',
        '/town/x',
        '/cuento/no-es-un-cuento',
        '/llamada/luna',
        '/lugar/no-existe',
      ]) {
        final app = TestApp(tester);
        await _open(app, stored: seed('curso'), location: at);
        await _townReady(app);
        await _land(app);
        expect(_address(tester), '/town', reason: at);
        expect(find.byKey(TownHostKeys.bar), findsOneWidget, reason: at);
        expect(find.byType(NocheTabBar), findsNothing, reason: at);
        expect(tester.takeException(), isNull, reason: at);
        await _drop(app);
      }
    },
  );

  testWidgets('a lesson opened by its address goes back to the Town', (
    tester,
  ) async {
    final app = TestApp(tester);
    await _open(app, stored: seed('curso'), location: '/nivel');
    await app.until(
      () => _on(findShellRoute(const LevelCheckRoute())),
      what: 'the level check',
    );
    expect(await tester.binding.handlePopRoute(), isTrue);
    await _townReady(app);
    expect(_address(tester), '/town');
    expect(find.byKey(TownHostKeys.bar), findsOneWidget);
  });

  testWidgets(
    'the Town\'s content fails: the bar stays, a part opens, and Try again recovers',
    (tester) async {
      var broken = true;
      final app = TestApp(tester)
        ..townFetch = (path) async {
          if (broken) throw const SocketException('offline');
          return _townFile(path);
        };
      await _open(app, stored: seed('curso'));
      await app.until(
        () => _on(find.byKey(LoadFailed.screenKey)),
        what: 'the failed Town',
      );
      expect(find.byKey(TownHostKeys.bar), findsOneWidget);
      expect(find.byKey(TownHostKeys.languageButton), findsOneWidget);
      expect(find.byKey(LoadFailed.retryKey), findsOneWidget);
      expect(find.byKey(LoadFailed.homeKey), findsNothing);

      await _openPart(app, 'me');
      expect(find.byKey(const Key('yo-level-check')), findsOneWidget);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await _land(app);
      expect(find.byKey(TownHostKeys.bar), findsOneWidget);

      broken = false;
      await app.tap(find.byKey(LoadFailed.retryKey));
      await _townReady(app);
      expect(find.byKey(LoadFailed.screenKey), findsNothing);
      expect(find.byKey(_creator), findsOneWidget);
    },
  );

  testWidgets(
    'a part\'s course fails: "Back to Town" and the phone\'s back return to the Town',
    (tester) async {
      final app = TestApp(tester)..offline = true;
      // the Town's files are read though the network is down
      app.townFetch = (path) async => _townFile(path);
      final history = FakeBrowserHistory(tester);
      app.historyBack = history.back;
      await _open(app, stored: seed('curso'));
      await _townReady(app);

      Future<void> openFailed() async {
        await app.tap(find.byKey(TownHostKeys.part('library')));
        await app.until(
          () => _on(find.byKey(LoadFailed.screenKey)),
          what: 'the failed course',
        );
        await app.settle(rounds: 5);
      }

      await openFailed();
      expect(find.text(backToTownLabel), findsOneWidget);
      await app.tap(find.byKey(LoadFailed.homeKey));
      await _land(app);
      expect(history.stack, ['/town']);
      expect(find.byKey(TownHostKeys.bar), findsOneWidget);

      await app.tap(find.byKey(TownHostKeys.part('library')));
      await _land(app);
      expect(find.byKey(LoadFailed.screenKey), findsOneWidget);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await _land(app);
      expect(history.stack, ['/town']);
      expect(find.byKey(TownHostKeys.bar), findsOneWidget);

      // the network back: Try again opens the part
      app.offline = false;
      await app.tap(find.byKey(TownHostKeys.part('library')));
      await _land(app);
      await app.tap(find.byKey(LoadFailed.retryKey));
      await app.until(() => _on(findShellTab('library')), what: 'Biblioteca');
    },
  );

  testWidgets(
    'the language menu changes the whole app, the choice survives a restart and the welcome is not asked again',
    (tester) async {
      final app = TestApp(tester);
      await _open(app);
      await _townReady(app);
      await app.tap(find.byKey(const Key('welcome-next-button')));
      await app.tap(find.byKey(const Key('welcome-next-button')));
      await app.tap(find.byKey(const Key('welcome-new-button')));
      await app.advance(1000);
      await _makeCharacter(app);

      // parts already open before the change
      await _openPart(app, 'words');
      expect(await tester.binding.handlePopRoute(), isTrue);
      await _land(app);

      for (final code in ['fr', 'ar', 'es']) {
        await _chooseLanguage(app, code);
        await _land(app);
        expect(_languageOf(app), code);
        expect(
          find.byKey(const ValueKey('welcome-step-0')),
          findsNothing,
          reason: code,
        );
        expect(
          find.descendant(
            of: find.byKey(TownHostKeys.languageButton),
            matching: find.text(code.toUpperCase()),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull, reason: code);

        for (final id in _parts) {
          await _openPart(app, id);
          if (_tabParts.contains(id)) {
            final bar = tester.widget<NocheTabBar>(find.byType(NocheTabBar));
            expect(bar.languageCode, code, reason: '$code $id');
          }
          expect(tester.takeException(), isNull, reason: '$code $id');
          expect(await tester.binding.handlePopRoute(), isTrue);
          await _land(app);
          expect(
            find.byKey(TownHostKeys.bar),
            findsOneWidget,
            reason: '$code $id',
          );
        }
        // opening the parts did not change the language back
        expect(_languageOf(app), code);
      }

      await _chooseLanguage(app, 'fr');
      await _land(app);
      expect(app.spaces.kv.read('coqui.town.active_pack'), isNull);
      final persisted = Map<String, String>.from(app.spaces.kv.values);
      await _drop(app);

      final again = TestApp(tester);
      await _open(again, initialStorage: persisted);
      await _townReady(again);
      expect(_languageOf(again), 'fr');
      expect(
        find.descendant(
          of: find.byKey(TownHostKeys.languageButton),
          matching: find.text('FR'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('welcome-step-0')), findsNothing);
    },
  );

  testWidgets('the menu marks the language shown', (tester) async {
    final app = TestApp(tester);
    await _open(app, stored: seed('curso'));
    await _townReady(app);
    expect(
      find.bySemanticsLabel(languageButtonLabel('Spanish')),
      findsOneWidget,
    );
    await app.tap(find.byKey(TownHostKeys.languageButton));
    await app.settle(rounds: 5);
    for (final name in ['Spanish', 'French', 'Arabic']) {
      expect(find.text(name), findsOneWidget);
    }
    final check = find.byWidgetPredicate(
      (w) => w is NocheIcon && w.data == NocheIcons.check,
    );
    expect(
      find.descendant(
        of: find.byKey(TownHostKeys.languageOption('es')),
        matching: check,
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(TownHostKeys.languageOption('fr')),
        matching: check,
      ),
      findsNothing,
    );
  });

  testWidgets(
    '/town?pack=fr is applied once, then the address is /town and a later choice stays',
    (tester) async {
      final app = TestApp(tester);
      final history = FakeBrowserHistory(tester);
      app.historyBack = history.back;
      await _open(app, stored: seed('curso'), location: '/town?pack=fr');
      await _townReady(app);
      await _land(app);
      expect(_languageOf(app), 'fr');
      expect(_address(tester), '/town');
      expect(history.stack, ['/town']);
      expect(find.byKey(const ValueKey('welcome-step-0')), findsNothing);

      await _chooseLanguage(app, 'es');
      await _land(app);
      expect(_languageOf(app), 'es');

      // typed again while the app runs: applied again, once
      GoRouter.of(tester.element(find.byKey(TownHostKeys.bar)))
          .go('/town?pack=ar');
      await _land(app);
      await _townReady(app);
      expect(_languageOf(app), 'ar');
      expect(_address(tester), '/town');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a language with no Town pack shows the Spanish Town and is left as it is',
    (tester) async {
      final app = TestApp(tester);
      await _open(
        app,
        initialStorage: {
          PalabrasStore.sharedStorageKey: jsonEncode({'idioma': 'it'}),
        },
      );
      await _townReady(app);
      expect(
        find.descendant(
          of: find.byKey(TownHostKeys.languageButton),
          matching: find.text('ES'),
        ),
        findsOneWidget,
      );
      expect(_languageOf(app), 'it');
    },
  );

  testWidgets(
    'the bar is in the chosen language while its pack loads, after it failed, and when it is ready',
    (tester) async {
      Future<LoadedTownPack> read(String code) =>
          TownPackLoader((path) async => _townFile(path)).load(code);
      // French and Arabic wait for the test
      final held = <Completer<LoadedTownPack>>[];
      final app = TestApp(tester)
        ..loadTownPack = (code) {
          if (code == 'es') return read(code);
          held.add(Completer<LoadedTownPack>());
          return held.last.future;
        };
      await _open(app, stored: seed('curso'));
      await _townReady(app);

      const written = {
        'fr': ['Bibliothèque', 'Mots', 'Révision', 'Parler', 'Vidéos', 'Moi'],
        'ar': ['المكتبة', 'الكلمات', 'المراجعة', 'تكلم', 'الفيديو', 'أنا'],
      };
      void expectNames(String code, String phase) {
        for (var i = 0; i < _parts.length; i++) {
          final name = find.descendant(
            of: find.byKey(TownHostKeys.part(_parts[i])),
            matching: find.text(written[code]![i]),
          );
          expect(name, findsOneWidget, reason: '$code $phase ${_parts[i]}');
          expect(
            tester.widget<Text>(name).textDirection,
            code == 'ar' ? TextDirection.rtl : TextDirection.ltr,
            reason: '$code $phase',
          );
        }
        expect(
          find.descendant(
            of: find.byKey(TownHostKeys.languageButton),
            matching: find.text(code.toUpperCase()),
          ),
          findsOneWidget,
          reason: '$code $phase',
        );
      }

      for (final code in ['fr', 'ar']) {
        await app.tap(find.byKey(TownHostKeys.languageButton));
        await app.settle(rounds: 5);
        await app.tap(find.byKey(TownHostKeys.languageOption(code)));
        await app.settle(rounds: 5);
        expect(find.byKey(TownHostKeys.screen), findsNothing);
        expect(find.byKey(shellLoadingKey), findsOneWidget);
        expectNames(code, 'loading');

        held.last.completeError(const SocketException('offline'));
        await app.until(
          () => _on(find.byKey(LoadFailed.screenKey)),
          what: 'the failed $code pack',
        );
        await app.settle(rounds: 5);
        expectNames(code, 'failed');

        await app.tap(find.byKey(LoadFailed.retryKey));
        await app.settle(rounds: 5);
        expectNames(code, 'loading again');
        final pack = await tester.runAsync(() => read(code));
        held.last.complete(pack);
        await _townReady(app);
        expectNames(code, 'ready');
        expect(tester.takeException(), isNull, reason: code);
      }
    },
  );

  group('phone layout', () {
    for (final width in [320.0, 360.0, 390.0, 412.0]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('${width.toInt()} wide, text scale $scale', (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          for (final code in ['es', 'fr', 'ar']) {
            final app = TestApp(tester);
            await _open(
              app,
              stored: seed('curso'),
              location: '/town?pack=$code',
              size: Size(width, 780),
            );
            await _townReady(app);
            await _land(app);
            expect(tester.takeException(), isNull, reason: code);

            final bar = tester.getRect(find.byKey(TownHostKeys.bar));
            expect(bar.height, 56);
            final targets = [
              find.byKey(TownHostKeys.languageButton),
              for (final id in _parts) find.byKey(TownHostKeys.part(id)),
            ];
            var left = -1.0;
            for (final target in targets) {
              final rect = tester.getRect(target);
              expect(rect.width, greaterThanOrEqualTo(48), reason: '$target');
              expect(rect.height, greaterThanOrEqualTo(48), reason: '$target');
              expect(rect.left, greaterThan(left), reason: '$target');
              left = rect.left;
              if (width >= 360) {
                expect(rect.left, greaterThanOrEqualTo(0), reason: '$target');
                expect(
                  rect.right,
                  lessThanOrEqualTo(width + 0.01),
                  reason: '$target',
                );
              }
            }
            if (width < 360) {
              // the last part is reached by scrolling the row sideways
              await tester.ensureVisible(find.byKey(TownHostKeys.part('me')));
              await app.settle(rounds: 5);
              expect(
                tester.getRect(find.byKey(TownHostKeys.part('me'))).right,
                lessThanOrEqualTo(width + 0.01),
              );
            }
            await _drop(app);
          }
        });
      }
    }
  });

  test('the Town\'s recordings are under its own pack', () {
    final townBase = townContentBaseOf(Uri.parse('https://h/field-notes/app/'));
    expect(
      townClipBaseOf(townBase, 'es').resolve('audio/es-PR/a.mp3').toString(),
      'https://h/field-notes/content/town/es/audio/es-PR/a.mp3',
    );
  });

  testWidgets(
    'the host asks for the Town player of the pack shown, and the platform player gets only that pack\'s scoped ids',
    (tester) async {
      final asked = <String>[];
      final players = <String, FakeClipPlayer>{};
      final lookups = <String, ClipInfo? Function(String id)>{};
      final app = TestApp(tester)
        ..townClipPlayer = (packCode, lookup) {
          asked.add(packCode);
          lookups[packCode] = lookup;
          return players[packCode] = FakeClipPlayer();
        };
      await _open(app, stored: seed('curso'));
      await _townReady(app);
      await _land(app);
      expect(asked, ['es']);

      Services services() => TownHostScreen.debugServicesOf(
        tester.element(find.byKey(TownHostKeys.screen)),
      )!;
      final pack = services().townPack! as LoadedTownPack;
      final clip = pack.audioManifest.keys.first;
      await services().clips.play(clip);
      expect(players['es']!.played, ['town-es::$clip']);
      expect(ScopedClipPlayer.unscope(players['es']!.played.single), clip);
      expect(lookups['es']!(clip), isNull, reason: 'an unscoped id');
      expect(
        lookups['es']!('town-es::$clip')?.id,
        townClipLookup(pack)(clip)?.id,
      );

      await _chooseLanguage(app, 'fr');
      await _land(app);
      expect(asked, ['es', 'fr']);
    },
  );
}
