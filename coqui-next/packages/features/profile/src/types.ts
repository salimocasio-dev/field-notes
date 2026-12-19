import type {
  AppRoute,
  BackupFileSaver,
  CourseCatalog,
  KeyValueStore,
  ProgressBackup,
  ProgressStoreCollection,
  Subscribable,
  TownPack,
} from "@coqui/contracts";
import type { CoquiServices } from "@coqui/wiring";

export type DashState = "done" | "current" | "notYet";

export interface PickedTextFile {
  readonly name: string;
  readonly text: string;
}

export interface BackupFilePicker {
  pickJson(): Promise<PickedTextFile | null>;
}

export interface ExportedTextFile {
  readonly fileName: string;
  readonly mimeType: string;
  readonly text: string;
}

export interface DictionaryExportSource {
  /** Reads verbatim `es-en.tsv` UTF-8 text without modifications or restrictions. */
  readTsv(): Promise<string>;
  /** Reads verbatim `NOTICE.md` UTF-8 text without modifications or restrictions. */
  readNotice(): Promise<string>;
}

export interface DictionaryFileSaver {
  save(file: ExportedTextFile): Promise<string | null>;
}

export type OfflinePackStatus =
  | "bundled"
  | "installed"
  | "available"
  | "downloading"
  | "verifying"
  | "error";

export interface OfflinePackInfo {
  readonly id: string;
  readonly name: string;
  readonly description: string;
  readonly languageCode?: string;
  readonly sizeBytes: number;
  readonly entryCount?: number;
  readonly status: OfflinePackStatus;
  readonly removable: boolean;
  readonly progressFraction?: number;
  readonly verified?: boolean;
  readonly errorMessage?: string;
}

export interface OfflinePackManager {
  readonly packs: readonly OfflinePackInfo[];
  readonly changes?: Subscribable<void>;
  install?(packId: string): Promise<void>;
  remove?(packId: string): Promise<void>;
  verify?(packId: string): Promise<boolean>;
}

export interface LicenseNoticeFile {
  readonly fileName: string;
  readonly text: string;
}

export interface LicenseNoticeEntry {
  readonly id: string;
  readonly spdxId: string;
  readonly name: string;
  readonly version?: string;
  readonly license: string;
  readonly scope: string;
  readonly copyright?: string;
  readonly source?: string;
  readonly noticeFiles: readonly LicenseNoticeFile[];
}

export interface ProfileExtras {
  readonly progressStores?: ProgressStoreCollection;
  readonly availableCourses?: readonly CourseCatalog[];
  readonly townPack?: TownPack;
  readonly progressBackup?: ProgressBackup;
  readonly backupFileSaver?: BackupFileSaver;
  readonly backupFilePicker?: BackupFilePicker;
  readonly storageSpace?: (name: string) => KeyValueStore;
  readonly offlinePacks?: OfflinePackManager;
  readonly dictionaryExport?: DictionaryExportSource;
  readonly dictionaryFileSaver?: DictionaryFileSaver;
  readonly licenseNotices?: readonly LicenseNoticeEntry[];
  readonly levelCheckAvailable?: boolean;
}

export interface ProfileServicesProps {
  readonly services?: CoquiServices | undefined;
  readonly extras?: ProfileExtras | undefined;
}

export interface ProfileScreenProps extends ProfileServicesProps {
  readonly route: AppRoute;
}
