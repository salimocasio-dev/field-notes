// What a language switch does: a started language stays in "Your languages", the Character Creator does not come back
// for a language whose character is made, French and Arabic fetch each of their files once and no check files, and the
// Town's loading shows the right surface.
import 'dart:async';
import 'dart:convert';

import 'package:app/src/app.dart';
import 'package:app/src/home_chips.dart';
import 'package:app/src/shell.dart';
import 'package:app/src/town_runtime.dart';
import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/harness.dart';

// feature_town exports only its module, so the creator's keys are written here.
const _creatorScreen = ValueKey<String>('town_character_creator_screen');

String _townSave() => jsonEncode(
  TownSave(
    townDay: 1,
    timeBlock: TownTimeBlock.morning,
    currentBuildingId: 'family_house',
    currentRoomId: 'family_living',
    money: 0,
    slumpLevel: 0,
    appearance: CharacterAppearance(
      bodyId: 'kid_default',
      skinToneId: 'tone_2',
      hairId: 'hair_1',
      hairColorId: 'black',
      accentColorId: 'coral',
    ),
    worldFlags: const {
      'characterCreated': true,
      'lifeStage': 'a1_kid',
      'movedOut': false,
    },
    normalDailyNeedTarget: 3,
    lastRealDayUtc: '2026-11-19',
  ).toJson(),
);

/// Spanish with its welcome finished and a Town character made, but not one word saved.
Map<String, String> _spanishWithCharacter() => {
  PalabrasStore.sharedStorageKey: jsonEncode({'v': 1, 'idioma': 'es'}),
  PalabrasStore.storageKeyFor('es'): jsonEncode({
    'palabras': <String, Object?>{},
    'dias': <String, Object?>{},
    'cuentos': <String, Object?>{},
    'ajustes': {'min': 30, 'todo': 0, 'bienvenida': 1, 'habla': 1},
    'minutos': 0,
    'v': 1,
  }),
  'coqui.${townPackStorageSpace('es')}.town_save': _townSave(),
};

Future<LoadedTownPack> _realPack(String code) =>
    TownPackLoader((path) async => repoFile('content/town/$path')).load(code);

bool _on(Finder finder) => finder.evaluate().isNotEmpty;

Future<void> _townReady(TestApp app) async {
  await app.until(() => _on(find.byKey(TownHostKeys.screen)), what: 'the Town');
  await app.settle(rounds: 5);
}

String _packOf(TestApp app) =>
    (TownHostScreen.debugServicesOf(
              app.tester.element(find.byKey(TownHostKeys.screen)),
            )!.townPack!
            as LoadedTownPack)
        .packCode;

Future<void> _inPack(TestApp app, String code) async {
  await app.until(
    () => _on(find.byKey(TownHostKeys.screen)) && _packOf(app) == code,
    what: 'the $code Town',
  );
  await app.settle(rounds: 5);
}

/// The parts have loaded the language [code].
Future<void> _partsIn(TestApp app, String code) => app.until(() {
  final services = app.tester.widget<AppShell>(find.byType(AppShell)).services;
  return services != null && services.course.language.code == code;
}, what: 'the parts in $code');

void main() {
  group('a started language stays in "Your languages"', () {
    testWidgets('Spanish with a made character and no word is listed after '
        'switching to French', (tester) async {
      final app = TestApp(tester);
      await app.open(parts: false, initialStorage: _spanishWithCharacter());
      await _townReady(app);
      await app.leaveTownRoom();
      expect(app.storedFor('es'), isNotNull);
      expect(
        ProgressStores(app.spaces.kv, app.clock).hasProgress('es'),
        isFalse,
        reason:
            'no word, no story: only the Town save says Spanish was started',
      );

      await app.chooseLanguage('fr');
      await _inPack(app, 'fr');

      await app.tap(find.byKey(HomeChipKeys.language));
      await app.settle(rounds: 10);
      expect(find.text('Your languages'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('language-card-es')),
        findsOneWidget,
        reason: 'Spanish is under "Your languages"',
      );
      expect(find.byKey(const ValueKey('add-language-es')), findsNothing);
      expect(find.byKey(const ValueKey('add-language-ar')), findsOneWidget);
    });

    testWidgets('a language with no word and no character is still under '
        '"Add a language"', (tester) async {
      final app = TestApp(tester);
      await app.open(parts: false, initialStorage: _spanishWithCharacter());
      await _townReady(app);
      await app.leaveTownRoom();
      await app.tap(find.byKey(HomeChipKeys.language));
      await app.settle(rounds: 10);
      expect(find.byKey(const ValueKey('language-card-es')), findsOneWidget);
      expect(find.byKey(const ValueKey('add-language-fr')), findsOneWidget);
      expect(find.byKey(const ValueKey('language-card-fr')), findsNothing);
    });
  });

  group('the Character Creator does not come back for Spanish when '
      'switching away and back', () {
    Future<void> expectSpanishShowsNoCreator(TestApp app, String when) async {
      await _inPack(app, 'es');
      for (var i = 0; i < 30; i++) {
        expect(app.townOnboarding, isFalse, reason: '$when, frame $i');
        expect(find.byKey(_creatorScreen), findsNothing, reason: when);
        await app.advance(100);
      }
      final engine = TownHostScreen.debugServicesOf(
        app.tester.element(find.byKey(TownHostKeys.screen)),
      )!.townEngine!;
      expect((engine as AppTownEngine).characterCreated, isTrue, reason: when);
    }

    Future<void> awayAndBack(TestApp app) async {
      // French has no character yet: its creator shows, as it should
      await app.chooseLanguage('fr');
      await _inPack(app, 'fr');
      await app.until(() => app.townOnboarding, what: 'the French creator');
      await app.chooseLanguage('es');
      await expectSpanishShowsNoCreator(app, 'back from French, creator open');

      // and again after French's character is made
      await app.leaveTownRoom();
      await app.chooseLanguage('fr');
      await _inPack(app, 'fr');
      await app.makeCharacter();
      await app.chooseLanguage('es');
      await expectSpanishShowsNoCreator(
        app,
        'back from French, character made',
      );
    }

    testWidgets('a character saved by an earlier run', (tester) async {
      final app = TestApp(tester);
      await app.open(parts: false, initialStorage: _spanishWithCharacter());
      await _townReady(app);
      await app.leaveTownRoom();
      await expectSpanishShowsNoCreator(app, 'at the start');
      await awayAndBack(app);
    });

    testWidgets('a character made in this run', (tester) async {
      final app = TestApp(tester);
      await app.open(parts: false);
      await _townReady(app);
      await app.makeCharacter();
      await expectSpanishShowsNoCreator(app, 'after making it');
      await awayAndBack(app);
    });
  });

  group('French and Arabic', () {
    for (final code in ['fr', 'ar']) {
      testWidgets('switching to $code fetches each of its Town files once and '
          'no level-check file', (tester) async {
        final app = TestApp(tester)..split = true;
        await app.open(initialStorage: _spanishWithCharacter());
        await app.until(
          () => app.fetchedSplit.contains('check/es/level_check_form1.json'),
          what: 'the Spanish level check',
        );
        // the Town too, so that it and the parts both want the pack
        await app.openTab(NocheTabs.map);
        await _inPack(app, 'es');
        await _partsIn(app, 'es');
        app.townFetched.clear();
        app.fetchedSplit.clear();

        app.services.progressStores!.currentLanguageCode = code;
        await _inPack(app, code);
        await _partsIn(app, code);
        await app.settle(rounds: 20);

        final files = app.townFetched.where((p) => p.startsWith('$code/'));
        expect(files, isNotEmpty);
        final seen = <String>{};
        expect(
          [
            for (final p in files)
              if (!seen.add(p)) p,
          ],
          isEmpty,
          reason: 'a file fetched twice: ${app.townFetched}',
        );
        expect(
          app.fetchedSplit.where((p) => p.startsWith('check/')),
          isEmpty,
          reason: 'check files asked for $code',
        );
      });
    }
  });

  group('the Town loading', () {
    testWidgets('a language switch shows the dots from the first frame, and '
        'never the start\'s line', (tester) async {
      final gate = Completer<LoadedTownPack>();
      final app = TestApp(tester)
        ..loadTownPack = (code) => code == 'fr' ? gate.future : _realPack(code);
      await app.open(parts: false, initialStorage: _spanishWithCharacter());
      await _townReady(app);

      app.services.progressStores!.currentLanguageCode = 'fr';
      await app.until(
        () => !_on(find.byKey(TownHostKeys.screen)),
        what: 'the Town leaving',
      );
      expect(find.byKey(shellPartLoadingKey), findsOneWidget);
      expect(find.byKey(shellLoadingKey), findsNothing);
      expect(find.byKey(shellLoadingLineKey), findsNothing);
      await app.advance(1000);
      expect(find.byKey(shellPartLoadingKey), findsOneWidget);
      expect(find.text(loadingCourseLine), findsNothing);

      gate.complete(await _realPack('fr'));
      await _inPack(app, 'fr');
      expect(find.byKey(shellPartLoadingKey), findsNothing);
    });

    testWidgets('a language switch while the first load is still running '
        'shows the dots from the next frame, not the start\'s loading', (
      tester,
    ) async {
      // the first pack never comes back: the language is switched while that load is in flight
      final held = Completer<LoadedTownPack>();
      final asked = <String>[];
      final app = TestApp(tester)
        ..loadTownPack = (code) {
          asked.add(code);
          return held.future;
        };
      await app.open(
        initialStorage: {
          ..._spanishWithCharacter(),
          // French's welcome is over too, so its loading is not the welcome's ground
          PalabrasStore.storageKeyFor('fr'): jsonEncode({
            'palabras': <String, Object?>{},
            'dias': <String, Object?>{},
            'cuentos': <String, Object?>{},
            'ajustes': {'min': 30, 'todo': 0, 'bienvenida': 1, 'habla': 1},
            'minutos': 0,
            'v': 1,
          }),
        },
      );
      // the parts are up (the Me tab), so the language can be switched; the Town has not started loading yet
      await app.until(
        () => tester.widget<AppShell>(find.byType(AppShell)).services != null,
        what: 'the parts',
      );
      final stores = tester
          .widget<AppShell>(find.byType(AppShell))
          .services!
          .progressStores!;
      await app.openTab(NocheTabs.map);
      await app.until(() => asked.contains('es'), what: 'the first Town load');
      await app.advance(1500);
      expect(find.byKey(shellPartLoadingKey), findsNothing);

      stores.currentLanguageCode = 'fr';
      await tester.pump();
      // the switch reaches the host, then its next frame
      await tester.pump();
      expect(find.byKey(shellPartLoadingKey), findsOneWidget);
      expect(find.byKey(shellLoadingKey), findsNothing);
      expect(find.byKey(shellLoadingLineKey), findsNothing);
      await app.advance(1000);
      expect(find.byKey(shellPartLoadingKey), findsOneWidget);
      expect(find.text(loadingCourseLine), findsNothing);
    });

    testWidgets('the welcome is over the first load: ground only, then the '
        'start\'s loading once the welcome is finished', (tester) async {
      final gate = Completer<LoadedTownPack>();
      final app = TestApp(tester)..loadTownPack = (code) => gate.future;
      await app.open(parts: false);
      await app.until(
        () => _on(find.byKey(const ValueKey('welcome-step-0'))),
        what: 'the welcome',
      );
      await app.advance(1500);
      expect(find.byKey(shellLoadingKey), findsNothing);
      expect(find.byKey(shellLoadingDotsKey), findsNothing);
      expect(find.byKey(shellLoadingLineKey), findsNothing);
      expect(find.text(loadingCourseLine), findsNothing);
      expect(find.byKey(shellPartLoadingKey), findsNothing);

      await app.tap(find.byKey(const Key('welcome-next-button')));
      await app.tap(find.byKey(const Key('welcome-next-button')));
      await app.tap(find.byKey(const Key('welcome-new-button')));
      await app.advance(1500);
      expect(
        find.byKey(shellLoadingKey),
        findsOneWidget,
        reason: 'the welcome is done: the Town waits as it always did',
      );

      gate.complete(await _realPack('es'));
      await _townReady(app);
    });
  });
}
