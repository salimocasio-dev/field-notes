/// All screen wording for `feature_library`.
///
/// Screens in `feature_library/lib/` and tests in `feature_library/test/` both
/// read from this file so changing a phrase is a single-line edit.
library;

/// Single source of truth for user-visible and semantic wording in
/// `feature_library`.
abstract final class LibraryWording {
  // Library home (`ReadingHome`).
  static const String libraryTitle = 'Library';
  static const String addYourOwnPill = '+ Add your own';
  static const String storiesSection = 'Stories';
  static const String booksSection = 'Books';
  static const String videosSection = 'Videos';
  static const String allVideos = 'All videos';
  static const String videosEmptyPrompt =
      'Nothing saved yet. These fit your level.';
  static const String videosEmptyNoSuggestions = 'Nothing saved yet.';
  static const String savedVideoFallbackTitle = 'Saved video';
  static const String savedPlaylistFallbackTitle = 'Saved playlist';
  static const String videoThumbnailSemantic = 'Video thumbnail';

  static String videoMeta({int? watchedMinutes, int? totalMinutes}) {
    if (totalMinutes != null &&
        totalMinutes > 0 &&
        watchedMinutes != null &&
        watchedMinutes > 0) {
      return 'YouTube · $watchedMinutes of $totalMinutes min';
    }
    if (totalMinutes != null && totalMinutes > 0) {
      return 'YouTube · $totalMinutes min';
    }
    return 'YouTube';
  }

  static String savedPlaylistMeta({int? watchedCount, int? videoCount}) {
    if (watchedCount != null &&
        watchedCount >= 0 &&
        videoCount != null &&
        videoCount > 0) {
      return 'Playlist · $watchedCount of $videoCount';
    }
    if (videoCount != null && videoCount > 0) {
      return videoCount == 1
          ? 'Playlist · 1 video'
          : 'Playlist · $videoCount videos';
    }
    return 'Playlist';
  }

  static String suggestedPlaylistMeta({String? cefrLevel, String? accent}) {
    final parts = <String>[
      'Playlist',
      if (cefrLevel != null && cefrLevel.trim().isNotEmpty)
        'Level ${cefrLevel.trim()}',
      if (accent != null && accent.trim().isNotEmpty) accent.trim(),
    ];
    return parts.join(' · ');
  }

  static String videoDurationBadge({int? durationSeconds, int? totalMinutes}) {
    if (durationSeconds != null && durationSeconds > 0) {
      final hours = durationSeconds ~/ 3600;
      final minutes = (durationSeconds % 3600) ~/ 60;
      final seconds = durationSeconds % 60;
      final secText = seconds.toString().padLeft(2, '0');
      if (hours > 0) {
        final minText = minutes.toString().padLeft(2, '0');
        return '$hours:$minText:$secText';
      }
      return '$minutes:$secText';
    }
    if (totalMinutes != null && totalMinutes > 0) {
      return '$totalMinutes min';
    }
    return '';
  }

  static const String newStoryLocked = 'Come back when you learn more words.';
  static const String newStoryOpen = 'A new story at your level';
  static const String writeMyStory = 'Write my story';
  static const String writingStoryTitle = 'Writing your story';
  static const String writingStorySubtitle = 'With the words you know.';
  static const String newStoryTag = 'New';
  static const String noStoryMatchFocused =
      'There’s no new story that fits both your practice words and your current level.';
  static const String storyWriteFailed =
      'The story couldn’t be written. Try again.';
  static const String storySaveFailed =
      'The story couldn’t be saved. Try again.';
  static const String emptyShelfBooks = 'No books on your shelf yet.';
  static const String continueReading = 'Continue reading';
  static const String practiceWordsLabel = 'Practice words (optional)';
  static const String practiceWordsHelper =
      'Separate words or phrases with commas. Leave blank for review.';
  static const String cancel = 'Cancel';
  static const String removeBookTitle = 'Remove this book?';
  static const String removeStoryTitle = 'Remove this story?';
  static const String removeBody =
      'It goes off your shelf and off this device, with your place in it.';
  static const String removeButton = 'Remove';
  static const String removeFromLibrary = 'Remove from library';
  static const String removeFailed = "Couldn't remove it. Try again.";
  static const String wordNoMeaning =
      'No meaning for this word in the course yet.';
  static const String wordNoRecording = 'No recording for this word yet.';
  static const String learnThisWord = 'Learn this word';
  static const String inRepaso = 'In Repaso.';
  static const String inRepasoToday = 'In Repaso. It comes back today.';
  static const String meaningLabel = 'Meaning in English';
  static const String meaningHint = 'Type what it means';
  static const String needMeaning =
      'Add a meaning so Repaso can ask this word.';

  // Reader completion ("Fin") and shelf badge.
  static const String readerFin = 'Fin';
  static const String backToLibrary = 'Library';
  static const String readAgain = 'Read again';
  static const String readBadge = 'Read ✓';

  static String keepReadingPageProgress({
    required int page,
    required int totalPages,
    required int minutesLeft,
  }) => 'Page $page of $totalPages · $minutesLeft min left in the chapter';

  static String keepReadingPageSemantic({
    required int page,
    required int totalPages,
  }) => 'Page $page of $totalPages';

  // Import screen (`ImportScreen`), paste screen (`PasteTextScreen`),
  // importer (`BookImporter`), and coverage (`BookCoverage`).
  static const String importTitle = 'Add your own';
  static const String importClose = 'Close';
  static const String addingNowHeading = 'Adding now';
  static const String readyHeading = 'Ready';
  static const String stepOpeningDetail =
      'Opening the file. Then: reading the pages.';
  static const String stepReadingDetail =
      'Reading the pages. Then: checking its words against yours.';
  static const String stepCheckingDetail = 'Checking its words against yours.';
  static const String formatEpub = 'EPUB';
  static const String formatTxt = 'TXT';
  static const String formatWord = 'Word';
  static const String formatPasted = 'Text';
  static const String formatPdf = 'PDF';
  static const String formatWebPage = 'Web page';

  static const String coveragePhraseStretch =
      'A stretch for now. Reading gets easy near 98%.';
  static const String coveragePhraseClose =
      'Close. Reading gets easy near 98%.';
  static const String coveragePhraseEasy = 'Easy to read now.';

  static const String pasteTextTile = 'Paste text';
  static const String chooseFileButton = 'Choose a file';
  static const String pasteScreenTitle = 'Paste text';
  static const String pasteTitleLabel = 'Title (optional)';
  static const String pasteBodyHint = 'Paste or type text here';
  static const String pasteAddButton = 'Add';
  static const String untitledBook = 'Untitled text';

  // The "Web page" tile, its screen (`WebPageScreen`), and the Share line.
  static const String webPageTile = 'Web page';
  static const String webPageScreenTitle = 'Web page';
  static const String webPageAddressLabel = 'Page address';
  static const String webPageAddressHint = 'https://';
  static const String webPageAddButton = 'Add';
  // The "YouTube video" tile. It opens the video module's screen
  // (`VideosRoute`); the Library has no YouTube screen of its own.
  static const String youTubeTile = 'YouTube video';
  static const String shareLine = 'Or from any app: Share, then Coquí.';
  static const String stepOpeningPageDetail =
      'Opening the page. Then: reading the pages.';

  static const String errorLockedBook =
      "Locked by the store it came from. Coquí can't open locked books.";
  static const String errorInvalidText =
      "Couldn't read this file as plain text.";
  static const String errorInvalidEpub = "Couldn't read this EPUB file.";
  static const String errorInvalidDocx = "Couldn't read this Word file.";
  static const String errorCouldNotOpen = "Couldn't open this file.";
  static const String errorCouldNotAdd = "Couldn't add this text.";
  static const String errorEmptyText = 'This file has no text to read.';
  static const String errorStorageFull =
      "Couldn't save this book on this device.";
  static const String errorPickerUnavailable =
      "Choosing a file isn't available here yet. Use Paste text meanwhile.";
  static const String errorInvalidPdf = "Couldn't read this PDF file.";
  static const String errorProtectedPdf =
      "This PDF is protected. Coquí can't open protected PDFs.";
  static const String errorScannedOnWeb =
      'This PDF is scanned pages. Coquí reads scanned pages in the phone app.';
  static const String errorScannedUnavailable =
      "Reading scanned pages isn't available here yet.";
  static const String errorScannedFailed =
      "Couldn't read the text on these scanned pages.";
  static const String errorWebPageOnWeb =
      "This site can't be read from the web app. Use the phone app, or copy its text into Paste text.";
  static const String errorWebPageUnavailable =
      "Adding web pages isn't available here yet. Use Paste text meanwhile.";
  static const String errorWebPageAddress =
      "That doesn't look like a web address.";
  static const String errorWebPageCouldNotOpen =
      "Couldn't open this page. Check the address and your connection.";
  static const String errorWebPageNoText = 'This page has no text to read.';
  static const String errorWebPageUnsupported =
      "Coquí can't read what's at this address.";

  static String formatList(List<String> formats) {
    if (formats.isEmpty) return '';
    if (formats.length == 1) return formats.first;
    if (formats.length == 2) return '${formats[0]} or ${formats[1]}';
    final head = formats.sublist(0, formats.length - 1).join(', ');
    return '$head or ${formats.last}';
  }

  static String importIntro(List<String> formats) =>
      'Books and documents in ${formatList(formats)}. Only you can see what you add.';

  static String stepOfTotal(int step, {int total = 3}) =>
      'Step $step of $total.';

  static String stepSemanticLabel(int step, {int total = 3}) =>
      'Step $step of $total';

  static String stepReadingPagesDetail(int done, int total) =>
      'Reading the pages, $done of $total. Then: checking its words against yours.';

  static String stepReadingScannedPagesDetail(int done, int total) =>
      'Reading the scanned pages, $done of $total. Then: checking its words against yours.';

  static String bookMetaLine({
    required String format,
    required int pages,
    int? chapters,
  }) {
    final pagesText = pages == 1 ? '1 page' : '$pages pages';
    if (chapters != null && chapters > 1) {
      return '$format · $pagesText · $chapters chapters';
    }
    return '$format · $pagesText';
  }

  static String coverageHeadline(int percent) =>
      "You've heard $percent% of its words.";

  static String coverageSemanticLabel(int percent) =>
      'You know $percent percent of its words';

  static String errorUnsupportedFormat(List<String> formats) =>
      'Only ${formatList(formats)} files can be opened right now.';

  static String skippedScannedPagesWarning(int count, {required bool isWeb}) {
    final prefix = count == 1
        ? '1 scanned page was skipped.'
        : '$count scanned pages were skipped.';
    final suffix = isWeb
        ? ' Coquí reads scanned pages in the phone app.'
        : " Reading scanned pages isn't available here yet.";
    return '$prefix$suffix';
  }

  static String formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      final kb = bytes / 1024;
      return '${kb.toStringAsFixed(bytes < 10 * 1024 ? 1 : 0)} KB';
    }
    final mb = bytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }
}
