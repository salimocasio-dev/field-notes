import type { Clock, ProgressStore, SpeechListener } from '@coqui/contracts';

let shownDay = '';

/** Resets the in-memory day marker so tests can simulate a fresh page load (`resetSpeechNoteDay`). */
export function resetSpeechNoteDay(): void {
  shownDay = '';
}

export const SPEECH_NOTE_TEXT = "Speaking in stories isn't available on this phone right now.";
export const SPEECH_NOTE_SETTING = 'notaHabla';

export interface SpeechNoteOptions {
  readonly speech: SpeechListener;
  readonly progress: ProgressStore;
  readonly clock: Clock;
}

/**
 * Returns the once-per-UTC-day speech note when `speech.available()` is false (`speech_note.dart`).
 */
export async function speechNote({
  speech,
  progress,
  clock,
}: SpeechNoteOptions): Promise<string | null> {
  let available: boolean;
  try {
    available = await speech.available();
  } catch {
    available = false;
  }
  if (available) return null;

  const today = new Date(clock.nowMs()).toISOString().slice(0, 10);
  if (shownDay !== today) {
    if (progress.setting(SPEECH_NOTE_SETTING) === today) return null;
    progress.setSetting(SPEECH_NOTE_SETTING, today);
    shownDay = today;
  }
  return SPEECH_NOTE_TEXT;
}
