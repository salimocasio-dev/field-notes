// The tab bar on a phone: whenever it should show, it arrives by its own duration and rests wholly on the screen, its
// names with it.
import 'dart:io';

import 'package:app/src/app.dart';
import 'package:app/src/motion.dart';
import 'package:app/src/shell.dart';
import 'package:app/src/town_host_screen.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/harness.dart';

const _size = Size(390, 844);

// feature_town exports only its module, so the map's and the room's keys are written here.
const _townMap = ValueKey<String>('town_map_screen');
const _room = ValueKey<String>('town_home_entry_screen');
const _backToRoom = ValueKey<String>('town_map_back_to_room');
const _roomMap = ValueKey<String>('town_room_map_button');

Future<void> _loadNocheFonts() async {
  final dir = '$repoRoot/coqui/packages/core/coqui_ui';
  for (final entry in nocheFontFiles.entries) {
    for (final prefix in const ['', 'packages/coqui_ui/']) {
      final loader = FontLoader('$prefix${entry.key}');
      for (final path in entry.value.values) {
        loader.addFont(
          Future.value(
            ByteData.sublistView(File('$dir/$path').readAsBytesSync()),
          ),
        );
      }
      await loader.load();
    }
  }
}

double _barDy(WidgetTester tester) => tester
    .widget<Transform>(find.byKey(ShellKeys.tabBarMotion))
    .transform
    .getTranslation()
    .y;

double _barOpacity(WidgetTester tester) => tester
    .widget<Opacity>(
      find
          .descendant(
            of: find.byKey(ShellKeys.tabBarMotion),
            matching: find.byType(Opacity),
          )
          .first,
    )
    .opacity;

void _expectWithinHeight(Rect rect, String what) {
  expect(rect.top, greaterThanOrEqualTo(0), reason: '$what: $rect');
  expect(rect.bottom, lessThanOrEqualTo(_size.height), reason: '$what: $rect');
}

/// The bar is at rest, and it and every name on it are wholly on the screen.
void _expectBarAtRest(WidgetTester tester, String state) {
  expect(find.byKey(ShellKeys.tabBar), findsOneWidget, reason: state);
  expect(_barDy(tester), 0, reason: '$state: translation');
  expect(_barOpacity(tester), 1, reason: '$state: opacity');
  _expectWithinHeight(
    tester.getRect(find.byKey(ShellKeys.tabBar)),
    '$state: the bar',
  );
  final bar = find.descendant(
    of: find.byKey(ShellKeys.tabBar),
    matching: find.byType(NocheTabBar),
  );
  _expectWithinHeight(tester.getRect(bar), '$state: NocheTabBar');
  // each tab's own name (the bar also holds unseen text that only measures)
  for (final id in NocheTabs.order) {
    final label = find.descendant(
      of: find.byKey(NocheTabBar.itemKey(id)),
      matching: find.byType(Text),
    );
    expect(label, findsOneWidget, reason: '$state: the name of $id');
    _expectWithinHeight(tester.getRect(label), '$state: the name of $id');
  }
}

/// Pumps, with real time for what is read from disk, until [ok].
Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() ok,
  String what,
) async {
  for (var i = 0; i < 400; i++) {
    if (ok()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }
  fail('$what never came');
}

/// Lets what is under way finish (town_shell_test.dart's `_land`: the Town never stops asking for frames, so
/// pumpAndSettle cannot be used on it).
Future<void> _land(TestApp app) async {
  await app.settle(rounds: 10);
  await app.advance(1000);
  await app.settle(rounds: 5);
}

/// Lets what is under way finish, then the bar is at rest on the screen.
Future<void> _rest(TestApp app, String state) async {
  await _land(app);
  _expectBarAtRest(app.tester, state);
  expect(app.tester.takeException(), isNull, reason: state);
}

void main() {
  setUpAll(_loadNocheFonts);

  testWidgets('the tab bar is wholly on a phone screen whenever it shows', (
    tester,
  ) async {
    // The first run: the character is made and the Town left on its map.
    final first = TestApp(tester);
    await first.open(parts: false, size: _size, ratio: 3, reduceMotion: false);
    await first.makeCharacter();
    await first.settle(rounds: 10);
    final persisted = Map<String, String>.from(first.spaces.kv.values);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    // The returning user. Pumped by hand, so that no time passes before the
    // bar's arrival is timed.
    final app = TestApp(tester)
      ..spaces = Spaces(persisted)
      ..speech = FakeSpeechListener()
      ..call = FakeCallSession();
    addTearDown(app.call.dispose);
    await tester.pumpWidget(
      CoquiApp(platform: app.platform(), initialLocation: '/town'),
    );
    await _pumpUntil(
      tester,
      () => find.byType(AppShell).evaluate().isNotEmpty,
      'the shell',
    );
    expect(_barDy(tester), ShellMotion.tabBarSinkDistance);
    await tester.pump(ShellMotion.loadTabBarDelay + NocheMotion.pageIn);
    expect(_barDy(tester), 0, reason: 'the arrival at load');
    expect(_barOpacity(tester), 1, reason: 'the arrival at load');

    await app.until(
      () => find.byKey(_townMap).evaluate().isNotEmpty,
      what: 'the Town Map',
    );
    expect(find.byKey(TownHostKeys.screen), findsOneWidget);
    await _rest(app, 'a returning user on the Town');
    expect(app.townInRoom, isFalse);

    for (final id in NocheTabs.order) {
      if (id == NocheTabs.map) continue;
      await app.openTab(id);
      await app.until(
        () => findShellTab(id).evaluate().isNotEmpty,
        what: 'the tab $id',
      );
      await _rest(app, 'the tab $id');
      expect(app.selectedTab, id);

      await app.openTab(NocheTabs.map);
      await _rest(app, 'back on the Town from $id');
      expect(app.selectedTab, NocheTabs.map);
    }

    // Into a room: the bar sinks and is gone.
    await tester.tap(find.byKey(_backToRoom));
    await _pumpUntil(tester, () => app.townInRoom, 'the room');
    await tester.pump(NocheMotion.pageOut);
    expect(find.byKey(ShellKeys.tabBar), findsNothing, reason: 'in a room');
    await app.until(
      () => find.byKey(_room).evaluate().isNotEmpty,
      what: 'the room',
    );
    await _land(app);

    // Out of it: the bar rises.
    await tester.ensureVisible(find.byKey(_roomMap));
    await tester.pump();
    await tester.tap(find.byKey(_roomMap));
    await _pumpUntil(tester, () => !app.townInRoom, 'the room closed');
    expect(_barDy(tester), ShellMotion.tabBarSinkDistance);
    await tester.pump(NocheMotion.followAfter + NocheMotion.move);
    expect(_barDy(tester), 0, reason: 'the rise');
    expect(_barOpacity(tester), 1, reason: 'the rise');
    await _rest(app, 'the room closed');
  });
}
