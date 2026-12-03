import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_library/feature_library.dart';
import 'package:feature_library/src/book_importer.dart';
import 'package:feature_library/src/reading.dart';
import 'package:feature_library/src/reading_home.dart';
import 'package:feature_library/src/story_generator.dart';
import 'package:feature_library/src/text_reader.dart';
import 'package:feature_library/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart' show TestCourse, TimedClips, settle;

class _QuotaDropKeyValueStore extends FakeKeyValueStore {
  _QuotaDropKeyValueStore({this.dropKeyPrefix});

  final String? dropKeyPrefix;
  bool failing = false;

  @override
  Future<void> write(String key, String value) {
    if (failing || (dropKeyPrefix != null && key.startsWith(dropKeyPrefix!))) {
      return Future<void>.value();
    }
    return super.write(key, value);
  }
}

class _CountingGateBookFileStore implements BookFileStore {
  _CountingGateBookFileStore(this.inner, {this.gatedId, this.gate});

  final FakeBookFileStore inner;
  final String? gatedId;
  final Completer<void>? gate;
  final List<String> reads = [];
  final List<String> deletes = [];

  @override
  Future<void> writeBook(String id, String content) =>
      inner.writeBook(id, content);

  @override
  Future<String?> readBook(String id) async {
    reads.add(id);
    if (id == gatedId && gate != null && !gate!.isCompleted) {
      await gate!.future;
    }
    return inner.readBook(id);
  }

  @override
  Future<void> deleteBook(String id) async {
    deletes.add(id);
    await inner.deleteBook(id);
  }
}

Services _buildServices({
  required KeyValueStore Function(String space) storage,
  ImportFilePicker? filePicker,
  BookFileStore? bookFiles,
  ProgressStore? progress,
  CourseCatalog? course,
  Clock? clock,
}) {
  final clk = clock ?? FakeClock();
  final cat = course ?? TestCourse();
  return Services(
    progress: progress ?? FakeProgressStore(clock: clk, language: cat.language),
    course: cat,
    clips: TimedClips(),
    speech: FakeSpeechListener(),
    call: FakeCallSession(),
    nav: FakeNavigator(),
    clock: clk,
    rng: FakeRng(),
    haptics: FakeHaptics(),
    info: FakeAppInfo(),
    pictures: FakePictureSource(),
    storage: storage,
    entitlements: FakeEntitlements(),
    filePicker: filePicker,
    bookFiles: bookFiles,
  );
}

void main() {
  group('ReadingStore with BookFileStore', () {
    test('stores bodies in BookFileStore, sets bodyFile: true, and supports cold-start async reads', () async {
      final kv = FakeKeyValueStore();
      final files = FakeBookFileStore();
      final store = ReadingStore(kv, bookFiles: files);

      final added = await store.add(
        now: 500,
        title: 'El faro',
        body: 'La luz del faro.\n\nEl mar está tranquilo.',
        generated: false,
        format: LibraryWording.formatTxt,
        byteSize: 40,
        importedAt: 500,
        estimatedPages: 1,
      );

      expect(
        files.books[added.id],
        'La luz del faro.\n\nEl mar está tranquilo.',
      );
      expect(kv.read(ReadingStore.bodyKeyFor(added.id)), isNull);

      final rawIndex = jsonDecode(kv.read('texts')!) as List;
      final addedIndex = rawIndex.single as Map;
      expect(addedIndex['bodyFile'], isTrue);
      expect(addedIndex.containsKey('body'), isFalse);
      expect(addedIndex.containsKey('bodyKey'), isFalse);

      // Fresh BookFileStore instance simulates cold start (empty Expando cache).
      final coldFiles = FakeBookFileStore(books: Map.of(files.books));
      final coldStore = ReadingStore(kv, bookFiles: coldFiles);

      // Before async load, sync reads miss uncached bodyFile entries.
      expect(coldStore.text(added.id), isNull);
      expect(coldStore.texts(), isEmpty);

      final loadedOne = await coldStore.loadText(added.id);
      expect(loadedOne, isNotNull);
      expect(loadedOne!.body, 'La luz del faro.\n\nEl mar está tranquilo.');

      // Now cached for synchronous reads too.
      expect(
        coldStore.text(added.id)?.body,
        'La luz del faro.\n\nEl mar está tranquilo.',
      );

      // Fresh store again to verify loadTexts() cold-start path.
      final coldFiles2 = FakeBookFileStore(books: Map.of(files.books));
      final coldStore2 = ReadingStore(kv, bookFiles: coldFiles2);
      final loadedAll = await coldStore2.loadTexts();
      expect(loadedAll.map((t) => t.id), [added.id]);
      expect(
        loadedAll.single.body,
        'La luz del faro.\n\nEl mar está tranquilo.',
      );
      expect(coldStore2.texts().map((t) => t.id), [added.id]);
    });

    test('reads legacy bodyKey and inline body entries alongside BookFileStore and preserves uncached entries on add', () async {
      final kv = FakeKeyValueStore();
      await kv.write(ReadingStore.bodyKeyFor('biblioteca-kv-1'), 'En KV.');
      await kv.write(
        'texts',
        jsonEncode([
          {
            'id': 'biblioteca-file-0',
            'title': 'En archivo',
            'bodyFile': true,
            'generated': false,
          },
          {
            'id': 'biblioteca-kv-1',
            'title': 'En clave',
            'bodyKey': 'body:biblioteca-kv-1',
            'generated': false,
          },
          {
            'id': 'biblioteca-inline-2',
            'title': 'En línea',
            'body': 'En línea.',
            'generated': false,
          },
        ]),
      );

      final files = FakeBookFileStore(
        books: {'biblioteca-file-0': 'En archivo.'},
      );
      final store = ReadingStore(kv, bookFiles: files);

      // Before async load: legacy entries still read synchronously.
      expect(store.texts().map((t) => t.id), [
        'biblioteca-kv-1',
        'biblioteca-inline-2',
      ]);
      expect(store.text('biblioteca-kv-1')?.body, 'En KV.');
      expect(store.text('biblioteca-inline-2')?.body, 'En línea.');

      // Adding a new book preserves the uncached bodyFile entry and legacy entries verbatim.
      final added = await store.add(
        now: 900,
        title: 'Nuevo libro',
        body: 'Texto nuevo.',
        generated: false,
      );

      final rawIndex = jsonDecode(kv.read('texts')!) as List;
      expect(rawIndex.length, 4);
      final byId = {
        for (final entry in rawIndex.cast<Map>()) entry['id'] as String: entry,
      };
      expect(byId[added.id]?['bodyFile'], isTrue);
      expect(byId['biblioteca-file-0']?['bodyFile'], isTrue);
      expect(byId['biblioteca-kv-1']?['bodyKey'], 'body:biblioteca-kv-1');
      expect(byId['biblioteca-inline-2']?['body'], 'En línea.');

      final loaded = await store.loadTexts();
      expect(loaded.map((t) => t.id), [
        added.id,
        'biblioteca-file-0',
        'biblioteca-kv-1',
        'biblioteca-inline-2',
      ]);
      expect(loaded[1].body, 'En archivo.');
      expect(loaded[2].body, 'En KV.');
      expect(loaded[3].body, 'En línea.');
    });

    test('loadTexts skips a single unreadable bodyFile while loadText propagates the error', () async {
      final kv = FakeKeyValueStore();
      await kv.write(
        'texts',
        jsonEncode([
          {
            'id': 'biblioteca-file-0',
            'title': 'Archivo roto',
            'bodyFile': true,
            'generated': false,
          },
          {
            'id': 'biblioteca-inline-1',
            'title': 'En línea',
            'body': 'Sigue aquí.',
            'generated': false,
          },
        ]),
      );
      final files = FakeBookFileStore(
        books: {'biblioteca-file-0': 'Contenido'},
        readError: StateError('disk error'),
      );
      final store = ReadingStore(kv, bookFiles: files);

      await expectLater(
        store.loadText('biblioteca-file-0'),
        throwsA(isA<StateError>()),
      );

      final shelf = await store.loadTexts();
      expect(shelf.map((t) => t.id), ['biblioteca-inline-1']);
    });

    test('BookStorageFullException propagates on add, leaves texts untouched, and maps in BookImporter', () async {
      final kv = FakeKeyValueStore();
      final files = FakeBookFileStore(quotaBytes: 5);
      final store = ReadingStore(kv, bookFiles: files);

      await expectLater(
        store.add(
          now: 100,
          title: 'Largo',
          body: 'Más de cinco bytes.',
          generated: false,
        ),
        throwsA(isA<BookStorageFullException>()),
      );
      expect(files.books, isEmpty);
      expect(kv.read('texts'), isNull);

      final importer = BookImporter(
        store: store,
        progress: FakeProgressStore(),
        language: Language.spanish,
        clock: FakeClock(),
        stepYield: () async {},
      );
      await expectLater(
        importer.importFile(
          PickedImportFile(
            name: 'largo.txt',
            bytes: Uint8List.fromList(utf8.encode('Más de cinco bytes.')),
          ),
          jobId: 'job-1',
        ),
        throwsA(
          isA<ImportFailure>().having(
            (f) => f.reason,
            'reason',
            LibraryWording.errorStorageFull,
          ),
        ),
      );
    });

    test('stores chaptered book as single BookFileStore JSON without KV duplicates, hydrates on cold start, and rolls back on texts failure', () async {
      final kv = FakeKeyValueStore();
      final files1 = FakeBookFileStore();
      final store1 = ReadingStore(kv, bookFiles: files1);
      final added = await store1.add(
        now: 1,
        title: 'Capítulos',
        body: 'Capítulo uno.\n\nCapítulo dos.',
        generated: false,
        chapters: const [
          ReadingChapter(title: 'Uno', paragraphs: ['Capítulo uno.']),
          ReadingChapter(title: 'Dos', paragraphs: ['Capítulo dos.']),
        ],
      );

      // Zero body:<id> or chapters:<id> keys in KV.
      expect(kv.read(ReadingStore.bodyKeyFor(added.id)), isNull);
      expect(kv.read(ReadingStore.chaptersKeyFor(added.id)), isNull);

      final rawIndex = jsonDecode(kv.read('texts')!) as List;
      final addedEntry = rawIndex.single as Map;
      expect(addedEntry['bodyFile'], isTrue);
      expect(addedEntry['chaptersFile'], isTrue);
      expect(addedEntry.containsKey('body'), isFalse);
      expect(addedEntry.containsKey('bodyKey'), isFalse);
      expect(addedEntry.containsKey('chapters'), isFalse);
      expect(addedEntry.containsKey('chaptersKey'), isFalse);

      // Single JSON file in BookFileStore omits redundant body when it equals joinChapterParagraphs.
      final fileJson = jsonDecode(files1.books[added.id]!) as Map;
      expect(fileJson['v'], 1);
      expect(fileJson.containsKey('body'), isFalse);
      expect((fileJson['chapters'] as List).length, 2);

      // Cold-start hydration restores both chapters and derived body.
      final coldFiles = FakeBookFileStore(books: Map.of(files1.books));
      final coldStore = ReadingStore(kv, bookFiles: coldFiles);
      expect(coldStore.text(added.id), isNull);
      final loaded = await coldStore.loadText(added.id);
      expect(loaded, isNotNull);
      expect(loaded!.body, 'Capítulo uno.\n\nCapítulo dos.');
      expect(loaded.chapters, hasLength(2));
      expect(loaded.chapters![1].title, 'Dos');

      // Rollback when texts write fails cleans up the BookFileStore file.
      final dropTextsKv = _QuotaDropKeyValueStore(dropKeyPrefix: 'texts');
      final files2 = FakeBookFileStore();
      final store2 = ReadingStore(dropTextsKv, bookFiles: files2);
      await expectLater(
        store2.add(
          now: 2,
          title: 'Índice',
          body: 'Texto.',
          generated: false,
          chapters: const [
            ReadingChapter(title: 'Uno', paragraphs: ['Texto.']),
          ],
        ),
        throwsA(isA<ReadingStorageFullException>()),
      );
      expect(files2.books, isEmpty);
      expect(dropTextsKv.read('texts'), isNull);
    });

    test(
      'remove throws and restores texts if BookFileStore.deleteBook fails',
      () async {
        final kv = FakeKeyValueStore();
        final files = FakeBookFileStore();
        final store = ReadingStore(kv, bookFiles: files);
        final book = await store.add(
          now: 50,
          title: 'No se borra',
          body: 'Contenido.',
          generated: false,
        );
        await store.savePlace(book.id, const ReadingPlace(page: 1));
        final originalTexts = kv.read('texts');

        files.deleteError = StateError('disk delete error');
        await expectLater(store.remove(book.id), throwsA(isA<StateError>()));
        expect(kv.read('texts'), originalTexts);
        expect(kv.read('place:${book.id}'), isNotNull);
        expect(files.books.containsKey(book.id), isTrue);
        expect(store.text(book.id)?.body, 'Contenido.');
      },
    );

    test('remove calls deleteBook when texts rewrite succeeds and leaves bookFile intact if texts rewrite fails', () async {
      final kv = _QuotaDropKeyValueStore();
      final files = FakeBookFileStore();
      final store = ReadingStore(kv, bookFiles: files);
      final book = await store.add(
        now: 50,
        title: 'Para quitar',
        body: 'Contenido del libro.',
        generated: false,
      );
      await store.savePlace(book.id, const ReadingPlace(page: 1));
      expect(files.books.containsKey(book.id), isTrue);

      kv.failing = true;
      await expectLater(
        store.remove(book.id),
        throwsA(isA<ReadingStorageFullException>()),
      );
      expect(files.books.containsKey(book.id), isTrue);

      kv.failing = false;
      expect(await store.remove(book.id), isTrue);
      expect(files.books, isEmpty);
      expect(kv.read('place:${book.id}'), isNull);
    });

    test('loadTexts skips redundant readBook calls when cached while loadText always reads BookFileStore', () async {
      final kv = FakeKeyValueStore();
      await kv.write(
        'texts',
        jsonEncode([
          {
            'id': 'biblioteca-cached-0',
            'title': 'En caché',
            'bodyFile': true,
            'generated': false,
          },
        ]),
      );
      final files = _CountingGateBookFileStore(
        FakeBookFileStore(books: {'biblioteca-cached-0': 'Texto guardado.'}),
      );
      final store = ReadingStore(kv, bookFiles: files);

      final first = await store.loadTexts();
      expect(first.single.body, 'Texto guardado.');
      expect(files.reads, ['biblioteca-cached-0']);

      // Second loadTexts uses the in-memory cache without re-reading BookFileStore.
      final second = await store.loadTexts();
      expect(second.single.body, 'Texto guardado.');
      expect(files.reads, ['biblioteca-cached-0']);

      // Explicit loadText always hits BookFileStore.
      final explicit = await store.loadText('biblioteca-cached-0');
      expect(explicit?.body, 'Texto guardado.');
      expect(files.reads, ['biblioteca-cached-0', 'biblioteca-cached-0']);
    });

    test('remove preserves a second cached file-backed book in texts and BookFileStore', () async {
      final kv = FakeKeyValueStore();
      final files = FakeBookFileStore();
      final store = ReadingStore(kv, bookFiles: files);

      final bookA = await store.add(
        now: 100,
        title: 'Libro A',
        body: 'Contenido A.',
        generated: false,
      );
      final bookB = await store.add(
        now: 200,
        title: 'Libro B',
        body: 'Contenido B.',
        generated: false,
      );

      expect(await store.remove(bookA.id), isTrue);

      final rawIndex = jsonDecode(kv.read('texts')!) as List;
      expect(rawIndex.length, 1);
      final entryB = rawIndex.single as Map;
      expect(entryB['id'], bookB.id);
      expect(entryB['bodyFile'], isTrue);
      expect(entryB.containsKey('body'), isFalse);
      expect(entryB.containsKey('bodyKey'), isFalse);
      expect(files.books.containsKey(bookA.id), isFalse);
      expect(files.books[bookB.id], 'Contenido B.');
      expect((await store.loadText(bookB.id))?.body, 'Contenido B.');
    });

    test('remove on cold start preserves a second uncached file-backed book intact', () async {
      final kv = FakeKeyValueStore();
      await kv.write(
        'texts',
        jsonEncode([
          {
            'id': 'biblioteca-a',
            'title': 'Libro A',
            'bodyFile': true,
            'generated': false,
          },
          {
            'id': 'biblioteca-b',
            'title': 'Libro B',
            'bodyFile': true,
            'generated': false,
          },
        ]),
      );
      final files = _CountingGateBookFileStore(
        FakeBookFileStore(
          books: {
            'biblioteca-a': 'Contenido A.',
            'biblioteca-b': 'Contenido B.',
          },
        ),
      );
      final store = ReadingStore(kv, bookFiles: files);

      expect(await store.remove('biblioteca-a'), isTrue);
      expect(files.deletes, ['biblioteca-a']);
      expect(files.inner.books.containsKey('biblioteca-a'), isFalse);
      expect(files.inner.books['biblioteca-b'], 'Contenido B.');

      final rawIndex = jsonDecode(kv.read('texts')!) as List;
      expect(rawIndex.length, 1);
      final entryB = rawIndex.single as Map;
      expect(entryB['id'], 'biblioteca-b');
      expect(entryB['bodyFile'], isTrue);
      expect(entryB.containsKey('body'), isFalse);
      expect(entryB.containsKey('bodyKey'), isFalse);
      expect((await store.loadText('biblioteca-b'))?.body, 'Contenido B.');
    });

    test('clearNew on an uncached file-backed book preserves bodyFile on both uncached books', () async {
      final kv = FakeKeyValueStore();
      await kv.write(
        'texts',
        jsonEncode([
          {
            'id': 'biblioteca-a',
            'title': 'Libro A',
            'bodyFile': true,
            'generated': false,
            'isNew': true,
          },
          {
            'id': 'biblioteca-b',
            'title': 'Libro B',
            'bodyFile': true,
            'generated': false,
            'isNew': true,
          },
        ]),
      );
      final files = FakeBookFileStore(
        books: {'biblioteca-a': 'Contenido A.', 'biblioteca-b': 'Contenido B.'},
      );
      final store = ReadingStore(kv, bookFiles: files);

      await store.clearNew('biblioteca-a');

      final rawIndex = jsonDecode(kv.read('texts')!) as List;
      expect(rawIndex.length, 2);
      final byId = {
        for (final entry in rawIndex.cast<Map>()) entry['id'] as String: entry,
      };
      expect(byId['biblioteca-a']?['bodyFile'], isTrue);
      expect(byId['biblioteca-a']?.containsKey('body'), isFalse);
      expect(byId['biblioteca-a']?.containsKey('isNew'), isFalse);
      expect(byId['biblioteca-b']?['bodyFile'], isTrue);
      expect(byId['biblioteca-b']?.containsKey('body'), isFalse);
      expect(byId['biblioteca-b']?['isNew'], isTrue);
    });

    test('clearNew on a chaptered file-backed book preserves chaptersFile and bodyFile and hydrates both on cold start', () async {
      final kv = FakeKeyValueStore();
      final files = FakeBookFileStore();
      final store = ReadingStore(kv, bookFiles: files);

      final added = await store.add(
        now: 250,
        title: 'Capítulos nuevos',
        body: 'Capítulo uno.\n\nCapítulo dos.',
        generated: false,
        isNew: true,
        chapters: const [
          ReadingChapter(title: 'Uno', paragraphs: ['Capítulo uno.']),
          ReadingChapter(title: 'Dos', paragraphs: ['Capítulo dos.']),
        ],
      );

      // Cold-start store before clearNew ensures raw index entry is updated without cache.
      final coldBeforeClear = ReadingStore(
        kv,
        bookFiles: FakeBookFileStore(books: Map.of(files.books)),
      );
      await coldBeforeClear.clearNew(added.id);

      final rawIndex = jsonDecode(kv.read('texts')!) as List;
      final entry = rawIndex.single as Map;
      expect(entry['id'], added.id);
      expect(entry['bodyFile'], isTrue);
      expect(entry['chaptersFile'], isTrue);
      expect(entry.containsKey('isNew'), isFalse);
      expect(entry.containsKey('body'), isFalse);
      expect(entry.containsKey('chapters'), isFalse);
      expect(kv.read(ReadingStore.bodyKeyFor(added.id)), isNull);
      expect(kv.read(ReadingStore.chaptersKeyFor(added.id)), isNull);

      // Fresh cold-start store hydrates both body and chapters from BookFileStore.
      final coldAfterClear = ReadingStore(
        kv,
        bookFiles: FakeBookFileStore(books: Map.of(files.books)),
      );
      final loaded = await coldAfterClear.loadText(added.id);
      expect(loaded, isNotNull);
      expect(loaded!.isNew, isFalse);
      expect(loaded.body, 'Capítulo uno.\n\nCapítulo dos.');
      expect(loaded.chapters, hasLength(2));
      expect(loaded.chapters![0].title, 'Uno');
      expect(loaded.chapters![1].title, 'Dos');
    });
  });

  group(
    'LibraryModule, ImportScreen, ReadingHome, and TextReader adoption',
    () {
      testWidgets(
        'LibraryModule passes Services.filePicker and Services.bookFiles to ImportScreen',
        (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(390, 844);
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final kv = FakeKeyValueStore();
          final files = FakeBookFileStore();
          final picker = FakeImportFilePicker([
            PickedImportFile(
              name: 'El faro.txt',
              bytes: Uint8List.fromList(utf8.encode('Casa agua.\n\nSol luna.')),
            ),
          ]);
          final services = _buildServices(
            storage: (_) => kv,
            filePicker: picker,
            bookFiles: files,
          );
          final screen = const LibraryModule().screenFor(
            const ImportRoute(),
            services,
          )!;

          await tester.pumpWidget(MaterialApp(home: screen));
          await settle(tester);

          await tester.tap(find.text(LibraryWording.chooseFileButton));
          await tester.pumpAndSettle();
          await settle(tester);

          expect(picker.asked, [supportedImportExtensions]);
          expect(files.books.length, 1);
          final storedId = files.books.keys.single;
          expect(files.books[storedId], 'Casa agua.\n\nSol luna.');
          expect(kv.read(ReadingStore.bodyKeyFor(storedId)), isNull);
          expect(find.text('El faro'), findsWidgets);
        },
      );

      testWidgets(
        'ImportScreen maps BookStorageFullException to storage-full error card',
        (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(390, 844);
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final kv = FakeKeyValueStore();
          final files = FakeBookFileStore(quotaBytes: 5);
          final picker = FakeImportFilePicker([
            PickedImportFile(
              name: 'Grande.txt',
              bytes: Uint8List.fromList(
                utf8.encode('Un texto demasiado largo para caber.'),
              ),
            ),
          ]);
          final services = _buildServices(
            storage: (_) => kv,
            filePicker: picker,
            bookFiles: files,
          );
          final screen = const LibraryModule().screenFor(
            const ImportRoute(),
            services,
          )!;

          await tester.pumpWidget(MaterialApp(home: screen));
          await settle(tester);

          await tester.tap(find.text(LibraryWording.chooseFileButton));
          await tester.pumpAndSettle();
          await settle(tester);

          expect(find.text(LibraryWording.errorStorageFull), findsOneWidget);
          expect(files.books, isEmpty);
          expect(kv.read('texts'), isNull);
        },
      );

      testWidgets(
        'ImportScreen and ReadingHome load cold-start BookFileStore books, and ReadingHome removes from BookFileStore',
        (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(390, 844);
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          const bookId = 'biblioteca-cold-1';
          final kv = FakeKeyValueStore();
          await kv.write(
            'texts',
            jsonEncode([
              {
                'id': bookId,
                'title': 'Cuento frío',
                'bodyFile': true,
                'generated': false,
                'format': LibraryWording.formatTxt,
                'importedAt': 100,
                'estimatedPages': 1,
              },
            ]),
          );

          // Cold-start on ImportScreen.
          final importFiles = FakeBookFileStore(
            books: {bookId: 'Hola mundo.\n\nAdiós mundo.'},
          );
          final importServices = _buildServices(
            storage: (_) => kv,
            bookFiles: importFiles,
          );
          await tester.pumpWidget(
            MaterialApp(
              home: const LibraryModule().screenFor(
                const ImportRoute(),
                importServices,
              )!,
            ),
          );
          await settle(tester);
          expect(find.text('Cuento frío'), findsWidgets);

          // Cold-start on ReadingHome with a fresh FakeBookFileStore instance, then remove.
          final homeFiles = FakeBookFileStore(
            books: {bookId: 'Hola mundo.\n\nAdiós mundo.'},
          );
          final homeServices = _buildServices(
            storage: (_) => kv,
            bookFiles: homeFiles,
          );
          await tester.pumpWidget(
            MaterialApp(
              home: ReadingHome(
                services: homeServices,
                generator: StoryGenerator(const []),
              ),
            ),
          );
          await settle(tester);

          expect(
            find.byKey(const ValueKey('library-book:$bookId')),
            findsOneWidget,
          );

          await tester.longPress(
            find.byKey(const ValueKey('library-book:$bookId')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('library-remove-confirm')));
          await settle(tester);
          await tester.pumpAndSettle();

          expect(homeFiles.books, isEmpty);
          expect(
            find.byKey(const ValueKey('library-book:$bookId')),
            findsNothing,
          );
        },
      );

      testWidgets(
        'TextReader opens a cold-start BookFileStore book and shows textUnavailable on readError',
        (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(390, 844);
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          const bookId = 'biblioteca-reader-1';
          final kv = FakeKeyValueStore();
          await kv.write(
            'texts',
            jsonEncode([
              {
                'id': bookId,
                'title': 'Lectura fría',
                'bodyFile': true,
                'generated': false,
              },
            ]),
          );

          final okFiles = FakeBookFileStore(
            books: {bookId: 'La lluvia cae suave.'},
          );
          final okServices = _buildServices(
            storage: (_) => kv,
            bookFiles: okFiles,
          );
          await tester.pumpWidget(
            MaterialApp(
              home: TextReader(
                key: const ValueKey('ok'),
                services: okServices,
                id: bookId,
              ),
            ),
          );
          await settle(tester);

          expect(tester.takeException(), isNull);
          expect(find.text(ReaderTexts.textUnavailable), findsNothing);
          expect(
            find.textContaining('lluvia cae suave.', findRichText: true),
            findsOneWidget,
          );

          // Fresh FakeBookFileStore with readError -> shows ReaderTexts.textUnavailable cleanly.
          final badFiles = FakeBookFileStore(
            books: {bookId: 'La lluvia cae suave.'},
            readError: StateError('disk failed'),
          );
          final badServices = _buildServices(
            storage: (_) => kv,
            bookFiles: badFiles,
          );
          await tester.pumpWidget(
            MaterialApp(
              home: TextReader(
                key: const ValueKey('bad'),
                services: badServices,
                id: bookId,
              ),
            ),
          );
          await settle(tester);

          expect(tester.takeException(), isNull);
          expect(find.text(ReaderTexts.textUnavailable), findsOneWidget);
        },
      );

      testWidgets(
        'ImportScreen keeps pre-existing cold-start book visible when an import finishes while readBook is pending',
        (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(390, 844);
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          const coldBookId = 'biblioteca-cold-pending';
          final kv = FakeKeyValueStore();
          await kv.write(
            'texts',
            jsonEncode([
              {
                'id': coldBookId,
                'title': 'Cuento frío pendiente',
                'bodyFile': true,
                'generated': false,
                'format': LibraryWording.formatTxt,
                'importedAt': 100,
                'estimatedPages': 1,
              },
            ]),
          );

          final gate = Completer<void>();
          final files = _CountingGateBookFileStore(
            FakeBookFileStore(
              books: {coldBookId: 'Hola mundo.\n\nAdiós mundo.'},
            ),
            gatedId: coldBookId,
            gate: gate,
          );
          final picker = FakeImportFilePicker([
            PickedImportFile(
              name: 'Nuevo libro.txt',
              bytes: Uint8List.fromList(utf8.encode('Casa agua.\n\nSol luna.')),
            ),
          ]);
          final services = _buildServices(
            storage: (_) => kv,
            filePicker: picker,
            bookFiles: files,
          );
          final screen = const LibraryModule().screenFor(
            const ImportRoute(),
            services,
          )!;

          await tester.pumpWidget(MaterialApp(home: screen));
          await settle(tester);

          // Cold-start async read is still pending.
          expect(files.reads, contains(coldBookId));
          expect(find.text('Cuento frío pendiente'), findsNothing);

          // Import a new book while the cold-start readBook is still pending.
          await tester.tap(find.text(LibraryWording.chooseFileButton));
          await tester.pumpAndSettle();
          await settle(tester);

          expect(find.text('Nuevo libro'), findsWidgets);

          // Complete the pending cold-start read; the restarted async refresh
          // must surface the pre-existing cold-start book as well.
          gate.complete();
          await settle(tester);
          await tester.pumpAndSettle();

          expect(find.text('Nuevo libro'), findsWidgets);
          expect(find.text('Cuento frío pendiente'), findsWidgets);
        },
      );

      testWidgets(
        'ReadingHome keeps pre-existing cold-start book visible when generator updates while readBook is pending',
        (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(390, 844);
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          const coldBookId = 'biblioteca-home-pending';
          final kv = FakeKeyValueStore();
          await kv.write(
            'texts',
            jsonEncode([
              {
                'id': coldBookId,
                'title': 'Lectura pendiente',
                'bodyFile': true,
                'generated': false,
                'format': LibraryWording.formatTxt,
                'importedAt': 100,
                'estimatedPages': 1,
              },
            ]),
          );

          final gate = Completer<void>();
          final files = _CountingGateBookFileStore(
            FakeBookFileStore(
              books: {coldBookId: 'Hola mundo.\n\nAdiós mundo.'},
            ),
            gatedId: coldBookId,
            gate: gate,
          );
          final services = _buildServices(storage: (_) => kv, bookFiles: files);

          await tester.pumpWidget(
            MaterialApp(
              home: ReadingHome(
                services: services,
                generator: StoryGenerator(const []),
              ),
            ),
          );
          await settle(tester);

          expect(files.reads, contains(coldBookId));
          expect(
            find.byKey(const ValueKey('library-book:$coldBookId')),
            findsNothing,
          );

          // Update generator while the cold-start read is still pending.
          await tester.pumpWidget(
            MaterialApp(
              home: ReadingHome(
                services: services,
                generator: StoryGenerator(const []),
              ),
            ),
          );
          await settle(tester);

          gate.complete();
          await settle(tester);
          await tester.pumpAndSettle();

          expect(
            find.byKey(const ValueKey('library-book:$coldBookId')),
            findsOneWidget,
          );
        },
      );
    },
  );
}
