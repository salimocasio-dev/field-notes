export {
  LIBRARY_MODULE_ID,
  ownsLibraryRoute,
  LibraryScreen,
  Screen,
  type LibraryScreenProps,
} from "./module.tsx";

export { LibraryWording, ReaderTexts } from "./wording.ts";

export {
  isYouTubeVideoId,
  supportsRepasoCatalog,
  repasoStoryFinished,
  RepasoServing,
  repasoServing,
  WebPageBlockedError,
  isWebPageBlockedError,
  type VideoShelfKind,
  type VideoShelfCard,
  type VideoShelfData,
  type VideoShelfSource,
  type RepasoScoring,
  type RepasoSentence,
  type RepasoPairLine,
  type RepasoWhere,
  type RepasoSay,
  type RepasoWord,
  type RepasoData,
  type RepasoCatalog,
  type PickedImportFile,
  type ImportFilePicker,
  type ScannedPageReader,
  type SharedImport,
  type ShareInbox,
  type LibraryExtraServices,
} from "./contracts.ts";

export {
  readingWords,
  readingKey,
  readingExactKey,
  readingLines,
  READING_PAGE_SIZE,
  DEFAULT_STAGE_MAX,
  MAX_STORY_NEW_WORDS,
  PERSONAL_BOOK_PREFIX,
  ReaderParagraph,
  paragraphText,
  sentenceRanges,
  joinChapterParagraphs,
  ReadingStorageFullError,
  makeReadingPlace,
  ReadingStore,
  ReadingVocabulary,
  readingCoverageTotal,
  readingCoverage,
  meetsReadingCoverage,
  tracksReading,
  readingProgress,
  sortShelfByRecent,
  keepReadingBook,
  keepReadingEyebrow,
  type ReaderSentence,
  type ReaderSentenceRange,
  type ReadingChapter,
  type ReadingText,
  type ReadingPlace,
  type ReadingCoverage,
  type AddReadingTextInput,
} from "./reading.ts";

export {
  coveragePhraseStretch,
  coveragePhraseClose,
  coveragePhraseEasy,
  coveragePhrase,
  BookCoverage,
  coverage,
  coverageOfText,
} from "./book-coverage.ts";

export { STORY_PLOTS, type StoryPlot } from "./story-plots.ts";
export {
  StoryGenerator,
  type StoryDraft,
  type StoryGenerateOptions,
  type StoryCanWriteOptions,
} from "./story-generator.ts";

export { ReadingAudio, type ReadingAudioWordMatch } from "./reading-audio.ts";

export {
  READER_LINE_SPACING_MULTIPLIER,
  READER_PALETTES,
  paletteForTheme,
  READER_SPEED_VALUES,
  ReaderSettings,
  loadReaderSettings,
  saveReaderSettings,
  ReaderDocument,
  ReaderEarIndex,
  ReaderWordMeanings,
  type ReaderPageTheme,
  type ReaderFont,
  type ReaderLineSpacing,
  type ReaderPalette,
  type ReaderSettingsInput,
  type ReaderChapterDoc,
  type WordMarkKind,
} from "./reader-model.ts";

export {
  extractReaderSentence,
  ReaderWordKeeper,
  type ExtractedReaderSentence,
  type ReaderKeepState,
  type KeepWordInput,
} from "./reader-word-keeper.ts";

export {
  isDropCapEligible,
  firstGraphemeEnd,
  paginateDocument,
  pageForAnchor,
  estimateBookPages,
  estimateBookPagesFromText,
  makePreviewReadingText,
  type PageParagraphSlice,
  type ReaderPage,
  type PaginateDocumentInput,
} from "./reader-pagination.ts";

export {
  youTubeThumbnailUrl,
  LibraryVideoCard,
  LibraryVideoShelfData,
  type LibraryVideoKind,
} from "./video-shelf.ts";

export {
  astToParsedBook,
  parsePastedBook,
  type ParsedBook,
} from "./parsers/ast-to-book.ts";
export {
  ImportFailure,
  assertPlainTextDocumentAst,
  type PlainTextHeadingNode,
  type PlainTextParagraphNode,
  type PlainTextBlockNode,
  type PlainTextChapterAst,
  type PlainTextDocumentFormat,
  type PlainTextDocumentAst,
} from "./parsers/document-ast.ts";

export {
  parseWebPageAddress,
  sharedWebAddress,
  webFileName,
  webContentKind,
  headerCharset,
  type WebContentKind,
} from "./parsers/web-page-parser.ts";

export {
  deriveBookTitleFromFileName,
  deriveBookTitleFromText,
  parsePlainTextParagraphs,
  decodeTxtBytes,
} from "./parsers/text-parser.ts";

export {
  WorkerPolicyViolationError,
  installRestrictiveWorkerPolicy,
  parseDocumentRequest,
  type DocumentParseRequest,
  type DocumentWorkerOutboundMessage,
} from "./worker/worker-policy.ts";

export {
  DEFAULT_WORKER_PARSE_TIMEOUT_MS,
  WorkerUnavailableError,
  createWebWorkerDocumentParser,
  createInProcessIsolatedDocumentParser,
  createDefaultDocumentParser,
  type DocumentImportWorkerClient,
  type DocumentParseOptions,
} from "./worker/document-import-client.ts";

export {
  SUPPORTED_IMPORT_FORMATS,
  SUPPORTED_IMPORT_EXTENSIONS,
  asWebPageJobState,
  BookImporter,
  type ImportJobState,
  type ImportErrorItem,
  type ImportBookResult,
  type BookImporterOptions,
} from "./book-importer.ts";

export {
  LibraryServicesProvider,
  useLibraryServices,
  type LibraryServices,
  type LibraryServicesProviderProps,
} from "./services.ts";

export { ReadingHome, type ReadingHomeProps } from "./ui/ReadingHome.tsx";
export {
  SILENT_PAGE_IDLE_CAP_MS,
  TextReader,
  type TextReaderProps,
} from "./ui/TextReader.tsx";
export {
  ReaderSettingsSheet,
  type ReaderSettingsSheetProps,
} from "./ui/ReaderSettingsSheet.tsx";
export {
  WordMeaningBubble,
  type WordMeaningBubbleProps,
} from "./ui/WordMeaningBubble.tsx";
export { ImportScreen, type ImportScreenProps } from "./ui/ImportScreen.tsx";
