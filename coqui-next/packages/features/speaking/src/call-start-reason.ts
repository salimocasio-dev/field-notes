import { CallStartError } from './call-contracts.ts';
import { CALL_TEXTS } from './call-text.ts';
import { SPEAK_WORDING } from './wording.ts';

/** Ways a call can fail to start (`call_start_reason.dart`: `CallStartReason`). */
export const CALL_START_REASONS = [
  'microphone',
  'library',
  'failed',
  'unavailable',
  'dailyLimit',
  'authRequired',
  'serviceBusy',
] as const;

export type CallStartReason = (typeof CALL_START_REASONS)[number];

const MIC_ERROR_PATTERN = /NotAllowed|PermissionDenied|NotFound|Permission|microphone|denied/i;
const MIC_ERROR_LATE_PATTERN = /microphone|permission/i;

/** A call-token server refusal: the error state shows the calm back button. */
export function isServerRefusal(reason: CallStartReason): boolean {
  return reason === 'dailyLimit' || reason === 'authRequired' || reason === 'serviceBusy';
}

/** Maps what `CallSession.start` rejected with into a `CallStartReason`. */
export function callStartReason(error: unknown): CallStartReason {
  if (error instanceof CallStartError) {
    return error.kind;
  }
  const text = error instanceof Error ? `${error.name}: ${error.message}` : String(error);
  if (MIC_ERROR_PATTERN.test(text)) return 'microphone';
  if (text.includes('LibraryError')) return 'library';
  if (text.includes('NotAvailable')) return 'unavailable';
  return 'failed';
}

/** The one plain line each start failure reason shows (`call_start_reason.dart`: `callStartLine`). */
export function callStartLine(reason: CallStartReason, partnerName: string): string {
  switch (reason) {
    case 'microphone':
      return CALL_TEXTS.micOff;
    case 'library':
      return CALL_TEXTS.libraryFailed;
    case 'failed':
    case 'unavailable':
      return CALL_TEXTS.notStarted;
    case 'dailyLimit':
      return SPEAK_WORDING.callsDoneToday(partnerName);
    case 'authRequired':
      return SPEAK_WORDING.callsNotOpenForYou(partnerName);
    case 'serviceBusy':
      return SPEAK_WORDING.partnerBusy(partnerName);
  }
}

/** Whether a call that dropped before connecting was caused by the microphone (`callDroppedLine`). */
export function callDroppedLine(lastError: string): string {
  return MIC_ERROR_LATE_PATTERN.test(lastError) ? CALL_TEXTS.micOff : CALL_TEXTS.notStarted;
}
