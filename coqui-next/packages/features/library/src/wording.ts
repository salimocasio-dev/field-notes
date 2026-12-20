export const LibraryWording = {
  libraryTitle: "Library",
  addYourOwnPill: "+ Add your own",
  storiesSection: "Stories",
  booksSection: "Books",
  videosSection: "Videos",
  allVideos: "All videos",
  videosEmptyPrompt: "Nothing saved yet. These fit your level.",
  videosEmptyNoSuggestions: "Nothing saved yet.",
  savedVideoFallbackTitle: "Saved video",
  savedPlaylistFallbackTitle: "Saved playlist",
  videoThumbnailSemantic: "Video thumbnail",

  videoMeta(options: { watchedMinutes?: number | null; totalMinutes?: number | null } = {}): string {
    const { watchedMinutes, totalMinutes } = options;
    if (
      totalMinutes !== undefined &&
      totalMinutes !== null &&
      totalMinutes > 0 &&
      watchedMinutes !== undefined &&
      watchedMinutes !== null &&
      watchedMinutes > 0
    ) {
      return `YouTube · ${String(watchedMinutes)} of ${String(totalMinutes)} min`;
    }
    if (totalMinutes !== undefined && totalMinutes !== null && totalMinutes > 0) {
      return `YouTube · ${String(totalMinutes)} min`;
    }
    return "YouTube";
  },

  savedPlaylistMeta(options: { watchedCount?: number | null; videoCount?: number | null } = {}): string {
    const { watchedCount, videoCount } = options;
    if (
      watchedCount !== undefined &&
      watchedCount !== null &&
      watchedCount >= 0 &&
      videoCount !== undefined &&
      videoCount !== null &&
      videoCount > 0
    ) {
      return `Playlist · ${String(watchedCount)} of ${String(videoCount)}`;
    }
    if (videoCount !== undefined && videoCount !== null && videoCount > 0) {
      return videoCount === 1
        ? "Playlist · 1 video"
        : `Playlist · ${String(videoCount)} videos`;
    }
    return "Playlist";
  },

  suggestedPlaylistMeta(options: { cefrLevel?: string | null; accent?: string | null } = {}): string {
    const parts: string[] = ["Playlist"];
    const cefr = options.cefrLevel?.trim();
    if (cefr !== undefined && cefr !== "") {
      parts.push(`Level ${cefr}`);
    }
    const accent = options.accent?.trim();
    if (accent !== undefined && accent !== "") {
      parts.push(accent);
    }
    return parts.join(" · ");
  },

  videoDurationBadge(options: { durationSeconds?: number | null; totalMinutes?: number | null } = {}): string {
    const { durationSeconds, totalMinutes } = options;
    if (durationSeconds !== undefined && durationSeconds !== null && durationSeconds > 0) {
      const hours = Math.floor(durationSeconds / 3600);
      const minutes = Math.floor((durationSeconds % 3600) / 60);
      const seconds = Math.floor(durationSeconds % 60);
      const secText = String(seconds).padStart(2, "0");
      if (hours > 0) {
        const minText = String(minutes).padStart(2, "0");
        return `${String(hours)}:${minText}:${secText}`;
      }
      return `${String(minutes)}:${secText}`;
    }
    if (totalMinutes !== undefined && totalMinutes !== null && totalMinutes > 0) {
      return `${String(totalMinutes)} min`;
    }
    return "";
  },

  newStoryLocked: "Come back when you learn more words.",
  newStoryOpen: "A new story at your level",
  writeMyStory: "Write my story",
  writingStoryTitle: "Writing your story",
  writingStorySubtitle: "With the words you know.",
  newStoryTag: "New",
  noStoryMatchFocused:
    "There’s no new story that fits both your practice words and your current level.",
  storyWriteFailed: "The story couldn’t be written. Try again.",
  storySaveFailed: "The story couldn’t be saved. Try again.",
  emptyShelfBooks: "No books on your shelf yet.",
  continueReading: "Continue reading",
  practiceWordsLabel: "Practice words (optional)",
  practiceWordsHelper: "Separate words or phrases with commas. Leave blank for review.",
  cancel: "Cancel",
  removeBookTitle: "Remove this book?",
  removeStoryTitle: "Remove this story?",
  removeBody: "It goes off your shelf and off this device, with your place in it.",
  removeButton: "Remove",
  removeFromLibrary: "Remove from library",
  removeHint: "Press and hold, or press Delete, to remove from library.",
  removeFailed: "Couldn't remove it. Try again.",
  wordNoMeaning: "No meaning for this word in the course yet.",
  wordNoRecording: "No recording for this word yet.",
  learnThisWord: "Learn this word",
  inRepaso: "In Repaso.",
  inRepasoToday: "In Repaso. It comes back today.",
  meaningLabel: "Meaning in English",
  meaningHint: "Type what it means",
  needMeaning: "Add a meaning so Repaso can ask this word.",

  writeStoryPromptTitle: "What should your story have?",
  writeStoryWordsPlaceholder: "e.g. café, mañana, caminar",
  writeStoryAction: "Write story",
  emptyLibraryTitle: "Your library is waiting",
  emptyLibraryBody: "Add a book, article, PDF, or write your own story to read here.",
  readAction: "Read",
  pageCountLabel(pages: number): string {
    return pages === 1 ? "1 page" : `${String(pages)} pages`;
  },

  readerFin: "Fin",
  finSubtitle: "You reached the end of this book.",
  backToLibrary: "Library",
  readAgain: "Read again",
  readBadge: "Read ✓",

  keepReadingPageProgress(options: { page: number; totalPages: number; minutesLeft: number }): string {
    return `Page ${String(options.page)} of ${String(options.totalPages)} · ${String(options.minutesLeft)} min left in the chapter`;
  },

  keepReadingPageSemantic(options: { page: number; totalPages: number }): string {
    return `Page ${String(options.page)} of ${String(options.totalPages)}`;
  },

  importTitle: "Add your own",
  importClose: "Close",
  addingNowHeading: "Adding now",
  readyHeading: "Ready",
  stepOpeningDetail: "Opening the file. Then: reading the pages.",
  stepReadingDetail: "Reading the pages. Then: checking its words against yours.",
  stepCheckingDetail: "Checking its words against yours.",
  formatEpub: "EPUB",
  formatTxt: "TXT",
  formatWord: "Word",
  formatPasted: "Text",
  formatPdf: "PDF",
  formatWebPage: "Web page",

  coveragePhraseStretch: "A stretch for now. Reading gets easy near 98%.",
  coveragePhraseClose: "Close. Reading gets easy near 98%.",
  coveragePhraseEasy: "Easy to read now.",

  pasteTextTile: "Paste text",
  chooseFileButton: "Choose a file",
  pasteScreenTitle: "Paste text",
  pasteTitleLabel: "Title (optional)",
  pasteBodyHint: "Paste or type text here",
  pasteAddButton: "Add",
  untitledBook: "Untitled text",

  webPageTile: "Web page",
  webPagePhoneOnlyNote: "Phone app",
  webPageUnavailableNote: "Unavailable",
  webPageScreenTitle: "Web page",
  webPageAddressLabel: "Page address",
  webPageAddressHint: "https://",
  webPageAddButton: "Add",
  youTubeTile: "YouTube video",
  shareLine: "Or from any app: Share, then Coquí.",
  stepOpeningPageDetail: "Opening the page. Then: reading the pages.",

  errorLockedBook: "Locked by the store it came from. Coquí can't open locked books.",
  errorInvalidText: "Couldn't read this file as plain text.",
  errorInvalidEpub: "Couldn't read this EPUB file.",
  errorInvalidDocx: "Couldn't read this Word file.",
  errorCouldNotOpen: "Couldn't open this file.",
  errorCouldNotAdd: "Couldn't add this text.",
  errorEmptyText: "This file has no text to read.",
  errorStorageFull: "Couldn't save this book on this device.",
  errorPickerUnavailable: "Choosing a file isn't available here yet. Use Paste text meanwhile.",
  errorInvalidPdf: "Couldn't read this PDF file.",
  errorProtectedPdf: "This PDF is protected. Coquí can't open protected PDFs.",
  errorScannedOnWeb: "This PDF is scanned pages. Coquí reads scanned pages in the phone app.",
  errorScannedUnavailable: "Reading scanned pages isn't available here yet.",
  errorScannedFailed: "Couldn't read the text on these scanned pages.",
  errorWebPageOnWeb:
    "This site can't be read from the web app. Use the phone app, or copy its text into Paste text.",
  errorWebPageUnavailable: "Adding web pages isn't available here yet. Use Paste text meanwhile.",
  errorWebPageAddress: "That doesn't look like a web address.",
  errorWebPageCouldNotOpen: "Couldn't open this page. Check the address and your connection.",
  errorWebPageNoText: "This page has no text to read.",
  errorWebPageUnsupported: "Coquí can't read what's at this address.",

  formatList(formats: readonly string[]): string {
    if (formats.length === 0) return "";
    if (formats.length === 1) return formats[0] ?? "";
    if (formats.length === 2) return `${formats[0] ?? ""} or ${formats[1] ?? ""}`;
    const head = formats.slice(0, formats.length - 1).join(", ");
    return `${head} or ${formats[formats.length - 1] ?? ""}`;
  },

  importIntro(formats: readonly string[]): string {
    return `Books and documents in ${LibraryWording.formatList(formats)}. Only you can see what you add.`;
  },

  stepOfTotal(step: number, total = 3): string {
    return `Step ${String(step)} of ${String(total)}.`;
  },

  stepSemanticLabel(step: number, total = 3): string {
    return `Step ${String(step)} of ${String(total)}`;
  },

  stepReadingPagesDetail(done: number, total: number): string {
    return `Reading the pages, ${String(done)} of ${String(total)}. Then: checking its words against yours.`;
  },

  stepReadingScannedPagesDetail(done: number, total: number): string {
    return `Reading the scanned pages, ${String(done)} of ${String(total)}. Then: checking its words against yours.`;
  },

  bookMetaLine(options: { format: string; pages: number; chapters?: number | null }): string {
    const pagesText = options.pages === 1 ? "1 page" : `${String(options.pages)} pages`;
    if (options.chapters !== undefined && options.chapters !== null && options.chapters > 1) {
      return `${options.format} · ${pagesText} · ${String(options.chapters)} chapters`;
    }
    return `${options.format} · ${pagesText}`;
  },

  coverageHeadline(percent: number): string {
    return `You've heard ${String(percent)}% of its words.`;
  },

  coverageSemanticLabel(percent: number): string {
    return `You know ${String(percent)} percent of its words`;
  },

  errorUnsupportedFormat(formats: readonly string[]): string {
    return `Only ${LibraryWording.formatList(formats)} files can be opened right now.`;
  },

  skippedScannedPagesWarning(count: number, options: { isWeb: boolean }): string {
    const prefix =
      count === 1
        ? "1 scanned page was skipped."
        : `${String(count)} scanned pages were skipped.`;
    const suffix = options.isWeb
      ? " Coquí reads scanned pages in the phone app."
      : " Reading scanned pages isn't available here yet.";
    return `${prefix}${suffix}`;
  },

  formatFileSize(bytes: number): string {
    if (bytes < 1024) return `${String(bytes)} B`;
    if (bytes < 1024 * 1024) {
      const kb = bytes / 1024;
      return `${kb.toFixed(bytes < 10 * 1024 ? 1 : 0)} KB`;
    }
    const mb = bytes / (1024 * 1024);
    return `${mb.toFixed(1)} MB`;
  },
} as const;

export const ReaderTexts = {
  close: "Close",
  audioUnavailable: "No recording for this yet.",
  textUnavailable: "This text is not available.",
  previousPage: "Previous page",
  nextPage: "Next page",
  finishBook: "Finish book",
  textSize: "Text and page",
  settingsButton: "Aa",
  smallerText: "A−",
  largerText: "A+",
  textSizeLabel: "Text size",
  fontLabel: "Font",
  fontHelpLine: "No font is fastest for everyone. Keep the one you read most easily.",
  lineSpacingLabel: "Line spacing",
  pageThemeLabel: "Page",
  readingHelpersLabel: "Reading helpers",
  underlineLearningWords: "Underline words I'm still learning",
  lightUpSentence: "Light up the sentence being read",
  chaptersTitle: "Chapters",
  listenAction: "Listen",
  pauseAction: "Pause",
  untitledChapter(index: number): string {
    return `Chapter ${String(index)}`;
  },
  pageCounter(page: number, totalPages: number): string {
    return `${String(page)} / ${String(totalPages)}`;
  },
  playWordAudio(word: string): string {
    return `Hear ${word}`;
  },
} as const;
