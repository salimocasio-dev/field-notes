import type { WordsSkill } from './words-view.ts';

export const WORDS_MOTION = {
  chartArrivalDelayMs: 120,
  reviewActionDelayMs: 60,
  noticeHoldMs: 4500,
  midnightMarginMs: 1000,
  skillListDistancePx: 16,
} as const;

export type SkillFollowSide = 'start' | 'end';

const SKILL_ORDER: Readonly<Record<WordsSkill, number>> = {
  listening: 0,
  speaking: 1,
  reading: 2,
};

export function skillFollowSide(from: WordsSkill, to: WordsSkill): SkillFollowSide {
  return SKILL_ORDER[to] >= SKILL_ORDER[from] ? 'end' : 'start';
}
