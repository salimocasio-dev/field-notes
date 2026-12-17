import { isRecord } from '../json-record.ts';
import {
  AutoTranscriptException,
  ENABLE_AUTO_TRANSCRIPTS,
  type AutoTranscriptProvider,
} from './auto-transcript.ts';
import { parseSubtitles } from './cue-parser.ts';
import type { TranscriptStore } from './transcript-store.ts';

function readScribeProxyEnv(): string {
  const metaEnv: unknown = Reflect.get(import.meta, 'env');
  if (typeof metaEnv === 'object' && metaEnv !== null) {
    const value: unknown = Reflect.get(metaEnv, 'VITE_COQUI_SCRIBE_PROXY_URL');
    if (typeof value === 'string') return value;
  }
  return '';
}

export const SCRIBE_PROXY_URL = readScribeProxyEnv();
export const SCRIBE_MODEL_ID = 'scribe_v2';
export const SCRIBE_TESTING_CAP_USD = 5.0;
export const SCRIBE_COST_PER_HOUR_USD = 0.2;

export const ALLOWED_AUDIO_EXTENSIONS: readonly string[] = Object.freeze([
  'mp3',
  'm4a',
  'wav',
  'ogg',
  'webm',
  'mp4',
  'aac',
  'flac',
]);

const BLOCKED_YOUTUBE_HOSTS = [
  'youtube.com',
  'youtu.be',
  'youtube-nocookie.com',
  'googlevideo.com',
  'ytimg.com',
] as const;

const BLOCKED_SSRF_HOST_SUFFIXES = ['.localhost', '.local', '.internal', '.arpa'] as const;
const IPV4_LITERAL = /^\d{1,3}(?:\.\d{1,3}){3}$/;

const DEFAULT_RETRY_DELAY_MS = 500;
const DEFAULT_MAX_RETRY_DELAY_MS = 10_000;

/** Whether `rawUrl` is a permitted non-YouTube HTTPS creator audio URL. */
export function isAllowedCreatorAudioUri(rawUrl: string | URL): boolean {
  let url: URL;
  try {
    url = rawUrl instanceof URL ? rawUrl : new URL(rawUrl);
  } catch {
    return false;
  }
  if (url.protocol.toLowerCase() !== 'https:') return false;
  let host = url.hostname.trim().toLowerCase();
  while (host.endsWith('.')) {
    host = host.slice(0, -1);
  }
  if (host === '') return false;
  if (
    host === 'localhost' ||
    BLOCKED_SSRF_HOST_SUFFIXES.some((suffix) => host.endsWith(suffix)) ||
    !host.includes('.') ||
    IPV4_LITERAL.test(host) ||
    host.includes(':') ||
    host.startsWith('[') ||
    host.endsWith(']')
  ) {
    return false;
  }
  for (const blocked of BLOCKED_YOUTUBE_HOSTS) {
    if (host === blocked || host.endsWith(`.${blocked}`)) {
      return false;
    }
  }
  return true;
}

const AUDIO_MIME_BY_EXTENSION: Readonly<Record<string, string>> = {
  mp3: 'audio/mpeg',
  m4a: 'audio/mp4',
  wav: 'audio/wav',
  ogg: 'audio/ogg',
  webm: 'audio/webm',
  mp4: 'video/mp4',
  aac: 'audio/aac',
  flac: 'audio/flac',
};

/** Maps `fileName`'s extension to its MIME type, or `null` when unsupported. */
export function mimeTypeForAudioFileName(fileName: string): string | null {
  const slash = Math.max(fileName.lastIndexOf('/'), fileName.lastIndexOf('\\'));
  const base = slash >= 0 ? fileName.slice(slash + 1) : fileName;
  const dot = base.lastIndexOf('.');
  if (dot < 0 || dot === base.length - 1) return null;
  const ext = base.slice(dot + 1).toLowerCase();
  return AUDIO_MIME_BY_EXTENSION[ext] ?? null;
}

export type ScribeAudioSource =
  | {
      readonly kind: 'localFile';
      readonly fileName: string;
      readonly bytes: Uint8Array;
      readonly mimeType: string;
    }
  | {
      readonly kind: 'creatorUrl';
      readonly url: string;
    };

export function createCreatorLicensedAudioUrl(url: string): ScribeAudioSource {
  if (!isAllowedCreatorAudioUri(url)) {
    throw new TypeError(`Must be a non-YouTube HTTPS audio URL: "${url}".`);
  }
  return { kind: 'creatorUrl', url };
}

export interface PickedAudioFile {
  readonly name: string;
  readonly bytes: Uint8Array;
}

export interface AudioFilePickerLike {
  pick(options?: {
    readonly allowedExtensions?: readonly string[] | undefined;
  }): Promise<PickedAudioFile | null>;
}

export type ScribeAudioSourceResolver = (videoId: string) => Promise<ScribeAudioSource | null>;

export function filePickerAudioSourceResolver(
  picker: AudioFilePickerLike | null | undefined,
): ScribeAudioSourceResolver {
  return async () => {
    if (picker === null || picker === undefined) {
      throw new AutoTranscriptException(
        'unconfigured',
        'No audio file picker is available on this platform.',
      );
    }
    const file = await picker.pick({ allowedExtensions: ALLOWED_AUDIO_EXTENSIONS });
    if (file === null) return null;
    const mimeType = mimeTypeForAudioFileName(file.name);
    if (file.bytes.length === 0 || mimeType === null) {
      throw new AutoTranscriptException(
        'invalidAudioSource',
        file.bytes.length === 0
          ? `Selected audio file "${file.name}" is empty.`
          : `Unsupported audio format for "${file.name}".`,
      );
    }
    return { kind: 'localFile', fileName: file.name, bytes: file.bytes, mimeType };
  };
}

export class ScribeProxyConfig {
  readonly proxyUrl: string;
  readonly modelId: string;
  readonly testingCapUsd: number;

  constructor(options?: {
    readonly proxyUrl?: string | undefined;
    readonly modelId?: string | undefined;
    readonly testingCapUsd?: number | undefined;
  }) {
    this.proxyUrl = options?.proxyUrl ?? SCRIBE_PROXY_URL;
    this.modelId = options?.modelId ?? SCRIBE_MODEL_ID;
    this.testingCapUsd = options?.testingCapUsd ?? SCRIBE_TESTING_CAP_USD;
  }

  get parsedUri(): URL | null {
    const trimmed = this.proxyUrl.trim();
    if (trimmed === '') return null;
    try {
      return new URL(trimmed);
    } catch {
      return null;
    }
  }

  get isConfigured(): boolean {
    const uri = this.parsedUri;
    if (uri === null || uri.hostname === '') return false;
    const scheme = uri.protocol.toLowerCase();
    if (scheme === 'https:') return true;
    const host = uri.hostname.toLowerCase();
    return scheme === 'http:' && (host === 'localhost' || host === '127.0.0.1');
  }
}

export const SCRIBE_TIMESTAMPS_GRANULARITIES = ['word', 'character', 'none'] as const;
export type ScribeTimestampsGranularity = (typeof SCRIBE_TIMESTAMPS_GRANULARITIES)[number];

export interface ScribeTranscribeRequest {
  readonly videoId: string;
  readonly source: ScribeAudioSource;
  readonly languageCode?: string | null | undefined;
  readonly modelId: string;
  readonly timestampsGranularity: ScribeTimestampsGranularity;
}

export interface ScribeWord {
  readonly text: string;
  readonly startSeconds: number;
  readonly endSeconds: number;
  readonly type: string;
  readonly speakerId?: string | null | undefined;
}

export interface ScribeSegment {
  readonly text: string;
  readonly startSeconds: number;
  readonly endSeconds: number;
  readonly speakerId?: string | null | undefined;
}

export interface ScribeTranscriptResponse {
  readonly text?: string | undefined;
  readonly languageCode?: string | null | undefined;
  readonly words?: readonly ScribeWord[] | undefined;
  readonly segments?: readonly ScribeSegment[] | undefined;
}

export function parseScribeTranscriptResponse(json: unknown): ScribeTranscriptResponse {
  if (!isRecord(json)) return {};
  const rawWords = json['words'];
  const words: ScribeWord[] = [];
  if (Array.isArray(rawWords)) {
    for (const item of rawWords) {
      if (!isRecord(item)) continue;
      const start = typeof item['start'] === 'number' ? item['start'] : 0;
      const end = typeof item['end'] === 'number' ? item['end'] : start;
      const speakerRaw = item['speaker_id'];
      words.push({
        text: typeof item['text'] === 'string' ? item['text'] : '',
        startSeconds: start,
        endSeconds: end,
        type: typeof item['type'] === 'string' ? item['type'] : 'word',
        speakerId:
          typeof speakerRaw === 'string' || typeof speakerRaw === 'number'
            ? String(speakerRaw)
            : undefined,
      });
    }
  }
  const rawSegments = json['segments'] ?? json['utterances'];
  const segments: ScribeSegment[] = [];
  if (Array.isArray(rawSegments)) {
    for (const item of rawSegments) {
      if (!isRecord(item)) continue;
      const start = typeof item['start'] === 'number' ? item['start'] : 0;
      const end = typeof item['end'] === 'number' ? item['end'] : start;
      const speakerRaw = item['speaker_id'];
      segments.push({
        text: typeof item['text'] === 'string' ? item['text'] : '',
        startSeconds: start,
        endSeconds: end,
        speakerId:
          typeof speakerRaw === 'string' || typeof speakerRaw === 'number'
            ? String(speakerRaw)
            : undefined,
      });
    }
  }
  return {
    text: typeof json['text'] === 'string' ? json['text'] : '',
    languageCode: typeof json['language_code'] === 'string' ? json['language_code'] : undefined,
    words,
    segments,
  };
}

export interface ScribeTranscriptTransport {
  transcribe(request: ScribeTranscribeRequest): Promise<ScribeTranscriptResponse>;
}

const CUE_SPACES = /\s+/g;
const CLOSING_PUNCTUATION = /^[,.;:!?…،؛؟)\]}»"']+$/;
const SENTENCE_ENDING_PUNCTUATION = /[.!?…؟。！？]["'”»)\]]*$/;

function sanitizeCueText(raw: string): string {
  return raw
    .replaceAll('\r\n', ' ')
    .replaceAll('\r', ' ')
    .replaceAll('\n', ' ')
    .replaceAll('-->', '->')
    .replace(CUE_SPACES, ' ')
    .trim();
}

function formatVttTimestamp(ms: number): string {
  const clamped = ms < 0 ? 0 : ms;
  const hours = Math.trunc(clamped / 3_600_000);
  const minutes = Math.trunc((clamped % 3_600_000) / 60_000);
  const seconds = Math.trunc((clamped % 60_000) / 1000);
  const millis = clamped % 1000;
  return (
    `${String(hours).padStart(2, '0')}:` +
    `${String(minutes).padStart(2, '0')}:` +
    `${String(seconds).padStart(2, '0')}.` +
    String(millis).padStart(3, '0')
  );
}

function formatCue(startSeconds: number, endSeconds: number, text: string): string {
  const startMs = Math.max(0, Number.isFinite(startSeconds) ? Math.round(startSeconds * 1000) : 0);
  let endMs = Math.max(0, Number.isFinite(endSeconds) ? Math.round(endSeconds * 1000) : 0);
  if (endMs <= startMs) endMs = startMs + 250;
  return `${formatVttTimestamp(startMs)} --> ${formatVttTimestamp(endMs)}\n${text}`;
}

/**
 * Converts an ElevenLabs Scribe response into WebVTT text.
 * Returns `''` when `response` yields no subtitle cues.
 */
export function scribeToWebVtt(
  response: ScribeTranscriptResponse,
  options?: {
    readonly maxWordsPerCue?: number | undefined;
    readonly maxCueDurationSeconds?: number | undefined;
    readonly maxPauseSeconds?: number | undefined;
  },
): string {
  const maxWordsPerCue = options?.maxWordsPerCue ?? 12;
  const maxCueDurationSeconds = options?.maxCueDurationSeconds ?? 6.0;
  const maxPauseSeconds = options?.maxPauseSeconds ?? 0.8;
  const cues: string[] = [];

  const segments = response.segments ?? [];
  const words = response.words ?? [];

  if (segments.length > 0) {
    for (const segment of segments) {
      const clean = sanitizeCueText(segment.text);
      if (clean === '') continue;
      cues.push(formatCue(segment.startSeconds, segment.endSeconds, clean));
    }
  } else if (words.length > 0) {
    let buffer = '';
    let cueStart: number | null = null;
    let cueEnd = 0;
    let lastWordEnd: number | null = null;
    let currentSpeaker: string | null = null;
    let cueWordCount = 0;
    let sawSpacing = false;

    const flush = (): void => {
      const clean = sanitizeCueText(buffer);
      if (clean !== '' && cueStart !== null) {
        cues.push(formatCue(cueStart, cueEnd, clean));
      }
      buffer = '';
      cueStart = null;
      cueEnd = 0;
      currentSpeaker = null;
      cueWordCount = 0;
      sawSpacing = false;
    };

    for (const word of words) {
      if (word.type === 'audio_event') continue;
      if (word.type === 'spacing') {
        sawSpacing = true;
        continue;
      }
      const token = sanitizeCueText(word.text);
      if (token === '') continue;

      const wordStart = word.startSeconds;
      const wordEnd = word.endSeconds < wordStart ? wordStart : word.endSeconds;
      const speaker = word.speakerId ?? null;

      if (cueWordCount > 0) {
        const pauseBreak = lastWordEnd !== null && wordStart - lastWordEnd >= maxPauseSeconds;
        const speakerBreak =
          currentSpeaker !== null && speaker !== null && speaker !== currentSpeaker;
        const durationBreak = cueStart !== null && wordEnd - cueStart > maxCueDurationSeconds;
        const countBreak = cueWordCount >= maxWordsPerCue;
        if (pauseBreak || speakerBreak || durationBreak || countBreak) {
          flush();
        }
      }

      if (buffer === '') {
        cueStart = wordStart;
        cueEnd = wordEnd;
        currentSpeaker = speaker;
        buffer = token;
      } else {
        const attachWithoutSpace = !sawSpacing && CLOSING_PUNCTUATION.test(token);
        if (!attachWithoutSpace) buffer += ' ';
        buffer += token;
        if (wordEnd > cueEnd) cueEnd = wordEnd;
        currentSpeaker ??= speaker;
      }

      lastWordEnd = wordEnd;
      cueWordCount += 1;
      sawSpacing = false;

      if (SENTENCE_ENDING_PUNCTUATION.test(token)) {
        flush();
      }
    }

    if (buffer !== '') flush();
  }

  if (cues.length === 0) return '';
  return `WEBVTT\n\n${cues.join('\n\n')}\n`;
}

export type RetryDelay = (delayMs: number) => Promise<void>;

export interface ElevenLabsScribeProviderOptions {
  readonly transport: ScribeTranscriptTransport;
  readonly store: TranscriptStore;
  readonly audioSourceResolver: ScribeAudioSourceResolver;
  readonly proxyConfig?: ScribeProxyConfig | undefined;
  readonly defaultLanguageCode?: string | null | undefined;
  readonly modelId?: string | undefined;
  readonly enabled?: boolean | undefined;
  readonly maxRetries?: number | undefined;
  readonly initialRetryDelayMs?: number | undefined;
  readonly maxRetryDelayMs?: number | undefined;
  readonly wait?: RetryDelay | undefined;
}

const defaultScribeWait: RetryDelay = (delayMs) =>
  new Promise((resolve) => {
    setTimeout(resolve, delayMs);
  });

export class ElevenLabsScribeAutoTranscriptProvider implements AutoTranscriptProvider {
  private readonly transport: ScribeTranscriptTransport;
  private readonly store: TranscriptStore;
  private readonly audioSourceResolver: ScribeAudioSourceResolver;
  readonly proxyConfig: ScribeProxyConfig | undefined;
  readonly defaultLanguageCode: string | null | undefined;
  readonly modelId: string;
  readonly enabled: boolean;
  readonly maxRetries: number;
  readonly initialRetryDelayMs: number;
  readonly maxRetryDelayMs: number;
  private readonly wait: RetryDelay;

  constructor(options: ElevenLabsScribeProviderOptions) {
    this.transport = options.transport;
    this.store = options.store;
    this.audioSourceResolver = options.audioSourceResolver;
    this.proxyConfig = options.proxyConfig;
    this.defaultLanguageCode = options.defaultLanguageCode;
    this.modelId = options.modelId ?? SCRIBE_MODEL_ID;
    this.enabled = options.enabled ?? ENABLE_AUTO_TRANSCRIPTS;
    const retries = options.maxRetries ?? 2;
    this.maxRetries = retries < 0 ? 0 : retries;
    this.initialRetryDelayMs = options.initialRetryDelayMs ?? DEFAULT_RETRY_DELAY_MS;
    this.maxRetryDelayMs = options.maxRetryDelayMs ?? DEFAULT_MAX_RETRY_DELAY_MS;
    this.wait = options.wait ?? defaultScribeWait;
  }

  private backoffMs(attempt: number): number {
    const shift = Math.min(attempt, 20);
    const raw = this.initialRetryDelayMs * (1 << shift);
    return Math.max(0, Math.min(raw, this.maxRetryDelayMs));
  }

  async generate(
    videoId: string,
    options?: { readonly languageCode?: string | null | undefined },
  ): Promise<string> {
    if (!this.enabled) {
      throw new AutoTranscriptException('disabled', 'Auto-transcripts are disabled.');
    }

    const cached = this.store.read(videoId);
    if (cached !== null && parseSubtitles(cached).length > 0) {
      return cached;
    }

    if (this.proxyConfig !== undefined && !this.proxyConfig.isConfigured) {
      throw new AutoTranscriptException('unconfigured', 'Scribe proxy URL is not configured.');
    }

    const source = await this.audioSourceResolver(videoId);
    if (source === null) {
      throw new AutoTranscriptException('cancelled', 'Audio selection was cancelled.');
    }

    if (source.kind === 'localFile') {
      if (
        source.bytes.length === 0 ||
        source.fileName.trim() === '' ||
        source.mimeType.trim() === ''
      ) {
        throw new AutoTranscriptException('invalidAudioSource', 'Audio file is empty or invalid.');
      }
    } else if (!isAllowedCreatorAudioUri(source.url)) {
      throw new AutoTranscriptException(
        'invalidAudioSource',
        'Audio URL is not an allowed non-YouTube HTTPS source.',
      );
    }

    const trimmedLanguage = (options?.languageCode ?? this.defaultLanguageCode ?? '').trim();
    const effectiveLanguage = trimmedLanguage === '' ? null : trimmedLanguage;

    let response: ScribeTranscriptResponse;
    for (let attempt = 0; ; attempt++) {
      const request: ScribeTranscribeRequest = {
        videoId,
        source,
        languageCode: effectiveLanguage,
        modelId: this.modelId,
        timestampsGranularity: 'word',
      };
      try {
        response = await this.transport.transcribe(request);
        break;
      } catch (error: unknown) {
        if (error instanceof AutoTranscriptException) {
          if (!error.isRetryable || attempt >= this.maxRetries) throw error;
          const retryAfterSeconds = error.retryAfterSeconds;
          if (
            retryAfterSeconds !== undefined &&
            retryAfterSeconds * 1000 > this.maxRetryDelayMs
          ) {
            throw error;
          }
          const backoffMs = this.backoffMs(attempt);
          const retryAfterMs =
            retryAfterSeconds !== undefined && retryAfterSeconds > 0
              ? retryAfterSeconds * 1000
              : 0;
          const waitMs = Math.max(0, Math.min(Math.max(backoffMs, retryAfterMs), this.maxRetryDelayMs));
          await this.wait(waitMs);
          continue;
        }
        throw new AutoTranscriptException(
          'failed',
          error instanceof Error ? error.message : String(error),
        );
      }
    }

    const vtt = scribeToWebVtt(response);
    if (parseSubtitles(vtt).length === 0) {
      throw new AutoTranscriptException(
        'emptyTranscript',
        'Transcription returned no timed subtitles.',
      );
    }

    const concurrent = this.store.read(videoId);
    if (concurrent !== null && parseSubtitles(concurrent).length > 0) {
      return concurrent;
    }

    await this.store.save(videoId, vtt);
    return vtt;
  }
}
