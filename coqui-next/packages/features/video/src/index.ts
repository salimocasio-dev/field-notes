export {
  isYouTubePlaylistId,
  isYouTubeVideoId,
  youTubePlaylistId,
  youTubeVideoId,
} from './youtube-links.ts';
export {
  defaultOpenExternalUrl,
  openExternalUrlWithFallback,
  youTubePlaylistUrl,
  youTubeThumbnailUrl,
  youTubeVideoUrl,
} from './youtube-urls.ts';

export {
  COQUI_APP_ID,
  DEFAULT_APP_IDENTITY_ORIGIN,
  YOUTUBE_NOCOOKIE_HOST,
  YOUTUBE_STANDARD_HOST,
  buildYouTubeEmbedUrl,
  resolveWebEmbedOrigin,
  validateAppIdentityOrigin,
  type BuildYouTubeEmbedUrlOptions,
  type YouTubeEmbedHost,
} from './player/identity.ts';
export {
  IsolatedNativeYouTubePort,
  UnavailableNativeYouTubePort,
  isFatalWebResourceError,
  mapYouTubeStateCode,
  type IsolatedNativeYouTubePortOptions,
  type IsolatedYouTubeWebViewBridge,
  type NativeErrorEvent,
  type NativeMetadataEvent,
  type NativePlayerBounds,
  type NativePluginListenerHandle,
  type NativeStateChangeEvent,
  type NativeWebResourceErrorEvent,
  type NativeYouTubeMountOptions,
} from './player/native-webview-port.ts';
export {
  DEFAULT_VIDEO_PLAYBACK,
  VIDEO_PLAY_STATES,
  type VideoPlayState,
  type VideoPlayback,
  type VideoPlayerFactory,
  type VideoPlayerPort,
  type VideoPlayerViewProps,
} from './player/types.ts';
export {
  DEFAULT_HANDSHAKE_RETRY_MS,
  DEFAULT_HANDSHAKE_TIMEOUT_MS,
  DEFAULT_MOUNT_LOAD_TIMEOUT_MS,
  WebYouTubePort,
  type WebYouTubePortOptions,
} from './player/web-iframe-port.ts';
export {
  createYouTubePlayerPort,
  isIsolatedYouTubeWebViewBridge,
  resolveIsolatedYouTubeBridge,
  type CreateYouTubePlayerPortOptions,
} from './player/youtube-port.ts';

export { VIDEO_WORDING } from './wording.ts';
export { notifyVideoStoreChanged, videoStoreChanges } from './video-store-changes.ts';
export {
  VIDEO_STORAGE_PREFIX,
  VIDEO_STORAGE_SPACE,
  createPrefixedKeyValueStore,
  resolveVideoStorage,
} from './video-storage.ts';
export { SAVED_KINDS, VideoShelf, type SavedItem, type SavedKind } from './video-shelf.ts';
export { PlaylistPlaceStore } from './playlist-place.ts';
export {
  VideoWatchProgressStore,
  type VideoWatchProgress,
} from './video-watch-progress.ts';
export { PlayTimeCounter } from './play-time.ts';
export {
  CEFR_LEVELS,
  knownWordsFrom,
  learnerCefrLevel,
  levelDistance,
  seenWordsFrom,
  type CefrLevel,
} from './learner.ts';
export { rankFeed, type FeedEntry } from './video-feed.ts';
export {
  ENABLE_PENDING_PERMISSION_PLAYLISTS,
  LICENSE_STATUSES,
  PLAYLISTS,
  allowBundledTranscriptFor,
  bundledTranscriptAssetFor,
  enabledPlaylists,
  playlistById,
  playlistFor,
  playlistIndexOf,
  transcriptAssetForVideo,
  videoFor,
  type LicenseStatus,
  type Playlist,
  type RegistryFilterOptions,
  type VideoItem,
} from './playlists/playlist-registry.ts';
export {
  TranscriptScorer,
  buildComprehensionScore,
  type ComprehensionScore,
  type TranscriptScorerOptions,
} from './transcript-scorer.ts';
export {
  EMPTY_VIDEO_SHELF_DATA,
  RegistryVideoShelfSource,
  VIDEO_SHELF_KINDS,
  createVideoShelfSource,
  type CreateVideoShelfSourceOptions,
  type RegistryVideoShelfSourceOptions,
  type VideoShelfCard,
  type VideoShelfData,
  type VideoShelfKind,
  type VideoShelfSource,
} from './video-shelf-source.ts';

export { parseSubtitles, type Cue } from './transcripts/cue-parser.ts';
export {
  BUNDLED_TRANSCRIPT_PATHS,
  loadBundledTranscript,
} from './transcripts/bundled-transcripts.ts';
export { TranscriptStore } from './transcripts/transcript-store.ts';
export {
  WORD_STATUSES,
  WordLookup,
  type WordInfo,
  type WordLookupOptions,
  type WordStatus,
} from './transcripts/word-lookup.ts';
export {
  KEEP_STATES,
  WordKeeper,
  type KeepState,
  type WordKeeperOptions,
} from './transcripts/keep-word.ts';
export {
  CourseWordResolver,
  SubtitleHeardTracker,
  type PlaybackSample,
} from './transcripts/heard-words.ts';
export {
  AUTO_TRANSCRIPT_ERROR_KINDS,
  AutoTranscriptException,
  ENABLE_AUTO_TRANSCRIPTS,
  PERSONAL_USE_TRANSCRIPTS,
  type AutoTranscriptErrorKind,
  type AutoTranscriptExceptionOptions,
  type AutoTranscriptProvider,
} from './transcripts/auto-transcript.ts';
export {
  CAPTION_PROXY_URL,
  CaptionProxyConfig,
  YouTubeCaptionTranscriptProvider,
  youtubeJson3ToWebVtt,
  type CaptionClientLike,
  type CaptionFetchResultLike,
  type CaptionRetryWait,
  type YouTubeCaptionTranscriptProviderOptions,
} from './transcripts/youtube-caption-transcript.ts';
export {
  ALLOWED_AUDIO_EXTENSIONS,
  ElevenLabsScribeAutoTranscriptProvider,
  SCRIBE_COST_PER_HOUR_USD,
  SCRIBE_MODEL_ID,
  SCRIBE_PROXY_URL,
  SCRIBE_TESTING_CAP_USD,
  SCRIBE_TIMESTAMPS_GRANULARITIES,
  ScribeProxyConfig,
  createCreatorLicensedAudioUrl,
  filePickerAudioSourceResolver,
  isAllowedCreatorAudioUri,
  mimeTypeForAudioFileName,
  parseScribeTranscriptResponse,
  scribeToWebVtt,
  type AudioFilePickerLike,
  type ElevenLabsScribeProviderOptions,
  type PickedAudioFile,
  type RetryDelay,
  type ScribeAudioSource,
  type ScribeAudioSourceResolver,
  type ScribeSegment,
  type ScribeTimestampsGranularity,
  type ScribeTranscribeRequest,
  type ScribeTranscriptResponse,
  type ScribeTranscriptTransport,
  type ScribeWord,
} from './transcripts/scribe-transcript.ts';
export {
  TRANSCRIPT_AUTO_STATES,
  TranscriptController,
  type TranscriptAssetLoader,
  type TranscriptAutoState,
  type TranscriptControllerOptions,
  type TranscriptOpenCard,
} from './transcripts/transcript-controller.ts';

export { YouTubeThumbnail, type YouTubeThumbnailProps } from './ui/YouTubeThumbnail.tsx';
export {
  RemoveSubtitlesSheet,
  type RemoveSubtitlesSheetProps,
} from './ui/RemoveSubtitlesSheet.tsx';
export {
  TranscriptWordCard,
  type TranscriptWordCardProps,
} from './ui/TranscriptWordCard.tsx';
export { TranscriptEditor, type TranscriptEditorProps } from './ui/TranscriptEditor.tsx';
export {
  TranscriptCueList,
  formatCueTime,
  type TranscriptCueListProps,
} from './ui/TranscriptCueList.tsx';
export { TranscriptPanel, type TranscriptPanelProps } from './ui/TranscriptPanel.tsx';
export {
  VideoPlaybackControls,
  VideoPlayerFailedBanner,
  VideoScreenHeader,
  resolveVideoBackLabel,
  type VideoPlaybackControlsProps,
  type VideoPlayerFailedBannerProps,
  type VideoScreenHeaderProps,
} from './ui/VideoPlaybackControls.tsx';
export {
  GOOGLE_PRIVACY_URL,
  YOUTUBE_TERMS_URL,
  VideoInfoSection,
  VideoLegalFooter,
  VideoQueueSection,
  type VideoInfoSectionProps,
  type VideoLegalFooterProps,
  type VideoQueueSectionProps,
} from './ui/VideoQueueSection.tsx';
export {
  MIN_PLAYER_SIDE,
  VideoLandscapeLayout,
  VideoLandscapeSidePanel,
  VideoLandscapeStrip,
  computeSidewaysMetrics,
  type VideoLandscapeLayoutProps,
  type VideoLandscapeSidePanelProps,
  type VideoLandscapeStripProps,
  type VideoSidewaysMetrics,
} from './ui/VideoLandscapeLayout.tsx';
export { VIDEO_SPEEDS, VideoScreen, type VideoScreenProps } from './ui/VideoScreen.tsx';
export { PlaylistScreen, type PlaylistScreenProps } from './ui/PlaylistScreen.tsx';
export {
  VideosScreen,
  type TranscriptLoader,
  type VideosScreenProps,
} from './ui/VideosScreen.tsx';
export {
  VideoModuleScreen,
  createVideoModule,
  ownsVideoRoute,
  type CreateVideoModuleOptions,
  type VideoModuleDescriptor,
  type VideoModuleScreenProps,
} from './module.tsx';
