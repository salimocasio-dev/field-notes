// Every persisted `coqui.` key of the Flutter app, so the new code reads the same data.
// Each name is the full key: a named storage space `x` prefixes its keys `coqui.x.`
// (coqui_platform `storage/spaces.dart`).

// progress_backup.dart: kBackupFormat, kBackupVersion, kBackupKeyPrefix
/** The `format` every backup file names. */
export const BACKUP_FORMAT = 'coqui-progress';
/** The backup file version this app makes; it reads this one and older ones. */
export const BACKUP_VERSION = 1;
/** Every saved key with this prefix goes into the backup, except the excluded ones. */
export const BACKUP_KEY_PREFIX = 'coqui.';

/** The old single-language store. Owner: coqui_progress `shared_progress.dart`. */
export const LEGACY_PALABRAS_KEY = 'coqui.palabras.v1';
/** Voice-test diagnostics. Owner: feature_speaking `voice_test_controller.dart`. */
export const VOICE_TEST_RUN_KEY = 'coqui.hablaprueba.run';

// progress_backup.dart: kBackupExcludedKeys
/** Keys with the prefix that never go into a backup file. */
export const BACKUP_EXCLUDED_KEYS: readonly string[] = Object.freeze([
  LEGACY_PALABRAS_KEY,
  VOICE_TEST_RUN_KEY,
]);

// progress_backup.dart: isBackupKey
export function isBackupKey(key: string): boolean {
  return key.startsWith(BACKUP_KEY_PREFIX) && !BACKUP_EXCLUDED_KEYS.includes(key);
}

/** Streak, minutes and active language. Owner: coqui_progress `shared_progress.dart`. */
export const SHARED_PROGRESS_KEY = 'coqui.shared.v1';

/** One language's words and stories. Owner: coqui_progress `shared_progress.dart`. */
export function languageProgressKey(languageCode: string): string {
  // Dart: ArgumentError
  if (languageCode === '' || /[.\s]/.test(languageCode)) {
    throw new TypeError(
      'languageCode: must be a non-empty language code without dots or whitespace',
    );
  }
  return `coqui.${languageCode}.palabras.v1`;
}

/** Speech recognition is unavailable. Owner: coqui_platform `web_platform.dart`. */
export const SPEECH_UNAVAILABLE_KEY = 'coqui.habla.nodisp';

/** Old web app's last game; no Dart reader. Owner: coqui_platform `coqui_platform.dart`. */
export const LEGACY_GAME_LAST_KEY = 'coqui.juego.ult';
/** Old web app's game memory; no Dart reader. Owner: coqui_platform `coqui_platform.dart`. */
export const LEGACY_GAME_MEMORY_KEY = 'coqui.juego.mem';

/** Old reader text size. Owner: feature_library `reader_model.dart`. */
export const LEGACY_READER_SIZE_KEY = 'coqui.leer.tam';
/** Reader settings. Owner: feature_library `reader_model.dart`. */
export const READER_SETTINGS_KEY = 'coqui.leer.settings';

/** The learner's shelf of texts. Owner: feature_library `reading.dart`. */
export const LIBRARY_TEXTS_KEY = 'coqui.biblioteca.texts';

/** One text's body. Owner: feature_library `reading.dart`. */
export function libraryBodyKey(textId: string): string {
  return `coqui.biblioteca.body:${textId}`;
}

/** One text's chapters. Owner: feature_library `reading.dart`. */
export function libraryChaptersKey(textId: string): string {
  return `coqui.biblioteca.chapters:${textId}`;
}

/** The reading place in one text. Owner: feature_library `reading.dart`. */
export function libraryPlaceKey(textId: string): string {
  return `coqui.biblioteca.place:${textId}`;
}

/** Saved videos and playlists. Owner: feature_video `video_shelf.dart`. */
export const VIDEO_SAVED_KEY = 'coqui.video.saved';
/** Watch progress per video. Owner: feature_video `video_watch_progress.dart`. */
export const VIDEO_WATCH_PROGRESS_KEY = 'coqui.video.watch_progress';
/** Where each playlist was left. Owner: feature_video `playlist_place.dart`. */
export const VIDEO_PLAYLIST_PLACES_KEY = 'coqui.video.playlist_places';

/** One video's transcript. Owner: feature_video `transcripts/transcript_store.dart`. */
export function videoTranscriptKey(videoId: string): string {
  return `coqui.video.transcript.${videoId}`;
}

/** Finished checks. Owner: feature_check `check_store.dart`. */
export const CHECK_RESULTS_KEY = 'coqui.feature_check.results';
/** The check in progress. Owner: feature_check `check_store.dart`. */
export const CHECK_IN_PROGRESS_KEY = 'coqui.feature_check.in_progress';

/** One stage exam's session. Owner: feature_check `exam_session.dart`. */
export function stageExamSessionKey(testId: string): string {
  return `coqui.feature_check.stage_exam_session_${testId}`;
}

/** A language's stage exam results. Owner: feature_check `exam_session.dart`. */
export function stageExamResultsKey(languageCode: string): string {
  return `coqui.feature_check.stage_exam_results_${languageCode}`;
}

/** The last review served. Owner: feature_review `repaso_plan.dart`. */
export const REVIEW_LAST_KEY = 'coqui.review.repaso.last';
/** The last review kind. Owner: feature_review `repaso_plan.dart`. */
export const REVIEW_KIND_KEY = 'coqui.review.repaso.kind';

/** Call time used in one month (`month` 1-12). Owner: feature_speaking `call_minutes.dart`. */
export function callUsedMsKey(year: number, month: number): string {
  return `coqui.speak.usedMs-${String(year)}-${String(month)}`;
}

/** The install hint was shown. Owner: feature_profile `install_hint.dart`. */
export const INSTALL_HINT_SHOWN_KEY = 'coqui.yo.installHintShown';

// The Town asks for the space `town`; the app host gives it `town_<pack>` (es, fr, ar).

/** The Town save. Owner: app `town_runtime.dart`. */
export function townSaveKey(packCode: string): string {
  return `coqui.town_${packCode}.town_save`;
}

/** Copy of a Town save that could not be read. Owner: app `town_runtime.dart`. */
export function townUnreadableSaveKey(packCode: string): string {
  return `coqui.town_${packCode}.town_save_unreadable`;
}

/** First-quest tips state. Owner: feature_town `town_save_store.dart`. */
export function townFirstQuestTipsKey(packCode: string): string {
  return `coqui.town_${packCode}.town_first_quest_tips`;
}

/** Quiet mode. Owner: feature_town `town_save_store.dart`. */
export function townQuietModeKey(packCode: string): string {
  return `coqui.town_${packCode}.town_quiet_mode`;
}

/** Whether the Town map is open. Owner: feature_town `town_save_store.dart`. */
export function townMapOpenKey(packCode: string): string {
  return `coqui.town_${packCode}.town_map_open`;
}
