import type { ReadText } from '@coqui/content';
import type {
  AppInfo,
  BackupFileSaver,
  Clock,
  ExternalUrlOpener,
  Haptics,
  ImportFilePicker,
  Rng,
  TownPack,
  TownStageAssetResolver,
  TownStageFactory,
  WebPageFetcher,
} from '@coqui/contracts';
import type { BackupFilePicker, DictionaryFileSaver } from '@coqui/feature-profile';
import type {
  AppCheckTokenProvider,
  AppLifecycle,
  AudioCoordinator,
  AudioCoordinatorOptions,
  BackupStaging,
  CallCredentialProvider,
  CoquiStorage,
  CredentialStore,
  IsolatedYouTubePlayerBridge,
  NativeHttpGet,
  ProgressStorageOptions,
} from '@coqui/platform';

import type { MediaBlobStore } from '../media/store.ts';
import type { WindowChannel } from './presence.ts';

/** What a call needs of the app that only the app knows: who the learner is, and that it is our app. */
export interface CallSupport {
  readonly credentials: CallCredentialProvider;
  readonly appCheck: AppCheckTokenProvider;
}

/** What this build holds, as the build knew it. */
export interface BuildFacts {
  /** The asset pipeline's starter pack went into it. */
  readonly starterPack: boolean;
  /**
   * The level check's recordings it really holds, as repository paths
   * (`content/check/es/audio/….mp3`). A clip counts as recorded only if its file is in this list.
   */
  readonly checkRecordings: readonly string[];
  /** The pipeline's notices (`notices/README.md`) are in it. */
  readonly pipelineNotices: boolean;
}

/** What the app needs to offer the optional media packs from its own origin. */
export interface OptionalMediaHost {
  /** The build offers downloads from the app's own origin (`COQUI_OPTIONAL_MEDIA=self`). */
  readonly enabled: boolean;
  /** Where the installed packs are kept. */
  openStore(): MediaBlobStore;
  /** The bytes at `url`; rejects when the answer is not a success. */
  fetchBytes(url: string): Promise<Uint8Array>;
}

/** Everything the app takes from where it runs. Tests give fakes. */
export interface Host {
  readonly appInfo: AppInfo;
  readonly lifecycle: AppLifecycle;
  readonly clock: Clock;
  readonly rng: Rng;
  readonly haptics: Haptics;
  readonly openExternal: ExternalUrlOpener;
  /** The folder the app's files are served from, ending in a slash. */
  readonly base: string;
  readonly readText: ReadText;
  /**
   * The exact text of a file of the app: a byte-order mark and line endings are kept. For the files
   * the app hands on as they are.
   */
  readonly readExactText: ReadText;
  /**
   * The Town's stage for `pack`: its scenes come from the pack. `installedModels` says that
   * optional model packs are installed besides what this build holds.
   */
  createStageFactory(pack: TownPack, installedModels: boolean): TownStageFactory<HTMLElement>;
  /** Where a model of the build's own files is. */
  readonly stageAssets: TownStageAssetResolver;
  /** The call server's token address (`COQUI_CALL_TOKEN_URL`), checked by the build; null when unset. */
  readonly callTokenUrl: string | null;
  /** Who the learner is and the proof that this is our app; null where this host has none. */
  createCallSupport(): CallSupport | null;
  readonly optionalMedia: OptionalMediaHost;
  readonly build: BuildFacts;
  openStorage(): Promise<CoquiStorage>;
  /** Browser only: the other windows of the app, to tell them to step aside for a restore. */
  readonly windows?: WindowChannel;
  /**
   * Browser only: hears what other tabs change in the storage. `key` is null when all of it was
   * cleared. Returns the unsubscribe.
   */
  onOtherTabChange(listener: (key: string | null) => void): () => void;
  createBooks(): ProgressStorageOptions['books'];
  createRestoreJournal(): ProgressStorageOptions['journal'];
  createCredentials(): CredentialStore;
  createBackupSaver(): { readonly saver: BackupFileSaver; readonly staging?: BackupStaging };
  createAudio(options: AudioCoordinatorOptions): AudioCoordinator;
  createFilePicker(): ImportFilePicker;
  createBackupFilePicker(): BackupFilePicker;
  /** A phone only: the browser may not fetch other sites' pages. */
  createWebPageFetcher?(): WebPageFetcher;
  /** A phone only. */
  createNativeHttpGet?(): NativeHttpGet;
  /** A phone only: the text file saver that keeps a file's own name and type. */
  createDictionaryFileSaver?(): DictionaryFileSaver;
  /** A phone only: the isolated player the video part draws over the page. */
  createYouTubeBridge?(): IsolatedYouTubePlayerBridge;
}
