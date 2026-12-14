/// The one list of feature modules. The shell holds the only such list.
///
/// In order: Biblioteca, Palabras, Hablar, Yo (the four tabs besides the Town), the level check and the stage exams
/// (`CheckModule`, opened by `LevelCheckRoute` and `StageExamRoute`), Repaso (opened by `ReviewRoute`), the Town (`TownModule`, which the Town's host makes the Town from) and the
/// YouTube video module (opened by `VideoRoute`). A route opens the screen of the first module whose `screenFor`
/// answers it. The bar's centre tab is the Town, which the shell is given as it is.
///
/// Deferred (web: their code is a separate download, fetched the first time one of their screens opens): Biblioteca,
/// Palabras, the level check and stage exams, Repaso, and the video module, each a `DeferredModule` over a `deferred as` import.
/// The Town, Hablar and Yo stay eager: the Town and the welcome need them at the start. Outside the web (tests,
/// phones) all five libraries start loading at once, so they are there before the first tap.
library;

import 'dart:async';

import 'package:app/src/check_content.dart';
import 'package:app/src/voice_test_data.dart';
import 'package:app/src/deferred_modules.dart';
import 'package:coqui_contracts/coqui_contracts.dart'
    show
        AddWordRoute,
        AddedWordsProgress,
        AppRoute,
        BookRoute,
        CallRoute,
        ImportRoute,
        LanguagesRoute,
        LevelCheckRoute,
        PhoneVoice,
        PlaceRoute,
        PlansRoute,
        PlaylistRoute,
        ReviewRoute,
        StageExamRoute,
        StoryRoute,
        TabRoute,
        VideoRoute,
        VideosRoute,
        VoiceTestRoute;
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_check/feature_check.dart' deferred as check_feature;
import 'package:feature_library/feature_library.dart'
    deferred as library_feature;
import 'package:feature_profile/feature_profile.dart';
import 'package:feature_review/feature_review.dart' deferred as review_feature;
import 'package:feature_speaking/feature_speaking.dart';
import 'package:feature_town/feature_town.dart';
import 'package:feature_video/feature_video.dart' deferred as video_feature;
import 'package:feature_words/feature_words.dart' deferred as words_feature;
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;

// One part per deferred library, shared by the whole app: a library loads once.
final DeferredPart _libraryPart = DeferredPart(library_feature.loadLibrary);
final DeferredPart _wordsPart = DeferredPart(words_feature.loadLibrary);
final DeferredPart _checkPart = DeferredPart(check_feature.loadLibrary);
final DeferredPart _reviewPart = DeferredPart(review_feature.loadLibrary);
final DeferredPart _videoPart = DeferredPart(video_feature.loadLibrary);

/// For a widget test: when set, [coquiModules] makes its own deferred parts, and
/// each waits for this before it loads its library. Null in the app.
@visibleForTesting
Future<void> Function()? debugHoldDeferred;

DeferredPart _held(DeferredPart shared, Future<void> Function() load) {
  final hold = debugHoldDeferred;
  if (hold == null) return shared;
  return DeferredPart(() async {
    await hold();
    await load();
  });
}

// Which routes each deferred module answers. Each is a switch over every route with no default, so a new route type
// is a compile error here: say whether the module owns it. They match the real modules' `screenFor`.
bool _libraryOwns(AppRoute route, Services s) => switch (route) {
  BookRoute() || ImportRoute() => true,
  StoryRoute() ||
  ReviewRoute() ||
  LevelCheckRoute() ||
  StageExamRoute() ||
  CallRoute() ||
  VoiceTestRoute() ||
  TabRoute() ||
  LanguagesRoute() ||
  PlansRoute() ||
  AddWordRoute() ||
  PlaceRoute() ||
  VideosRoute() ||
  VideoRoute() ||
  PlaylistRoute() => false,
};

bool _wordsOwns(AppRoute route, Services s) => switch (route) {
  TabRoute(tab: 'words') => true,
  AddWordRoute() => s.progress.supportsAddedWords,
  StoryRoute() ||
  ReviewRoute() ||
  LevelCheckRoute() ||
  StageExamRoute() ||
  BookRoute() ||
  CallRoute() ||
  VoiceTestRoute() ||
  TabRoute() ||
  LanguagesRoute() ||
  PlansRoute() ||
  ImportRoute() ||
  PlaceRoute() ||
  VideosRoute() ||
  VideoRoute() ||
  PlaylistRoute() => false,
};

bool _checkOwns(AppRoute route, Services s) => switch (route) {
  LevelCheckRoute() || StageExamRoute() => true,
  StoryRoute() ||
  ReviewRoute() ||
  BookRoute() ||
  CallRoute() ||
  VoiceTestRoute() ||
  TabRoute() ||
  LanguagesRoute() ||
  PlansRoute() ||
  ImportRoute() ||
  AddWordRoute() ||
  PlaceRoute() ||
  VideosRoute() ||
  VideoRoute() ||
  PlaylistRoute() => false,
};

bool _reviewOwns(AppRoute route, Services s) => switch (route) {
  ReviewRoute() => true,
  StoryRoute() ||
  LevelCheckRoute() ||
  StageExamRoute() ||
  BookRoute() ||
  CallRoute() ||
  VoiceTestRoute() ||
  TabRoute() ||
  LanguagesRoute() ||
  PlansRoute() ||
  ImportRoute() ||
  AddWordRoute() ||
  PlaceRoute() ||
  VideosRoute() ||
  VideoRoute() ||
  PlaylistRoute() => false,
};

bool _videoOwns(AppRoute route, Services s) => switch (route) {
  VideosRoute() || PlaylistRoute() || VideoRoute() => true,
  StoryRoute() ||
  ReviewRoute() ||
  LevelCheckRoute() ||
  StageExamRoute() ||
  BookRoute() ||
  CallRoute() ||
  VoiceTestRoute() ||
  TabRoute() ||
  LanguagesRoute() ||
  PlansRoute() ||
  ImportRoute() ||
  AddWordRoute() ||
  PlaceRoute() => false,
};

/// The modules. [check] is the level check's and the stage exam's content (none: the module shows "not ready"). [bookImageUrl] turns a book page's picture (`img/<file>`) into its
/// address (the moments of Repaso's games, and Palabras' word pictures; Biblioteca shows no pictures since its rewrite of Nov 23, 2026); [voiceTest] is the voice test's content (null when its file could not be read).
/// [phoneVoice] is the phone's own voice, the same one as `Services.phoneVoice`, which Repaso uses to say a learner's
/// added word that has no recording (null: no voice).
List<FeatureModule> coquiModules({
  required String Function(String path) bookImageUrl,
  VoiceTestData? voiceTest,
  CheckContent check = const CheckContent.none(),
  PhoneVoice? phoneVoice,
}) {
  final library = _held(_libraryPart, library_feature.loadLibrary);
  final words = _held(_wordsPart, words_feature.loadLibrary);
  final checkPart = _held(_checkPart, check_feature.loadLibrary);
  final review = _held(_reviewPart, review_feature.loadLibrary);
  final video = _held(_videoPart, video_feature.loadLibrary);
  // Splitting does nothing outside the web: load all five at once, so they are there before the first tap.
  if (!kIsWeb) {
    for (final part in [library, words, checkPart, review, video]) {
      unawaited(part.load());
    }
  }
  return [
    deferredLibrary(library),
    deferredWords(words, bookImageUrl: bookImageUrl),
    speakingModule(voiceTest: voiceTest),
    const ProfileModule(),
    deferredCheck(checkPart, check: check, imageUrl: bookImageUrl),
    deferredReview(review, bookImageUrl: bookImageUrl, phoneVoice: phoneVoice),
    const TownModule(),
    deferredVideo(video),
  ];
}

/// Biblioteca: the tab `library`, [BookRoute] and [ImportRoute].
@visibleForTesting
DeferredModule deferredLibrary(DeferredPart part) => DeferredModule(
  id: 'library',
  tabId: 'library',
  part: part,
  make: () => library_feature.LibraryModule(),
  owns: _libraryOwns,
);

/// Palabras: the tab `words` and [AddWordRoute]. [bookImageUrl] turns a word picture's path (`word_assets/<slug>.png`) into its address.
@visibleForTesting
DeferredModule deferredWords(
  DeferredPart part, {
  required String Function(String path) bookImageUrl,
}) => DeferredModule(
  id: 'words',
  tabId: 'words',
  part: part,
  make: () => words_feature.WordsModule(imageUrl: bookImageUrl),
  owns: _wordsOwns,
);

/// The level check and the stage exams (`CheckModule`): no tab. It comes before Repaso in the list, so it answers
/// [LevelCheckRoute].
@visibleForTesting
DeferredModule deferredCheck(
  DeferredPart part, {
  required CheckContent check,
  required String Function(String path) imageUrl,
}) => DeferredModule(
  id: 'check',
  part: part,
  make: () => check_feature.CheckModule(
    levelCheck: check.levelCheck,
    soundTestClipId: check.soundTestClipId,
    stageExams: check.stageExams,
    stageExamSoundTestClipId: check.stageExamSoundTestClipId,
    imageUrl: imageUrl,
  ),
  owns: _checkOwns,
);

/// Repaso: no tab.
@visibleForTesting
DeferredModule deferredReview(
  DeferredPart part, {
  required String Function(String path) bookImageUrl,
  PhoneVoice? phoneVoice,
}) => DeferredModule(
  id: 'review',
  part: part,
  make: () => review_feature.ReviewModule(
    imageUrl: bookImageUrl,
    speakText: phoneVoice?.speak,
    stopSpeaking: phoneVoice?.stop,
    canSpeakText: phoneVoice?.canSpeak,
  ),
  owns: _reviewOwns,
);

/// The video module: no tab.
@visibleForTesting
DeferredModule deferredVideo(DeferredPart part) => DeferredModule(
  id: 'video',
  part: part,
  make: () => video_feature.VideoModule(),
  owns: _videoOwns,
);

/// Hablar's module. There is no entry to the voice test on the tab (v=39 links it from nowhere): it opens by its
/// address only (`#/prueba-voz`). With no [voiceTest] (its file could not be read) that address opens the Town.
FeatureModule speakingModule({VoiceTestData? voiceTest}) => SpeakingModule(
  voiceTest: voiceTest == null ? null : voiceTestContent(voiceTest),
  shortCallsEnabled: true,
);

/// The voice test's content, from the file read at the start: its lines, each with its hint and its targets, and the
/// seven Spanish words around them (`VoiceTestLabels`, by the names [VoiceTestData.labelNames] holds).
VoiceTestContent voiceTestContent(VoiceTestData data) => VoiceTestContent(
  lines: [
    for (final l in data.lines)
      VoiceLine(l.text, [
        for (final t in l.targets) VoiceTarget(t.word, t.forms),
      ], hint: l.hint),
  ],
  labels: VoiceTestLabels(
    listening: data.labels['listening']!,
    processing: data.labels['processing']!,
    unavailable: data.labels['unavailable']!,
    again: data.labels['again']!,
    mic: data.labels['mic']!,
    next: data.labels['next']!,
    progress: data.labels['progress']!,
  ),
);
