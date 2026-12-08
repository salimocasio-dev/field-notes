import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_library/feature_library.dart';
import 'package:feature_library/src/import_screen.dart';
import 'package:feature_library/src/motion.dart';
import 'package:feature_library/src/reading.dart';
import 'package:feature_library/src/reading_home.dart';
import 'package:feature_library/src/text_reader.dart';
import 'package:feature_library/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../tool/dev_main.dart';
import 'support.dart' show Rig, settle;

Future<void> ready(WidgetTester tester) async {
  await settle(tester);
  await tester.pump(const Duration(milliseconds: 300));
  await settle(tester);
}

void main() {
  test('the module owns Biblioteca, import, and book routes', () {
    final rig = Rig();
    const module = LibraryModule();
    expect(module.id, 'library');
    expect(module.tab(rig.services).label, CoquiLabels.library);
    expect(
      module.screenFor(const BookRoute('uno'), rig.services),
      isA<TextReader>(),
    );
    expect(
      module.screenFor(const ImportRoute(), rig.services),
      isA<ImportScreen>(),
    );
    for (final route in <AppRoute>[
      const StoryRoute('uno'),
      const StoryRoute('uno', listen: true),
      const ReviewRoute(),
      const LevelCheckRoute(),
      const CallRoute('casa'),
      const VoiceTestRoute(),
      const TabRoute('library'),
    ]) {
      expect(module.screenFor(route, rig.services), isNull, reason: '$route');
    }
  });

  testWidgets('the shelf leaves finished course transcripts out', (
    tester,
  ) async {
    final rig = Rig()..played(['uno']);
    const module = LibraryModule();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(builder: module.tab(rig.services).builder),
        ),
      ),
    );
    await ready(tester);
    expect(find.byType(ReadingHome), findsOneWidget);
    expect(find.byKey(const Key('library-home')), findsOneWidget);
    expect(find.text(LibraryWording.newStoryLocked), findsOneWidget);
    expect(find.byKey(const Key('library-write-story')), findsNothing);
    expect(find.text(LibraryWording.addYourOwnPill), findsOneWidget);
    expect(find.text('Uno'), findsNothing);
    expect(rig.course.bookAsked, isEmpty);
  });

  testWidgets('the dev shelf generates a story using a chosen practice word', (
    tester,
  ) async {
    await tester.pumpWidget(devApp());
    await ready(tester);
    expect(find.byType(NocheTabBar), findsOneWidget);
    expect(find.byKey(const Key('library-home')), findsOneWidget);
    await tester.tap(find.byKey(const Key('library-write-story')));
    await ready(tester);
    await tester.enterText(find.byType(TextFormField), 'jugo');
    await tester.tap(find.byKey(const Key('library-write-story-submit')));
    await tester.pumpAndSettle();
    await tester.pump(
      LibraryMotion.shelfInsertAfter +
          LibraryMotion.shelfInsertFadeDelay +
          NocheMotion.move,
    );
    await tester.pumpAndSettle();

    // New story lands on the shelf with a NEW tag; learner stays on Library.
    expect(find.byType(ReadingHome), findsOneWidget);
    expect(find.byType(NocheTabBar), findsOneWidget);
    expect(find.byType(TextReader), findsNothing);
    expect(find.text(LibraryWording.newStoryTag.toUpperCase()), findsOneWidget);

    final newTagFinder = find.text(LibraryWording.newStoryTag.toUpperCase());
    await tester.tap(newTagFinder);
    await ready(tester);
    expect(find.byType(TextReader), findsOneWidget);
    expect(find.byType(NocheTabBar), findsNothing);
    expect(find.byType(Image), findsNothing);
    expect(find.byKey(const Key('reader-page-counter')), findsOneWidget);

    await tester.tap(find.byKey(const Key('reader-close-button')));
    await ready(tester);
    expect(find.byType(NocheTabBar), findsOneWidget);
    expect(find.text('STORIES'), findsOneWidget);
    expect(find.text(LibraryWording.newStoryTag.toUpperCase()), findsNothing);
  });

  testWidgets('learner with no words sees locked slot and cannot open sheet', (
    tester,
  ) async {
    await tester.pumpWidget(devApp(options: const DevOptions(seed: 'vacio')));
    await ready(tester);
    expect(find.text(LibraryWording.newStoryLocked), findsOneWidget);
    expect(find.byKey(const Key('library-write-story')), findsNothing);

    await tester.tap(find.text(LibraryWording.newStoryLocked));
    await ready(tester);
    expect(find.byType(TextFormField), findsNothing);
    expect(find.text(LibraryWording.writeMyStory), findsNothing);
    expect(find.byType(TextReader), findsNothing);
  });

  testWidgets(
    'a pre-stored book resumes its saved page before A2 via Continue reading and the shelf book cover',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final nav = DevNavigator();
      final clock = FakeClock();
      final services = fakeServices(clock: clock, nav: nav);
      final store = ReadingStore(services.storage(ReadingStore.space));
      final body = List.generate(
        180,
        (i) => 'Palabra número ${i + 1} en una frase sencilla.',
      ).join(' ');
      final book = await store.add(
        now: 100,
        title: 'Mi cuaderno',
        body: body,
        generated: false,
      );
      await store.savePlace(
        book.id,
        const ReadingPlace(page: 0, openedAt: 200),
      );

      const module = LibraryModule();
      await tester.pumpWidget(
        MaterialApp(
          home: ValueListenableBuilder<AppRoute?>(
            valueListenable: nav.current,
            builder: (context, route, _) {
              if (route is BookRoute) {
                return module.screenFor(route, services)!;
              }
              return ReadingHome(services: services);
            },
          ),
        ),
      );
      await ready(tester);
      final bookShelfKey = ValueKey('library-book:${book.id}');
      expect(find.byKey(bookShelfKey), findsOneWidget);
      expect(find.text('Continue reading'), findsOneWidget);

      await tester.ensureVisible(find.byKey(bookShelfKey));
      await tester.tap(find.byKey(bookShelfKey));
      await ready(tester);
      expect(find.byType(TextReader), findsOneWidget);
      final totalPages = store.place(book.id).totalPages;
      expect(totalPages, isNotNull);
      expect(totalPages!, greaterThan(1));
      expect(find.byKey(const Key('reader-page-counter')), findsOneWidget);
      expect(find.text('1 / $totalPages'), findsOneWidget);

      // Tap outer right fifth to advance to page 2.
      final readerRect = tester.getRect(find.byType(TextReader));
      await tester.tapAt(Offset(readerRect.right - 20, readerRect.center.dy));
      await ready(tester);
      expect(find.text('2 / $totalPages'), findsOneWidget);

      await tester.tap(find.byKey(const Key('reader-close-button')));
      await ready(tester);

      expect(find.byType(ReadingHome), findsOneWidget);
      expect(find.byKey(bookShelfKey), findsOneWidget);
      expect(find.textContaining('Page 2 of $totalPages'), findsOneWidget);
      expect(store.place(book.id).words, isEmpty);

      await tester.tap(find.text('Continue reading'));
      await ready(tester);
      expect(find.byType(TextReader), findsOneWidget);
      expect(find.text('2 / $totalPages'), findsOneWidget);
    },
  );

  testWidgets('a text that is not there says so in one line; the X goes back', (
    tester,
  ) async {
    for (final id in ['biblioteca-gone', 'no-such-book']) {
      final rig = Rig();
      const module = LibraryModule();
      await tester.pumpWidget(
        MaterialApp(home: module.screenFor(BookRoute(id), rig.services)!),
      );
      await ready(tester);
      expect(find.text(ReaderTexts.textUnavailable), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.tap(find.byKey(const Key('reader-close-button')));
      expect(rig.nav.routes, isEmpty);
      expect(rig.nav.backs, 1, reason: id);
    }
  });

  testWidgets('an existing book route opens the book\'s lines as text', (
    tester,
  ) async {
    final rig = Rig();
    const module = LibraryModule();
    await tester.pumpWidget(
      MaterialApp(
        home: module.screenFor(const BookRoute('uno'), rig.services)!,
      ),
    );
    await ready(tester);
    expect(find.textContaining(' / '), findsOneWidget);
    expect(
      find.textContaining('Me llamo Carmen', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets(
    'a word tap plays only its recorded word and credits one audible ear meeting',
    (tester) async {
      final course = _WordCatalog();
      final clips = FakeClipPlayer();
      final progress = FakeProgressStore();
      final services = fakeServices(
        course: course,
        clips: clips,
        progress: progress,
      );
      final store = ReadingStore(services.storage(ReadingStore.space));
      final text = await store.add(
        now: 0,
        title: 'Prueba',
        body: '¡Casa!',
        generated: false,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: TextReader(services: services, id: text.id),
        ),
      );
      await ready(tester);

      final rich = find.text('¡Casa!', findRichText: true);
      expect(rich, findsOneWidget);
      final box = tester.getRect(rich);
      final point = Offset(box.left + 24, box.top + 18);
      await tester.tapAt(point);
      await ready(tester);
      expect(clips.played, ['one-word']);
      expect(progress.word('casa')?.oida, 1);
      expect(progress.hasRead(text.id), isFalse);
      expect(store.place(text.id).words, isEmpty);

      // Tap elsewhere to dismiss the bubble, then tap word again while muted.
      await tester.tapAt(Offset(box.left + 2, box.bottom + 80));
      await ready(tester);

      clips.muted = true;
      await tester.tapAt(point);
      await ready(tester);
      expect(progress.word('casa')?.oida, 1);
    },
  );

  testWidgets('verified A2 enables encountered vocabulary and completion', (
    tester,
  ) async {
    final progress = FakeProgressStore();
    progress.import(
      jsonEncode({
        ...progress.raw,
        'nivel': {'cefr': 'A2'},
      }),
    );
    final services = fakeServices(progress: progress);
    final store = ReadingStore(services.storage(ReadingStore.space));
    final text = await store.add(
      now: 0,
      title: 'Prueba',
      body: '¡Hola! ¡Hola, casa!',
      generated: false,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: TextReader(services: services, id: text.id),
      ),
    );
    await ready(tester);
    expect(store.place(text.id).words, {'hola', 'casa'});
    final readerRect = tester.getRect(find.byType(TextReader));
    await tester.tapAt(Offset(readerRect.right - 20, readerRect.center.dy));
    await ready(tester);
    expect(progress.hasRead(text.id), isTrue);
  });

  testWidgets(
    'unverified and A1 learners record markRead on Fin without word records',
    (tester) async {
      Future<void> advanceToFin() async {
        for (
          var i = 0;
          i < 10 &&
              find.byKey(const Key('reader-fin-title')).evaluate().isEmpty;
          i++
        ) {
          await tester.tap(find.byKey(const Key('reader-next-page')));
          await ready(tester);
        }
        expect(find.byKey(const Key('reader-fin-title')), findsOneWidget);
      }

      // (a) No level result (levelResult == null): markRead recorded on Fin,
      //     with encountered reading words and progress.words remaining empty.
      final unverifiedProgress = _NullLevelProgressStore();
      expect(unverifiedProgress.levelResult, isNull);
      final unverifiedServices = fakeServices(progress: unverifiedProgress);
      final unverifiedStore = ReadingStore(
        unverifiedServices.storage(ReadingStore.space),
      );
      final unverifiedText = await unverifiedStore.add(
        now: 0,
        title: 'Prueba sin nivel',
        body: '¡Hola! ¡Hola, casa!',
        generated: true,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: TextReader(
            key: ValueKey(unverifiedText.id),
            services: unverifiedServices,
            id: unverifiedText.id,
          ),
        ),
      );
      await ready(tester);
      expect(unverifiedProgress.hasRead(unverifiedText.id), isFalse);
      expect(unverifiedStore.place(unverifiedText.id).words, isEmpty);

      await advanceToFin();
      expect(unverifiedProgress.hasRead(unverifiedText.id), isTrue);
      expect(unverifiedStore.place(unverifiedText.id).finished, isTrue);
      expect(unverifiedStore.place(unverifiedText.id).words, isEmpty);
      expect(unverifiedProgress.words, isEmpty);

      // (b) Explicit A1 level result: markRead recorded on Fin, zero word records.
      final a1Progress = FakeProgressStore();
      a1Progress.import(
        jsonEncode({
          ...a1Progress.raw,
          'nivel': {'cefr': 'A1'},
        }),
      );
      expect(a1Progress.levelResult?['cefr'], 'A1');
      final a1Services = fakeServices(progress: a1Progress);
      final a1Store = ReadingStore(a1Services.storage(ReadingStore.space));
      final a1Text = await a1Store.add(
        now: 1,
        title: 'Prueba A1',
        body: '¡Hola! ¡Hola, casa!',
        generated: false,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: TextReader(
            key: ValueKey(a1Text.id),
            services: a1Services,
            id: a1Text.id,
          ),
        ),
      );
      await ready(tester);
      expect(a1Progress.hasRead(a1Text.id), isFalse);
      expect(a1Store.place(a1Text.id).words, isEmpty);

      await advanceToFin();
      expect(a1Progress.hasRead(a1Text.id), isTrue);
      expect(a1Store.place(a1Text.id).finished, isTrue);
      expect(a1Store.place(a1Text.id).words, isEmpty);
      expect(a1Progress.words, isEmpty);

      // (c) Course book via LibraryModule with no level result records markRead
      //     while keeping progress.words empty.
      final rig = Rig(progress: _NullLevelProgressStore());
      expect(rig.store.levelResult, isNull);
      const module = LibraryModule();
      await tester.pumpWidget(
        MaterialApp(
          home: module.screenFor(const BookRoute('uno'), rig.services)!,
        ),
      );
      await ready(tester);
      expect(rig.store.hasRead('uno'), isFalse);

      await advanceToFin();
      expect(rig.store.hasRead('uno'), isTrue);
      expect(rig.store.words, isEmpty);
    },
  );
}

class _NullLevelProgressStore extends FakeProgressStore {
  @override
  Map<String, dynamic>? get levelResult => null;
}

class _WordCatalog extends FakeCourseCatalog {
  @override
  RepasoData get repaso => RepasoData(
    sentences: [],
    words: [
      RepasoWord(
        word: 'casa',
        place: 'casa',
        scoring: RepasoScoring.cual,
        solo: 'one-word',
      ),
    ],
  );

  @override
  ClipInfo? clip(String id) => id == 'one-word'
      ? ClipInfo(
          id: id,
          who: 'narr',
          text: 'Casa.',
          startMs: 0,
          endMs: 500,
          url: '',
        )
      : super.clip(id);
}
