import type {
  AppInfo,
  ClipPlayer,
  Clock,
  Entitlements,
  Language,
  PhoneVoice,
  SpeechListener,
} from '@coqui/contracts';
import type { CallSession } from './call-contracts.ts';
import { LIBSAMPLERATE_WORKLET_ASSET } from './web-call-session.ts';

/** Matches `@coqui/platform`'s `GateCReport` shape without importing `@coqui/platform`. */
export interface AudioDiagnosticsTortureReport {
  readonly cycles: number;
  readonly leakedMicTracks: number;
  readonly permissionPrompts: number;
  readonly maxRecoveryMs: number;
  readonly staleDropped: number;
  readonly failures: readonly string[];
}

export interface AudioDiagnosticsHost {
  readonly runAudioTorture?: () => Promise<AudioDiagnosticsTortureReport>;
  readonly testClipId?: string;
}

export type SpeakingDiagnosticsPlatform = 'web' | 'ios' | 'android';
export type CallUnavailableReason = 'mobile_disabled' | 'plan_required' | 'session_unavailable';

export interface SpeakingDiagnosticsReport {
  readonly checkedAtMs: number;
  readonly platform: SpeakingDiagnosticsPlatform;
  readonly speechAvailable: boolean;
  readonly phoneVoiceAvailable: boolean;
  readonly clipPlayerMuted: boolean;
  readonly clipCheckPassed: boolean | null;
  readonly callsAllowed: boolean;
  readonly callsEntitled: boolean;
  readonly callSessionAvailable: boolean;
  readonly workletAssetPath: string;
  readonly callUnavailableReason: CallUnavailableReason | null;
  readonly tortureReport: AudioDiagnosticsTortureReport | null;
}

export interface RunSpeakingDiagnosticsOptions {
  readonly clock: Clock;
  readonly appInfo: AppInfo;
  readonly language: Language;
  readonly entitlements: Entitlements;
  readonly speechListener: SpeechListener;
  readonly phoneVoice: PhoneVoice;
  readonly clipPlayer: ClipPlayer;
  readonly callSession: CallSession;
  readonly host?: AudioDiagnosticsHost;
  readonly includeTorture?: boolean;
}

/**
 * Runs non-billing local audio & speaking readiness checks (zero ElevenLabs API calls).
 * Never calls `callSession.start()`, and never loads the ElevenLabs SDK when `callsAllowed` is false.
 */
export async function runSpeakingDiagnostics(
  options: RunSpeakingDiagnosticsOptions,
): Promise<SpeakingDiagnosticsReport> {
  const {
    clock,
    appInfo,
    language,
    entitlements,
    speechListener,
    phoneVoice,
    clipPlayer,
    callSession,
    host,
    includeTorture = false,
  } = options;

  let speechAvailable: boolean;
  try {
    speechAvailable = await speechListener.available();
  } catch {
    speechAvailable = false;
  }

  let phoneVoiceAvailable: boolean;
  try {
    phoneVoiceAvailable = phoneVoice.canSpeak(language.recognitionLocale);
  } catch {
    phoneVoiceAvailable = false;
  }

  const clipPlayerMuted = clipPlayer.muted;
  let clipCheckPassed: boolean | null = null;
  if (host?.testClipId !== undefined && !clipPlayerMuted) {
    try {
      clipCheckPassed = await clipPlayer.play(host.testClipId, 1500);
    } catch {
      clipCheckPassed = false;
    }
  }

  const platform: SpeakingDiagnosticsPlatform = appInfo.isIos
    ? 'ios'
    : appInfo.isAndroid
      ? 'android'
      : 'web';

  const callsAllowed = appInfo.callsAllowed;
  const callsEntitled = entitlements.has('calls');
  const callSessionAvailable = callsAllowed ? callSession.available : false;

  let callUnavailableReason: CallUnavailableReason | null = null;
  if (!callsAllowed) {
    callUnavailableReason = 'mobile_disabled';
  } else if (!callsEntitled) {
    callUnavailableReason = 'plan_required';
  } else if (!callSessionAvailable) {
    callUnavailableReason = 'session_unavailable';
  }

  let tortureReport: AudioDiagnosticsTortureReport | null = null;
  if (includeTorture && host?.runAudioTorture !== undefined) {
    tortureReport = await host.runAudioTorture();
  }

  return Object.freeze({
    checkedAtMs: clock.nowMs(),
    platform,
    speechAvailable,
    phoneVoiceAvailable,
    clipPlayerMuted,
    clipCheckPassed,
    callsAllowed,
    callsEntitled,
    callSessionAvailable,
    workletAssetPath: LIBSAMPLERATE_WORKLET_ASSET,
    callUnavailableReason,
    tortureReport,
  });
}

export type AudioDiagnosticsState = 'idle' | 'running' | 'ready' | 'error';

export interface AudioDiagnosticsSnapshot {
  readonly state: AudioDiagnosticsState;
  readonly report: SpeakingDiagnosticsReport | null;
  readonly errorMessage: string | null;
}

/** Observable controller wrapping `runSpeakingDiagnostics` for the Hablar diagnostics panel. */
export class AudioDiagnosticsController {
  readonly #options: Omit<RunSpeakingDiagnosticsOptions, 'includeTorture'>;
  readonly #listeners = new Set<() => void>();
  #state: AudioDiagnosticsState = 'idle';
  #report: SpeakingDiagnosticsReport | null = null;
  #errorMessage: string | null = null;
  #run = 0;
  #snapshot: AudioDiagnosticsSnapshot;

  constructor(options: Omit<RunSpeakingDiagnosticsOptions, 'includeTorture'>) {
    this.#options = options;
    this.#snapshot = this.#buildSnapshot();
  }

  get state(): AudioDiagnosticsState {
    return this.#state;
  }
  get report(): SpeakingDiagnosticsReport | null {
    return this.#report;
  }
  get errorMessage(): string | null {
    return this.#errorMessage;
  }

  getSnapshot(): AudioDiagnosticsSnapshot {
    return this.#snapshot;
  }

  subscribe(listener: () => void): () => void {
    this.#listeners.add(listener);
    return () => {
      this.#listeners.delete(listener);
    };
  }

  #buildSnapshot(): AudioDiagnosticsSnapshot {
    return Object.freeze({
      state: this.#state,
      report: this.#report,
      errorMessage: this.#errorMessage,
    });
  }

  #notify(): void {
    this.#snapshot = this.#buildSnapshot();
    for (const listener of [...this.#listeners]) {
      listener();
    }
  }

  async run(includeTorture = false): Promise<SpeakingDiagnosticsReport | null> {
    const my = ++this.#run;
    this.#state = 'running';
    this.#errorMessage = null;
    this.#notify();

    try {
      const report = await runSpeakingDiagnostics({
        ...this.#options,
        includeTorture,
      });
      if (my !== this.#run) return null;
      this.#report = report;
      this.#state = 'ready';
      this.#notify();
      return report;
    } catch (error: unknown) {
      if (my !== this.#run) return null;
      this.#state = 'error';
      this.#errorMessage = error instanceof Error ? error.message : String(error);
      this.#notify();
      return null;
    }
  }
}
