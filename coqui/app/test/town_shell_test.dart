// The Town as home, on the one shell: the first run, the tabs and the ways back from them, the browser's history, the
// languages sheet, failures, narrow phones and the Town's clip base.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app/src/app.dart';
import 'package:app/src/content.dart';
import 'package:app/src/home_chips.dart';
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
const _townMap = ValueKey<String>('town_map_screen');

/// A French save whose welcome is done and with one word of the Town (`pain`) due to be said.
Map<String, String> _breadToSay() {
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
    PalabrasStore.sharedStorageKey: jsonEncode({'v': 1, 'idioma': 'fr'}),
    PalabrasStore.storageKeyFor('fr'): jsonEncode({
      'palabras': {
        'pain': {
          'w': 'pain',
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

const _closet = ValueKey<String>('town_mirror_closet_button');
const _closetAction = ValueKey<String>('town_room_closet_action_button');
const _roomMap = ValueKey<String>('town_room_map_button');

// the four tabs the bar has beside the Town
const _tabs = ['library', 'words', 'speak', 'me'];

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
    parts: false,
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

// The Creator opens from a mirror/clothes prop's chip, never from the player.
// False when the test cannot reach the prop in this room: nothing was tapped.
Future<bool> _openCreatorFromBedroomClothes(
  WidgetTester tester,
  TestApp app,
) async {
  final town = TownHostScreen.debugServicesOf(
    tester.element(find.byKey(TownHostKeys.screen)),
  )!;
  town.townEngine!.dispatch(
    const TravelTo('family_house', roomId: 'family_house_bedroom'),
  );
  await _land(app);
  expect(town.townEngine!.state.currentRoomId, 'family_house_bedroom');
  expect(find.byKey(_closetAction), findsNothing);

  final pack = town.townPack! as LoadedTownPack;
  final room = pack.rooms['family_house_bedroom']!;
  final area = room.touchAreas.firstWhere(
    (a) => a.id == 'ta_fh_bedroom_clothes',
  );
  final stage = find.byKey(const ValueKey<String>('town_room_pixel_view'));
  final zoomButton = find.byKey(
    const ValueKey<String>('town_room_camera_zoom_button'),
  );
  final views = find.descendant(of: stage, matching: find.byType(PixelView));
  if (_on(zoomButton)) {
    // 3D bedroom (#994): switch to Overview (1260x1080 SE) and tap the projected
    // clothes rack (`ta_fh_bedroom_clothes`, world (2.28, -0.42, 0.74)).
    await _tapShown(app, zoomButton);
    await app.settle(rounds: 5);
    await tester.ensureVisible(stage);
    await tester.pump();
    final size = tester.getSize(stage);
    final point =
        tester.getTopLeft(stage) +
        Offset(size.width * (893.5 / 1260.0), size.height * (692.3 / 1080.0));
    await tester.tapAt(point);
    await app.settle(rounds: 5);
  } else if (_on(views) &&
      tester.widget<PixelView>(views).width == room.sizeW) {
    await tester.ensureVisible(stage);
    await tester.pump();
    final view = tester.widget<PixelView>(views);
    expect(view.width, room.sizeW);
    expect(view.height, room.sizeH);
    final size = tester.getSize(stage);
    final point =
        tester.getTopLeft(stage) +
        Offset(
          (area.x + area.w / 2) * size.width / view.width,
          (area.y + area.h / 2) * size.height / view.height,
        );
    await tester.tapAt(point);
    await app.settle(rounds: 5);
  } else {
    // The app test cannot find the clothes rack in a 3D room with no zoom button.
    // coqui/requests/1271-app-needs-feature-town-closet-target-3d-room.md asks
    // feature_town for a keyed target.
    return false;
  }

  if (_on(find.byKey(_closetAction))) {
    await _tapShown(app, find.byKey(_closetAction));
  } else {
    // Only for builds before #917, where room props are still stage-locked and the player sprite opens the Creator.
    // Once #917 lands props are never locked and _closet is only the chip's outer key, so this cannot pass by accident.
    expect(find.byKey(_closet), findsOneWidget);
    await _tapShown(app, find.byKey(_closet));
  }
  return true;
}

Future<void> _finishWelcome(TestApp app) async {
  await app.tap(find.byKey(const Key('welcome-next-button')));
  await app.tap(find.byKey(const Key('welcome-next-button')));
  await app.tap(find.byKey(const Key('welcome-new-button')));
  await app.advance(1000);
}

/// Opens the tab [id] from the bar.
Future<void> _openTab(TestApp app, String id) async {
  await app.openTab(id);
  await app.until(() => _on(findShellTab(id)), what: 'the tab $id');
  await app.settle(rounds: 5);
}

Future<void> _land(TestApp app) async {
  await app.settle(rounds: 10);
  await app.advance(1000);
  await app.settle(rounds: 5);
}

/// Chooses [code] from the Town's language chip, and waits for the Town in it.
Future<void> _chooseLanguage(TestApp app, String code) async {
  await app.chooseLanguage(code);
  await _townReady(app);
}

Future<void> _drop(TestApp app) async {
  await app.tester.pumpWidget(const SizedBox.shrink());
  await app.tester.pump();
}

NocheTabBar _bar(WidgetTester tester) =>
    tester.widget<NocheTabBar>(find.byType(NocheTabBar));

/// The Town is on the stage: in a room, with no bar and no language pill; at the first-run creator, with no bar and
/// the pill; else the one bar under it, its centre lit.
void _expectTownShown(TestApp app, String reason) {
  if (app.townOnboarding) {
    expect(find.byKey(TownHostKeys.screen), findsOneWidget, reason: reason);
    expect(find.byType(NocheTabBar), findsNothing, reason: reason);
    expect(find.byKey(HomeChipKeys.language), findsOneWidget, reason: reason);
    return;
  }
  if (app.townInRoom) {
    expect(find.byKey(TownHostKeys.screen), findsOneWidget, reason: reason);
    expect(find.byType(NocheTabBar), findsNothing, reason: reason);
    expect(find.byKey(HomeChipKeys.language), findsNothing, reason: reason);
    return;
  }
  expect(find.byType(NocheTabBar), findsOneWidget, reason: reason);
  expect(app.selectedTab, NocheTabs.map, reason: reason);
  expect(find.byKey(HomeChipKeys.language), findsOneWidget, reason: reason);
}

/// The names [code]'s bar writes, left to right: its pack's tab names, the centre by the shell's name for the Town.
List<String> _barNames(String code) {
  final centre = {'es': 'Pueblo', 'fr': 'Ville', 'ar': 'المدينة'}[code]!;
  final names = code == 'es'
      ? Language.spanish.tabNames
      : ((jsonDecode(_townFile('$code/manifest.json'))
                    as Map<String, dynamic>)['language']
                as Map<String, dynamic>)['tabNames']
            as Map<String, dynamic>;
  return [
    for (final id in NocheTabs.order)
      id == NocheTabs.map ? centre : names[id] as String,
  ];
}

/// The bar is [code]'s: five items in their fixed order, written in its script.
void _expectBarOf(WidgetTester tester, String code, {String? reason}) {
  final bar = _bar(tester);
  expect(bar.languageCode, code, reason: reason);
  expect(bar.script, code == 'ar' ? 'Arab' : 'Latn', reason: reason);
  final names = _barNames(code);
  var left = -1.0;
  for (var i = 0; i < NocheTabs.order.length; i++) {
    final item = find.byKey(NocheTabBar.itemKey(NocheTabs.order[i]));
    expect(
      find.descendant(of: item, matching: find.text(names[i])),
      findsOneWidget,
      reason: '$reason ${names[i]}',
    );
    final x = tester.getRect(item).left;
    expect(x, greaterThan(left), reason: '$reason ${names[i]}');
    left = x;
  }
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
  for (final size in const [Size(1280, 800), Size(390, 844), Size(375, 667)]) {
    testWidgets('Town Map, tab bar and tab content share a column at $size', (
      tester,
    ) async {
      final app = TestApp(tester);
      await app.open(parts: false, size: size, ratio: 1, reduceMotion: false);
      await _townReady(app);
      await app.finishWelcomeIfShown();
      await _makeCharacter(app);
      await _land(app);
      expect(app.townInRoom, isTrue);
      expect(app.tabBarShown, isFalse);
      expect(tester.getSize(find.byKey(_room)), size);

      await app.leaveTownRoom();
      _expectBarOf(tester, 'es');
      final barFade = find.ancestor(
        of: find.byType(NocheTabBar),
        matching: find.byType(Opacity),
      );
      expect(tester.widget<Opacity>(barFade.first).opacity, 1);
      for (final id in NocheTabs.order) {
        expect(
          find.byKey(NocheTabBar.itemKey(id)).hitTestable(),
          findsOneWidget,
        );
      }

      final width = size.width > 480 ? 480.0 : size.width;
      final column = Rect.fromLTWH(
        (size.width - width) / 2,
        0,
        width,
        size.height,
      );
      expect(tester.getRect(find.byKey(_townMap)), column);
      final pixels = tester.getRect(
        find.byKey(const ValueKey('town_map_pixel_view')),
      );
      expect(pixels.intersect(column), column);
      for (final key in [
        HomeChipKeys.language,
        const ValueKey('town_map_back_to_room'),
      ]) {
        final control = tester.getRect(find.byKey(key));
        expect(control.intersect(column), control);
      }
      final bar = tester.getRect(find.byType(NocheTabBar));
      expect(bar.left, column.left);
      expect(bar.right, column.right);
      expect(bar.bottom, column.bottom);

      for (final id in _tabs) {
        await _openTab(app, id);
        await _land(app);
        expect(app.selectedTab, id);
        expect(tester.getRect(findShellTab(id)), column, reason: id);
        expect(tester.getRect(find.byType(NocheTabBar)), bar, reason: id);
      }

      await _openTab(app, NocheTabs.map);
      await _land(app);
      await app.returnToTownRoom();
      expect(tester.getSize(find.byKey(_room)), size);
      expect(app.tabBarShown, isFalse);
    });
  }

  testWidgets(
    'a first launch is the welcome over the Town and the bar, then the creator, then the room, with nothing of historia/ fetched',
    (tester) async {
      final app = TestApp(tester);
      await _open(app);
      await _townReady(app);

      expect(find.byKey(const ValueKey('welcome-step-0')), findsOneWidget);
      expect(find.byKey(_creator), findsOneWidget);
      // the creator fills home: no bar over it, so no tab to jump out to
      expect(app.townOnboarding, isTrue);
      expect(find.byType(NocheTabBar), findsNothing);
      // the welcome is over the creator: a tap on Start does not reach it
      expect(find.byKey(_creatorConfirm).hitTestable(), findsNothing);
      _expectNoOldPills();

      await _finishWelcome(app);
      expect(
        find.byKey(const Key('welcome-new-button')).hitTestable(),
        findsNothing,
      );
      expect(find.byKey(_creator), findsOneWidget);
      expect(app.townOnboarding, isTrue);
      expect(find.byType(NocheTabBar), findsNothing);

      await _makeCharacter(app);
      expect(find.byKey(_room), findsOneWidget);
      if (app.townInRoom) {
        expect(find.byType(NocheTabBar), findsNothing);
        expect(find.byKey(HomeChipKeys.language), findsNothing);
      }
      await app.leaveTownRoom();
      expect(find.byType(NocheTabBar), findsOneWidget);
      expect(find.byKey(HomeChipKeys.language), findsOneWidget);
      expect(app.fetched, isEmpty);
      expect(find.byType(AppShell, skipOffstage: false), findsOneWidget);
      _expectTownShown(app, 'the room');
      _expectBarOf(tester, 'es', reason: 'es');
      expect(_barNames('es'), [
        'Biblioteca',
        'Palabras',
        'Pueblo',
        'Hablar',
        'Yo',
      ]);
      // five items and no more: Repaso and Videos are reached from their tabs
      expect(
        find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith('tab-item:'),
        ),
        findsNWidgets(5),
      );
      for (final word in ['Repaso', 'Videos']) {
        expect(
          find.descendant(
            of: find.byType(NocheTabBar),
            matching: find.text(word),
          ),
          findsNothing,
        );
      }
      _expectNoOldPills();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'each tab opens from the bar and comes back by the phone, the browser and the centre tab, the Town unchanged',
    (tester) async {
      final app = TestApp(tester);
      final history = FakeBrowserHistory(tester);
      app.historyBack = history.back;
      await _open(app, stored: seed('curso'));
      await _townReady(app);
      await _makeCharacter(app);
      await app.leaveTownRoom();
      expect(history.stack, ['/town']);
      expect(app.fetched, isEmpty);

      final map = tester.element(find.byKey(_townMap));
      final packFetches = app.townFetched
          .where((p) => p == 'es/manifest.json')
          .length;

      void expectTown(String reason) {
        _expectTownShown(app, reason);
        expect(history.stack, ['/town'], reason: reason);
        expect(tester.element(find.byKey(_townMap)), same(map), reason: reason);
        expect(tester.takeException(), isNull, reason: reason);
      }

      for (final id in _tabs) {
        // the first one here also loads the parts for the first time
        await _openTab(app, id);
        expect(history.stack, ['/town', '/tab/$id'], reason: id);
        expect(app.selectedTab, id);
        expect(find.byKey(HomeChipKeys.language), findsNothing, reason: id);

        // the phone's back
        expect(await tester.binding.handlePopRoute(), isTrue, reason: id);
        await _land(app);
        expectTown('$id, the phone\'s back');

        // the browser's back
        await _openTab(app, id);
        history.back();
        await _land(app);
        expectTown('$id, the browser\'s back');

        // the centre tab
        await _openTab(app, id);
        await app.openTab(NocheTabs.map);
        await _land(app);
        expectTown('$id, the centre tab');
      }
      expect(app.fetched, isNotEmpty);
      expect(app.haptics.ticks, greaterThanOrEqualTo(_tabs.length));
      expect(
        app.townFetched.where((p) => p == 'es/manifest.json').length,
        packFetches,
      );
    },
  );

  testWidgets(
    'Repaso opens from Palabras and Videos from Biblioteca, and each comes back to its tab, then the Town',
    (tester) async {
      final app = TestApp(tester);
      final history = FakeBrowserHistory(tester);
      app.historyBack = history.back;
      await _open(app, stored: seed('curso'));
      await _townReady(app);
      await _makeCharacter(app);
      await app.leaveTownRoom();
      final map = tester.element(find.byKey(_townMap));

      for (final (tab, entry, route, address) in [
        ('words', const Key('words-due-card'), const ReviewRoute(), '/repaso'),
        (
          'library',
          const Key('library-videos-entry'),
          const VideosRoute(),
          '/videos',
        ),
      ]) {
        await _openTab(app, tab);
        await app.until(() => _on(find.byKey(entry)), what: '$address entry');
        await _tapShown(app, find.byKey(entry));
        await app.until(() => _on(findShellRoute(route)), what: address);
        expect(history.stack, ['/town', '/tab/$tab', address]);

        expect(await tester.binding.handlePopRoute(), isTrue);
        await _land(app);
        expect(history.stack, ['/town', '/tab/$tab']);
        expect(findShellTab(tab), findsOneWidget);
        expect(findShellRoute(route), findsNothing);

        expect(await tester.binding.handlePopRoute(), isTrue);
        await _land(app);
        expect(history.stack, ['/town']);
        _expectTownShown(app, address);
        expect(tester.element(find.byKey(_townMap)), same(map));
        expect(tester.takeException(), isNull);
      }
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
      await app.leaveTownRoom();

      await _openTab(app, 'words');
      await app.openTab('me');
      await app.openTab('library');
      expect(history.stack, ['/town', '/tab/library']);
      history.back();
      await _land(app);
      expect(history.stack, ['/town']);
      expect(find.byKey(_townMap), findsOneWidget);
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
      await app.leaveTownRoom();

      // a lesson from a tab opened from the Town, then home
      await _openTab(app, 'words');
      await app.go(const ReviewRoute());
      expect(history.stack, ['/town', '/tab/words', '/repaso']);
      app.services.nav.go(const TabRoute('map'));
      await _land(app);
      expect(history.stack, ['/town']);
      expect(find.byKey(_townMap), findsOneWidget);

      // a lesson from the Town, left for Palabras
      await app.go(const ReviewRoute());
      await _land(app);
      expect(history.stack, ['/town', '/repaso']);
      app.services.nav.go(const TabRoute('words'));
      await _land(app);
      expect(history.stack, ['/town', '/tab/words']);
      expect(findShellTab('words'), findsOneWidget);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await _land(app);
      expect(history.stack, ['/town']);
      expect(find.byKey(_townMap), findsOneWidget);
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
      await app.leaveTownRoom();
      final field = find.byType(TextField, skipOffstage: false);
      expect(field, findsNothing);

      await _openTab(app, 'words');
      await app.tap(find.byKey(const Key('words-add-pill')));
      await app.advance(1000);
      await app.settle(rounds: 5);
      expect(field, findsOneWidget);
      expect(history.stack, ['/town', '/tab/words']);

      history.back();
      await _land(app);
      expect(history.stack, ['/town']);
      expect(field, findsNothing);
      expect(find.byKey(_townMap), findsOneWidget);
      expect(
        find.byKey(NocheTabBar.itemKey('words')).hitTestable(),
        findsOneWidget,
      );
      // the app's own page is still there
      _expectTownShown(app, 'after the sheet');
      expect(tester.takeException(), isNull);

      await _openTab(app, 'words');
      expect(field, findsNothing);
      expect(
        find.byKey(const Key('words-add-pill')).hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  // the room's own microphone, on its own review button in the companion-free French pack's starting room: only
  // the recogniser is the test's, and it answers after he has left, cancelled or not
  testWidgets(
    'a listening started in a room ends when a tab opens: nothing graded, nothing played, the mic ready again',
    (tester) async {
      final speech = HeldSpeech();
      final players = <FakeClipPlayer>[];
      final app = TestApp(tester)
        ..speechListener = speech
        ..townClipPlayer = (packCode, lookup) {
          players.add(FakeClipPlayer());
          return players.last;
        };
      await _open(app, initialStorage: _breadToSay());
      await _townReady(app);
      await _makeCharacter(app);

      NocheMicState micState() =>
          tester.widget<NocheMic>(find.byKey(_roomMic)).state;
      await _tapShown(app, find.byKey(_roomReview));
      await tester.ensureVisible(find.byKey(_roomMic));
      await app.tap(find.byKey(_roomMic));
      expect(speech.turns, hasLength(1));
      expect(micState(), NocheMicState.listening);

      Map<String, Object?> storedMap() =>
          jsonDecode(app.storedFor('fr')!) as Map<String, Object?>;
      final savedWords = storedMap()['palabras'];
      final savedDays = storedMap()['dias'];
      final played = players.single.played.length;
      // a room has no bar: Palabras is opened by the shell's own navigator
      app.services.nav.go(const TabRoute('words'));
      await app.until(() => _on(findShellTab('words')), what: 'the tab words');
      await app.settle(rounds: 5);
      expect(speech.turns.single.cancelled, 1);

      // the word he said arrives now, under Palabras
      speech.turns.single.heard(['pain']);
      await app.advance(2000);
      await app.settle(rounds: 5);
      expect(storedMap()['palabras'], savedWords);
      expect(storedMap()['dias'], savedDays);
      expect(players.single.played, hasLength(played));

      expect(await tester.binding.handlePopRoute(), isTrue);
      await _land(app);
      await tester.ensureVisible(find.byKey(_roomMic));
      await app.settle(rounds: 5);
      expect(micState(), NocheMicState.ready);
      expect(storedMap()['palabras'], savedWords);
      expect(storedMap()['dias'], savedDays);

      // and it listens again, graded as before
      await app.tap(find.byKey(_roomMic));
      expect(speech.turns, hasLength(2));
      speech.turns.last.heard(['pain']);
      await app.advance(1000);
      await app.settle(rounds: 5);
      expect(storedMap()['palabras'], isNot(savedWords));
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
      await app.leaveTownRoom();
      await _openTab(app, 'words');
      expect(await tester.binding.handlePopRoute(), isTrue);
      await _land(app);
      expect(find.byType(AppShell, skipOffstage: false), findsOneWidget);
      // the part is kept
      expect(findShellTab('words', skipOffstage: false), findsOneWidget);
      expect(await tester.binding.handlePopRoute(), isFalse);
      await _drop(app);

      final offline = TestApp(tester)..offline = true;
      offline.townFetch = (path) async => _townFile(path);
      await _open(offline, stored: seed('curso'));
      await _townReady(offline);
      await _makeCharacter(offline);
      await offline.leaveTownRoom();
      await offline.openTab('library');
      await offline.until(
        () => _on(find.byKey(LoadFailed.screenKey)),
        what: 'the failed course',
      );
      expect(await tester.binding.handlePopRoute(), isTrue);
      await _land(offline);
      expect(find.byKey(LoadFailed.screenKey), findsNothing);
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

      await app.openTab('library');
      await app.until(
        () => _on(find.byKey(LoadFailed.screenKey)),
        what: 'the failed Spanish course',
      );
      await app.tap(find.byKey(LoadFailed.homeKey));
      await _land(app);

      await _chooseLanguage(app, 'fr');
      await _land(app);
      await _openTab(app, 'library');
      await _land(app);
      expect(find.byKey(LoadFailed.screenKey), findsNothing);
      _expectBarOf(tester, 'fr');
      expect(app.services.course.language.code, 'fr');
      expect(_languageOf(app), 'fr');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a language that changes while a part is on screen goes home at once; the bar changes before anything has loaded',
    (tester) async {
      final arabic = Completer<CourseCatalog>();
      final app = TestApp(tester)
        ..loadCourse = (code) async =>
            code == 'ar' ? arabic.future : FakeCourseCatalog();
      final history = FakeBrowserHistory(tester);
      app.historyBack = history.back;
      await _open(app, stored: seed('curso'));
      await _townReady(app);
      await _makeCharacter(app);
      await app.leaveTownRoom();
      await _openTab(app, 'words');
      await _land(app);

      app.services.progressStores!.currentLanguageCode = 'ar';
      await _land(app);
      expect(history.stack, ['/town']);
      _expectTownShown(app, 'while Arabic loads');
      // Arabic has no character yet: the bar shows once it is made
      if (app.townOnboarding) await app.makeCharacter();
      _expectBarOf(tester, 'ar', reason: 'while Arabic loads');

      // a tab opened meanwhile waits under the bar, none of it in Spanish
      await app.openTab('words');
      await _land(app);
      expect(history.stack, ['/town', '/tab/words']);
      expect(find.byKey(shellLoadingKey), findsOneWidget);
      expect(findShellTab('words'), findsNothing);
      expect(find.byType(NocheTabBar), findsOneWidget);

      arabic.complete(FakeCourseCatalog.arabic());
      await app.until(
        () => !_on(find.byKey(shellLoadingKey)),
        what: 'the Arabic parts',
      );
      await _land(app);
      expect(findShellTab('words'), findsOneWidget);
      expect(app.services.course.language.code, 'ar');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a lesson\'s address with the parts not there yet takes the whole screen, the bar hidden',
    (tester) async {
      final course = Completer<CourseCatalog>();
      final app = TestApp(tester)..loadCourse = (_) => course.future;
      await _open(app, stored: seed('curso'), location: '/libro/la-familia');
      await _land(app);
      expect(find.byKey(shellLoadingKey), findsOneWidget);
      expect(find.byType(NocheTabBar), findsNothing);
      expect(find.byKey(HomeChipKeys.language), findsNothing);

      course.complete(FakeCourseCatalog());
      await app.until(
        () => _on(findShellRoute(const BookRoute('la-familia'))),
        what: 'the book',
      );
      await _land(app);
      expect(find.byType(NocheTabBar), findsNothing);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await _townReady(app);
      await _land(app);
      _expectTownShown(app, 'back from the book');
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
      await app.leaveTownRoom();

      // a book is a page of the shell's own navigator: with the motion on it
      // would slide out, under a layer whose tickers are stopped
      await _openTab(app, 'words');
      await app.go(const BookRoute('la-familia'));
      expect(findShellRoute(const BookRoute('la-familia')), findsOneWidget);
      app.services.nav.go(const TabRoute('town'));
      await _land(app);
      expect(
        find.byKey(
          ShellKeys.route(const BookRoute('la-familia')),
          skipOffstage: false,
        ),
        findsNothing,
      );
      expect(find.byKey(_townMap), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'on the first run nothing leaves the app by back; the creator opened from the room goes back to it, and the room\'s back goes to the map when the Town reports its rooms, else leaves the app',
    (tester) async {
      final app = TestApp(tester);
      await _open(app);
      await _townReady(app);
      final pops = _systemPops(tester);

      // under the welcome
      expect(await tester.binding.handlePopRoute(), isTrue);
      await _finishWelcome(app);

      // on the creator, and by the creator's own back button if it shows one
      expect(await tester.binding.handlePopRoute(), isTrue);
      if (_on(find.byKey(_creatorBack))) {
        await _tapShown(app, find.byKey(_creatorBack));
      }
      expect(find.byKey(_creator), findsOneWidget);
      expect(pops, isEmpty);

      await _makeCharacter(app);
      if (await _openCreatorFromBedroomClothes(tester, app)) {
        await app.until(() => _on(find.byKey(_creator)), what: 'the creator');
        expect(await tester.binding.handlePopRoute(), isTrue);
        await _land(app);
        expect(find.byKey(_room), findsOneWidget);
        expect(find.byKey(_creator), findsNothing);
        expect(pops, isEmpty);
      }

      if (app.townInRoom) {
        expect(await tester.binding.handlePopRoute(), isTrue);
        await _land(app);
        expect(find.byKey(_townMap), findsOneWidget);
        expect(find.byKey(_room), findsNothing);
        expect(pops, isEmpty);
        expect(await tester.binding.handlePopRoute(), isFalse);
      } else {
        expect(await tester.binding.handlePopRoute(), isFalse);
      }
    },
  );

  testWidgets(
    'the welcome\'s "I understand some Spanish" opens the level check, and its X returns to the Town',
    (tester) async {
      final app = TestApp(tester)..split = true;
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

      // the new level check's start screen, and its own back button
      await app.until(
        () => _on(find.byKey(const Key('check-start-back'))),
        what: 'the level check start screen',
      );
      await app.tap(find.byKey(const Key('check-start-back')));
      await _land(app);
      expect(history.stack, ['/town']);
      expect(find.byKey(_creator), findsOneWidget);
      _expectTownShown(app, 'after the level check');
      expect(find.byKey(const Key('welcome-some-button')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'an address that names nothing, a lesson no module answers, or the old map opens the Town',
    (tester) async {
      for (final at in [
        '/x',
        '/tab/map',
        '/tab/nope',
        '/tab/town',
        '/dev/town-bench',
        '/town/x',
        '/cuento/no-es-un-cuento',
        '/cuento/la-lluvia',
        '/cuento/la-lluvia?oir=1',
        '/lugar/casa',
        '/llamada/luna',
        '/lugar/no-existe',
      ]) {
        final app = TestApp(tester);
        await _open(app, stored: seed('curso'), location: at);
        await _townReady(app);
        await _land(app);
        expect(_address(tester), '/town', reason: at);
        _expectTownShown(app, at);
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
    await _land(app); // the bar of the lesson's way back leaves the creator
    expect(_address(tester), '/town');
    _expectTownShown(app, '/nivel');
  });

  testWidgets(
    'the Town\'s content fails: the bar and the language pill stay, a tab opens, and Try again recovers',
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
      _expectTownShown(app, 'the failed Town');
      expect(find.byKey(LoadFailed.retryKey), findsOneWidget);
      expect(find.byKey(LoadFailed.homeKey), findsNothing);
      // its button is above the bar
      expect(
        tester.getRect(find.byKey(LoadFailed.retryKey)).bottom,
        lessThanOrEqualTo(tester.getRect(find.byType(NocheTabBar)).top),
      );

      await _openTab(app, 'me');
      expect(find.byKey(const Key('yo-level-check')), findsOneWidget);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await _land(app);
      _expectTownShown(app, 'back from Yo');

      broken = false;
      await app.tap(find.byKey(LoadFailed.retryKey));
      await _townReady(app);
      expect(find.byKey(LoadFailed.screenKey), findsNothing);
      expect(find.byKey(_creator), findsOneWidget);
    },
  );

  testWidgets(
    'the parts fail: the bar stays on the tab\'s address, and "Back to Town", back and the centre tab all go home',
    (tester) async {
      final app = TestApp(tester)..offline = true;
      // the Town's files are read though the network is down
      app.townFetch = (path) async => _townFile(path);
      final history = FakeBrowserHistory(tester);
      app.historyBack = history.back;
      await _open(app, stored: seed('curso'));
      await _townReady(app);
      await _makeCharacter(app);
      await app.leaveTownRoom();

      Future<void> openFailed() async {
        await app.openTab('library');
        await app.until(
          () => _on(find.byKey(LoadFailed.screenKey)),
          what: 'the failed course',
        );
        await _land(app);
        expect(history.stack, ['/town', '/tab/library']);
        expect(_address(tester), '/tab/library');
        expect(find.byType(NocheTabBar), findsOneWidget);
        expect(app.selectedTab, 'library');
        expect(find.text(backToTownLabel), findsOneWidget);
        expect(
          tester.getRect(find.byKey(LoadFailed.homeKey)).bottom,
          lessThanOrEqualTo(tester.getRect(find.byType(NocheTabBar)).top),
        );
      }

      Future<void> expectHome(String reason) async {
        await _land(app);
        expect(history.stack, ['/town'], reason: reason);
        _expectTownShown(app, reason);
        expect(find.byKey(_townMap), findsOneWidget, reason: reason);
        expect(find.byKey(LoadFailed.screenKey), findsNothing, reason: reason);
      }

      await openFailed();
      await app.tap(find.byKey(LoadFailed.homeKey));
      await expectHome('Back to Town');

      await openFailed();
      expect(await tester.binding.handlePopRoute(), isTrue);
      await expectHome('the phone\'s back');

      await openFailed();
      await app.openTab(NocheTabs.map);
      await expectHome('the centre tab');

      // the network back: Try again opens the part
      await openFailed();
      app.offline = false;
      await app.tap(find.byKey(LoadFailed.retryKey));
      await app.until(
        () => !_on(find.byKey(LoadFailed.screenKey)),
        what: 'Biblioteca',
      );
      await _land(app);
      expect(findShellTab('library'), findsOneWidget);
      expect(app.services.course.language.code, 'es');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'the languages: the pill on the Town offers es, fr and ar, each changes the whole app, and the choice survives a restart',
    (tester) async {
      final app = TestApp(tester);
      await _open(app);
      await _townReady(app);
      await _finishWelcome(app);
      await _makeCharacter(app);
      await app.leaveTownRoom();
      expect(
        find.bySemanticsLabel(languagePillLabel('Spanish', 'A1')),
        findsOneWidget,
      );

      // opening the sheet starts no part
      await app.tap(find.byKey(HomeChipKeys.language));
      await app.settle(rounds: 5);
      expect(find.text('Your languages'), findsOneWidget);
      expect(find.byKey(const ValueKey('language-card-es')), findsOneWidget);
      for (final code in ['fr', 'ar']) {
        expect(
          find.byKey(ValueKey('add-language-$code')),
          findsOneWidget,
          reason: code,
        );
      }
      expect(await tester.binding.handlePopRoute(), isTrue);
      await _land(app);
      expect(app.fetched, isEmpty);
      _expectTownShown(app, 'the sheet closed');

      const english = {'es': 'Spanish', 'fr': 'French', 'ar': 'Arabic'};
      Future<void> expectLanguage(String code) async {
        await _land(app);
        expect(_languageOf(app), code);
        expect(
          find.byKey(const ValueKey('welcome-step-0')),
          findsNothing,
          reason: code,
        );
        _expectTownShown(app, code);
        // a language not yet played has no character: the bar shows once it is made
        if (app.townOnboarding) await app.makeCharacter();
        await app.leaveTownRoom();
        _expectBarOf(tester, code, reason: code);
        expect(
          find.descendant(
            of: find.byKey(HomeChipKeys.language),
            matching: find.text(english[code]!),
          ),
          findsOneWidget,
          reason: code,
        );
        final town = TownHostScreen.debugServicesOf(
          tester.element(find.byKey(TownHostKeys.screen)),
        )!;
        expect((town.townPack! as LoadedTownPack).packCode, code);
        expect(tester.takeException(), isNull, reason: code);
      }

      // before any part has been opened
      await _chooseLanguage(app, 'fr');
      await expectLanguage('fr');
      expect(app.fetched, isEmpty);

      // with parts already open
      for (final code in ['ar', 'es', 'fr']) {
        await _chooseLanguage(app, code);
        await expectLanguage(code);
        for (final id in _tabs) {
          await _openTab(app, id);
          await _land(app);
          expect(app.services.course.language.code, code, reason: '$code $id');
          _expectBarOf(tester, code, reason: '$code $id');
          expect(tester.takeException(), isNull, reason: '$code $id');
          expect(await tester.binding.handlePopRoute(), isTrue);
          await _land(app);
        }
        // opening the parts did not change the language back
        expect(_languageOf(app), code);
      }

      // from Yo's own language pill too
      await _openTab(app, 'me');
      await _land(app);
      await tester.scrollUntilVisible(
        find.byKey(const Key('me-language-chip')),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('me-scroll')),
              matching: find.byType(Scrollable),
              matchRoot: true,
            )
            .first,
      );
      await _tapShown(app, find.byKey(const Key('me-language-chip')));
      expect(find.text('Your languages'), findsOneWidget);
      final started = find.byKey(const ValueKey('language-card-ar'));
      await _tapShown(
        app,
        _on(started) ? started : find.byKey(const ValueKey('add-language-ar')),
      );
      await app.advance(1000);
      await _townReady(app);
      await expectLanguage('ar');

      expect(app.spaces.kv.read('coqui.town.active_pack'), isNull);
      final persisted = Map<String, String>.from(app.spaces.kv.values);
      await _drop(app);

      final again = TestApp(tester);
      await _open(again, initialStorage: persisted);
      await _townReady(again);
      await _land(again);
      expect(_languageOf(again), 'ar');
      // the character made before the restart opens the Town in its room
      await again.leaveTownRoom();
      _expectBarOf(tester, 'ar', reason: 'after a restart');
      expect(
        find.descendant(
          of: find.byKey(HomeChipKeys.language),
          matching: find.text('Arabic'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('welcome-step-0')), findsNothing);
    },
  );

  testWidgets(
    'the languages sheet works after the Town\'s content failed, and marks the language shown',
    (tester) async {
      final app = TestApp(tester)
        ..townFetch = (path) async => throw const SocketException('offline');
      await _open(app, stored: seed('curso'));
      await app.until(
        () => _on(find.byKey(LoadFailed.screenKey)),
        what: 'the failed Town',
      );

      await app.chooseLanguage('ar');
      await _land(app);
      expect(_languageOf(app), 'ar');
      _expectBarOf(tester, 'ar');
      expect(app.fetched, isEmpty);
      expect(tester.takeException(), isNull);

      await app.tap(find.byKey(HomeChipKeys.language));
      await app.settle(rounds: 5);
      final check = find.byWidgetPredicate(
        (w) => w is NocheIcon && w.data == NocheIcons.check,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('language-card-ar')),
          matching: check,
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('language-card-es')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('language-card-es')),
          matching: check,
        ),
        findsNothing,
      );
    },
  );

  testWidgets('the streak pill shows only with a streak', (tester) async {
    final app = TestApp(tester);
    await _open(app);
    await _townReady(app);
    expect(find.byKey(HomeChipKeys.streak), findsNothing);
    await _drop(app);

    final kept = TestApp(tester);
    await _open(kept, stored: seed('curso'));
    await _townReady(kept);
    final days = TownHostScreen.debugServicesOf(
      tester.element(find.byKey(TownHostKeys.screen)),
    )!.progress.streak;
    expect(days, greaterThan(0));
    expect(
      find.descendant(
        of: find.byKey(HomeChipKeys.streak),
        matching: find.text(streakLabel(days)),
      ),
      findsOneWidget,
    );
    expect(streakLabel(1), '1 day');
    expect(streakLabel(6), '6 days');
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
      GoRouter.of(tester.element(find.byKey(HomeChipKeys.language)))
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
          of: find.byKey(HomeChipKeys.language),
          matching: find.text('Spanish'),
        ),
        findsOneWidget,
      );
      final town = TownHostScreen.debugServicesOf(
        tester.element(find.byKey(TownHostKeys.screen)),
      )!;
      expect((town.townPack! as LoadedTownPack).packCode, 'es');
      expect(_languageOf(app), 'it');
    },
  );

  testWidgets(
    'the bar and the pill are in the chosen language while its pack loads, after it failed, and when it is ready',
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

      void expectNames(String code, String phase) {
        _expectBarOf(tester, code, reason: '$code $phase');
        expect(
          find.descendant(
            of: find.byKey(HomeChipKeys.language),
            matching: find.text(code == 'fr' ? 'French' : 'Arabic'),
          ),
          findsOneWidget,
          reason: '$code $phase',
        );
      }

      for (final code in ['fr', 'ar']) {
        await app.chooseLanguage(code);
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

            // the creator fills home: no bar, the screen is all its own
            expect(find.byType(NocheTabBar), findsNothing, reason: code);

            var chipsBottom = 0.0;
            for (final key in [HomeChipKeys.language, HomeChipKeys.streak]) {
              final rect = tester.getRect(find.byKey(key));
              expect(rect.left, greaterThanOrEqualTo(0), reason: '$code $key');
              expect(
                rect.right,
                lessThanOrEqualTo(width + 0.01),
                reason: '$code $key',
              );
              expect(rect.top, greaterThanOrEqualTo(0), reason: '$code $key');
              chipsBottom = rect.bottom;
            }

            // the creator's own writing starts under the chips
            expect(
              tester
                  .getRect(
                    find
                        .descendant(
                          of: find.byKey(_creator),
                          matching: find.byType(Text),
                        )
                        .first,
                  )
                  .top,
              greaterThanOrEqualTo(chipsBottom),
              reason: code,
            );

            // the creator's confirm button is all on the screen
            await tester.ensureVisible(find.byKey(_creatorConfirm));
            await app.settle(rounds: 5);
            final confirm = tester.getRect(find.byKey(_creatorConfirm));
            expect(confirm.bottom, lessThanOrEqualTo(780), reason: code);
            expect(
              find.byKey(_creatorConfirm).hitTestable(),
              findsOneWidget,
              reason: code,
            );
            // At twice the text size the room's own pills are wider than
            // their row, whatever is around the room (feature_town's): only
            // that overflow is let by there.
            final others = <FlutterErrorDetails>[];
            final report = FlutterError.onError!;
            if (scale > 1) {
              FlutterError.onError = (details) {
                final text = details.toString();
                if (!text.contains('overflowed') ||
                    !text.contains('noche_controls.dart')) {
                  others.add(details);
                }
              };
            }
            await _makeCharacter(app);
            await _land(app);
            FlutterError.onError = report;
            expect(others, isEmpty, reason: '$code room');
            expect(tester.takeException(), isNull, reason: '$code room');
            // the room's highest control, the way to the town map
            if (app.townInRoom) {
              // the room fills the screen: no bar and no chips over it
              expect(find.byType(NocheTabBar), findsNothing, reason: code);
              expect(
                find.byKey(HomeChipKeys.language),
                findsNothing,
                reason: code,
              );
              expect(
                find.byKey(HomeChipKeys.streak),
                findsNothing,
                reason: code,
              );
              final map = tester.getRect(find.byKey(_roomMap));
              expect(map.top, greaterThanOrEqualTo(0), reason: code);
              expect(map.left, greaterThanOrEqualTo(0), reason: code);
              expect(map.right, lessThanOrEqualTo(width + 0.01), reason: code);
              expect(
                find.byKey(_roomMap).hitTestable(),
                findsOneWidget,
                reason: code,
              );
            } else {
              expect(
                tester.getRect(find.byKey(_roomMap)).top,
                greaterThanOrEqualTo(chipsBottom),
                reason: code,
              );
            }
            // the map shows the bar: its five items fit the phone
            await app.leaveTownRoom();
            for (final id in NocheTabs.order) {
              final rect = tester.getRect(find.byKey(NocheTabBar.itemKey(id)));
              expect(rect.width, greaterThanOrEqualTo(48), reason: id);
              expect(rect.height, greaterThanOrEqualTo(48), reason: id);
              expect(rect.left, greaterThanOrEqualTo(0), reason: id);
              expect(rect.right, lessThanOrEqualTo(width + 0.01), reason: id);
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
