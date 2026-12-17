import {
  type AppInfo,
  type AppNavigator,
  type BookFileStore,
  type ClipPlayer,
  type Clock,
  type CourseCatalog,
  type Haptics,
  type KeyValueStore,
  type Language,
  type ProgressStore,
  type Rng,
  type WebPageFetcher,
  type WordDictionary,
  deleteKey,
  supportsDelete,
} from "@coqui/contracts";
import {
  useAppInfo,
  useAppNavigator,
  useBookFileStore,
  useClipPlayer,
  useClock,
  useCourseCatalog,
  useHaptics,
  useKeyValueStore,
  useLanguage,
  useProgressStore,
  useRng,
  useWordDictionary,
} from "@coqui/wiring";
import { createContext, createElement, useContext } from "react";
import type { PropsWithChildren } from "react";
import type {
  ImportFilePicker,
  LibraryExtraServices,
  ScannedPageReader,
  ShareInbox,
  VideoShelfSource,
} from "./contracts.ts";
import { ReadingStore } from "./reading.ts";
import type { DocumentImportWorkerClient } from "./worker/document-import-client.ts";

export interface LibraryServices {
  readonly courseCatalog: CourseCatalog;
  readonly language: Language;
  readonly appNavigator: AppNavigator;
  readonly wordDictionary: WordDictionary;
  readonly progressStore: ProgressStore;
  readonly keyValueStore: KeyValueStore;
  readonly bibliotecaStorage: KeyValueStore;
  readonly leerStorage: KeyValueStore;
  readonly clock: Clock;
  readonly rng: Rng;
  readonly haptics: Haptics;
  readonly appInfo: AppInfo;
  readonly clipPlayer: ClipPlayer;
  readonly bookFileStore: BookFileStore;
  readonly webPageFetcher: WebPageFetcher | null;
  readonly videoShelf: VideoShelfSource | null;
  readonly scannedPageReader: ScannedPageReader | null;
  readonly filePicker: ImportFilePicker | null;
  readonly shareInbox: ShareInbox | null;
  readonly documentParser: DocumentImportWorkerClient | null;
}

function makePrefixedStore(base: KeyValueStore, prefix: string): KeyValueStore {
  if (supportsDelete(base)) {
    return {
      read(key: string): string | null {
        return base.read(prefix + key);
      },
      write(key: string, value: string): Promise<void> {
        return base.write(prefix + key, value);
      },
      delete(key: string): Promise<void> {
        return deleteKey(base, prefix + key);
      },
    } as KeyValueStore;
  }
  return {
    read(key: string): string | null {
      return base.read(prefix + key);
    },
    write(key: string, value: string): Promise<void> {
      return base.write(prefix + key, value);
    },
  };
}

const LibraryExtrasContext = createContext<LibraryExtraServices>({});

export type LibraryServicesProviderProps = PropsWithChildren<{
  readonly extras: LibraryExtraServices;
}>;

export function LibraryServicesProvider({
  extras,
  children,
}: LibraryServicesProviderProps) {
  return createElement(LibraryExtrasContext, { value: extras }, children);
}

export function useLibraryServices(
  extras: LibraryExtraServices = {},
): LibraryServices {
  const ctxExtras = useContext(LibraryExtrasContext);
  const courseCatalog = useCourseCatalog();
  const language = useLanguage();
  const appNavigator = useAppNavigator();
  const wordDictionary = useWordDictionary();
  const progressStore = useProgressStore();
  const keyValueStore = useKeyValueStore();
  const clock = useClock();
  const rng = useRng();
  const haptics = useHaptics();
  const appInfo = useAppInfo();
  const clipPlayer = useClipPlayer();
  const bookFileStore = useBookFileStore();

  const storageSpace = extras.storageSpace ?? ctxExtras.storageSpace;
  const bibliotecaStorage =
    extras.bibliotecaStorage ??
    ctxExtras.bibliotecaStorage ??
    storageSpace?.(ReadingStore.space) ??
    makePrefixedStore(keyValueStore, "coqui.biblioteca.");
  const leerStorage =
    extras.leerStorage ??
    ctxExtras.leerStorage ??
    storageSpace?.("leer") ??
    makePrefixedStore(keyValueStore, "coqui.leer.");

  return {
    courseCatalog,
    language,
    appNavigator,
    wordDictionary,
    progressStore,
    keyValueStore,
    bibliotecaStorage,
    leerStorage,
    clock,
    rng,
    haptics,
    appInfo,
    clipPlayer,
    bookFileStore,
    webPageFetcher: extras.webPageFetcher ?? ctxExtras.webPageFetcher ?? null,
    videoShelf: extras.videoShelf ?? ctxExtras.videoShelf ?? null,
    scannedPageReader: extras.scannedPageReader ?? ctxExtras.scannedPageReader ?? null,
    filePicker: extras.filePicker ?? ctxExtras.filePicker ?? null,
    shareInbox: extras.shareInbox ?? ctxExtras.shareInbox ?? null,
    documentParser: extras.documentParser ?? ctxExtras.documentParser ?? null,
  };
}
