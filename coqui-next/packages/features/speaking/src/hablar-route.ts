import {
  callDone,
  callsFor,
  courseLanguage,
  SPANISH,
  type CallBrief,
  type CourseCatalog,
  type Place,
  type ProgressStore,
} from '@coqui/contracts';
import type { CallRoute } from './call-plan.ts';
import { dartTrim } from './call-text.ts';

/** Whether `brief` has an authored opening prompt and is ready to start live. */
export function isCallBriefLive(brief: CallBrief): boolean {
  return dartTrim(brief.opening) !== '';
}

/**
 * Resolves the live `CallBrief` for `placeId` and optional `callId` (`resolveCallBrief`).
 * Returns `null` when missing or when `opening` is empty.
 */
export function resolveCallBrief(
  course: CourseCatalog,
  placeId: string,
  callId: string | null = null,
): CallBrief | null {
  let brief: CallBrief | null = null;
  if (callId === null) {
    brief = course.callFor(placeId);
  } else {
    for (const candidate of callsFor(course, placeId)) {
      if (candidate.id === callId) {
        brief = candidate;
        break;
      }
    }
  }
  if (brief === null || !isCallBriefLive(brief)) return null;
  return brief;
}

/** Loads deduplicated focus words for `place` from its stories (`loadPlaceCallWords`). */
export async function loadPlaceCallWords(
  course: CourseCatalog,
  place: Place,
): Promise<{ readonly words: readonly string[]; readonly readFailed: boolean }> {
  let failedReads = 0;
  const stories = await Promise.all(
    place.stories.map((id) =>
      course.story(id).catch(() => {
        failedReads += 1;
        return null;
      }),
    ),
  );

  const words: string[] = [];
  const seen = new Set<string>();
  for (const story of stories) {
    if (story === null) continue;
    const storyPlace = story['place'];
    if (storyPlace !== undefined && storyPlace !== null && storyPlace !== '' && storyPlace !== place.name) {
      continue;
    }
    const focusWords = story['focus_words'];
    if (!Array.isArray(focusWords)) continue;
    for (const word of focusWords) {
      if (typeof word === 'string' && !seen.has(word)) {
        seen.add(word);
        words.push(word);
      }
    }
  }
  return { words, readFailed: failedReads > 0 };
}

export interface NextConversationOptions {
  readonly shortCallsEnabled?: boolean;
  readonly completed?: ReadonlySet<string>;
}

/**
 * Picks the next conversation route (`hablar_route.dart`: `nextConversation`).
 * Prefers the two beginner house tasks when `shortCallsEnabled` is true.
 */
export function nextConversation(
  course: CourseCatalog,
  progress: ProgressStore,
  options: NextConversationOptions = {},
): CallRoute | null {
  const shortCallsEnabled = options.shortCallsEnabled ?? false;
  const completed = options.completed ?? new Set<string>();
  const done = (brief: CallBrief): boolean =>
    completed.has(brief.id) || callDone(progress, brief.id);
  const toRoute = (brief: CallBrief): CallRoute => ({
    type: 'callRoute',
    placeId: brief.placeId,
    callId: brief.isMain ? null : brief.id,
  });

  const language = courseLanguage(course);
  let fallback: CallRoute | null = null;

  for (const place of course.places) {
    const live = callsFor(course, place.id).filter(isCallBriefLive);
    const main = resolveCallBrief(course, place.id);
    const short = shortCallsEnabled ? live.filter((brief) => !brief.isMain) : [];

    if (place.id === 'casa' && language.code === SPANISH.code) {
      const beginner: CallBrief[] = [];
      for (const id of ['casa_saludo', 'casa_agua']) {
        for (const brief of short) {
          if (brief.id === id) beginner.push(brief);
        }
      }
      for (const brief of beginner) {
        if (!done(brief)) return toRoute(brief);
      }
      if (main !== null) return toRoute(main);
      const firstBeginner = beginner[0];
      if (firstBeginner !== undefined) return toRoute(firstBeginner);
    }

    if (fallback === null) {
      const firstShort = short[0];
      fallback = firstShort !== undefined ? toRoute(firstShort) : main === null ? null : toRoute(main);
    }
  }

  return fallback;
}
