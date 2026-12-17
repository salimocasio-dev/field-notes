// The six native plugins of this package (Kotlin `dev.salimocasio.coqui.platform`,
// Swift target `CoquiPlatform`). Everything else reaches native code through these.
import { registerPlugin, type PluginListenerHandle } from '@capacitor/core';
import type {
  YouTubePlayerBounds,
  YouTubePlayerErrorEvent,
  YouTubePlayerMetadataEvent,
  YouTubePlayerMountOptions,
  YouTubePlayerStateChangeEvent,
  YouTubePlayerWebResourceErrorEvent,
} from './youtube-player';

/** `CoquiStorage`: preferences, book files and the restore journal. */
export interface NativeStoragePlugin {
  prefsGetAll(): Promise<{ readonly entries: Readonly<Record<string, string>> }>;
  prefsSet(options: { key: string; value: string }): Promise<void>;
  /** Removes the key whatever the type of its value. */
  prefsRemove(options: { key: string }): Promise<void>;
  /** Every `coqui.` key, also those `prefsGetAll` leaves out as not readable text. */
  prefsKeys(): Promise<{ readonly keys: readonly string[] }>;
  /** Resolves once the earlier changes are on disk, as far as the system can say. */
  prefsFlush(): Promise<void>;
  booksWrite(options: { fileName: string; content: string }): Promise<void>;
  booksRead(options: { fileName: string }): Promise<{ readonly content?: string | null }>;
  booksDelete(options: { fileName: string }): Promise<void>;
  booksList(): Promise<{
    readonly fileNames: readonly string[];
    /** Temporary files an interrupted book write left behind. */
    readonly stagingNames: readonly string[];
  }>;
  booksDeleteStaging(options: { fileName: string }): Promise<void>;
  journalRead(): Promise<{ readonly text?: string | null }>;
  journalWrite(options: { text: string }): Promise<void>;
  /** Also removes what an interrupted journal write left behind. */
  journalClear(): Promise<void>;
  /** Temporary files an interrupted journal write left behind. */
  journalStagingNames(): Promise<{ readonly names: readonly string[] }>;
}

/** `CoquiCredentials`: Keychain on iOS, Android Keystore on Android. */
export interface NativeCredentialsPlugin {
  get(options: { name: string }): Promise<{ readonly value?: string | null }>;
  set(options: { name: string; value: string }): Promise<void>;
  delete(options: { name: string }): Promise<void>;
}

/** `CoquiWebPage`: the SSRF-guarded page download. */
export interface NativeWebPagePlugin {
  fetch(options: {
    url: string;
    maxBytes: number;
    timeoutMs: number;
    maxRedirects: number;
    userAgent: string;
  }): Promise<{
    readonly url: string;
    readonly status: number;
    readonly contentType?: string | null;
    readonly bodyBase64: string;
  }>;
}

export interface NativeIntent {
  readonly action?: string | null;
  readonly data?: string | null;
  readonly type?: string | null;
  readonly text?: string | null;
}

/** `CoquiLifecycle`: foreground/background and incoming intents. */
export interface NativeLifecyclePlugin {
  addListener(
    eventName: 'appStateChange',
    listener: (event: { readonly state: 'active' | 'background' }) => void,
  ): Promise<PluginListenerHandle>;
  addListener(
    eventName: 'newIntent',
    listener: (event: NativeIntent) => void,
  ): Promise<PluginListenerHandle>;
  launchIntent(): Promise<{ readonly intent?: NativeIntent | null }>;
}

/** `CoquiBackupFile`: saving the learner's backup file. */
export interface NativeBackupFilePlugin {
  save(options: { fileName: string; text: string }): Promise<{ readonly location?: string | null }>;
  /** Saves UTF-8 text under the exact name; Android's picker is given the MIME essence. */
  saveText(options: {
    fileName: string;
    mimeType: string;
    text: string;
  }): Promise<{ readonly location?: string | null }>;
  /** Deletes the staged copies no save is using; `remaining` names the ones still there. */
  purgeStaging(): Promise<{ readonly remaining: readonly string[] }>;
}

/** `CoquiYouTubePlayer`: an isolated child web view with no channel from the page to native. */
export interface NativeYouTubePlayerPlugin {
  mount(options: YouTubePlayerMountOptions): Promise<void>;
  updateBounds(options: { playerId: string; bounds: YouTubePlayerBounds }): Promise<void>;
  play(options: { playerId: string }): Promise<void>;
  pause(options: { playerId: string }): Promise<void>;
  seekTo(options: { playerId: string; seconds: number }): Promise<void>;
  setRate(options: { playerId: string; rate: number }): Promise<void>;
  loadVideo(options: { playerId: string; videoId: string; embedUrl: string }): Promise<void>;
  getCurrentTime(options: { playerId: string }): Promise<{ readonly seconds: number }>;
  destroy(options: { playerId: string }): Promise<void>;
  destroyAll(): Promise<void>;
  addListener(
    eventName: 'stateChange',
    listener: (event: YouTubePlayerStateChangeEvent) => void,
  ): Promise<PluginListenerHandle>;
  addListener(
    eventName: 'metadata',
    listener: (event: YouTubePlayerMetadataEvent) => void,
  ): Promise<PluginListenerHandle>;
  addListener(
    eventName: 'error',
    listener: (event: YouTubePlayerErrorEvent) => void,
  ): Promise<PluginListenerHandle>;
  addListener(
    eventName: 'webResourceError',
    listener: (event: YouTubePlayerWebResourceErrorEvent) => void,
  ): Promise<PluginListenerHandle>;
}

export const nativeStoragePlugin = registerPlugin<NativeStoragePlugin>('CoquiStorage');
export const nativeCredentialsPlugin = registerPlugin<NativeCredentialsPlugin>('CoquiCredentials');
export const nativeWebPagePlugin = registerPlugin<NativeWebPagePlugin>('CoquiWebPage');
export const nativeLifecyclePlugin = registerPlugin<NativeLifecyclePlugin>('CoquiLifecycle');
export const nativeBackupFilePlugin = registerPlugin<NativeBackupFilePlugin>('CoquiBackupFile');
export const nativeYouTubePlayerPlugin =
  registerPlugin<NativeYouTubePlayerPlugin>('CoquiYouTubePlayer');
