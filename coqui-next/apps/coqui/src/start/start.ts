import { ContentCatalog, OfflineDictionary, TownPackLoader, type LoadedTownPack } from '@coqui/content';
import {
  supportsLanguageCatalog,
  SPANISH,
  type AppNavigator,
  type BackupFileSaver,
  type CourseCatalog,
  type Language,
  type ProgressBackup,
} from '@coqui/contracts';
import { ProgressStorage, type AudioCoordinator, type CredentialStore } from '@coqui/platform';
import { AppProgressBackup, ProgressStores } from '@coqui/progress';
import { prepareActiveTownPack } from '@coqui/town-overlays';
import type { CoquiServices } from '@coqui/wiring';

import { preBillingEntitlements } from './entitlements.ts';
import type { Host } from './host.ts';
import type { IntentInbox } from './intents.ts';
import { languageOnlyCatalog } from './language-catalog.ts';
import { NO_SHELL_NAMES, parseShellNames, SHELL_NAMES_PATH, type ShellNames } from './shell-names.ts';
import { AppTownEngine } from './town-engine.ts';
import {
  mergeTownItemIdWords,
  storeLanguageForPack,
  townPackStorageSpace,
  tryNormalizeTownPackCode,
  type TownPackCode,
} from './town-packs.ts';
import { createWriteGate } from './write-gate.ts';

/** The services the app builds that are not yet part of `CoquiServices`. */
export interface ExtraServices {
  readonly progressStores: ProgressStores;
  readonly progressBackup: ProgressBackup;
  readonly backupFileSaver: BackupFileSaver;
  readonly credentials: CredentialStore;
  readonly intents: IntentInbox;
  readonly audio: AudioCoordinator;
  readonly townPack: LoadedTownPack;
}

/** One run of the app, from a cold start to a restart. */
export interface CoquiRun {
  readonly services: CoquiServices;
  readonly extras: ExtraServices;
  readonly engine: AppTownEngine;
  readonly shellNames: ShellNames;
  /** Writes everything that is being held back. Does nothing after `dispose`. */
  flush(): Promise<void>;
  /** Ends the run. Nothing of it writes afterwards. */
  dispose(): Promise<void>;
}

export interface StartOptions {
  readonly navigator: AppNavigator;
  readonly intents: IntentInbox;
  /** Progress was replaced or erased under this run: start again from nothing. */
  restart(): void;
}

async function readShellNames(host: Host): Promise<ShellNames> {
  try {
    return parseShellNames(await host.readText(SHELL_NAMES_PATH));
  } catch {
    // Words only: the app starts without them.
    return NO_SHELL_NAMES;
  }
}

async function loadCourse(
  host: Host,
  packCode: TownPackCode,
  pack: LoadedTownPack,
): Promise<{ readonly catalog: CourseCatalog; readonly language: Language }> {
  if (packCode !== 'es') {
    const language = storeLanguageForPack(packCode, pack.language);
    return { catalog: languageOnlyCatalog(language), language };
  }
  const catalog = new ContentCatalog(host.readText);
  await catalog.load();
  return {
    catalog,
    language: supportsLanguageCatalog(catalog) ? catalog.language : SPANISH,
  };
}

/** Takes back one thing a start had already made. */
type Undo = () => void | Promise<void>;

/**
 * Starts one run. A start that fails closes what it had made before it rejects, so that trying
 * again never leaves two live owners of the same storage.
 */
export async function startCoqui(host: Host, options: StartOptions): Promise<CoquiRun> {
  const made: Undo[] = [];
  try {
    return await assemble(host, options, made);
  } catch (error) {
    for (const undo of made.reverse()) {
      try {
        await undo();
      } catch (undoError) {
        console.error('could not close a failed start', undoError);
      }
    }
    throw error;
  }
}

async function assemble(host: Host, options: StartOptions, made: Undo[]): Promise<CoquiRun> {
  const books = host.createBooks();
  const credentials = host.createCredentials();
  const backupSaver = host.createBackupSaver();
  const storage = await host.openStorage();
  const progressStorage = new ProgressStorage({
    storage,
    books,
    journal: host.createRestoreJournal(),
    isNativeHost: () => !host.appInfo.isWeb,
    ...(backupSaver.staging === undefined ? {} : { backupStaging: backupSaver.staging }),
  });
  // Before anything reads progress: an interrupted restore is undone first.
  await progressStorage.recover();

  // Every write of this run goes through here. Only `ProgressStorage` uses the raw storage.
  const gate = createWriteGate();
  const stores = new ProgressStores(gate.wrap(storage.progress), host.clock);
  made.push(() => {
    stores.dispose();
  });
  const shellNames = await readShellNames(host);
  const requested = stores.currentLanguageCode;
  const packCode = tryNormalizeTownPackCode(requested) ?? 'es';
  const pack = prepareActiveTownPack(await new TownPackLoader(host.readText).load(packCode));
  const { catalog, language } = await loadCourse(host, packCode, pack);
  if (language.code !== requested) stores.currentLanguageCode = language.code;
  const progress = stores.forLanguage(language);
  const dictionary = OfflineDictionary.load(host.readText);
  mergeTownItemIdWords(pack, progress);
  const engine = new AppTownEngine({
    pack,
    progress,
    clock: host.clock,
    rng: host.rng,
    townStore: gate.wrap(storage.space(townPackStorageSpace(packCode))),
  });
  made.push(() => engine.dispose());

  // Last, so that a load that fails leaves no audio graph behind.
  const audio = host.createAudio({
    base: host.base,
    lifecycle: host.lifecycle,
    native: !host.appInfo.isWeb,
    clipInfo: (clipId) => {
      const town = pack.audioManifest[clipId];
      if (town?.metadata['recorded'] === true) {
        const { speakerId, text, assetPath } = town;
        return {
          id: clipId,
          who: speakerId ?? '',
          text: text ?? '',
          habla: null,
          startMs: 0,
          endMs: 0,
          url: assetPath,
        };
      }
      const clip = catalog.clip(clipId);
      return clip === null ? null : { ...clip, url: `historia/${clip.url}` };
    },
  });
  made.push(() => {
    audio.dispose();
  });
  let closed = false;
  const flush = async (): Promise<void> => {
    if (closed) return;
    await stores.flush();
    await engine.flushWrites();
    await storage.flush();
  };
  const stopLifecycle = host.lifecycle.onStateChange((state) => {
    if (state !== 'background') return;
    flush().catch((error: unknown) => {
      console.error('could not save when the app left the screen', error);
    });
  });
  made.push(stopLifecycle);
  // A new language is a new course, pack and dictionary: the app starts again with them.
  stores.changes.subscribe(() => {
    if (!closed && stores.currentLanguageCode !== language.code) options.restart();
  });
  const replaced = (): void => {
    // Memory still holds the old progress: it must never be written over the new one.
    closed = true;
    options.restart();
  };
  const progressBackup = new AppProgressBackup({
    keys: storage.progress,
    books,
    build: host.appInfo.build,
    clock: host.clock,
    flush,
    onRestored: replaced,
    onErased: replaced,
    storage: {
      replaceAll: (next) => gate.replacing(() => progressStorage.replaceAll(next)),
      eraseAll: () => gate.replacing(() => progressStorage.eraseAll()),
    },
  });

  return {
    engine,
    shellNames,
    flush,
    services: {
      courseCatalog: catalog,
      language,
      appNavigator: options.navigator,
      entitlements: preBillingEntitlements(host.appInfo.callsAllowed),
      wordDictionary: dictionary,
      progressStore: progress,
      townEngine: engine,
      keyValueStore: gate.wrap(storage.space('app')),
      clock: host.clock,
      rng: host.rng,
      haptics: host.haptics,
      appInfo: host.appInfo,
      clipPlayer: audio.clips,
      speechListener: audio.speech,
      phoneVoice: audio.voice,
      externalUrlOpener: host.openExternal,
      bookFileStore: books,
      townStageFactory: host.stageFactory,
    },
    extras: {
      progressStores: stores,
      progressBackup,
      backupFileSaver: backupSaver.saver,
      credentials,
      intents: options.intents,
      audio,
      townPack: pack,
    },
    async dispose() {
      stopLifecycle();
      // A replace or erase that is running holds this run's writes. It needs nothing from the
      // run, so wait for its outcome: the writes are then dropped or written, never held.
      await gate.settled();
      try {
        await flush();
      } catch (error) {
        console.error('could not save before closing', error);
      }
      closed = true;
      await engine.dispose();
      stores.dispose();
      audio.dispose();
    },
  };
}
