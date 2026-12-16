// speech.dart: SpeechResult
/** What one listening gave. */
export interface SpeechResult {
  readonly alternatives: readonly string[];
  /** A Web Speech error name, such as `no-speech`. */
  readonly error: string | null;
  /** Milliseconds from the start of listening to the first sound. */
  readonly msToSound: number | null;
  readonly confidence: number | null;
}

// speech.dart: SpeechResult.topGuess
export function topGuess(result: SpeechResult): string | null {
  return result.alternatives[0] ?? null;
}

// speech.dart: SpeechResult.normalizeConfidence
/** A platform confidence in `(0, 1]`, or null when unavailable or not above 0. */
export function normalizeConfidence(raw: number | null, hasRating = true): number | null {
  if (!hasRating || raw === null || !Number.isFinite(raw) || raw <= 0) return null;
  return raw > 1 ? 1 : raw;
}

// speech.dart: SpeechTurn
export interface SpeechTurn {
  readonly result: Promise<SpeechResult>;
  readonly speechEnd: Promise<void>;
  cancel(): void;
}

export interface ListenOptions {
  readonly locale: string;
  /** Dart: `Duration limit`. */
  readonly limitMs: number;
  /** Default 5. */
  readonly maxAlternatives?: number;
}

// speech.dart: SpeechListener
export interface SpeechListener {
  available(): Promise<boolean>;
  listen(options: ListenOptions): SpeechTurn;
}
