import { type ProgressStore, recordStreakDay } from '@coqui/contracts';

export interface TownStreakState {
  readonly needsClearedToday: number;
  readonly newWordsMetToday: number;
  readonly savedWordCompletedToday: boolean;
  readonly hasAnyNeed: boolean;
  readonly lastRealDayUtc: string;
  streakRecordedDayUtc: string | null;
}

// town_engine_state.dart: recordStreakDayIfMet.
export function recordStreakDayIfMet(state: TownStreakState, progress: ProgressStore): void {
  if (state.streakRecordedDayUtc === state.lastRealDayUtc) return;
  const activity =
    state.needsClearedToday >= 1 || state.newWordsMetToday >= 1 || state.savedWordCompletedToday;
  if (!activity || state.hasAnyNeed) return;
  state.streakRecordedDayUtc = state.lastRealDayUtc;
  recordStreakDay(progress);
}
