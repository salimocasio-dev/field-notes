// The active Town's engine and pack reach the parts' Services (Me) and the shell's own (Your languages), and both are
// made again when that engine changes. Pack content (a building sign) and identities are checked here, not feature_profile's
// wording.
import 'dart:async';
import 'dart:convert';

import 'package:app/src/app.dart';
import 'package:app/src/navigator.dart';
import 'package:app/src/shell.dart';
import 'package:app/src/town_runtime.dart';
import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'support/harness.dart';

// Spanish's A1 start building: its sign is pack content.
const _spanishStart = 'Casa de la Familia';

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

Services _townServices(TestApp app) => TownHostScreen.debugServicesOf(
  app.tester.element(find.byKey(TownHostKeys.screen, skipOffstage: false)),
)!;

String _packCode(TestApp app) =>
    (_townServices(app).townPack! as LoadedTownPack).packCode;

Future<void> _townIn(TestApp app, String code) async {
  await app.until(
    () => _on(find.byKey(TownHostKeys.screen)) && _packCode(app) == code,
    what: 'the $code Town',
  );
  await app.settle(rounds: 5);
}

// on the Me tab with the Spanish Town loaded behind it
Future<void> _meWithTown(TestApp app) async {
  await app.open(initialStorage: _spanishWithCharacter());
  await app.until(
    () => app.tester.widget<AppShell>(find.byType(AppShell)).services != null,
    what: 'the parts',
  );
  await app.openTab(NocheTabs.map);
  await _townIn(app, 'es');
  await app.leaveTownRoom();
  await app.openTab(NocheTabs.me);
  await app.settle(rounds: 10);
}

// feature_profile exports only its module, so its screens are found by name; each holds the Services it was given.
Services _servicesOf(WidgetTester tester, String screen) {
  final found = find.byWidgetPredicate(
    (w) => w.runtimeType.toString() == screen,
  );
  expect(found, findsOneWidget);
  // ignore: avoid_dynamic_calls
  return (tester.widget(found) as dynamic).services as Services;
}

Services _partsServices(TestApp app) =>
    app.tester.widget<AppShell>(find.byType(AppShell)).services!;

// A tab that counts its taps and says which Services it was built on.
class _Probe extends StatefulWidget {
  const _Probe(this.services, this.onInit);
  final Services services;
  final void Function() onInit;
  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  int taps = 0;
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () => setState(() => taps++),
    child: Text('probe:$taps:${identityHashCode(widget.services)}'),
  );
}

class _ProbeModule implements FeatureModule {
  const _ProbeModule(this.onInit);
  final void Function() onInit;
  @override
  String get id => 'words';
  @override
  FeatureTab? tab(Services s) => FeatureTab(
    id: 'words',
    label: 'words',
    icon: Icons.circle,
    builder: (_) => _Probe(s, onInit),
  );
  @override
  Widget? screenFor(AppRoute route, Services s) => null;
}

void main() {
  testWidgets('Me gets the Town\'s engine and pack and shows its building', (
    tester,
  ) async {
    final app = TestApp(tester)..loadTownPack = _realPack;
    await _meWithTown(app);

    final town = _townServices(app);
    expect(town.townEngine, isA<AppTownEngine>());
    final yo = (services: _servicesOf(tester, 'YoScreen'));
    expect(identical(yo.services.townEngine, town.townEngine), isTrue);
    expect(identical(yo.services.townPack, town.townPack), isTrue);
    expect(
      identical(yo.services.townPack, (town.townEngine! as AppTownEngine).pack),
      isTrue,
    );
    // the live Town's building and its 14 places, in Me's own place texts
    String textOf(String key) =>
        tester.widget<Text>(find.byKey(Key(key))).data!;
    expect(textOf('me-place-name'), _spanishStart);
    expect(textOf('me-place-progress'), contains('14'));
  });

  testWidgets('Your languages gets the same engine and pack and shows the '
      'live building', (tester) async {
    final app = TestApp(tester)..loadTownPack = _realPack;
    await _meWithTown(app);
    final town = _townServices(app);

    await app.go(const LanguagesRoute());
    final sheet = (services: _servicesOf(tester, 'LanguagesSheet'));
    expect(identical(sheet.services.townEngine, town.townEngine), isTrue);
    expect(identical(sheet.services.townPack, town.townPack), isTrue);
    // the active language's card counts the Town's 14 places (it shows no building name)
    final card = find.byKey(const ValueKey('language-card-es'));
    expect(card, findsOneWidget);
    expect(
      find.descendant(of: card, matching: find.textContaining('14')),
      findsOneWidget,
    );
  });

  testWidgets('the parts\' and the shell\'s Services are made again when the '
      'Town engine arrives after them', (tester) async {
    final app = TestApp(tester)..loadTownPack = _realPack;
    await app.open(initialStorage: _spanishWithCharacter());
    await app.until(
      () => tester.widget<AppShell>(find.byType(AppShell)).services != null,
      what: 'the parts',
    );
    // the Town has not started: the parts carry none
    final before = _partsServices(app);
    expect(before.townEngine, isNull);
    expect(before.townPack, isNull);
    await app.go(const LanguagesRoute());
    expect(_servicesOf(tester, 'LanguagesSheet').townEngine, isNull);
    app.services.nav.back();
    await app.settle(rounds: 10);

    await app.openTab(NocheTabs.map);
    await _townIn(app, 'es');
    final engine = _townServices(app).townEngine!;
    final after = _partsServices(app);
    expect(identical(after, before), isFalse);
    expect(identical(after.townEngine, engine), isTrue);

    await app.go(const LanguagesRoute());
    final sheet = (services: _servicesOf(tester, 'LanguagesSheet'));
    expect(identical(sheet.services.townEngine, engine), isTrue);
    expect(
      identical(sheet.services.townPack, (engine as AppTownEngine).pack),
      isTrue,
    );
  });

  testWidgets('a language switch gives both Services the new engine and none '
      'keeps the old one', (tester) async {
    final app = TestApp(tester)..loadTownPack = _realPack;
    await _meWithTown(app);
    final oldEngine = _townServices(app).townEngine!;
    expect(identical(_partsServices(app).townEngine, oldEngine), isTrue);

    await app.openTab(NocheTabs.map);
    await app.leaveTownRoom();
    await app.chooseLanguage('fr');
    await _townIn(app, 'fr');
    final newEngine = _townServices(app).townEngine!;
    expect(identical(newEngine, oldEngine), isFalse);
    expect((newEngine as AppTownEngine).pack.packCode, 'fr');

    // the parts are loaded again for French: they carry the new engine, not the old
    await app.until(
      () =>
          tester.widget<AppShell>(find.byType(AppShell)).services != null &&
          identical(_partsServices(app).townEngine, newEngine),
      what: 'the parts with the French engine',
    );
    expect(identical(_partsServices(app).townEngine, oldEngine), isFalse);

    await app.go(const LanguagesRoute());
    final sheet = (services: _servicesOf(tester, 'LanguagesSheet'));
    expect(identical(sheet.services.townEngine, newEngine), isTrue);
    expect(identical(sheet.services.townEngine, oldEngine), isFalse);
    expect(identical(sheet.services.townPack, newEngine.pack), isTrue);
  });

  testWidgets('a delayed Town load keeps an unsaved add-word draft and '
      'gives the parts the new engine', (tester) async {
    final gate = Completer<LoadedTownPack>();
    final app = TestApp(tester)..loadTownPack = (code) => gate.future;
    await app.open(initialStorage: _spanishWithCharacter());
    await app.until(
      () => tester.widget<AppShell>(find.byType(AppShell)).services != null,
      what: 'the parts',
    );
    // the Town starts loading and is held
    await app.openTab(NocheTabs.map);
    await app.settle(rounds: 5);
    await app.openTab('words');
    await app.go(const AddWordRoute());
    final field = find.byKey(const Key('add-word-field'));
    expect(field, findsOneWidget);
    await tester.enterText(field, 'testdraft');
    await tester.pump();
    final before = _partsServices(app);
    expect(before.townEngine, isNull);

    gate.complete(await _realPack('es'));
    await app.until(
      () => _partsServices(app).townEngine != null,
      what: 'the parts on the Town engine',
    );
    await app.settle(rounds: 10);
    expect(identical(_partsServices(app), before), isFalse);
    expect(
      tester
          .widget<EditableText>(
            find.descendant(of: field, matching: find.byType(EditableText)),
          )
          .controller
          .text,
      'testdraft',
    );
  });

  group('the shell and new Services', () {
    Future<void> run(
      WidgetTester tester, {
      required Object? firstKey,
      required Object? secondKey,
      required bool kept,
    }) async {
      final course = FakeCourseCatalog();
      await course.load();
      final nav = ShellNavigator();
      final router = GoRouter(
        initialLocation: '/tab/words',
        routes: [
          GoRoute(path: '/tab/:id', builder: (_, _) => const SizedBox.shrink()),
        ],
      );
      addTearDown(router.dispose);
      addTearDown(nav.dispose);
      nav.router = router;
      var made = 0;
      final modules = [_ProbeModule(() => made++)];
      Future<void> pump(Services s, Object? key) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Material(
              child: testShell(
                services: s,
                modules: modules,
                nav: nav,
                route: const TabRoute('words'),
                partsKey: key,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      final first = fakeServices(course: course, nav: nav);
      final second = fakeServices(course: course, nav: nav);
      await pump(first, firstKey);
      await tester.tap(find.textContaining('probe:0'));
      await tester.pump();
      expect(find.textContaining('probe:1'), findsOneWidget);
      await pump(second, secondKey);
      if (kept) {
        // same parts on new Services: the state stays, the tab is on the new Services
        expect(made, 1);
        expect(
          find.text('probe:1:${identityHashCode(second)}'),
          findsOneWidget,
        );
      } else {
        // new parts: the state is gone
        expect(made, 2);
        expect(
          find.text('probe:0:${identityHashCode(second)}'),
          findsOneWidget,
        );
      }
    }

    testWidgets('new Services under the same partsKey keep the tab state', (
      tester,
    ) async {
      final key = Object();
      await run(tester, firstKey: key, secondKey: key, kept: true);
    });

    testWidgets('a new partsKey (a course load) resets the tab state', (
      tester,
    ) async {
      await run(tester, firstKey: Object(), secondKey: Object(), kept: false);
    });

    testWidgets('without a partsKey any new Services reset the tab state', (
      tester,
    ) async {
      await run(tester, firstKey: null, secondKey: null, kept: false);
    });
  });
}
