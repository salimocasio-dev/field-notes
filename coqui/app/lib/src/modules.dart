/// The one list of feature modules. The shell holds the only such list.
///
/// In order: Biblioteca, Palabras, Hablar, Yo (the four tabs besides the Town), Repaso and the level check (opened by
/// `ReviewRoute` and `LevelCheckRoute`), the Town (`TownModule`, which the Town's host makes the Town from) and the
/// YouTube video module (opened by `VideoRoute`). A route opens the screen of the first module whose `screenFor`
/// answers it. The bar's centre tab is the Town, which the shell is given as it is.
///
/// Deferred (web: their code is a separate download, fetched the first time one of their screens opens): Biblioteca,
/// Palabras, Repaso and the level check, and the video module, each a `DeferredModule` over a `deferred as` import.
/// The Town, Hablar and Yo stay eager: the Town and the welcome need them at the start. Outside the web (tests,
/// phones) all four libraries start loading at once, so they are there before the first tap.
library;

import 'dart:async';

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
final DeferredPart _reviewPart = DeferredPart(review_feature.loadLibrary);
final DeferredPart _videoPart = DeferredPart(video_feature.loadLibrary);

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

bool _reviewOwns(AppRoute route, Services s) => switch (route) {
  ReviewRoute() || LevelCheckRoute() => true,
  StoryRoute() ||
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

/// The modules. [bookImageUrl] turns a book page's picture (`img/<file>`) into its
/// address (the moments of Repaso's games; Biblioteca shows no pictures since its rewrite of Nov 23, 2026); [voiceTest] is the voice test's content (null when its file could not be read).
/// [phoneVoice] is the phone's own voice, the same one as `Services.phoneVoice`, which Repaso uses to say a learner's
/// added word that has no recording (null: no voice).
List<FeatureModule> coquiModules({
  required String Function(String path) bookImageUrl,
  VoiceTestData? voiceTest,
  PhoneVoice? phoneVoice,
}) {
  // Splitting does nothing outside the web: load all four at once, so they are there before the first tap.
  if (!kIsWeb) {
    for (final part in [_libraryPart, _wordsPart, _reviewPart, _videoPart]) {
      unawaited(part.load());
    }
  }
  return [
    deferredLibrary(_libraryPart),
    deferredWords(_wordsPart),
    speakingModule(voiceTest: voiceTest),
    const ProfileModule(),
    deferredReview(
      _reviewPart,
      bookImageUrl: bookImageUrl,
      phoneVoice: phoneVoice,
    ),
    const TownModule(),
    deferredVideo(_videoPart),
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

/// Palabras: the tab `words` and [AddWordRoute].
@visibleForTesting
DeferredModule deferredWords(DeferredPart part) => DeferredModule(
  id: 'words',
  tabId: 'words',
  part: part,
  make: () => words_feature.WordsModule(),
  owns: _wordsOwns,
);

/// Repaso and the level check: no tab.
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
