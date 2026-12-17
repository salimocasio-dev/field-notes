import type { CallBrief, Subscribable } from '@coqui/contracts';
import {
  CallStartError,
  type CallEvent,
  type CallSession,
  type CallToken,
  type CallTokenSource,
} from './call-contracts.ts';
import {
  clampWordList,
  DANNY_DEFAULT_ALLOWED_ORIGINS,
  FORBIDDEN_CALL_OVERRIDE_KEYS,
  isOriginAllowedForCall,
} from './call-policy.ts';

/** Self-hosted ElevenLabs client IIFE bundle path (never a CDN). */
export const ELEVENLABS_CLIENT_ASSET = 'assets/elevenlabs/lib.iife.js';

/** Self-hosted libsamplerate AudioWorklet path (never a CDN). */
export const LIBSAMPLERATE_WORKLET_ASSET = 'assets/elevenlabs/libsamplerate.worklet.js';

const MICROPHONE_ERROR_PATTERN =
  /NotAllowed|PermissionDenied|NotFound|Permission|microphone|denied/i;

const FORBIDDEN_DYNAMIC_VAR_KEYS = new Set<string>(FORBIDDEN_CALL_OVERRIDE_KEYS);

/** Conversation handle returned by `ConvLibrary.startSession` (`conv.dart`: `Conv`). */
export interface Conv {
  sendUserMessage(text: string): void;
  endSession(): void;
  getInputVolume(): number;
  getOutputVolume(): number;
  setVolume(volume: number): void;
}

/** Error shape rejected by `ConvLibrary.startSession` (`conv.dart`: `ConvStartError`). */
export interface ConvStartError {
  readonly name: string;
  readonly message: string;
}

/** Options passed to `ConvLibrary.startSession` (`conv.dart`: `ConvOptions`). */
export interface ConvOptions {
  readonly agentId?: string;
  readonly signedUrl?: string;
  readonly conversationToken?: string;
  readonly connectionType: string;
  readonly libsampleratePath: string;
  readonly dynamicVariables?: Readonly<Record<string, string>>;
  readonly clientTools: Readonly<Record<string, (parameters: unknown) => unknown>>;
  readonly onConnect: (details: unknown) => void;
  readonly onDisconnect: (details: unknown) => void;
  readonly onError: (error: unknown) => void;
  readonly onMessage: (message: unknown) => void;
  readonly onModeChange: (mode: unknown) => void;
}

/** Injectable ElevenLabs conversation library (`conv.dart`: `ConvLibrary`). */
export interface ConvLibrary {
  load(): Promise<boolean>;
  readonly loaded: boolean | null;
  readonly libsampleratePath?: string;
  startSession(options: ConvOptions): Promise<Conv>;
}

/** Maps a `startSession` error name + message into `CallStartError` (`call_session.dart`). */
export function mapConvStartError(name: string, message: string): CallStartError {
  const combined = `${name} ${message}`;
  const kind = MICROPHONE_ERROR_PATTERN.test(combined) ? 'microphone' : 'failed';
  return new CallStartError(kind, message, name || 'Error');
}

function splitWordList(raw: string | undefined): readonly string[] {
  if (raw === undefined || raw.trim() === '') return [];
  return clampWordList(raw.split(','));
}

function isRecord(value: unknown): value is Readonly<Record<string, unknown>> {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function errorText(error: unknown): string {
  if (isRecord(error)) {
    const message = error['message'];
    if (typeof message === 'string' && message !== '') return message;
  }
  if (error instanceof Error && error.message !== '') return error.message;
  if (typeof error === 'string') return error;
  return '';
}

function extractConvStartParts(error: unknown): ConvStartError {
  if (error instanceof Error) {
    return { name: error.name || 'Error', message: error.message };
  }
  if (isRecord(error)) {
    const name = typeof error['name'] === 'string' && error['name'] !== '' ? error['name'] : 'Error';
    const message = typeof error['message'] === 'string' ? error['message'] : '';
    return { name, message };
  }
  return { name: 'Error', message: typeof error === 'string' ? error : '' };
}

export interface WebCallSessionOptions {
  readonly library: ConvLibrary | null;
  readonly callsAllowed: boolean;
  readonly isWeb?: boolean;
  readonly tokenSource?: CallTokenSource | null;
  readonly libsampleratePath?: string;
  readonly enforceOriginLock?: boolean;
  readonly origin?: string | null;
  readonly allowedOrigins?: readonly string[];
  readonly beforeStart?: () => void;
  readonly afterCall?: () => void;
}

/**
 * Live call session backed by an injectable `ConvLibrary` (`call_session.dart`: `ConvCallSession`).
 * Enforces build gating, web origin lock, token-mode vs legacy dynamic variables, and audio
 * suspension symmetry.
 */
export class WebCallSession implements CallSession {
  readonly #library: ConvLibrary | null;
  readonly #callsAllowed: boolean;
  readonly #isWeb: boolean;
  readonly #tokenSource: CallTokenSource | null;
  readonly #libsampleratePath: string | undefined;
  readonly #enforceOriginLock: boolean;
  readonly #origin: string | null | undefined;
  readonly #allowedOrigins: readonly string[];
  readonly #beforeStart: (() => void) | undefined;
  readonly #afterCall: (() => void) | undefined;

  readonly #listeners = new Set<(event: CallEvent) => void>();
  readonly events: Subscribable<CallEvent> = {
    subscribe: (listener) => {
      this.#listeners.add(listener);
      return () => {
        this.#listeners.delete(listener);
      };
    },
  };

  #suspended = false;
  #run = 0;
  #cancelledRun = -1;
  #conv: Conv | null = null;

  constructor(options: WebCallSessionOptions) {
    this.#library = options.library;
    this.#callsAllowed = options.callsAllowed;
    this.#isWeb = options.isWeb ?? true;
    this.#tokenSource = options.tokenSource ?? null;
    this.#libsampleratePath = options.libsampleratePath;
    // Client-side defense-in-depth guard mirroring Danny's ElevenLabs allowlist/origin-lock;
    // never replaces provider-side enforcement. Fail closed by default on web.
    this.#enforceOriginLock = options.enforceOriginLock ?? this.#isWeb;
    this.#origin = options.origin;
    this.#allowedOrigins = options.allowedOrigins ?? DANNY_DEFAULT_ALLOWED_ORIGINS;
    this.#beforeStart = options.beforeStart;
    this.#afterCall = options.afterCall;
  }

  get #permittedOnPlatform(): boolean {
    if (!this.#callsAllowed || this.#library === null) return false;
    return this.#isWeb || this.#tokenSource !== null;
  }

  #originAllowed(): boolean {
    if (!this.#enforceOriginLock) return true;
    if (this.#origin !== undefined) {
      return this.#origin !== null && isOriginAllowedForCall(this.#origin, this.#allowedOrigins);
    }
    if (!this.#isWeb) return true;
    const loc: unknown = Reflect.get(globalThis, 'location');
    const rawOrigin = isRecord(loc) && typeof loc['origin'] === 'string' ? loc['origin'] : '';
    return isOriginAllowedForCall(rawOrigin, this.#allowedOrigins);
  }

  get available(): boolean {
    if (!this.#permittedOnPlatform || this.#library === null || !this.#originAllowed()) {
      return false;
    }
    if (this.#library.loaded !== true) {
      void this.#library.load().catch(() => false);
    }
    return this.#library.loaded !== false;
  }

  #emit(runId: number, event: CallEvent): void {
    if (runId !== this.#run) return;
    for (const listener of [...this.#listeners]) {
      listener(event);
    }
  }

  #resume(): void {
    if (!this.#suspended) return;
    this.#suspended = false;
    try {
      this.#afterCall?.();
    } catch {
      // Keep audio cleanup resilient.
    }
  }

  async start(brief: CallBrief, variables: Readonly<Record<string, string>>): Promise<void> {
    const library = this.#library;
    if (!this.#permittedOnPlatform || library === null) {
      throw new CallStartError('unavailable', 'Calls are off on this build.');
    }
    if (!this.#originAllowed()) {
      throw new CallStartError('authRequired', 'Origin is not allowed for live calls.');
    }

    if (this.#conv !== null) {
      const previous = this.#conv;
      this.#conv = null;
      try {
        previous.endSession();
      } catch {
        // Ignore cleanup errors when superseding an active session.
      }
      this.#resume();
    } else if (this.#suspended) {
      this.#resume();
    }

    const my = ++this.#run;
    try {
      this.#beforeStart?.();
    } catch {
      // Ignore suspend hook errors and still mark suspended for matching afterCall symmetry.
    }
    this.#suspended = true;

    let loaded: boolean;
    try {
      loaded = await library.load();
    } catch {
      loaded = false;
    }
    if (!loaded) {
      if (my === this.#run) this.#resume();
      throw new CallStartError('library', 'The voice library did not load.');
    }
    if (my !== this.#run || this.#cancelledRun === my) return;

    const clientTools: Readonly<Record<string, (parameters: unknown) => unknown>> = {
      show_picture: (parameters: unknown) => {
        const args: Record<string, unknown> = isRecord(parameters)
          ? { ...parameters }
          : { picture: parameters };
        this.#emit(my, { type: 'tool', name: 'show_picture', args });
        return 'shown';
      },
    };

    const onConnect = (): void => {
      this.#emit(my, { type: 'connected' });
    };
    const onDisconnect = (details: unknown): void => {
      if (my === this.#run) this.#resume();
      const reason = isRecord(details) && typeof details['reason'] === 'string' ? details['reason'] : '';
      this.#emit(my, { type: 'ended', reason });
    };
    const onError = (error: unknown): void => {
      this.#emit(my, { type: 'callError', message: errorText(error) });
    };
    const onMessage = (message: unknown): void => {
      if (!isRecord(message)) return;
      const text = message['message'] ?? message['text'];
      if (typeof text !== 'string' || text === '') return;
      const isUser = message['role'] === 'user' || message['source'] === 'user';
      this.#emit(my, isUser ? { type: 'heard', text } : { type: 'agentLine', text });
    };
    const onModeChange = (modeEvent: unknown): void => {
      if (!isRecord(modeEvent)) return;
      const mode = modeEvent['mode'];
      if (typeof mode === 'string') {
        this.#emit(my, { type: 'mode', mode });
      }
    };

    const workletPath =
      this.#libsampleratePath ?? library.libsampleratePath ?? LIBSAMPLERATE_WORKLET_ASSET;

    let convOptions: ConvOptions;
    const tokenSource = this.#tokenSource;
    if (tokenSource !== null) {
      let token: CallToken;
      try {
        token = await tokenSource.fetchToken(brief, {
          wordsOpen: splitWordList(variables['words_open']),
          wordsHeard: splitWordList(variables['words_heard']),
        });
      } catch (error: unknown) {
        if (my === this.#run) this.#resume();
        if (error instanceof CallStartError) throw error;
        throw new CallStartError('failed', errorText(error) || String(error));
      }
      if (my !== this.#run || this.#cancelledRun === my) return;
      convOptions = {
        ...(token.signedUrl !== null ? { signedUrl: token.signedUrl } : {}),
        ...(token.conversationToken !== null ? { conversationToken: token.conversationToken } : {}),
        connectionType: token.connectionType,
        libsampleratePath: workletPath,
        clientTools,
        onConnect,
        onDisconnect,
        onError,
        onMessage,
        onModeChange,
      };
    } else {
      const dynamicVariables: Record<string, string> = {
        place: variables['place'] ?? '',
        job: brief.job,
        words_open: variables['words_open'] ?? '',
        words_heard: variables['words_heard'] ?? '',
        minutes: String(brief.minutes),
        opening: brief.opening,
      };
      for (const [key, value] of Object.entries(variables)) {
        if (!FORBIDDEN_DYNAMIC_VAR_KEYS.has(key) && !Object.hasOwn(dynamicVariables, key)) {
          dynamicVariables[key] = value;
        }
      }
      convOptions = {
        agentId: brief.agentId,
        connectionType: 'websocket',
        libsampleratePath: workletPath,
        dynamicVariables,
        clientTools,
        onConnect,
        onDisconnect,
        onError,
        onMessage,
        onModeChange,
      };
    }

    let conv: Conv;
    try {
      conv = await library.startSession(convOptions);
    } catch (error: unknown) {
      if (my === this.#run) this.#resume();
      if (error instanceof CallStartError) throw error;
      const parts = extractConvStartParts(error);
      throw mapConvStartError(parts.name, parts.message);
    }

    if (my !== this.#run || this.#cancelledRun === my) {
      try {
        conv.endSession();
      } catch {
        // Ignore cleanup errors on late answers.
      }
      return;
    }
    this.#conv = conv;
  }

  send(text: string): void {
    try {
      this.#conv?.sendUserMessage(text);
    } catch {
      // Safe no-op when session is closing.
    }
  }

  setVolume(volume: number): void {
    try {
      this.#conv?.setVolume(volume);
    } catch {
      // Safe no-op when session lacks volume control.
    }
  }

  inputVolume(): number {
    try {
      return this.#conv?.getInputVolume() ?? 0;
    } catch {
      return 0;
    }
  }

  outputVolume(): number {
    try {
      return this.#conv?.getOutputVolume() ?? 0;
    } catch {
      return 0;
    }
  }

  end(): Promise<void> {
    this.#resume();
    const active = this.#conv;
    this.#conv = null;
    if (active === null) {
      this.#cancelledRun = this.#run;
      return Promise.resolve();
    }
    try {
      active.endSession();
    } catch {
      // Safe no-op when already disconnected.
    }
    return Promise.resolve();
  }
}

interface RawElevenLabsConversation {
  startSession(options: Readonly<Record<string, unknown>>): Promise<unknown>;
}

interface RawConvHandle {
  sendUserMessage?(text: string): void;
  endSession?(): void;
  getInputVolume?(): number;
  getOutputVolume?(): number;
  setVolume?(options: { readonly volume: number }): void;
}

function readConversationGlobal(): RawElevenLabsConversation | null {
  const win = globalThis as Record<string, unknown>;
  const existing = win['ELConv'];
  if (isRecord(existing) && typeof existing['startSession'] === 'function') {
    return existing as unknown as RawElevenLabsConversation;
  }
  const client = win['ElevenLabsClient'];
  if (isRecord(client)) {
    const conv = client['Conversation'];
    if (isRecord(conv) && typeof conv['startSession'] === 'function') {
      win['ELConv'] = conv;
      return conv as unknown as RawElevenLabsConversation;
    }
  }
  return null;
}

export interface BrowserConvLibraryOptions {
  readonly url?: string;
  readonly libsampleratePath?: string;
  readonly doc?: Document;
}

/**
 * Classic `<script>` loader for the self-hosted `@elevenlabs/client` bundle (`el_conv.dart`).
 * Uses no inline script, no `eval`, and no CDN URL.
 */
export class BrowserConvLibrary implements ConvLibrary {
  readonly #url: string;
  readonly #doc: Document | undefined;
  readonly libsampleratePath: string;
  #loading: Promise<boolean> | null = null;
  #loaded: boolean | null = null;

  constructor(options: BrowserConvLibraryOptions = {}) {
    this.#url = options.url ?? ELEVENLABS_CLIENT_ASSET;
    this.libsampleratePath = options.libsampleratePath ?? LIBSAMPLERATE_WORKLET_ASSET;
    this.#doc = options.doc ?? (typeof document === 'undefined' ? undefined : document);
  }

  get loaded(): boolean | null {
    return readConversationGlobal() !== null ? true : this.#loaded;
  }

  load(): Promise<boolean> {
    if (readConversationGlobal() !== null) {
      this.#loaded = true;
      return Promise.resolve(true);
    }
    if (this.#loading !== null) return this.#loading;
    const doc = this.#doc;
    if (doc === undefined) {
      this.#loaded = false;
      return Promise.resolve(false);
    }

    const pending = new Promise<boolean>((resolve) => {
      const script = doc.createElement('script');
      script.async = true;
      script.setAttribute('data-coqui-elconv', '1');

      const finish = (ok: boolean): void => {
        this.#loading = null;
        this.#loaded = ok;
        resolve(ok);
      };

      script.addEventListener(
        'load',
        () => {
          if (readConversationGlobal() !== null) {
            finish(true);
          } else {
            script.remove();
            finish(false);
          }
        },
        { once: true },
      );

      script.addEventListener(
        'error',
        () => {
          script.remove();
          finish(false);
        },
        { once: true },
      );

      script.src = this.#url;
      doc.head.appendChild(script);
    });

    this.#loading = pending;
    return pending;
  }

  async startSession(options: ConvOptions): Promise<Conv> {
    const elConv = readConversationGlobal();
    if (elConv === null) {
      throw new Error('ElevenLabs Conversation export not found.');
    }

    const payload: Record<string, unknown> = {
      connectionType: options.connectionType,
      libsampleratePath: options.libsampleratePath,
      clientTools: options.clientTools,
      onConnect: options.onConnect,
      onDisconnect: options.onDisconnect,
      onError: options.onError,
      onMessage: options.onMessage,
      onModeChange: options.onModeChange,
      ...(options.signedUrl !== undefined ? { signedUrl: options.signedUrl } : {}),
      ...(options.conversationToken !== undefined
        ? { conversationToken: options.conversationToken }
        : {}),
      ...(options.agentId !== undefined ? { agentId: options.agentId } : {}),
      ...(options.dynamicVariables !== undefined
        ? { dynamicVariables: options.dynamicVariables }
        : {}),
    };

    const rawHandle = await elConv.startSession(payload);
    const handle: RawConvHandle = isRecord(rawHandle) ? rawHandle : {};

    return {
      sendUserMessage(text: string): void {
        handle.sendUserMessage?.(text);
      },
      endSession(): void {
        handle.endSession?.();
      },
      getInputVolume(): number {
        const value = handle.getInputVolume?.();
        return typeof value === 'number' && Number.isFinite(value) ? value : 0;
      },
      getOutputVolume(): number {
        const value = handle.getOutputVolume?.();
        return typeof value === 'number' && Number.isFinite(value) ? value : 0;
      },
      setVolume(volume: number): void {
        handle.setVolume?.({ volume });
      },
    };
  }
}
