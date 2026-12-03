/// Every English line the video screen shows or says. Screens and tests read them from here.
abstract final class VideoWording {
  static const countsAsListening = 'Counts as listening';
  static const minutesNote =
      "Minutes count here. Words don't yet: Coquí has no text for this video.";
  static const back5 = '5 s back';
  static const speed = 'Speed';
  static const play = 'Play';
  static const pause = 'Pause';
  static const loop = 'Loop';
  static const playback = 'Playback';
  static const onYouTube = 'on YouTube';
  static const previous = 'Previous';
  static const next = 'Next';
  static const upNext = 'Up next';
  static const showQueue = 'Show the list';
  static const hideQueue = 'Hide the list';
  static const youTubeTerms = 'YouTube Terms of Service: youtube.com/t/terms';
  static const googlePrivacy =
      'Google Privacy Policy: policies.google.com/privacy';

  static const transcript = 'Transcript';
  static const addSubtitles = 'Add subtitles';
  static const replaceSubtitles = 'Replace subtitles';
  static const removeSubtitles = 'Remove subtitles';
  static const cancel = 'Cancel';
  static const loadFile = 'Load file';
  static const subtitlesLabel = 'Subtitles text';
  static const subtitlesHint = 'Paste the text of a .srt or .vtt file';
  static const noSubtitlesFound =
      'No subtitles found in that text. Paste a .srt or .vtt track.';
  static const fileUnreadable = 'That file could not be read.';
  static const noTranscript =
      'No subtitles for this video yet. Add a .srt or .vtt track to read along.';
  static const generateSubtitles = 'Generate subtitles';
  static const generatingSubtitles = 'Making subtitles…';
  static const generateFailed =
      'Subtitles could not be made. Check your connection and try again.';
  static const generateCapReached =
      'Auto-subtitles are paused: the \$5 testing limit has been reached. '
      'You can still paste or load a .srt or .vtt file.';
  static const tryAgain = 'Try again';
  static const oneNewWord = 'One new word in this line';
  static const closeCard = 'Close';
  static const noMeaning = 'No meaning for this word in the course yet.';
  static const statusKnown = 'Known';
  static const statusLearning = 'Learning';
  static const statusNew = 'New';
  static const keepWord = 'Learn this word';
  static const inRepaso = 'In Repaso.';
  static const inRepasoToday = 'In Repaso. It comes back today.';
  static const meaningLabel = 'Meaning';
  static const meaningHint = 'Type what it means';
  static const needMeaning = 'It needs a meaning first.';

  /// What a screen reader says for a transcript line: "0:03, then the text".
  static String lineLabel(String time, String text) => '$time, $text';

  /// What a screen reader says for a tappable word.
  static String wordLabel(String word, String status) => '$word, $status';

  static const hubTitle = 'Videos';
  static const pasteLabel = 'YouTube link';
  static const pasteHint = 'Paste a video or playlist link';
  static const open = 'Open';
  static const save = 'Save';
  static const remove = 'Remove';
  static const badLink = 'That is not a YouTube video or playlist link.';
  static const saved = 'Saved.';
  static const alreadySaved = 'Already saved.';
  static const playlistSaved =
      'Saved. This list has no videos Coquí can queue yet.';
  static const savedShelf = 'Saved';
  static const savedVideo = 'Saved video';
  static const savedPlaylist = 'Saved playlist';
  static const suggested = 'Suggested for your level';
  static const noVideosYet = 'No videos yet';
  static const noSuggestions = 'Nothing to suggest yet.';

  /// "92% known": the comprehension badge.
  static String percentKnown(double p) => '${p.round()}% known';

  /// What a screen reader says for the badge.
  static String percentKnownLabel(double p) =>
      '${p.round()} percent of the words known';

  /// "Level A1 · Spain".
  static String levelAccent(String level, String accent) =>
      'Level $level · $accent';

  /// "2 of 5": where the video is in its playlist.
  static String position(int index, int total) => '${index + 1} of $total';

  /// "3 of 9 min" once the length is known, "3 min" before.
  static String minutesListened(int listened, int? total) =>
      total == null ? '$listened min' : '$listened of $total min';

  /// What a screen reader says for the listening bar.
  static String minutesListenedLabel(int listened, int? total) => total == null
      ? '$listened minutes watched'
      : '$listened of $total minutes watched';

  /// "1.25×": the speed as the button shows it.
  static String rate(double r) {
    final s = r == r.roundToDouble() ? r.toStringAsFixed(0) : '$r';
    return '$s×';
  }

  /// What a screen reader says for the speed button.
  static String speedNow(double r) =>
      '$speed, now ${rate(r).replaceAll('×', '')}';
}
