/** Every English line the video screen shows or says. Screens and tests read them from here. */
export const VIDEO_WORDING = {
  back5: '5 s back',
  speed: 'Speed',
  play: 'Play',
  pause: 'Pause',
  loop: 'Loop',
  playback: 'Playback',
  onYouTube: 'on YouTube',
  previous: 'Previous',
  next: 'Next',
  upNext: 'Up next',
  showQueue: 'Show the list',
  hideQueue: 'Hide the list',
  youTubeTerms: 'YouTube Terms of Service: youtube.com/t/terms',
  googlePrivacy: 'Google Privacy Policy: policies.google.com/privacy',

  transcript: 'Transcript',
  addSubtitles: 'Add subtitles',
  replaceSubtitles: 'Replace subtitles',
  removeSubtitles: 'Remove subtitles',
  removeSubtitlesTitle: 'Remove subtitles?',
  removeSubtitlesBody:
    'The text under this video goes away. Words you chose to learn stay in Repaso.',
  cancel: 'Cancel',
  loadFile: 'Load file',
  subtitlesLabel: 'Subtitles text',
  subtitlesHint: 'Paste the text of a .srt or .vtt file',
  noSubtitlesFound: 'No subtitles found in that text. Paste a .srt or .vtt track.',
  fileUnreadable: 'That file could not be read.',
  noTranscript: 'For subtitles, look for CC.',
  haveYourOwn: 'Have your own?',
  addHere: 'Add here',
  generateSubtitles: 'Generate subtitles',
  generatingSubtitles: 'Making subtitles…',
  generateFailed: 'Subtitles could not be made. Check your connection and try again.',
  generateCapReached:
    'Auto-subtitles are paused: the $5 testing limit has been reached. ' +
    'You can still paste or load a .srt or .vtt file.',
  tryAgain: 'Try again',
  closeCard: 'Close',
  playLineAgain: 'Play this line again',
  noMeaning: 'No meaning for this word in the course yet.',
  keepWord: 'Learn this word',
  inRepaso: 'In Repaso.',
  inRepasoToday: 'In Repaso. It comes back today.',
  meaningLabel: 'Meaning',
  meaningHint: 'Type what it means',
  needMeaning: 'It needs a meaning first.',

  /** What a screen reader says for a transcript line: "0:03, then the text". */
  lineLabel(time: string, text: string): string {
    return `${time}, ${text}`;
  },

  /** What a screen reader says for a tappable word. */
  wordLabel(word: string): string {
    return word;
  },

  hubTitle: 'Videos',
  pasteLabel: 'YouTube link',
  pasteHint: 'Paste a video or playlist link',
  hubHint:
    'Paste the link of a YouTube video or playlist above, then tap Open. You can save it once it is open.',
  open: 'Open',
  save: 'Save',
  savedLabel: 'Saved',
  remove: 'Remove',
  badLink: 'That is not a YouTube video or playlist link.',
  saved: 'Saved.',
  removed: 'Removed.',
  playlistSaved: 'Saved. This list has no videos Coquí can queue yet.',
  savedShelf: 'Saved',
  savedVideo: 'Saved video',
  savedPlaylist: 'Saved playlist',
  youTubePlaylist: 'YouTube playlist',
  suggested: 'Suggested for your level',
  noSuggestions: 'Nothing to suggest yet.',

  playlistLabel: 'Playlist',
  videosLabel: 'Videos',
  backToVideos: 'Back to Videos',
  backToPlaylist: 'Back to the playlist',
  openInYouTube: 'Open in YouTube',
  youTubeLinkCopied: 'YouTube link copied.',
  noQueueableVideos: 'This list has no videos Coquí can queue yet.',
  playerLoadFailed: "The video didn't load. Check your connection and try again.",
  subtitlesTag: 'Subtitles',
  youAreHere: 'You are here',
  startPlaylist: 'Start',
  continuePlaylist: 'Continue',
  videoThumbnail: 'Video thumbnail',

  /** "9 videos · 44 min". */
  playlistSummary(count: number, minutes: number): string {
    return `${String(count)} ${count === 1 ? 'video' : 'videos'} · ${String(minutes)} min`;
  },

  /** "Continue · 3 of 9" or "Start · 1 of 9". */
  playlistAction(options: { readonly currentIndex: number | null; readonly total: number }): string {
    const { currentIndex, total } = options;
    return currentIndex !== null && currentIndex >= 0
      ? `${VIDEO_WORDING.continuePlaylist} · ${VIDEO_WORDING.position(currentIndex, total)}`
      : `${VIDEO_WORDING.startPlaylist} · ${VIDEO_WORDING.position(0, total)}`;
  },

  /** "6 min · Subtitles · You are here". */
  videoRowMeta(options: {
    readonly minutes: number;
    readonly hasSubtitles: boolean;
    readonly isCurrent: boolean;
  }): string {
    const parts = [`${String(options.minutes)} min`];
    if (options.hasSubtitles) parts.push(VIDEO_WORDING.subtitlesTag);
    if (options.isCurrent) parts.push(VIDEO_WORDING.youAreHere);
    return parts.join(' · ');
  },

  /** "Up next · 9 videos". */
  upNextCount(total: number): string {
    return `${VIDEO_WORDING.upNext} · ${String(total)} ${total === 1 ? 'video' : 'videos'}`;
  },

  /** "92% known": the comprehension badge. */
  percentKnown(p: number): string {
    return `${String(Math.round(p))}% known`;
  },

  /** What a screen reader says for the badge. */
  percentKnownLabel(p: number): string {
    return `${String(Math.round(p))} percent of the words known`;
  },

  /** "Level A1 · Spain". */
  levelAccent(level: string, accent: string): string {
    return `Level ${level} · ${accent}`;
  },

  /** "2 of 5": where the video is in its playlist. */
  position(index: number, total: number): string {
    return `${String(index + 1)} of ${String(total)}`;
  },

  /** "1.25×": the speed as the button shows it. */
  rate(r: number): string {
    const s = r === Math.round(r) ? r.toFixed(0) : String(r);
    return `${s}×`;
  },

  /** What a screen reader says for the speed button. */
  speedNow(r: number): string {
    return `${VIDEO_WORDING.speed}, now ${VIDEO_WORDING.rate(r).replaceAll('×', '')}`;
  },
} as const;
