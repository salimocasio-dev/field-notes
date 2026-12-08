/// The one list of feature modules. The shell holds the only such list.
///
/// In order: Biblioteca, Palabras, Hablar, Yo (the four tabs besides the Town), Repaso and the level check (opened by
/// `ReviewRoute` and `LevelCheckRoute`), the Town (`TownModule`, which the Town's host makes the Town from) and the
/// YouTube video module (opened by `VideoRoute`). A route opens the screen of the first module whose `screenFor`
/// answers it. The bar's centre tab is the Town, which the shell is given as it is.
library;

import 'package:app/src/voice_test_data.dart';
import 'package:coqui_contracts/coqui_contracts.dart' show PhoneVoice;
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_library/feature_library.dart';
import 'package:feature_profile/feature_profile.dart';
import 'package:feature_review/feature_review.dart';
import 'package:feature_speaking/feature_speaking.dart';
import 'package:feature_town/feature_town.dart';
import 'package:feature_video/feature_video.dart';
import 'package:feature_words/feature_words.dart';

/// The modules. [bookImageUrl] turns a book page's picture (`img/<file>`) into its
/// address (the moments of Repaso's games; Biblioteca shows no pictures since its rewrite of Nov 23, 2026); [voiceTest] is the voice test's content (null when its file could not be read).
/// [phoneVoice] is the phone's own voice, the same one as `Services.phoneVoice`, which Repaso uses to say a learner's
/// added word that has no recording (null: no voice).
List<FeatureModule> coquiModules({
  required String Function(String path) bookImageUrl,
  VoiceTestData? voiceTest,
  PhoneVoice? phoneVoice,
}) => [
  const LibraryModule(),
  const WordsModule(),
  speakingModule(voiceTest: voiceTest),
  const ProfileModule(),
  ReviewModule(
    imageUrl: bookImageUrl,
    speakText: phoneVoice?.speak,
    stopSpeaking: phoneVoice?.stop,
    canSpeakText: phoneVoice?.canSpeak,
  ),
  const TownModule(),
  const VideoModule(),
];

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
