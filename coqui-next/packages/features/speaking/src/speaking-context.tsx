import type { KeyValueStore } from '@coqui/contracts';
import { useKeyValueStore } from '@coqui/wiring';
import { createContext, useContext, useMemo, type ReactNode } from 'react';
import type { AudioDiagnosticsHost } from './audio-diagnostics.ts';
import { UNAVAILABLE_CALL_SESSION, type CallSession } from './call-contracts.ts';
import type { VoiceTestContent } from './voice-test-controller.ts';
import { VOICE_TEST_SPACE } from './voice-test-controller.ts';

export interface SpeakingOptions {
  readonly callSession?: CallSession;
  readonly speakStorage?: KeyValueStore;
  readonly voiceTestStorage?: KeyValueStore;
  readonly voiceTest?: VoiceTestContent;
  readonly voiceTestEntry?: string;
  readonly callsLater?: string;
  readonly showSpeechNote?: boolean;
  readonly showDiagnostics?: boolean;
  readonly diagnosticsHost?: AudioDiagnosticsHost;
  readonly completedCallIds?: ReadonlySet<string>;
  readonly shortCallsEnabled?: boolean;
  readonly reduceMotion?: boolean;
}

const DEFAULT_SPEAKING_OPTIONS: SpeakingOptions = Object.freeze({});
const SpeakingOptionsContext = createContext<SpeakingOptions>(DEFAULT_SPEAKING_OPTIONS);

export interface SpeakingProviderProps {
  readonly options?: SpeakingOptions;
  readonly children: ReactNode;
}

/** Provides feature-speaking specific dependencies until `@coqui/wiring` carries them natively. */
export function SpeakingProvider({ options, children }: SpeakingProviderProps) {
  return (
    <SpeakingOptionsContext value={options ?? DEFAULT_SPEAKING_OPTIONS}>
      {children}
    </SpeakingOptionsContext>
  );
}

export function useSpeakingOptions(): SpeakingOptions {
  return useContext(SpeakingOptionsContext);
}

function createPrefixedKeyValueStore(store: KeyValueStore, space: string): KeyValueStore {
  const prefix = `coqui.${space}.`;
  return {
    read(key: string): string | null {
      return store.read(`${prefix}${key}`);
    },
    write(key: string, value: string): Promise<void> {
      return store.write(`${prefix}${key}`, value);
    },
  };
}

export function useSpeakingCallSession(): CallSession {
  const options = useSpeakingOptions();
  return options.callSession ?? UNAVAILABLE_CALL_SESSION;
}

export function useSpeakStorage(): KeyValueStore {
  const options = useSpeakingOptions();
  const baseStore = useKeyValueStore();
  return useMemo(
    () => options.speakStorage ?? createPrefixedKeyValueStore(baseStore, 'speak'),
    [options.speakStorage, baseStore],
  );
}

export function useVoiceTestStorage(): KeyValueStore {
  const options = useSpeakingOptions();
  const baseStore = useKeyValueStore();
  return useMemo(
    () => options.voiceTestStorage ?? createPrefixedKeyValueStore(baseStore, VOICE_TEST_SPACE),
    [options.voiceTestStorage, baseStore],
  );
}
