export interface AuthMessage {
  readonly credential: string;
  readonly appCheck: string;
}

export function parseAuthMessage(text: string, maxChars: number): AuthMessage | null {
  if (text.length > maxChars) return null;
  let parsed: unknown;
  try {
    parsed = JSON.parse(text);
  } catch {
    return null;
  }
  if (typeof parsed !== 'object' || parsed === null || Array.isArray(parsed)) return null;
  const record = parsed as Record<string, unknown>;
  const keys = Object.keys(record).sort().join(',');
  if (keys !== 'appCheck,credential,type' || record['type'] !== 'auth') return null;
  const { credential, appCheck } = record;
  if (typeof credential !== 'string' || typeof appCheck !== 'string') return null;
  if (credential === '' || appCheck === '') return null;
  return { credential, appCheck };
}

const PIPELINE_REASONS: readonly string[] = ['completed', 'learner_left', 'pipeline_error'];

// Only these fixed values ever reach a close frame or a log line.
export function mapPipelineReason(reason: string): string {
  return PIPELINE_REASONS.includes(reason) ? reason : 'pipeline_ended';
}

const SERVER_CLOSE_REASONS: readonly string[] = [
  'lease_lost',
  'lease_unconfirmed',
  'unavailable',
  'pipeline_error',
];

export function closeCodeFor(reason: string): number {
  return SERVER_CLOSE_REASONS.includes(reason) ? 1011 : 1000;
}
