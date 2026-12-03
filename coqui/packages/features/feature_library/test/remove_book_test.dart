import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_library/src/reading.dart';
import 'package:feature_library/src/reading_home.dart';
import 'package:feature_library/src/story_generator.dart';
import 'package:feature_library/src/wording.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart' show TestCourse, settle;

/// A store whose writes to [failKey] fail, as a full device does.
class _FailingStore extends FakeKeyValueStore {
  _FailingStore(this.failKey);

  final String failKey;
  bool failing = false;

  @override
  Future<void> write(String key, String value) {
    if (failing && key == failKey) throw StateError('full');
    return super.write(key, value);
  }
}

/// A store whose next write to [key] waits until [release] is called.
class _SlowStore extends FakeKeyValueStore {
  _SlowStore(this.key);

  final String key;
  Completer<void>? _gate;
  bool _armed = false;

  void hold() {
    _gate = Completer<void>();
    _armed = true;
  }

  void release() => _gate?.complete();

  @override
  Future<void> write(String k, String value) async {
    if (_armed && k == key) {
      _armed = false;
      await _gate!.future;
    }
    return super.write(k, value);
  }
}

Future<ReadingText> _addBook(ReadingStore store, int now, String title) =>
    store.add(
      now: now,
      title: title,
      body: 'Uno. Dos. Tres.',
      generated: false,
      chapters: const [
        ReadingChapter(title: 'Uno', paragraphs: ['Uno. Dos. Tres.']),
      ],
    );

Future<void> _pumpHome(WidgetTester tester, Services services) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.pumpWidget(
    MaterialApp(
      home: ReadingHome(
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
  );
  await settle(tester);
}

Future<Services> _services() async {
  final course = TestCourse();
  await course.load();
  return fakeServices(course: course, pictures: FakePictureSource());
}

void main() {
  group('ReadingStore.remove', () {
    test(
      'takes the text, its body, chapters and place, and nothing else',
      () async {
        final kv = FakeKeyValueStore();
        final store = ReadingStore(kv);
        final gone = await _addBook(store, 100, 'Gone');
        final kept = await _addBook(store, 200, 'Kept');
        await store.savePlace(gone.id, const ReadingPlace(page: 2));
        await store.savePlace(kept.id, const ReadingPlace(page: 1));

        expect(await store.remove(gone.id), isTrue);

        expect(store.texts().map((t) => t.id), [kept.id]);
        expect(store.text(gone.id), isNull);
        expect(kv.values.containsKey(ReadingStore.bodyKeyFor(gone.id)), false);
        expect(
          kv.values.containsKey(ReadingStore.chaptersKeyFor(gone.id)),
          false,
        );
        expect(kv.values.containsKey('place:${gone.id}'), false);

        expect(store.text(kept.id)!.body, 'Uno. Dos. Tres.');
        expect(store.text(kept.id)!.chapters, hasLength(1));
        expect(store.place(kept.id).page, 1);
      },
    );

    test('an unknown id removes nothing', () async {
      final store = ReadingStore(FakeKeyValueStore());
      final kept = await _addBook(store, 100, 'Kept');
      expect(await store.remove('nope'), isFalse);
      expect(store.texts().map((t) => t.id), [kept.id]);
      expect(await ReadingStore(FakeKeyValueStore()).remove('nope'), isFalse);
    });

    test('a failed index write throws and keeps the text whole', () async {
      final kv = _FailingStore('texts');
      final store = ReadingStore(kv);
      final book = await _addBook(store, 100, 'Stays');
      kv.failing = true;

      await expectLater(
        store.remove(book.id),
        throwsA(isA<ReadingStorageFullException>()),
      );

      expect(store.texts().map((t) => t.id), [book.id]);
      expect(store.text(book.id)!.body, 'Uno. Dos. Tres.');
      expect(store.text(book.id)!.chapters, hasLength(1));
    });
  });

  group('Removing from the shelf', () {
    testWidgets('holding a book, then Remove, takes it off the shelf', (
      tester,
    ) async {
      final services = await _services();
      final store = ReadingStore(services.storage(ReadingStore.space));
      final book = await _addBook(store, 100, 'Mi libro');
      await _pumpHome(tester, services);

      await tester.longPress(find.byKey(ValueKey('library-book:${book.id}')));
      await tester.pumpAndSettle();

      expect(find.text(LibraryWording.removeBookTitle), findsOneWidget);
      expect(find.text(LibraryWording.removeBody), findsOneWidget);

      await tester.tap(find.byKey(const Key('library-remove-confirm')));
      await settle(tester);
      await tester.pumpAndSettle();

      expect(find.byKey(ValueKey('library-book:${book.id}')), findsNothing);
      expect(find.text(LibraryWording.removeBookTitle), findsNothing);
      expect(find.text(LibraryWording.emptyShelfBooks), findsOneWidget);
      expect(store.texts(), isEmpty);
    });

    testWidgets('Cancel keeps the book', (tester) async {
      final services = await _services();
      final store = ReadingStore(services.storage(ReadingStore.space));
      final book = await _addBook(store, 100, 'Mi libro');
      await _pumpHome(tester, services);

      await tester.longPress(find.byKey(ValueKey('library-book:${book.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('library-remove-cancel')));
      await tester.pumpAndSettle();

      expect(find.text(LibraryWording.removeBookTitle), findsNothing);
      expect(find.byKey(ValueKey('library-book:${book.id}')), findsOneWidget);
      expect(store.texts().map((t) => t.id), [book.id]);
    });

    testWidgets('a tap still opens the book, not the sheet', (tester) async {
      final nav = FakeNavigator();
      final course = TestCourse();
      await course.load();
      final services = fakeServices(
        course: course,
        pictures: FakePictureSource(),
        nav: nav,
      );
      final store = ReadingStore(services.storage(ReadingStore.space));
      final book = await _addBook(store, 100, 'Mi libro');
      await _pumpHome(tester, services);

      await tester.tap(find.byKey(ValueKey('library-book:${book.id}')));
      await tester.pumpAndSettle();

      expect(find.text(LibraryWording.removeBookTitle), findsNothing);
      expect(nav.routes.last, BookRoute(book.id));
    });

    testWidgets('a story asks "Remove this story?" and goes too', (
      tester,
    ) async {
      final services = await _services();
      final store = ReadingStore(services.storage(ReadingStore.space));
      final story = await store.add(
        now: 100,
        title: 'La casa',
        body: 'La casa es azul.',
        generated: true,
      );
      await _pumpHome(tester, services);

      await tester.longPress(find.byKey(ValueKey('library-book:${story.id}')));
      await tester.pumpAndSettle();
      expect(find.text(LibraryWording.removeStoryTitle), findsOneWidget);

      await tester.tap(find.byKey(const Key('library-remove-confirm')));
      await settle(tester);
      await tester.pumpAndSettle();

      expect(find.byKey(ValueKey('library-book:${story.id}')), findsNothing);
      expect(store.texts(), isEmpty);
    });

    testWidgets('a failed remove keeps the sheet open and says so', (
      tester,
    ) async {
      final kv = _FailingStore('texts');
      final course = TestCourse();
      await course.load();
      final services = fakeServices(
        course: course,
        pictures: FakePictureSource(),
        storage: (_) => kv,
      );
      final store = ReadingStore(kv);
      final book = await _addBook(store, 100, 'Mi libro');
      await _pumpHome(tester, services);

      await tester.longPress(find.byKey(ValueKey('library-book:${book.id}')));
      await tester.pumpAndSettle();
      kv.failing = true;
      await tester.tap(find.byKey(const Key('library-remove-confirm')));
      await settle(tester);

      expect(find.text(LibraryWording.removeFailed), findsOneWidget);
      expect(find.text(LibraryWording.removeBookTitle), findsOneWidget);
      expect(store.texts().map((t) => t.id), [book.id]);
    });

    testWidgets(
      'a failed BookFileStore.deleteBook keeps the sheet open and keeps the book on the shelf',
      (tester) async {
        final kv = FakeKeyValueStore();
        final files = FakeBookFileStore();
        final course = TestCourse();
        await course.load();
        final clk = FakeClock();
        final services = Services(
          progress: FakeProgressStore(clock: clk, language: course.language),
          course: course,
          clips: FakeClipPlayer(),
          speech: FakeSpeechListener(),
          call: FakeCallSession(),
          nav: FakeNavigator(),
          clock: clk,
          rng: FakeRng(),
          haptics: FakeHaptics(),
          info: FakeAppInfo(),
          pictures: FakePictureSource(),
          storage: (_) => kv,
          entitlements: FakeEntitlements(),
          bookFiles: files,
        );
        final store = ReadingStore(kv, bookFiles: files);
        final book = await _addBook(store, 100, 'Mi libro');
        await _pumpHome(tester, services);

        files.deleteError = StateError('disk delete failed');
        await tester.longPress(find.byKey(ValueKey('library-book:${book.id}')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('library-remove-confirm')));
        await settle(tester);

        expect(find.text(LibraryWording.removeFailed), findsOneWidget);
        expect(find.text(LibraryWording.removeBookTitle), findsOneWidget);
        expect(store.texts().map((t) => t.id), [book.id]);
        expect(files.books.containsKey(book.id), isTrue);
      },
    );

    testWidgets('the sheet cannot be closed while removing, and the shelf '
        'follows once it ends', (tester) async {
      final kv = _SlowStore('texts');
      final course = TestCourse();
      await course.load();
      final services = fakeServices(
        course: course,
        pictures: FakePictureSource(),
        storage: (_) => kv,
      );
      final store = ReadingStore(kv);
      final book = await _addBook(store, 100, 'Mi libro');
      await _pumpHome(tester, services);

      await tester.longPress(find.byKey(ValueKey('library-book:${book.id}')));
      await tester.pumpAndSettle();
      kv.hold();
      await tester.tap(find.byKey(const Key('library-remove-confirm')));
      await tester.pump();

      // Scrim tap and system back are both ignored mid-removal.
      await tester.tapAt(const Offset(195, 40));
      await tester.pumpAndSettle();
      expect(find.text(LibraryWording.removeBookTitle), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(LibraryWording.removeBookTitle), findsOneWidget);

      kv.release();
      await settle(tester);
      await tester.pumpAndSettle();

      expect(find.text(LibraryWording.removeBookTitle), findsNothing);
      expect(find.byKey(ValueKey('library-book:${book.id}')), findsNothing);
      expect(store.texts(), isEmpty);
    });

    testWidgets('a text already gone closes the sheet and leaves the shelf', (
      tester,
    ) async {
      final services = await _services();
      final store = ReadingStore(services.storage(ReadingStore.space));
      final book = await _addBook(store, 100, 'Mi libro');
      await _pumpHome(tester, services);

      await tester.longPress(find.byKey(ValueKey('library-book:${book.id}')));
      await tester.pumpAndSettle();
      expect(await store.remove(book.id), isTrue);
      await tester.tap(find.byKey(const Key('library-remove-confirm')));
      await settle(tester);
      await tester.pumpAndSettle();

      expect(find.text(LibraryWording.removeBookTitle), findsNothing);
      expect(find.byKey(ValueKey('library-book:${book.id}')), findsNothing);
      expect(find.text(LibraryWording.emptyShelfBooks), findsOneWidget);
    });

    testWidgets('removing the book being read takes Continue reading too', (
      tester,
    ) async {
      final services = await _services();
      final store = ReadingStore(services.storage(ReadingStore.space));
      final book = await _addBook(store, 100, 'Mi libro');
      await store.savePlace(
        book.id,
        const ReadingPlace(page: 1, openedAt: 200),
      );
      await _pumpHome(tester, services);
      expect(find.text(LibraryWording.continueReading), findsOneWidget);

      await tester.longPress(
        find.byKey(ValueKey('library-book:${book.id}')).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('library-remove-confirm')));
      await settle(tester);
      await tester.pumpAndSettle();

      expect(find.text(LibraryWording.continueReading), findsNothing);
      expect(find.textContaining('Keep reading'), findsNothing);
      expect(store.texts(), isEmpty);
    });

    testWidgets('a screen reader gets "Remove from library" on each item', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final services = await _services();
      final store = ReadingStore(services.storage(ReadingStore.space));
      final book = await _addBook(store, 100, 'Mi libro');
      await _pumpHome(tester, services);

      final node = tester.getSemantics(
        find.byKey(ValueKey('library-book:${book.id}')),
      );
      final data = node.getSemanticsData();
      final labels = [
        for (final id in data.customSemanticsActionIds ?? const <int>[])
          CustomSemanticsAction.getAction(id)?.label,
      ];
      expect(labels, contains(LibraryWording.removeFromLibrary));
      handle.dispose();
    });
  });
}
