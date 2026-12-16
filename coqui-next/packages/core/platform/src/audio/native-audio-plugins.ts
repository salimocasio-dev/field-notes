// The three audio plugins of this package (Kotlin `dev.salimocasio.coqui.platform`, Swift target
// `CoquiPlatform`).
import { registerPlugin, type PluginListenerHandle } from '@capacitor/core';

/**
 * `CoquiSpeech`: the phone's recogniser (speech_channel_test.dart's protocol). Every event carries
 * the `sessionId` of the session that produced it; each session sends exactly one `outcome`.
 * `listen` rejects with a speech_to_text error name as its code.
 */
export interface NativeSpeechPlugin {
  /** Microphone and speech recognition already granted (nothing is asked). */
  hasPermission(): Promise<{ readonly granted: boolean }>;
  /** Asks for what is undecided; available when granted and a recogniser exists. */
  initialize(): Promise<{ readonly available: boolean }>;
  listen(options: { sessionId: number; localeId: string; onDevice: boolean }): Promise<void>;
  /** With a `sessionId`, acts only if that session is the current one. */
  stop(options?: { sessionId?: number }): Promise<void>;
  cancel(options?: { sessionId?: number }): Promise<void>;
  addListener(
    eventName: 'status',
    listener: (event: { readonly sessionId: number; readonly status: string }) => void,
  ): Promise<PluginListenerHandle>;
  addListener(
    eventName: 'result',
    listener: (event: {
      readonly sessionId: number;
      readonly alternates: readonly string[];
      readonly confidence?: number | null;
      readonly hasConfidenceRating: boolean;
      readonly final: boolean;
    }) => void,
  ): Promise<PluginListenerHandle>;
  addListener(
    eventName: 'outcome',
    listener: (event: { readonly sessionId: number; readonly error?: string | null }) => void,
  ): Promise<PluginListenerHandle>;
}

export interface NativeVoice {
  /** The id the native side knows the voice by. */
  readonly id: string;
  readonly lang: string;
  /** Whether the voice runs on the device. */
  readonly local: boolean;
}

/** `CoquiVoice`: the phone's own offline text-to-speech. */
export interface NativeVoicePlugin {
  voices(): Promise<{ readonly voices: readonly NativeVoice[] }>;
  speak(options: { id: number; text: string; voice: string }): Promise<{
    readonly started: boolean;
  }>;
  stop(): Promise<void>;
  addListener(eventName: 'voicesChanged', listener: () => void): Promise<PluginListenerHandle>;
  addListener(
    eventName: 'done',
    listener: (event: { readonly id: number; readonly ok: boolean }) => void,
  ): Promise<PluginListenerHandle>;
}

export type AudioSessionMode = 'playback' | 'record' | 'duplex' | 'spoken';

/** `CoquiAudioSession`: the audio session (iOS) or audio focus (Android), and interruptions. */
export interface NativeAudioSessionPlugin {
  setMode(options: { mode: AudioSessionMode }): Promise<void>;
  addListener(
    eventName: 'interruption',
    listener: (event: {
      readonly phase: 'began' | 'ended';
      readonly shouldResume: boolean;
    }) => void,
  ): Promise<PluginListenerHandle>;
  /** iOS only. */
  addListener(
    eventName: 'routeChange',
    listener: (event: { readonly reason: string }) => void,
  ): Promise<PluginListenerHandle>;
}

export const nativeSpeechPlugin = registerPlugin<NativeSpeechPlugin>('CoquiSpeech');
export const nativeVoicePlugin = registerPlugin<NativeVoicePlugin>('CoquiVoice');
export const nativeAudioSessionPlugin =
  registerPlugin<NativeAudioSessionPlugin>('CoquiAudioSession');
