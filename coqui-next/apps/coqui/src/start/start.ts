import {
  ContentCatalog,
  OfflineDictionary,
  prepareActiveTownPack,
  TownPackLoader,
  type LoadedTownPack,
} from '@coqui/content';
import {
  languageProgressKey,
  LEGACY_PALABRAS_KEY,
  SHARED_PROGRESS_KEY,
  supportsLanguageCatalog,
  SPANISH,
  type AppNavigator,
  type BackupFileSaver,
  type CallSession,
  type ClipInfo,
  type CourseCatalog,
  type KeyValueStore,
  type Language,
  type ProgressBackup,
  type TownStageAssetResolver,
} from '@coqui/contracts';
import { createVideoShelfSource } from '@coqui/feature-video';
import {
  BUNDLED_SPDX_NOTICES,
  type BackupFilePicker,
  type DictionaryExportSource,
  type DictionaryFileSaver,
  type LicenseNoticeEntry,
} from '@coqui/feature-profile';
import type { VoiceTestContent } from '@coqui/feature-speaking';
import {
  ProgressStorage,
  RestoreFailedError,
  type AppLifecycle,
  type AudioCoordinator,
  type CoquiStorage,
  type CredentialStore,
} from '@coqui/platform';
import { ProgressStores } from '@coqui/progress';
import type { CoquiServices } from '@coqui/wiring';

import { createMediaManager, type MediaManager } from '../media/manager.ts';
import { parsePins, PINS_PATH } from '../media/pins.ts';
import type { MediaBlobStore } from '../media/store.ts';
import { GuardedProgressBackup, isOwnRecord, readableWords } from './backup.ts';
import { callSetupOf, createCallSessionFor } from './call-session.ts';
import { loadCheckContent, withCheckClips, type CheckContent } from './check-content.ts';
import { createDictionaryExport } from './dictionary-export.ts';
import { preBillingEntitlements } from './entitlements.ts';
import { loadFamilyHouseQuestsOnce } from './family-house-quests.ts';
import type { Host } from './host.ts';
import type { IntentInbox } from './intents.ts';
import { languageOnlyCatalog } from './language-catalog.ts';
import { readPipelineNotices } from './licence-notices.ts';
import { createPresence, type Presence } from './presence.ts';
import { NO_SHELL_NAMES, parseShellNames, SHELL_NAMES_PATH, type ShellNames } from './shell-names.ts';
import { createStorageSpaces } from './storage-spaces.ts';
import { appStorageLock, refusingWhileRestoring } from './storage-lock.ts';
import { AppTownEngine, encode, TOWN_SAVE_KEY, type SaveFailedState } from './town-engine.ts';
import {
  mergeTownItemIdWords,
  storeLanguageForPack,
  townPackStorageSpace,
  tryNormalizeTownPackCode,
  type TownPackCode,
} from './town-packs.ts';
import { VOICE_TEST_PATH, parseVoiceTest } from './voice-test.ts';
import { createWriteGate, type WriteGate } from './write-gate.ts';

/** The services the app builds that are not yet part of `CoquiServices`. */
export interface ExtraServices {
  readonly progressStores: ProgressStores;
  readonly progressBackup: ProgressBackup;
  readonly backupFileSaver: BackupFileSaver;
  readonly credentials: CredentialStore;
  readonly intents: IntentInbox;
  readonly audio: AudioCoordinator;
  readonly townPack: LoadedTownPack;
  /** The features' stores by name; the Town's is the active pack's own. */
  readonly storageSpace: (name: string) => KeyValueStore;
  /** The level check and the A1 exam, as far as they could be read. */
  readonly check: CheckContent;
  /** The voice test's lines; null when its file could not be read. */
  readonly voiceTest: VoiceTestContent | null;
  readonly callSession: CallSession;
  /** Whether calls are on: the one decision that `appInfo` and the plan follow. */
  readonly callsOn: boolean;
  readonly backupFilePicker: BackupFilePicker;
  readonly dictionaryExport: DictionaryExportSource;
  /** A phone only: never the backup's saver. */
  readonly dictionaryFileSaver: DictionaryFileSaver | null;
  /** Every language the app offers, each with its own catalog or the language alone. */
  readonly availableCourses: readonly CourseCatalog[];
  /** The notices of the app and of this build, for About > Licences. */
  readonly licenseNotices: readonly LicenseNoticeEntry[];
  readonly media: MediaManager;
  /** Where a Town model is: an installed one, else the build's own. */
  readonly stageAssets: TownStageAssetResolver;
  /** Whether this device installed the `town_extended` pack, whose models the Town may load. */
  readonly installedModels: boolean;
}

/** One run of the app, from a cold start to a restart. */
export interface CoquiRun {
  readonly services: CoquiServices;
  readonly extras: ExtraServices;
  readonly engine: AppTownEngine;
  readonly shellNames: ShellNames;
  /**
   * Whether a language the learner chose was refused because this device is not saving what they
   * have: the run kept its language. It clears when the next choice starts, or once nothing is
   * unsaved.
   */
  readonly languageRefused: SaveFailedState;
  /** Writes everything that is being held back. Does nothing after `dispose`. */
  flush(): Promise<void>;
  /** Ends the run. Nothing of it writes afterwards, whatever still holds it. */
  dispose(): Promise<void>;
}

export interface RestartOptions {
  /** Clear the in-memory welcome memory when starting over or restoring a backup. */
  readonly resetWelcome?: boolean;
}

export interface StartOptions {
  readonly navigator: AppNavigator;
  readonly intents: IntentInbox;
  /** What this run holds is no longer what is stored: start again from nothing. */
  restart(options?: RestartOptions): void;
}

async function readShellNames(host: Host): Promise<ShellNames> {
  try {
    return parseShellNames(await host.readText(SHELL_NAMES_PATH));
  } catch {
    // Words only: the app starts without them.
    return NO_SHELL_NAMES;
  }
}

const NO_MEDIA_STORE: MediaBlobStore = {
  read: () => Promise.resolve(null),
  replace: () => Promise.reject(new Error('This build has no optional media.')),
  remove: () => Promise.resolve(),
};

/** The optional media packs: the build's pins, and what is installed that still matches them. */
async function openMedia(host: Host): Promise<MediaManager> {
  let pins = parsePins('');
  // Only a build with the starter pack holds the pins file: any other has no optional media, and
  // does not ask for it.
  if (host.build.starterPack) {
    try {
      pins = parsePins(await host.readText(PINS_PATH));
    } catch {
      // No pins file: no optional media.
    }
  }
  const media = createMediaManager({
    pins,
    store: pins.size === 0 ? NO_MEDIA_STORE : host.optionalMedia.openStore(),
    offer: host.optionalMedia.enabled,
    starterBundled: host.build.starterPack,
    base: host.base,
    fetchBytes: (url) => host.optionalMedia.fetchBytes(url),
  });
  try {
    await media.open();
  } catch (error) {
    // What is installed is only an extra: the app starts without it.
    console.warn('the installed media could not be read', error);
  }
  return media;
}

/** The voice test's lines; null when the file cannot be read (the voice test alone is left out). */
async function readVoiceTest(host: Host): Promise<VoiceTestContent | null> {
  try {
    return parseVoiceTest(await host.readText(VOICE_TEST_PATH));
  } catch {
    return null;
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

/** A start that fails because the learner's saved progress cannot be opened: no second attempt. */
export class ProgressNotOpenedError extends Error {
  override readonly name: string = 'ProgressNotOpenedError';
}

/** The active language's record holds a word that cannot be read. Storage is left as it is. */
export class UnreadableWordsError extends ProgressNotOpenedError {
  override readonly name = 'UnreadableWordsError';

  constructor(key: string) {
    super(`${key}: a word cannot be read`);
  }
}

/** An old learner's progress was not copied out of `coqui.palabras.v1`. */
export class MigrationIncompleteError extends ProgressNotOpenedError {
  override readonly name = 'MigrationIncompleteError';

  constructor() {
    super('the old progress was not copied to storage');
  }
}

/**
 * `ProgressStores` copies an old learner's progress as it is made, and swallows a write that
 * fails: the store would then open empty and be saved empty. So what is stored is read before
 * anything else writes. The old text is left as it is.
 */
async function requireMigrated(stores: ProgressStores, storage: CoquiStorage): Promise<void> {
  // No language store is open yet: this only waits for the copy's writes.
  await stores.flush();
  await storage.reload();
  const has = (key: string): boolean => (storage.progress.read(key) ?? '') !== '';
  if (!has(LEGACY_PALABRAS_KEY)) return;
  if (!has(languageProgressKey(SPANISH.code)) || !has(SHARED_PROGRESS_KEY)) {
    throw new MigrationIncompleteError();
  }
}

/** Takes back one thing a start had already made. */
type Undo = () => void | Promise<void>;

/** One run's requests to be started again: one is passed on, and none once the run is ending. */
function restartRequests(lifecycle: AppLifecycle, restart: (options?: RestartOptions) => void) {
  let over = false;
  let wanted = false;
  const now = (options?: RestartOptions): void => {
    if (over) return;
    over = true;
    restart(options);
  };
  const ifShown = (): void => {
    if (wanted && lifecycle.current() === 'active') now();
  };
  return {
    now,
    /** At once when the app is on screen, and otherwise when it next is. */
    whenShown: (): void => {
      wanted = true;
      // Not from inside the write that found out.
      queueMicrotask(ifShown);
    },
    shown: ifShown,
    /** Whether the run has been told to end, or has started to. */
    over: (): boolean => over,
    end: (): void => {
      over = true;
    },
  };
}

/** One yes/no state that can be read and followed, as `engine.saveFailed` is. */
function flag() {
  let value = false;
  const listeners = new Set<(failed: boolean) => void>();
  return {
    get: (): boolean => value,
    set: (next: boolean): void => {
      if (value === next) return;
      value = next;
      for (const listener of [...listeners]) listener(next);
    },
    state: {
      get: (): boolean => value,
      subscribe: (listener: (failed: boolean) => void): (() => void) => {
        listeners.add(listener);
        return () => {
          listeners.delete(listener);
        };
      },
    } satisfies SaveFailedState,
  };
}

interface RunParts {
  readonly gate: WriteGate;
  readonly presence: Presence;
  readonly restarts: ReturnType<typeof restartRequests>;
  readonly made: Undo[];
  /** Set once the run has started: whether it may end for another window's restore. */
  readonly aside: { mayEnd: (() => Promise<boolean>) | null };
}

/** Starts one run, and once more at once when the copy of an old learner's progress failed. */
export async function startCoqui(host: Host, options: StartOptions): Promise<CoquiRun> {
  try {
    return await startOnce(host, options);
  } catch (error) {
    // One refused write passes, and the old text is still there to copy.
    if (!(error instanceof MigrationIncompleteError)) throw error;
    return startOnce(host, options);
  }
}

/**
 * A start that fails closes what it had made before it rejects, so that trying again never leaves
 * two live owners of the same storage.
 */
async function startOnce(host: Host, options: StartOptions): Promise<CoquiRun> {
  const restarts = restartRequests(host.lifecycle, (restartOptions) => {
    if (restartOptions === undefined) options.restart();
    else options.restart(restartOptions);
  });
  const gate = createWriteGate({
    sharedWithOtherTabs: host.appInfo.isWeb,
    onStale: restarts.whenShown,
  });
  // Another window that wants to restore asks this run to end: it saves first, then lets go.
  // A run that is still starting holds nothing of the learner's: it ends at once. One that has
  // started ends only when nothing it holds would be lost.
  const aside: RunParts['aside'] = { mayEnd: null };
  const presence = createPresence({
    windows: host.windows,
    onStepAside: async () => {
      const { mayEnd } = aside;
      if (mayEnd !== null && !(await mayEnd().catch(() => false))) return;
      restarts.now();
    },
  });
  const made: Undo[] = [];
  // The first thing made, so the last thing undone: the place is kept until all of the run is gone.
  made.push(() => {
    presence.leave();
  });
  try {
    return await assemble(host, options, { gate, presence, restarts, made, aside });
  } catch (error) {
    restarts.end();
    // Nothing more is written, and what is being written is done, before anyone tries again.
    gate.retire();
    await gate.drained();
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

async function assemble(
  host: Host,
  options: StartOptions,
  { gate, presence, restarts, made, aside }: RunParts,
): Promise<CoquiRun> {
  // Before anything of storage is read: a restore under way in another window ends first.
  await presence.join();
  const books = host.createBooks();
  const credentials = host.createCredentials();
  const backupSaver = host.createBackupSaver();
  const storage = await host.openStorage();
  const journal = host.createRestoreJournal();
  // One lock for everything of this app that touches the stores. Passing one means "exclusive" to
  // the package, so it is left out where the package's own rule (no restore in a browser without
  // Web Locks) has to stay.
  const lock = appStorageLock(!host.appInfo.isWeb);
  const progressStorage = new ProgressStorage({
    storage,
    books,
    journal,
    isNativeHost: () => !host.appInfo.isWeb,
    ...(lock === undefined ? {} : { lock }),
    ...(backupSaver.staging === undefined ? {} : { backupStaging: backupSaver.staging }),
  });
  // Only its `snapshot()` is used: each capture first reads the journal, inside the lock.
  const exportStorage = new ProgressStorage({
    storage,
    books,
    journal,
    isNativeHost: () => !host.appInfo.isWeb,
    lock: refusingWhileRestoring(lock, journal),
  });
  // Before anything reads progress: an interrupted restore is undone first.
  await progressStorage.recover();

  // Every write of this run goes through the gate. Only `ProgressStorage` and the backup use the
  // raw storage and book store.
  const stopOtherTabs = host.appInfo.isWeb
    ? host.onOtherTabChange(gate.changedElsewhere)
    : () => undefined;
  made.push(stopOtherTabs);
  const stores = new ProgressStores(gate.wrap(storage.progress), host.clock);
  made.push(() => {
    stores.dispose();
  });
  await requireMigrated(stores, storage);
  const shellNames = await readShellNames(host);
  const requested = stores.currentLanguageCode;
  const packCode = tryNormalizeTownPackCode(requested) ?? 'es';
  const pack = prepareActiveTownPack(await new TownPackLoader(host.readText).load(packCode));
  // The Family House quests are Spanish only. A failed load fails the start, like the Town pack.
  const [{ catalog, language }, familyHouseQuests] = await Promise.all([
    loadCourse(host, packCode, pack),
    packCode === 'es' ? loadFamilyHouseQuestsOnce(host.readText, pack) : undefined,
  ]);
  if (language.code !== requested) stores.currentLanguageCode = language.code;
  const recordKey = languageProgressKey(language.code);
  const record = storage.progress.read(recordKey) ?? '';
  // Broken JSON opens empty; a word that cannot be read would fail every list later.
  if (record !== '' && !readableWords(record, host.clock)) throw new UnreadableWordsError(recordKey);
  const progress = stores.forLanguage(language);
  const dictionary = OfflineDictionary.load(host.readText);
  mergeTownItemIdWords(pack, progress);
  const townSpace = storage.space(townPackStorageSpace(packCode));
  const engine = new AppTownEngine({
    pack,
    progress,
    clock: host.clock,
    rng: host.rng,
    townStore: gate.wrap(townSpace),
  });
  made.push(() => engine.dispose());
  const storageSpace = createStorageSpaces(storage, gate, packCode, engine);
  const media = await openMedia(host);
  made.push(() => {
    media.dispose();
  });
  // The level check and the voice test are read together; each failing leaves out only itself.
  const [check, voiceTest] = await Promise.all([
    loadCheckContent(host.readText, language.code, { recordings: host.build.checkRecordings }),
    readVoiceTest(host),
  ]);
  const licenseNotices: readonly LicenseNoticeEntry[] = [
    ...BUNDLED_SPDX_NOTICES,
    ...(host.build.pipelineNotices ? await readPipelineNotices(host.readText) : []),
  ];
  const callSetup = callSetupOf(host);
  const callsOn = callSetup !== null;

  // Last, so that a load that fails leaves no audio graph behind.
  const audio = host.createAudio({
    base: host.base,
    lifecycle: host.lifecycle,
    native: !host.appInfo.isWeb,
    // The Town's recordings first (an installed one before the build's own file), then the
    // course's, then the level check's and the exam's.
    clipInfo: withCheckClips((clipId): ClipInfo | null => {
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
          url: media.urlFor(assetPath) ?? assetPath,
        };
      }
      const clip = catalog.clip(clipId);
      return clip === null ? null : { ...clip, url: `historia/${clip.url}` };
    }, check),
  });
  made.push(() => {
    audio.dispose();
  });
  const callSession = createCallSessionFor(callSetup, language.code, audio, host.base);
  const installedModels = media.packs.some(
    ({ id, status }) => id === 'town_extended' && status === 'installed',
  );
  const stageAssets: TownStageAssetResolver = (assetId) =>
    media.urlFor(`models/${assetId}.glb`) ?? host.stageAssets(assetId);
  const availableCourses: CourseCatalog[] = shellNames.languages.map((offered) =>
    offered.code === language.code ? catalog : languageOnlyCatalog(offered),
  );
  if (!availableCourses.includes(catalog)) availableCourses.push(catalog);
  // Whether a language is being changed, and the line that says the device did not take the choice.
  const refusal = flag();
  let choosing = false;
  // Set by a flush that failed and cleared by the next one that did not: while it is set the run
  // cannot say that everything it holds is saved.
  let flushFailed = false;
  const flush = async (): Promise<void> => {
    if (gate.retired) return;
    try {
      await stores.flush();
      await engine.flushWrites();
      // A refused write is asked for again by nothing that does not change: a device that has room
      // by now takes every record this run still holds, from here. What another tab saved since is
      // never written over: the gate leaves that key alone, and so does the Town's retry. A
      // feature's own records are its feature's to ask for again, not the run's.
      await gate.rewriteUnsaved(isOwnRecord);
      if (!gate.overtaken(`${townSpace.prefix}${TOWN_SAVE_KEY}`)) await engine.saveAgain();
      await storage.flush();
      // A key the device did not hold when it was read back is found, or not, by reading it again.
      if (!host.appInfo.isWeb && gate.waitsForDevice()) {
        await storage.reload();
        gate.confirmAgainstStorage(isOwnRecord, true);
      }
    } catch (error) {
      flushFailed = true;
      throw error;
    }
    flushFailed = false;
    clearRefusalIfSaved();
  };
  // A language, shared or Town record that the device has not taken is held in memory only: a run
  // that ended would lose it. A feature's own records are its feature's to keep.
  const holdsUnsaved = (): boolean =>
    !gate.retired &&
    (flushFailed ||
      [...gate.unsaved().keys()].some(isOwnRecord) ||
      (engine.characterCreated && engine.saveFailed.get()));
  // The line about a language that did not change goes once nothing is held, except while a change
  // is being checked: that check says what it found itself.
  const clearRefusalIfSaved = (): void => {
    if (!choosing && refusal.get() && !holdsUnsaved()) refusal.set(false);
  };
  made.push(engine.saveFailed.subscribe(clearRefusalIfSaved));
  // Saves what is held, then says whether the run holds nothing that would be lost if it ended. A
  // phone's storage holds a value as soon as the plugin has answered, so a plugin that dropped a
  // write looks as if it had taken it: after the flush the device is read again, and what it does
  // not hold is held here and asked for once more.
  const endsWithoutLoss = async (): Promise<boolean> => {
    const phone = !host.appInfo.isWeb;
    for (let attempt = 0; attempt < 2; attempt += 1) {
      try {
        await flush();
      } catch (error) {
        console.error('could not save before ending the run', error);
        return false;
      }
      if (!phone) break;
      let readable = true;
      try {
        await storage.reload();
      } catch (error) {
        readable = false;
        console.error('could not read what the device holds', error);
      }
      const missing = gate.confirmAgainstStorage(isOwnRecord, readable);
      if (missing === 0 || !readable) break;
    }
    return !holdsUnsaved();
  };
  aside.mayEnd = endsWithoutLoss;
  const stopLifecycle = host.lifecycle.onStateChange((state) => {
    if (state !== 'background') {
      restarts.shown();
      return;
    }
    flush().catch((error: unknown) => {
      console.error('could not save when the app left the screen', error);
    });
  });
  made.push(stopLifecycle);
  // A tab that was hidden when it went stale can be on screen by now.
  restarts.shown();
  // A new language is a new course, pack and dictionary: the app starts again with them. Only when
  // nothing would be lost: a device that is not taking this run's saves keeps the run in its
  // language, and says so. One check at a time; it reads the choice again once it has waited.
  const chooseLanguage = async (): Promise<void> => {
    refusal.set(false);
    const ends = await endsWithoutLoss();
    if (gate.retired || restarts.over()) return;
    if (stores.currentLanguageCode === language.code) return;
    if (ends) {
      restarts.now();
      return;
    }
    stores.currentLanguageCode = language.code;
    refusal.set(true);
  };
  stores.changes.subscribe(() => {
    if (stores.currentLanguageCode === language.code) {
      // Anything that is saved by now takes the line away.
      clearRefusalIfSaved();
      return;
    }
    if (choosing) return;
    choosing = true;
    chooseLanguage().then(
      () => {
        choosing = false;
        clearRefusalIfSaved();
      },
      (error: unknown) => {
        choosing = false;
        console.error('could not check a change of language', error);
      },
    );
  });
  // After a rollback that was verified the run carries on. After any other failure the package may
  // be refusing writes, or what is stored is no longer what the run holds.
  const overProgress = async (work: () => Promise<void>): Promise<void> => {
    const keepsRun = (error: unknown) => error instanceof RestoreFailedError && error.rolledBack;
    try {
      await gate.replacing(() => presence.alone(work), keepsRun);
    } catch (error) {
      if (!keepsRun(error)) restarts.now({ resetWelcome: true });
      throw error;
    }
  };
  const resetRestart = (): void => {
    restarts.now({ resetWelcome: true });
  };
  const progressBackup = new GuardedProgressBackup({
    keys: storage.progress,
    books,
    build: host.appInfo.build,
    clock: host.clock,
    flush,
    snapshot: () => exportStorage.snapshot(),
    unsaved: {
      records: () => gate.newest(),
      overtaken: (key) => gate.overtaken(key),
      retired: () => gate.retired,
      // Nothing is saved before the character exists, and a run that is over has nothing newer.
      town: () =>
        gate.retired || !engine.characterCreated || !engine.saveFailed.get()
          ? null
          : { key: `${townSpace.prefix}${TOWN_SAVE_KEY}`, text: encode(engine.exportSave()) },
    },
    onRestored: resetRestart,
    onErased: resetRestart,
    storage: {
      replaceAll: (next) => overProgress(() => progressStorage.replaceAll(next)),
      eraseAll: () => overProgress(() => progressStorage.eraseAll()),
    },
  });

  return {
    engine,
    shellNames,
    languageRefused: refusal.state,
    flush,
    services: {
      courseCatalog: catalog,
      language,
      appNavigator: options.navigator,
      entitlements: preBillingEntitlements(callsOn),
      wordDictionary: dictionary,
      progressStore: progress,
      townEngine: engine,
      keyValueStore: gate.wrap(storage.space('app')),
      clock: host.clock,
      rng: host.rng,
      haptics: host.haptics,
      appInfo: { ...host.appInfo, callsAllowed: callsOn },
      clipPlayer: audio.clips,
      speechListener: audio.speech,
      phoneVoice: audio.voice,
      externalUrlOpener: host.openExternal,
      bookFileStore: gate.wrapBooks(books),
      townStageFactory: host.createStageFactory(pack, installedModels),
      progressBackup,
      backupFileSaver: backupSaver.saver,
      progressStores: stores,
      storageSpace,
      credentials,
      intents: options.intents,
      townPack: pack,
      ...(familyHouseQuests === undefined ? {} : { familyHouseQuests }),
      microphone: audio.mic,
      callSession,
      filePicker: host.createFilePicker(),
      videoShelf: createVideoShelfSource({
        storage: storageSpace,
        progress,
        languageCode: () => language.code,
      }),
      ...(host.createWebPageFetcher === undefined
        ? {}
        : { webPageFetcher: host.createWebPageFetcher() }),
      ...(host.createNativeHttpGet === undefined
        ? {}
        : { nativeHttpGet: host.createNativeHttpGet() }),
    },
    extras: {
      progressStores: stores,
      progressBackup,
      backupFileSaver: backupSaver.saver,
      credentials,
      intents: options.intents,
      audio,
      townPack: pack,
      storageSpace,
      check,
      voiceTest,
      callSession,
      callsOn,
      backupFilePicker: host.createBackupFilePicker(),
      dictionaryExport: createDictionaryExport(host.readExactText),
      dictionaryFileSaver: host.createDictionaryFileSaver?.() ?? null,
      availableCourses,
      licenseNotices,
      media,
      stageAssets,
      installedModels,
    },
    async dispose() {
      restarts.end();
      stopOtherTabs();
      stopLifecycle();
      // A replace or erase that is running holds this run's writes. It needs nothing from the
      // run, so wait for its outcome: the writes are then dropped or written, never held.
      await gate.settled();
      // A backup being made reads the books after the progress: it ends first, whole or refused,
      // and does not find its run retired halfway.
      await progressBackup.filesMade();
      try {
        try {
          await flush();
        } catch (error) {
          console.error('could not save before closing', error);
        }
        // Whatever still holds this run's stores writes nothing from here on.
        gate.retire();
        await gate.drained();
        await engine.dispose();
        stores.dispose();
        audio.dispose();
        media.dispose();
      } finally {
        // Last: another window's restore may start the moment this is let go.
        presence.leave();
      }
    },
  };
}
