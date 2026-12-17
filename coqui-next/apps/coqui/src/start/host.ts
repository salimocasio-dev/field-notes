import type { ReadText } from '@coqui/content';
import type {
  AppInfo,
  BackupFileSaver,
  Clock,
  ExternalUrlOpener,
  Haptics,
  Rng,
  TownStageAssetResolver,
  TownStageFactory,
} from '@coqui/contracts';
import type {
  AppLifecycle,
  AudioCoordinator,
  AudioCoordinatorOptions,
  BackupStaging,
  CoquiStorage,
  CredentialStore,
  ProgressStorageOptions,
} from '@coqui/platform';

import type { WindowChannel } from './presence.ts';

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
  readonly stageFactory: TownStageFactory<HTMLElement>;
  readonly stageAssets: TownStageAssetResolver;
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
}
