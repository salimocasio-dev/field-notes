/**
 * One-line kill switch for generated subtitles.
 *
 * Setting this to `false` disables auto-transcripts everywhere while keeping
 * creator-bundled and learner-imported `.srt`/`.vtt` tracks working.
 */
export const ENABLE_AUTO_TRANSCRIPTS = true;

function readEnvFlag(name: string): string {
  const metaEnv: unknown = Reflect.get(import.meta, 'env');
  if (typeof metaEnv === 'object' && metaEnv !== null) {
    const value: unknown = Reflect.get(metaEnv, name);
    if (typeof value === 'string') return value;
  }
  return '';
}

/**
 * Build-time switch for personal-use transcripts
 * (`VITE_COQUI_PERSONAL_TRANSCRIPTS=true`).
 *
 * Off by default so public builds never load bundled transcripts for
 * `personalUsePendingPermission` playlists or run the live YouTube caption
 * fetcher. `ccBy`, `licensed`, and learner-imported transcripts do not
 * depend on this switch.
 */
export const PERSONAL_USE_TRANSCRIPTS =
  readEnvFlag('VITE_COQUI_PERSONAL_TRANSCRIPTS') === 'true';

export const AUTO_TRANSCRIPT_ERROR_KINDS = [
  'disabled',
  'cancelled',
  'unconfigured',
  'invalidAudioSource',
  'capReached',
  'rateLimited',
  'unauthorized',
  'transient',
  'emptyTranscript',
  'failed',
] as const;

export type AutoTranscriptErrorKind = (typeof AUTO_TRANSCRIPT_ERROR_KINDS)[number];

export interface AutoTranscriptExceptionOptions {
  readonly retryAfterSeconds?: number | undefined;
  readonly spentUsd?: number | undefined;
  readonly capUsd?: number | undefined;
}

/** Typed failure thrown by `AutoTranscriptProvider.generate`. */
export class AutoTranscriptException extends Error {
  readonly kind: AutoTranscriptErrorKind;
  readonly retryAfterSeconds: number | undefined;
  readonly spentUsd: number | undefined;
  readonly capUsd: number | undefined;

  constructor(
    kind: AutoTranscriptErrorKind,
    message: string,
    options?: AutoTranscriptExceptionOptions,
  ) {
    super(message);
    this.name = 'AutoTranscriptException';
    this.kind = kind;
    this.retryAfterSeconds = options?.retryAfterSeconds;
    this.spentUsd = options?.spentUsd;
    this.capUsd = options?.capUsd;
  }

  get isRetryable(): boolean {
    return this.kind === 'transient' || this.kind === 'rateLimited';
  }

  override toString(): string {
    return `AutoTranscriptException(${this.kind}: ${this.message})`;
  }
}

/** Makes subtitles for one video. */
export interface AutoTranscriptProvider {
  generate(videoId: string, options?: { readonly languageCode?: string | null | undefined }): Promise<string>;
}
