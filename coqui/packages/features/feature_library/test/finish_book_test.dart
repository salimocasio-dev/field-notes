import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_library/src/reading.dart';
import 'package:feature_library/src/reading_home.dart';
import 'package:feature_library/src/story_generator.dart';
import 'package:feature_library/src/text_reader.dart';
import 'package:feature_library/src/wording.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart' show TestCourse, settle;

Future<void> _loadNocheFonts() async {
  for (final entry in nocheFontFiles.entries) {
    for (final prefix in ['', 'packages/coqui_ui/']) {
      final loader = FontLoader('$prefix${entry.key}');
      for (final relPath in entry.value.values) {
        final file = File('../../core/coqui_ui/$relPath');
        loader.addFont(
          Future.value(ByteData.sublistView(file.readAsBytesSync())),
        );
      }
      await loader.load();
    }
  }
}

/// A store like SharedPreferences on a phone: the value is in the cache at
/// once, but the returned future waits for the platform while [hold] is true.
class _HeldWritesStore implements KeyValueStore, DeletableKeyValueStore {
  final Map<String, String> values = {};
  final List<Completer<void>> _held = [];
  bool hold = false;

  /// While [hold] is true, this many writes still land at once first.
  int passFirst = 0;

  @override
  String? read(String key) => values[key];

  @override
  Future<void> write(String key, String value) {
    values[key] = value;
    if (!hold) return Future<void>.value();
    if (passFirst > 0) {
      passFirst--;
      return Future<void>.value();
    }
    final gate = Completer<void>();
    _held.add(gate);
    return gate.future;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }

  void release() {
    hold = false;
    for (final gate in _held) {
      gate.complete();
    }
    _held.clear();
  }
}

/// Records the routes and tells the host, as the shell does.
class _Nav extends ChangeNotifier implements AppNavigator {
  final List<AppRoute> routes = [];
  int backs = 0;

  AppRoute? get current => routes.isEmpty ? null : routes.last;

  @override
  void go(AppRoute route) {
    routes.add(route);
    notifyListeners();
  }

  @override
  void back() {
    backs++;
    if (routes.isNotEmpty) routes.removeLast();
    notifyListeners();
  }
}

/// The shell in miniature: the library tab kept alive and hidden under the
/// book, which is drawn on top while its route is current.
class _Host extends StatelessWidget {
  const _Host({required this.services, required this.nav});

  final Services services;
  final _Nav nav;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: ListenableBuilder(
        listenable: nav,
        builder: (context, _) {
          final route = nav.current;
          final bookOpen = route is BookRoute;
          return Stack(
            children: [
              Offstage(
                offstage: bookOpen,
                child: TickerMode(
                  enabled: !bookOpen,
                  child: ReadingHome(
                    services: services,
                    generator: StoryGenerator([
                      (
                        title: 'La casa',
                        beats: [
                          ['La casa es azul.'],
                        ],
                      ),
                    ]),
                  ),
                ),
              ),
              if (route is BookRoute)
                TextReader(
                  key: ValueKey('book:${route.id}'),
                  services: services,
                  id: route.id,
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Rig {
  _Rig(this.held, this.nav, this.services);

  final _HeldWritesStore held;
  final _Nav nav;
  final Services services;

  ReadingStore get store => ReadingStore(held);
}

Future<_Rig> _rig() async {
  final course = TestCourse();
  await course.load();
  final heldStore = _HeldWritesStore();
  final nav = _Nav();
  final others = <String, FakeKeyValueStore>{};
  final services = fakeServices(
    course: course,
    pictures: FakePictureSource(),
    nav: nav,
    storage: (space) => space == ReadingStore.space
        ? heldStore
        : others.putIfAbsent(space, FakeKeyValueStore.new),
  );
  return _Rig(heldStore, nav, services);
}

void _view(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Future<void> _pumpHost(WidgetTester tester, _Rig rig) async {
  await tester.pumpWidget(_Host(services: rig.services, nav: rig.nav));
  await settle(tester);
}

Future<ReadingText> _shortBook(ReadingStore store, String title, int now) =>
    store.add(
      now: now,
      title: title,
      body: 'Uno. Dos. Tres.',
      generated: false,
      chapters: const [
        ReadingChapter(title: 'Uno', paragraphs: ['Uno. Dos. Tres.']),
      ],
    );

Future<ReadingText> _longBook(ReadingStore store, String title, int now) {
  final paragraphs = [
    for (var i = 0; i < 6; i++)
      'Cuando llegamos a Cabo Rojo, ya era de noche y la brisa del mar entraba '
          'por cada ventana abierta de la casa, y Abuela nos esperaba con una '
          'olla grande de arroz caliente sobre la mesa de madera.',
  ];
  return store.add(
    now: now,
    title: title,
    body: paragraphs.join('\n\n'),
    generated: false,
    chapters: [ReadingChapter(title: 'Uno', paragraphs: paragraphs)],
  );
}

Semantics _viewport(WidgetTester tester) => tester
    .widgetList<Semantics>(find.byType(Semantics))
    .firstWhere(
      (s) =>
          s.properties.customSemanticsActions?.keys.any(
            (a) =>
                a.label == ReaderTexts.nextPage ||
                a.label == ReaderTexts.finishBook,
          ) ??
          false,
    );

VoidCallback _finishAction(WidgetTester tester) =>
    _viewport(tester).properties.customSemanticsActions!.entries
        .firstWhere((e) => e.key.label == ReaderTexts.finishBook)
        .value;

String _counter(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('reader-page-counter'))).data!;

final _keepEyebrow = find.text(keepReadingEyebrow().toUpperCase());
final _minLeft = find.textContaining('min left');
final _continueButton = find.text(LibraryWording.continueReading);

/// The shelf line of a book on page [page] of [total], whatever its minutes.
Finder _line(int page, int total) => find.textContaining(
  LibraryWording.keepReadingPageSemantic(page: page, totalPages: total),
);

Future<void> _openFromShelf(WidgetTester tester, String id) async {
  await tester.tap(find.byKey(ValueKey('library-book:$id')));
  await settle(tester);
  expect(find.byKey(ValueKey('book:$id')), findsOneWidget);
}

Future<void> _openFromContinue(WidgetTester tester, String id) async {
  await tester.tap(_continueButton);
  await settle(tester);
  expect(find.byKey(ValueKey('book:$id')), findsOneWidget);
}

Future<void> _close(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('reader-close-button')));
  await settle(tester);
}

void main() {
  setUpAll(_loadNocheFonts);

  group('Finishing a book', () {
    testWidgets('a one-page book leaves Keep reading at once', (tester) async {
      _view(tester);
      final rig = await _rig();
      final book = await _shortBook(rig.store, 'Corto', 100);
      await _pumpHost(tester, rig);

      await _openFromShelf(tester, book.id);
      expect(_counter(tester), '1 / 1');
      await _close(tester);
      expect(rig.nav.backs, 1);
      expect(rig.nav.current, isNull);

      expect(_line(1, 1), findsOneWidget);
      expect(_continueButton, findsOneWidget);
      expect(_keepEyebrow, findsOneWidget);

      // The open writes the place once (lands); the reader's own page save
      // after it stays pending, as on a phone.
      rig.held
        ..hold = true
        ..passFirst = 1;
      await _openFromContinue(tester, book.id);
      _finishAction(tester)();
      await settle(tester);

      // Entering "Fin" updates the shelf immediately even before closing.
      expect(find.byKey(const Key('reader-fin-title')), findsOneWidget);
      expect(find.text(LibraryWording.readerFin), findsOneWidget);
      expect(rig.store.place(book.id).finished, isTrue);

      await tester.tap(find.byKey(const Key('reader-fin-library')));
      await settle(tester);

      expect(rig.nav.current, const TabRoute('library'));
      expect(_minLeft, findsNothing);
      expect(_continueButton, findsNothing);
      expect(_keepEyebrow, findsNothing);

      rig.held.release();
      await settle(tester);
      expect(rig.store.place(book.id).finished, isTrue);
      final raw = jsonDecode(rig.held.values['place:${book.id}']!) as Map;
      expect(raw['finished'], true);
      expect(_keepEyebrow, findsNothing);

      await tester.pumpWidget(const SizedBox());
      await _pumpHost(tester, rig);
      expect(_keepEyebrow, findsNothing);
      expect(_continueButton, findsNothing);
      expect(_minLeft, findsNothing);
      expect(find.byKey(Key('library-read-badge:${book.id}')), findsOneWidget);
    });

    testWidgets('a two-page book falls back to the older book', (tester) async {
      _view(tester);
      final rig = await _rig();
      final older = await _shortBook(rig.store, 'Viejo', 100);
      await rig.store.savePlace(
        older.id,
        const ReadingPlace(openedAt: 50, totalPages: 1),
      );
      final book = await _longBook(rig.store, 'Largo', 200);
      await _pumpHost(tester, rig);

      await _openFromShelf(tester, book.id);
      expect(_counter(tester), '1 / 2');
      await _close(tester);
      expect(_line(1, 2), findsOneWidget);

      await _openFromContinue(tester, book.id);
      expect(_counter(tester), '1 / 2');
      // The save of the new page stays pending, as on a phone.
      rig.held.hold = true;
      _viewport(tester).properties.onIncrease!();
      await settle(tester);
      expect(_counter(tester), '2 / 2');
      _finishAction(tester)();
      await settle(tester);

      expect(find.byKey(const Key('reader-fin-title')), findsOneWidget);
      expect(rig.store.place(book.id).finished, isTrue);

      await tester.tap(find.byKey(const Key('reader-fin-library')));
      await settle(tester);

      expect(rig.nav.current, const TabRoute('library'));
      expect(_keepEyebrow, findsOneWidget);
      expect(_line(1, 1), findsOneWidget);
      expect(_line(1, 2), findsNothing);

      rig.held.release();
      await settle(tester);
      expect(rig.store.place(book.id).finished, isTrue);
      final raw = jsonDecode(rig.held.values['place:${book.id}']!) as Map;
      expect(raw['finished'], true);
      expect(_line(1, 1), findsOneWidget);
    });

    testWidgets(
      'tapping Library twice in a row on Fin navigates to library once',
      (tester) async {
        _view(tester);
        final rig = await _rig();
        final book = await _shortBook(rig.store, 'Corto', 100);
        await _pumpHost(tester, rig);

        await _openFromShelf(tester, book.id);
        _finishAction(tester)();
        await settle(tester);
        expect(find.byKey(const Key('reader-fin-library')), findsOneWidget);

        final libraryBtn = tester.widget<NochePrimaryButton>(
          find.byKey(const Key('reader-fin-library')),
        );
        libraryBtn.onPressed!();
        libraryBtn.onPressed!();
        await settle(tester);

        expect(rig.nav.backs, 0);
        expect(rig.nav.routes.whereType<TabRoute>(), [
          const TabRoute('library'),
        ]);
        expect(rig.nav.current, const TabRoute('library'));
      },
    );

    testWidgets(
      'footer arrows navigate, Fin hides audio/minutes, Read again resets to page 1, A1 writes zero word records, and reopen preserves Read ✓',
      (tester) async {
        _view(tester);
        final rig = await _rig();
        final book = await _longBook(rig.store, 'Largo', 200);
        final story = await rig.store.add(
          now: 300,
          title: 'La casa',
          body: 'La casa es azul.',
          generated: true,
        );
        await _pumpHost(tester, rig);

        await _openFromShelf(tester, book.id);
        expect(_counter(tester), '1 / 2');

        // Next arrow goes from page 1 -> page 2.
        await tester.tap(find.byKey(const Key('reader-next-page')));
        await settle(tester);
        expect(_counter(tester), '2 / 2');

        // Next arrow from last page enters "Fin".
        await tester.tap(find.byKey(const Key('reader-next-page')));
        await settle(tester);
        expect(find.byKey(const Key('reader-fin-title')), findsOneWidget);
        expect(find.text(LibraryWording.readerFin), findsOneWidget);
        expect(find.text(book.title), findsOneWidget);
        expect(find.textContaining('min'), findsNothing);
        expect(rig.store.place(book.id).finished, isTrue);

        // A1/unverified learner: zero word records, while ProgressStore.markRead is recorded.
        expect(rig.services.progress.words, isEmpty);
        expect(rig.store.place(book.id).words, isEmpty);
        expect(rig.services.progress.hasRead(book.id), isTrue);

        // Back arrow on Fin returns to page 2 while keeping finished == true.
        await tester.tap(find.byKey(const Key('reader-prev-page')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('reader-fin-title')), findsNothing);
        expect(_counter(tester), '2 / 2');
        expect(rig.store.place(book.id).finished, isTrue);

        // Return to Fin, then tap Read again -> jumps to page 1.
        await tester.tap(find.byKey(const Key('reader-next-page')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('reader-fin-title')), findsOneWidget);
        await tester.tap(find.byKey(const Key('reader-fin-again')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('reader-fin-title')), findsNothing);
        expect(_counter(tester), '1 / 2');
        expect(rig.store.place(book.id).finished, isTrue);

        // Advance to end, finish again, and return to Library.
        await tester.tap(find.byKey(const Key('reader-next-page')));
        await settle(tester);
        await tester.tap(find.byKey(const Key('reader-next-page')));
        await settle(tester);
        await tester.tap(find.byKey(const Key('reader-fin-library')));
        await settle(tester);

        expect(
          find.byKey(Key('library-read-badge:${book.id}')),
          findsOneWidget,
        );
        expect(find.text(LibraryWording.readBadge), findsOneWidget);

        // Reopening the finished book starts on page 1 and preserves finished + Read ✓.
        await _openFromShelf(tester, book.id);
        expect(_counter(tester), '1 / 2');
        expect(rig.store.place(book.id).finished, isTrue);
        await _close(tester);
        expect(
          find.byKey(Key('library-read-badge:${book.id}')),
          findsOneWidget,
        );

        // Generated story also shows Read ✓ badge once finished.
        await _openFromShelf(tester, story.id);
        await tester.tap(find.byKey(const Key('reader-next-page')));
        await settle(tester);
        await tester.tap(find.byKey(const Key('reader-fin-library')));
        await settle(tester);
        expect(
          find.byKey(Key('library-read-badge:${story.id}')),
          findsOneWidget,
        );
        expect(rig.services.progress.hasRead(story.id), isTrue);
        expect(rig.store.place(story.id).words, isEmpty);
      },
    );
  });

  group('ReadingStore.savePlace', () {
    test('place is the new place at once, and changes says so', () async {
      final held = _HeldWritesStore();
      final store = ReadingStore(held);
      final seen = <String>[];
      final sub = store.changes.listen(seen.add);
      addTearDown(sub.cancel);
      held.hold = true;

      final write = store.savePlace(
        'a',
        const ReadingPlace(page: 3, finished: true, totalPages: 4),
      );

      expect(store.place('a').finished, isTrue);
      expect(store.place('a').page, 3);
      await Future<void>.delayed(Duration.zero);
      expect(seen, ['a']);

      held.release();
      await write;
      final raw = jsonDecode(held.values['place:a']!) as Map;
      expect(raw['finished'], true);
      expect(raw['page'], 3);
      expect(store.place('a').finished, isTrue);
    });
  });
}
