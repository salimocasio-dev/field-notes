export interface StartedCall {
  readonly callerId: string;
  readonly appId: string;
  readonly language: string;
  readonly placeId: string;
  readonly callId: string;
  readonly job: string;
  readonly opening: string;
  readonly wordsOpen: readonly string[];
  readonly wordsHeard: readonly string[];
  readonly maxDurationSeconds: number;
}
