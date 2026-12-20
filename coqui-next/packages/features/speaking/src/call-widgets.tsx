import { SPANISH, type Language } from '@coqui/contracts';
import { NocheMic, useReducedMotion, type NocheMicState } from '@coqui/ui';
import type { CallState } from './call-controller.ts';
import { CALL_TEXTS } from './call-text.ts';
import { toCourseLanguage } from './hablar-widgets.tsx';

/** Maps a `CallState` to the shared `NocheMicState` (`call_mic.dart`: `nocheMicStateForCall`). */
export function nocheMicStateForCall(state: CallState): NocheMicState {
  switch (state) {
    case 'idle':
      return 'ready';
    case 'connecting':
      return 'thinking';
    case 'danny':
      return 'theySpeak';
    case 'you':
      return 'listening';
    case 'proc':
      return 'thinking';
    case 'done':
      return 'right';
    case 'err':
      return 'notYet';
  }
}

/** Normalizes live call level metrics (`ring` 3..12, `wave` 1.3..1.9) into `0..1` (`callMicLevel`). */
export function callMicLevel(state: CallState, ring: number, wave: number): number {
  if (state === 'you') {
    return Math.max(0, Math.min(1, (ring - 3) / 9));
  }
  if (state === 'danny') {
    return Math.max(0, Math.min(1, (wave - 1.3) / 0.6));
  }
  return 0;
}

export interface CallMicStageProps {
  readonly state: CallState;
  readonly language: Language;
  readonly ring?: number;
  readonly wave?: number;
  readonly label?: string;
  readonly reduceMotion?: boolean;
  readonly compactLabel?: boolean;
  readonly labelGap?: number;
  readonly onTap: () => void;
}

/** Live call microphone stage backed by `@coqui/ui` `NocheMic` (`call_mic.dart`). */
export function CallMicStage({
  state,
  language,
  ring = 3,
  wave = 1.5,
  label,
  reduceMotion = false,
  compactLabel = false,
  labelGap = 20,
  onTap,
}: CallMicStageProps) {
  const systemReduced = useReducedMotion();
  const reduced = reduceMotion || systemReduced;
  const usingEnglishWord = language.code === SPANISH.code && state === 'you';
  const words = usingEnglishWord
    ? { ...language.micWords, listening: CALL_TEXTS.yourTurn }
    : language.micWords;
  const micCourse = usingEnglishWord
    ? { lang: 'en', dir: 'ltr' as const, script: 'Latn' }
    : toCourseLanguage(language);
  const level = reduced ? 0 : callMicLevel(state, ring, wave);

  return (
    <div
      data-testid="call-mic-stage"
      className="coqui-call-mic-stage"
      data-reduce={reduced ? 'true' : 'false'}
    >
      <NocheMic
        state={nocheMicStateForCall(state)}
        words={words}
        course={micCourse}
        level={level}
        compactLabel={compactLabel}
        labelGap={labelGap}
        ariaLabel={state === 'idle' ? CALL_TEXTS.startCall : label}
        onPress={state === 'idle' ? onTap : undefined}
      />
    </div>
  );
}
