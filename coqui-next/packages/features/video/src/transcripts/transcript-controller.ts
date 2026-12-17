import { findAddedWord, type KeyValueStore, type Subscribable } from '@coqui/contracts';
import type { CoquiServices } from '@coqui/wiring';
import { resolveVideoStorage } from '../video-storage.ts';
import { VIDEO_WORDING } from '../wording.ts';
import {
  AutoTranscriptException,
  ENABLE_AUTO_TRANSCRIPTS,
  type AutoTranscriptProvider,
} from './auto-transcript.ts';
import { parseSubtitles, type Cue } from './cue-parser.ts';
import { SubtitleHeardTracker, type PlaybackSample } from './heard-words.ts';
import { WordKeeper } from './keep-word.ts';
import type { AudioFilePickerLike } from './scribe-transcript.ts';
import { TranscriptStore } from './transcript-store.ts';
import { WordLookup, type WordInfo } from './word-lookup.ts';

export type TranscriptAssetLoader = (assetPath: string) => Promise<string | null>;

export const TRANSCRIPT_AUTO_STATES = ['idle', 'loading', 'failed', 'capReached'] as const;
export type TranscriptAutoState = (typeof TRANSCRIPT_AUTO_STATES)[number];

export interface TranscriptOpenCard {
  readonly info: WordInfo;
  readonly line: string;
  readonly opensSentence: boolean;
  readonly lineIndex: number;
  readonly wordIndex: number;
}

export interface TranscriptControllerOptions {
  readonly services: CoquiServices;
  readonly videoId: string;
  readonly videoStore?: KeyValueStore | undefined;
  readonly bundledAsset?: string | null | undefined;
  readonly loadAsset?: TranscriptAssetLoader | undefined;
  readonly provider?: AutoTranscriptProvider | null | undefined;
  readonly autoEnabled?: boolean | undefined;
  readonly autoFetch?: boolean | undefined;
  readonly filePicker?: AudioFilePickerLike | null | undefined;
}

export class TranscriptController {
  private servicesValue: CoquiServices;
  private videoIdValue: string;
  private explicitVideoStore: KeyValueStore | undefined;
  private bundledAsset: string | null;
  private loadAsset: TranscriptAssetLoader | undefined;
  private provider: AutoTranscriptProvider | null;
  private autoEnabled: boolean;
  private autoFetch: boolean;
  private filePickerValue: AudioFilePickerLike | null;

  private store: TranscriptStore;
  private lookupValue: WordLookup;
  private keeperValue: WordKeeper;
  private heardTracker: SubtitleHeardTracker;

  private userRawValue: string | null = null;
  private bundledCues: readonly Cue[] = [];
  private userCues: readonly Cue[] = [];
  private positionSeconds = 0;
  private currentIndexValue = -1;
  private editingValue = false;
  private confirmingRemoveValue = false;
  private editorNoteValue: string | null = null;
  private editorTextValue = '';
  private cardValue: TranscriptOpenCard | null = null;
  private askingMeaningValue = false;
  private meaningMissingValue = false;
  private meaningTextValue = '';
  private autoStateValue: TranscriptAutoState = 'idle';
  private loadToken = 0;
  private cardLookupToken = 0;
  private disposed = false;

  private readonly listeners = new Set<() => void>();

  readonly changes: Subscribable<void> = {
    subscribe: (listener: () => void): (() => void) => {
      this.listeners.add(listener);
      return () => {
        this.listeners.delete(listener);
      };
    },
  };

  constructor(options: TranscriptControllerOptions) {
    this.servicesValue = options.services;
    this.videoIdValue = options.videoId;
    this.explicitVideoStore = options.videoStore;
    this.bundledAsset = options.bundledAsset ?? null;
    this.loadAsset = options.loadAsset;
    this.provider = options.provider ?? null;
    this.autoEnabled = options.autoEnabled ?? ENABLE_AUTO_TRANSCRIPTS;
    this.autoFetch = options.autoFetch ?? false;
    this.filePickerValue = options.filePicker ?? this.resolveServiceFilePicker(options.services);

    const storage = resolveVideoStorage(this.servicesValue, this.explicitVideoStore);
    this.store = new TranscriptStore(storage);
    this.lookupValue = WordLookup.fromServices(
      this.servicesValue.progressStore,
      this.servicesValue.courseCatalog,
      this.servicesValue.language,
    );
    this.keeperValue = new WordKeeper({
      progress: this.servicesValue.progressStore,
      course: this.servicesValue.courseCatalog,
      nowMs: () => this.servicesValue.clock.nowMs(),
    });
    this.heardTracker = new SubtitleHeardTracker({
      course: this.servicesValue.courseCatalog,
      progress: this.servicesValue.progressStore,
      language: this.servicesValue.language,
    });
    this.load();
  }

  private resolveServiceFilePicker(services: CoquiServices): AudioFilePickerLike | null {
    const maybePicker: unknown = Reflect.get(services, 'filePicker');
    if (
      typeof maybePicker === 'object' &&
      maybePicker !== null &&
      typeof Reflect.get(maybePicker, 'pick') === 'function'
    ) {
      return maybePicker as AudioFilePickerLike;
    }
    return null;
  }

  get services(): CoquiServices {
    return this.servicesValue;
  }

  get videoId(): string {
    return this.videoIdValue;
  }

  get cues(): readonly Cue[] {
    return this.userCues.length > 0 ? this.userCues : this.bundledCues;
  }

  get userRaw(): string | null {
    return this.userRawValue;
  }

  get currentIndex(): number {
    return this.currentIndexValue;
  }

  get displayCueIndex(): number {
    const active = this.cues;
    if (this.currentIndexValue >= 0 && this.currentIndexValue < active.length) {
      return this.currentIndexValue;
    }
    const open = this.cardValue;
    if (open !== null && open.lineIndex >= 0 && open.lineIndex < active.length) {
      return open.lineIndex;
    }
    return -1;
  }

  get card(): TranscriptOpenCard | null {
    return this.cardValue;
  }

  get lookup(): WordLookup {
    return this.lookupValue;
  }

  get keeper(): WordKeeper {
    return this.keeperValue;
  }

  get editing(): boolean {
    return this.editingValue;
  }

  get confirmingRemove(): boolean {
    return this.confirmingRemoveValue;
  }

  get editorNote(): string | null {
    return this.editorNoteValue;
  }

  get editorText(): string {
    return this.editorTextValue;
  }

  get askingMeaning(): boolean {
    return this.askingMeaningValue;
  }

  get meaningMissing(): boolean {
    return this.meaningMissingValue;
  }

  get meaningText(): string {
    return this.meaningTextValue;
  }

  get autoState(): TranscriptAutoState {
    return this.autoStateValue;
  }

  get canGenerate(): boolean {
    return this.autoEnabled && this.provider !== null && this.cues.length === 0;
  }

  get canLoadFile(): boolean {
    return this.filePickerValue !== null;
  }

  configure(options: TranscriptControllerOptions): void {
    const oldServices = this.servicesValue;
    const oldVideoId = this.videoIdValue;
    const oldBundledAsset = this.bundledAsset;
    const oldProvider = this.provider;
    const oldAutoEnabled = this.autoEnabled;
    const oldAutoFetch = this.autoFetch;

    this.servicesValue = options.services;
    this.videoIdValue = options.videoId;
    this.explicitVideoStore = options.videoStore;
    this.bundledAsset = options.bundledAsset ?? null;
    this.loadAsset = options.loadAsset;
    this.provider = options.provider ?? null;
    this.autoEnabled = options.autoEnabled ?? ENABLE_AUTO_TRANSCRIPTS;
    this.autoFetch = options.autoFetch ?? false;
    this.filePickerValue = options.filePicker ?? this.resolveServiceFilePicker(options.services);

    if (
      oldServices.courseCatalog !== this.servicesValue.courseCatalog ||
      oldServices.progressStore !== this.servicesValue.progressStore ||
      oldServices.language !== this.servicesValue.language ||
      oldServices.keyValueStore !== this.servicesValue.keyValueStore
    ) {
      this.store = new TranscriptStore(
        resolveVideoStorage(this.servicesValue, this.explicitVideoStore),
      );
      this.lookupValue = WordLookup.fromServices(
        this.servicesValue.progressStore,
        this.servicesValue.courseCatalog,
        this.servicesValue.language,
      );
      this.keeperValue = new WordKeeper({
        progress: this.servicesValue.progressStore,
        course: this.servicesValue.courseCatalog,
        nowMs: () => this.servicesValue.clock.nowMs(),
      });
      this.heardTracker = new SubtitleHeardTracker({
        course: this.servicesValue.courseCatalog,
        progress: this.servicesValue.progressStore,
        language: this.servicesValue.language,
      });
      this.heardTracker.reset(this.cues);
    }

    if (oldVideoId !== this.videoIdValue || oldBundledAsset !== this.bundledAsset) {
      this.cardValue = null;
      this.cardLookupToken += 1;
      this.clearMeaning();
      this.editingValue = false;
      this.confirmingRemoveValue = false;
      this.editorNoteValue = null;
      this.autoStateValue = 'idle';
      this.load();
      this.notify();
    } else if (
      (!oldAutoFetch && this.autoFetch) ||
      (!oldAutoEnabled && this.autoEnabled) ||
      (oldProvider === null && this.provider !== null)
    ) {
      this.maybeAutoFetch(this.loadToken);
    }
  }

  setPositionSeconds(seconds: number): void {
    if (this.disposed) return;
    this.positionSeconds = seconds;
    const nextIndex = this.indexAt(seconds);
    if (nextIndex === this.currentIndexValue) return;
    this.currentIndexValue = nextIndex;
    this.notify();
  }

  recordPlaybackSample(sample: PlaybackSample): void {
    if (this.disposed) return;
    this.heardTracker.record(sample);
  }

  showCard(card: TranscriptOpenCard): void {
    const old = this.cardValue;
    if (old === null || old.info.word !== card.info.word || old.line !== card.line) {
      this.clearMeaning();
    }
    const addedMeaning = findAddedWord(this.servicesValue.progressStore, card.info.word)?.meaning;
    const resolvedMeaning = card.info.meaning ?? addedMeaning ?? null;
    this.cardValue = {
      ...card,
      info: { ...card.info, meaning: resolvedMeaning },
    };
    const lookupToken = ++this.cardLookupToken;
    this.notify();

    if (resolvedMeaning === null) {
      void this.lookupDictionaryMeaning(card, lookupToken);
    }
  }

  private async lookupDictionaryMeaning(
    card: TranscriptOpenCard,
    lookupToken: number,
  ): Promise<void> {
    try {
      const entries = await this.servicesValue.wordDictionary.lookup(card.info.word);
      if (this.disposed || lookupToken !== this.cardLookupToken || this.cardValue === null) return;
      const firstMeaning = entries[0]?.meaning.trim() ?? '';
      if (firstMeaning === '') return;
      this.cardValue = {
        ...this.cardValue,
        info: { ...this.cardValue.info, meaning: firstMeaning },
      };
      this.notify();
    } catch {
      // Dictionary lookup never rejects, and errors are safely ignored.
    }
  }

  closeCard(): void {
    this.cardLookupToken += 1;
    this.cardValue = null;
    this.clearMeaning();
    this.notify();
  }

  setMeaningText(text: string): void {
    this.meaningTextValue = text;
    if (this.meaningMissingValue && text.trim() !== '') {
      this.meaningMissingValue = false;
    }
    this.notify();
  }

  setEditorText(text: string): void {
    this.editorTextValue = text;
    this.notify();
  }

  clearMeaningMissing(): void {
    if (!this.meaningMissingValue) return;
    this.meaningMissingValue = false;
    this.notify();
  }

  keepWord(): boolean {
    const open = this.cardValue;
    if (open === null || this.keeperValue.stateOf(open.info.word) !== 'notKept') {
      return false;
    }
    const needsMeaning = this.keeperValue.needsMeaning(open.info);
    if (needsMeaning && !this.askingMeaningValue) {
      this.askingMeaningValue = true;
      this.notify();
      return true;
    }
    const kept = this.keeperValue.keep(open.info, {
      line: open.line,
      opensSentence: open.opensSentence,
      typedMeaning: needsMeaning ? this.meaningTextValue : null,
    });
    if (!kept) {
      if (needsMeaning && this.meaningTextValue.trim() === '') {
        this.meaningMissingValue = true;
        this.notify();
        return true;
      }
      return false;
    }
    this.clearMeaning();
    this.lookupValue = WordLookup.fromServices(
      this.servicesValue.progressStore,
      this.servicesValue.courseCatalog,
      this.servicesValue.language,
    );
    this.showCard({
      ...open,
      info: {
        word: open.info.word,
        status: this.lookupValue.statusOf(open.info.word),
        meaning: open.info.meaning,
      },
    });
    return false;
  }

  startEditing(): void {
    this.editingValue = true;
    this.editorNoteValue = null;
    this.notify();
  }

  cancelEditing(): void {
    this.editingValue = false;
    this.editorNoteValue = null;
    this.editorTextValue = '';
    this.notify();
  }

  cancelConfirmRemove(): void {
    if (!this.confirmingRemoveValue) return;
    this.confirmingRemoveValue = false;
    this.notify();
  }

  async commit(raw: string, options?: { readonly note?: boolean | undefined }): Promise<boolean> {
    const showNote = options?.note ?? true;
    const parsed = parseSubtitles(raw);
    if (parsed.length === 0) {
      if (showNote) {
        this.editorNoteValue = VIDEO_WORDING.noSubtitlesFound;
        this.notify();
      }
      return false;
    }
    const id = this.videoIdValue;
    const token = this.loadToken;
    await this.store.save(id, raw);
    if (this.disposed || id !== this.videoIdValue || token !== this.loadToken) return true;
    this.userRawValue = raw;
    this.userCues = parsed;
    this.editingValue = false;
    this.confirmingRemoveValue = false;
    this.editorNoteValue = null;
    this.editorTextValue = '';
    this.cardLookupToken += 1;
    this.cardValue = null;
    this.clearMeaning();
    this.autoStateValue = 'idle';
    this.currentIndexValue = this.indexAt(this.positionSeconds);
    this.heardTracker.reset(this.cues);
    this.notify();
    return true;
  }

  async loadFile(): Promise<void> {
    const picker = this.filePickerValue;
    if (picker === null) return;
    const id = this.videoIdValue;
    const token = this.loadToken;
    try {
      const file = await picker.pick({ allowedExtensions: ['srt', 'vtt'] });
      if (file === null || this.disposed || id !== this.videoIdValue || token !== this.loadToken) {
        return;
      }
      const decoded = new TextDecoder('utf-8', { fatal: false }).decode(file.bytes);
      await this.commit(decoded);
    } catch {
      if (!this.disposed && id === this.videoIdValue && token === this.loadToken) {
        this.editorNoteValue = VIDEO_WORDING.fileUnreadable;
        this.notify();
      }
    }
  }

  async loadBrowserFile(file: File): Promise<void> {
    const id = this.videoIdValue;
    const token = this.loadToken;
    try {
      const text = await file.text();
      if (this.disposed || id !== this.videoIdValue || token !== this.loadToken) return;
      await this.commit(text);
    } catch {
      if (!this.disposed && id === this.videoIdValue && token === this.loadToken) {
        this.editorNoteValue = VIDEO_WORDING.fileUnreadable;
        this.notify();
      }
    }
  }

  async requestRemove(confirmRemove?: () => Promise<boolean>): Promise<void> {
    if (this.userRawValue === null) return;
    if (confirmRemove !== undefined) {
      const id = this.videoIdValue;
      const token = this.loadToken;
      const confirmed = await confirmRemove();
      if (!confirmed || this.disposed || id !== this.videoIdValue || token !== this.loadToken) {
        return;
      }
      await this.remove();
      return;
    }
    this.confirmingRemoveValue = true;
    this.notify();
  }

  async remove(): Promise<void> {
    const id = this.videoIdValue;
    const token = this.loadToken;
    await this.store.remove(id);
    if (this.disposed || id !== this.videoIdValue || token !== this.loadToken) return;
    this.userRawValue = null;
    this.userCues = [];
    this.confirmingRemoveValue = false;
    this.cardLookupToken += 1;
    this.cardValue = null;
    this.clearMeaning();
    this.currentIndexValue = this.indexAt(this.positionSeconds);
    this.heardTracker.reset(this.cues);
    this.notify();
  }

  async generate(): Promise<void> {
    const provider = this.provider;
    if (provider === null || this.autoStateValue === 'loading') return;
    const id = this.videoIdValue;
    const token = this.loadToken;
    this.autoStateValue = 'loading';
    this.notify();
    try {
      const raw = await provider.generate(id, {
        languageCode: this.servicesValue.language.code,
      });
      if (this.disposed || id !== this.videoIdValue || token !== this.loadToken) return;
      if (this.userRawValue !== null) {
        this.autoStateValue = 'idle';
        this.notify();
        return;
      }
      const ok = await this.commit(raw, { note: false });
      if (!ok && id === this.videoIdValue && token === this.loadToken) {
        this.autoStateValue = 'failed';
        this.notify();
      }
    } catch (error: unknown) {
      if (this.disposed || id !== this.videoIdValue || token !== this.loadToken) return;
      if (error instanceof AutoTranscriptException) {
        if (error.kind === 'cancelled' || error.kind === 'disabled') {
          this.autoStateValue = 'idle';
        } else if (error.kind === 'capReached') {
          this.autoStateValue = 'capReached';
        } else {
          this.autoStateValue = 'failed';
        }
      } else {
        this.autoStateValue = 'failed';
      }
      this.notify();
    }
  }

  reconnect(): void {
    if (!this.disposed) return;
    this.disposed = false;
    this.load();
    this.notify();
  }

  dispose(): void {
    this.disposed = true;
    this.loadToken += 1;
    this.cardLookupToken += 1;
    this.listeners.clear();
  }

  private notify(): void {
    if (this.disposed) return;
    for (const listener of [...this.listeners]) {
      listener();
    }
  }

  private clearMeaning(): void {
    this.askingMeaningValue = false;
    this.meaningMissingValue = false;
    this.meaningTextValue = '';
  }

  private load(): void {
    const token = ++this.loadToken;
    this.userRawValue = this.store.read(this.videoIdValue);
    this.userCues = this.userRawValue === null ? [] : parseSubtitles(this.userRawValue);
    this.bundledCues = [];
    this.heardTracker.reset(this.cues);
    this.currentIndexValue = this.indexAt(this.positionSeconds);
    const path = this.bundledAsset;
    const loader = this.loadAsset;
    if (path === null || loader === undefined) {
      this.maybeAutoFetch(token);
      return;
    }
    void this.loadBundledAsync(path, loader, token);
  }

  private async loadBundledAsync(
    path: string,
    loader: TranscriptAssetLoader,
    token: number,
  ): Promise<void> {
    let raw: string | null;
    try {
      raw = await loader(path);
    } catch {
      raw = null;
    }
    if (this.disposed || token !== this.loadToken) return;
    if (raw !== null) {
      const parsed = parseSubtitles(raw);
      if (parsed.length > 0) {
        this.bundledCues = parsed;
        this.currentIndexValue = this.indexAt(this.positionSeconds);
        if (this.userCues.length === 0) {
          this.heardTracker.setCues(this.cues);
        }
        this.notify();
        return;
      }
    }
    this.maybeAutoFetch(token);
  }

  private maybeAutoFetch(token: number): void {
    if (
      !this.autoFetch ||
      !this.autoEnabled ||
      this.provider === null ||
      this.cues.length > 0 ||
      this.editingValue ||
      this.autoStateValue !== 'idle'
    ) {
      return;
    }
    queueMicrotask(() => {
      if (
        this.disposed ||
        token !== this.loadToken ||
        !this.autoFetch ||
        !this.autoEnabled ||
        this.provider === null ||
        this.cues.length > 0 ||
        this.editingValue ||
        this.autoStateValue !== 'idle'
      ) {
        return;
      }
      void this.generate();
    });
  }

  private indexAt(seconds: number): number {
    const atMs = Math.round(seconds * 1000);
    const active = this.cues;
    for (let i = active.length - 1; i >= 0; i--) {
      const cue = active[i];
      if (cue !== undefined && cue.startMs <= atMs && atMs < cue.endMs) {
        return i;
      }
    }
    return -1;
  }
}
