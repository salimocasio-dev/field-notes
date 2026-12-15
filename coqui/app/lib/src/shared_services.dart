/// The one place the app builds a [Services].
library;

import 'package:app/src/no_pictures.dart';
import 'package:app/src/platform.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_wiring/coqui_wiring.dart';

/// Builds a [Services] with every platform-wide field taken from [platform].
///
/// Every `Services(...)` in the app goes through here: the parts, the shell's
/// own screens and the Town. A platform service added to [AppPlatform] is
/// wired here once, so it reaches all three trees at the same time and none
/// is left null in one of them.
///
/// [phoneVoice] replaces the platform's voice for one tree (the Town's, which
/// goes quiet when the Town is not shown); left null, the platform's is used.
///
/// The values that differ per tree (progress, course, clips, speech, call,
/// navigation, rng, storage, motion, and the optional course, backup, video
/// and Town values) are parameters.
Services appServices({
  required AppPlatform platform,
  required ProgressStore progress,
  required CourseCatalog course,
  required ClipPlayer clips,
  required SpeechListener speech,
  required CallSession call,
  required AppNavigator nav,
  required Rng rng,
  required KeyValueStore Function(String space) storage,
  required bool reduceMotion,
  List<CourseCatalog> availableCourses = const [],
  ProgressStoreCollection? progressStores,
  ProgressBackup? progressBackup,
  VideoShelfSource? videoShelf,
  TownPack? townPack,
  TownEngine? townEngine,
  void Function(bool inRoom)? onTownRoomModeChanged,
  PhoneVoice? phoneVoice,
}) => Services(
  progress: progress,
  course: course,
  clips: clips,
  speech: speech,
  call: call,
  nav: nav,
  clock: platform.clock,
  rng: rng,
  haptics: platform.haptics,
  info: platform.info,
  pictures: const NoPictures(),
  storage: storage,
  reduceMotion: reduceMotion,
  entitlements: platform.entitlements,
  progressStores: progressStores,
  availableCourses: availableCourses,
  progressBackup: progressBackup,
  backupFileSaver: platform.backupFileSaver,
  filePicker: platform.filePicker,
  bookFiles: platform.bookFiles,
  webPages: platform.webPages,
  phoneVoice: phoneVoice ?? platform.phoneVoice,
  dictionary: platform.dictionary,
  townEngine: townEngine,
  townPack: townPack,
  onTownRoomModeChanged: onTownRoomModeChanged,
  videoShelf: videoShelf,
  openExternalUrl: platform.openExternalUrl,
);
