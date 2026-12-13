// Shared test helpers for feature_words: services on the fakes, custom course
// builder, seeding, and widget finders for Noche Words.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_words/feature_words.dart';
import 'package:feature_words/src/word_parts.dart';
import 'package:feature_words/src/words_tab.dart';
import 'package:feature_words/src/words_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 86 400 000 ms.
const day = Duration(days: 1);

/// A clip player whose clips end when the test says so (or when stopped).
class GateClips extends FakeClipPlayer {
  final List<Completer<bool>> open = [];

  @override
  Future<bool> play(String clipId, {Duration? limit}) {
    played.add(clipId);
    final c = Completer<bool>();
    open.add(c);
    return c.future;
  }

  /// Every clip that is playing reaches its end (or is cut off).
  void finish({bool toEnd = true}) {
    for (final c in [...open]) {
      if (!c.isCompleted) c.complete(toEnd);
    }
    open.clear();
  }

  @override
  Future<void> stop() async {
    stops++;
    finish(toEnd: false);
  }
}

/// An offline dictionary for tests, returning configured [entries] or
/// delegating to [onLookup] while recording every [lookedUp] query.
class FakeWordDictionary implements WordDictionary {
  FakeWordDictionary({
    this.languageCode = 'es',
    this.entries = const {},
    this.onLookup,
  });

  @override
  final String languageCode;
  final Map<String, List<DictionaryMeaning>> entries;
  final Future<List<DictionaryMeaning>> Function(String word)? onLookup;
  final List<String> lookedUp = [];

  @override
  Future<List<DictionaryMeaning>> lookup(String word) async {
    lookedUp.add(word);
    if (onLookup != null) return onLookup!(word);
    final key = addedWordKey(word);
    for (final e in entries.entries) {
      if (e.key == word || addedWordKey(e.key) == key) {
        return e.value;
      }
    }
    return const [];
  }
}

/// The services of a test, each fake within reach.
class Rig {
  Rig({
    FakeCourseCatalog? course,
    FakeClipPlayer? clips,
    FakeClock? clock,
    this.phoneVoice,
    this.dictionary,
  }) : clock = clock ?? FakeClock(),
       course = course ?? FakeCourseCatalog(),
       clips = clips ?? FakeClipPlayer() {
    progress = FakeProgressStore(clock: this.clock);
    final base = fakeServices(
      clock: this.clock,
      progress: progress,
      course: this.course,
      clips: this.clips,
      nav: nav,
      haptics: haptics,
      pictures: pictures,
      phoneVoice: phoneVoice,
    );
    services = dictionary == null
        ? base
        : Services(
            progress: base.progress,
            course: base.course,
            clips: base.clips,
            speech: base.speech,
            call: base.call,
            nav: base.nav,
            clock: base.clock,
            rng: base.rng,
            haptics: base.haptics,
            info: base.info,
            pictures: base.pictures,
            storage: base.storage,
            reduceMotion: base.reduceMotion,
            entitlements: base.entitlements,
            progressStores: base.progressStores,
            availableCourses: base.availableCourses,
            filePicker: base.filePicker,
            bookFiles: base.bookFiles,
            scannedPages: base.scannedPages,
            webPages: base.webPages,
            shareInbox: base.shareInbox,
            phoneVoice: base.phoneVoice,
            dictionary: dictionary,
            townEngine: base.townEngine,
            townPack: base.townPack,
          );
  }

  final FakeClock clock;
  final FakeCourseCatalog course;
  final FakeClipPlayer clips;
  final PhoneVoice? phoneVoice;
  final WordDictionary? dictionary;
  final FakeNavigator nav = FakeNavigator();
  final FakeHaptics haptics = FakeHaptics();
  final FakePictureSource pictures = FakePictureSource();
  late final FakeProgressStore progress;
  late final Services services;

  int get now => clock.nowMs();

  /// Seeds a word record: [ear] and [mouth] are stages, [due] is ear return in
  /// days from now (null: unscheduled), [mouthDue] is mouth return in days from
  /// now (null: unscheduled), [mouthN] is how many times mouth was asked.
  void word(
    String w, {
    int ear = 1,
    int mouth = 0,
    int mouthN = 0,
    double? due,
    double? dueMs,
    double? mouthDue,
    double? mouthDueMs,
    int earAparc = 0,
    int mouthAparc = 0,
  }) {
    final r = WordRecord(
      w: w,
      primera: now,
      ear: SkillRecord(
        etapa: ear,
        due: dueMs ?? (due == null ? 0 : now + due * 864e5),
        aparcada: earAparc,
      ),
      mouth: SkillRecord(
        etapa: mouth,
        n: mouthN,
        due: mouthDueMs ?? (mouthDue == null ? 0 : now + mouthDue * 864e5),
        aparcada: mouthAparc,
      ),
    );
    progress.put(r);
  }

  /// Sets the stored CEFR level band (e.g. `'A1'` or `'A2'`).
  void setCefr(String cefr) {
    final raw = jsonDecode(progress.export()) as Map<String, dynamic>;
    raw['nivel'] = <String, dynamic>{
      't': now,
      'log': <Object?>[],
      'historias': 0,
      'cefr': cefr,
    };
    progress.import(jsonEncode(raw));
  }

  /// A played story: its entry in the store says `n` 1.
  void played(String id) => progress.storyFinished(StoryResult(id: id));

  /// Stories 1 to 3 of the sample course played, and every word they bring heard.
  Future<List<String>> playSampleStories() async {
    for (final id in const [
      'la-lluvia',
      'el-bizcocho',
      'donde-esta-el-pajaro',
    ]) {
      final t = await course.story(id);
      progress.storyFinished(
        StoryResult(
          id: id,
          focusWords: [...(t['focus_words'] as List).cast<String>()],
          backAgain: [
            ...((t['back_again'] as List?) ?? const []).cast<String>(),
          ],
        ),
      );
    }
    return [for (final r in progress.words) r.w];
  }
}

/// Valid 1x1 PNG bytes for fake word picture providers in widget tests.
final Uint8List testWordImageBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

/// Fake [WordImageProvider] returning an in-memory 1x1 PNG while optionally
/// recording requested URLs into [requested].
WordImageProvider fakeWordImageProvider([List<String>? requested]) => (url) {
  requested?.add(url);
  return MemoryImage(testWordImageBytes);
};

/// A [FakeCourseCatalog] that also implements [WordPictureCatalog] with
/// configurable dedicated word pictures.
class WordPictureTestCourse extends FakeCourseCatalog
    implements WordPictureCatalog {
  WordPictureTestCourse({
    super.fetch,
    super.fixedClips,
    super.goodbyeWords,
    super.repaso,
    super.language,
    super.minApp,
    List<WordPictureEntry> wordPictures = const [],
  }) : wordPictureIndex = WordPictureIndex(entries: wordPictures);

  WordPictureTestCourse.arabic({
    super.fetch,
    super.fixedClips,
    super.goodbyeWords,
    super.repaso,
    super.language,
    super.minApp,
    List<WordPictureEntry> wordPictures = const [],
  }) : wordPictureIndex = WordPictureIndex(entries: wordPictures),
       super.arabic();

  @override
  final WordPictureIndex wordPictureIndex;
}

/// A custom course catalog for tests.
WordPictureTestCourse madeCourse({
  required List<Map<String, Object?>> places,
  Map<String, Map<String, Object?>> stories = const {},
  List<String> pairs = const [],
  Map<String, List<num>> marks = const {},
  List<WordPictureEntry> wordPictures = const [],
}) {
  final files = <String, String>{
    'datos/curso.json': jsonEncode({
      'lugares': places,
      'cuentos': {
        for (final id in stories.keys)
          id: {'t': (stories[id]!['title'] as String?) ?? id, 'min': 1},
      },
      'cual': ['cual-t'],
    }),
    'cuentos/cual-t.json': jsonEncode({
      'scene': 'frente',
      'items': [
        for (final w in pairs)
          {
            'w': w,
            'say': 'x',
            'si': {
              'cam': [1, 2, 3, 4],
            },
            'no': {
              'cam': [5, 6, 7, 8],
            },
          },
      ],
    }),
    'datos/nivel.json': '[]',
    'datos/llamadas.json': '{}',
    'datos/fijos.json': '{"clips":{},"despedidas":[]}',
    'audio/marcas.json': jsonEncode(marks),
    for (final e in stories.entries)
      'cuentos/${e.key}.json': jsonEncode(e.value),
  };
  return WordPictureTestCourse(
    fetch: (p) async => files[p] ?? (throw StateError('no file $p')),
    wordPictures: wordPictures,
  );
}

Map<String, Object?> place(
  String id,
  int n,
  String name,
  List<String> stories,
) => {'id': id, 'n': n, 'nombre': name, 'en': name, 'cuentos': stories};

/// Opens the tab on a phone of [size] logical px at [ratio], and waits until drawn.
Future<void> pumpTab(
  WidgetTester tester,
  Rig rig, {
  Size size = const Size(390, 844),
  double ratio = 3,
  int? stageMax,
  WordsSkill initialSkill = WordsSkill.listening,
  WordImageUrl? imageUrl,
  WordImageProvider? imageProvider,
}) async {
  tester.view.physicalSize = size * ratio;
  tester.view.devicePixelRatio = ratio;
  addTearDown(tester.view.reset);
  if (stageMax == null && initialSkill == WordsSkill.listening) {
    final module = (imageUrl == null && imageProvider == null)
        ? const WordsModule()
        : WordsModule(
            imageUrl: imageUrl ?? defaultWordImageUrl,
            imageProvider: imageProvider ?? networkWordImage,
          );
    await tester.pumpWidget(
      FeatureDevApp(module: module, services: rig.services),
    );
  } else {
    await tester.pumpWidget(
      MaterialApp(
        theme: coquiTheme(),
        home: Scaffold(
          backgroundColor: NocheColors.ground,
          body: WordsTab(
            services: rig.services,
            stageMax: stageMax,
            initialSkill: initialSkill,
            imageUrl: imageUrl ?? defaultWordImageUrl,
            imageProvider: imageProvider ?? networkWordImage,
          ),
        ),
      ),
    );
  }
  await tester.pumpAndSettle();
}

/// Finder for one word row on the Words screen.
Finder wordRow(String word) => find.byKey(ValueKey('word-row:$word'));

/// Scrolls a word row into view and taps it.
Future<void> tapWordRow(WidgetTester tester, String word) async {
  final finder = wordRow(word);
  await tester.scrollUntilVisible(
    finder,
    120,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Visible word rows ordered from top to bottom.
List<String> rowOrder(WidgetTester tester) {
  final rows = tester
      .widgetList<Pressable>(
        find.byWidgetPredicate(
          (w) =>
              w is Pressable &&
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith('word-row:'),
        ),
      )
      .toList();
  final at = {
    for (final r in rows)
      (r.key! as ValueKey<String>).value.substring('word-row:'.length): tester
          .getTopLeft(find.byWidget(r)),
  };
  final words = at.keys.toList()
    ..sort((a, b) => at[a]!.dy.compareTo(at[b]!.dy));
  return words;
}

/// The bottom "Start review" button state (present only when words are due).
({String label, bool enabled}) reviewButton(WidgetTester tester) {
  final button = tester.widget<NochePrimaryButton>(
    find.byKey(const Key('words-review-button')),
  );
  return (label: button.label, enabled: button.onPressed != null);
}

/// The status line shown when nothing is due, or null.
String? reviewDoneText(WidgetTester tester) {
  final f = find.byKey(const Key('words-review-done'));
  return f.evaluate().isEmpty ? null : tester.widget<Text>(f).data;
}

/// The number shown in the due card.
String dueCardCount(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('words-due-count'))).data!;

/// The open [NocheSheet] and widgets inside it.
Finder get sheet => find.byType(NocheSheet);
Finder inSheet(Finder f) => find.descendant(of: sheet, matching: f);

/// The close button inside the open [NocheSheet].
Finder get sheetCloseButton =>
    inSheet(find.bySemanticsLabel(NocheA11y.label(NocheA11y.closeSheet)));

/// Closes the currently open [NocheSheet].
Future<void> closeSheet(WidgetTester tester) async {
  await tester.tap(sheetCloseButton);
  await tester.pumpAndSettle();
}

/// All play buttons inside the open [WordSheet].
Finder get sheetPlayButtons => inSheet(
  find.byWidgetPredicate(
    (w) =>
        w is Pressable &&
        w.key is ValueKey<String> &&
        (w.key! as ValueKey<String>).value.startsWith('heard-line-play:'),
  ),
);

/// Stage values of every [NocheStageBar] inside [of].
List<int> stageBarValues(WidgetTester tester, Finder of) => [
  for (final bar in tester.widgetList<NocheStageBar>(
    find.descendant(of: of, matching: find.byType(NocheStageBar)),
  ))
    bar.stage,
];

/// The words of [addedRig] that Repaso can serve with a picture pair, due now.
const dueWords = [
  'w01',
  'w02',
  'w03',
  'w04',
  'w05',
  'w06',
  'w07',
  'w08',
  'w09',
  'w10',
  'w11',
  'w12',
  'w13',
  'w14',
];

RepasoWord _pairWord(String w, {String? meaning, String? solo}) => RepasoWord(
  word: w,
  place: 'casa',
  scoring: RepasoScoring.cual,
  meaning: meaning,
  solo: solo,
  pairLines: [RepasoPairLine(clip: 'l-$w', text: 'Este es $w.')],
);

/// A rig for adding words: Repaso has games data; 14 words with a picture
/// pair are due now, `casa` (a pair word) returns in 3 days, `pájaro` is a
/// pair word he has not met. With [zapatoInCourse] the course also has
/// `zapato` (picture, meaning "shoe", a solo clip); with [solInCourse] it has
/// `sol`, which Repaso cannot serve.
Rig addedRig({
  bool zapatoInCourse = false,
  bool solInCourse = false,
  int due = 14,
  FakeClipPlayer? clips,
  PhoneVoice? phoneVoice,
  WordDictionary? dictionary,
  List<WordPictureEntry>? wordPictures,
}) {
  final pairs = [...dueWords, 'casa', 'pájaro', if (zapatoInCourse) 'zapato'];
  final course = madeCourse(
    places: [
      place('casa', 1, 'La casa', ['s1']),
    ],
    stories: {
      's1': {
        'title': 'S1',
        'focus_words': <String>[],
        'clips': {
          'solo-zapato': {'who': 'a', 'text': 'zapato'},
        },
      },
    },
    pairs: pairs,
    marks: {
      'solo-zapato': [0, 500, 500],
    },
    wordPictures:
        wordPictures ??
        [
          if (zapatoInCourse)
            const WordPictureEntry(
              word: 'zapato',
              place: 'casa',
              picturable: true,
              image: 'word_assets/zapato.png',
            ),
        ],
  );
  course.repaso = RepasoData(
    sentences: [],
    words: [
      for (final w in dueWords) _pairWord(w),
      _pairWord('casa', meaning: 'house'),
      _pairWord('pájaro', meaning: 'bird'),
      if (zapatoInCourse)
        _pairWord('zapato', meaning: 'shoe', solo: 'solo-zapato'),
      if (solInCourse)
        RepasoWord(word: 'sol', place: 'casa', scoring: RepasoScoring.none),
    ],
  );
  final rig = Rig(
    course: course,
    clips: clips,
    phoneVoice: phoneVoice,
    dictionary: dictionary,
  );
  rig.played('s1');
  for (var i = 0; i < due; i++) {
    rig.word(dueWords[i], ear: 1, due: -1);
  }
  for (var i = due; i < dueWords.length; i++) {
    rig.word(dueWords[i], ear: 1, due: 30);
  }
  rig.word('casa', ear: 2, due: 3);
  return rig;
}

/// Stage of each [StageDots] inside the open sheet, top to bottom (Ear, Mouth).
List<int> sheetStages(WidgetTester tester) => [
  for (final d in tester.widgetList<StageDots>(inSheet(find.byType(StageDots))))
    d.stage,
];
