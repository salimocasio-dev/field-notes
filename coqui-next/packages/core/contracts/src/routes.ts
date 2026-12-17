// routes.dart: AppRoute and AppNavigator.
// StageExamRoute is published on its own, below, not as a member of `AppRoute`: the app's
// exhaustive route handling would stop compiling until it handles the new route (see the
// request to the app). Until then a screen that can open it takes `AppRoute | StageExamRoute`.
import { checkLevelFromStageSlug, type ExamStage } from './check';

/** Where the app can go; `type` is the Dart class name. */
export type AppRoute =
  /** A story, played, or told straight through (`listen`). */
  | { readonly type: 'storyRoute'; readonly id: string; readonly listen: boolean }
  /** Repaso; `practice` when nothing is due. */
  | { readonly type: 'reviewRoute'; readonly practice: boolean }
  | { readonly type: 'levelCheckRoute' }
  | { readonly type: 'bookRoute'; readonly id: string }
  /** A null `callId` opens the place's main call. */
  | { readonly type: 'callRoute'; readonly placeId: string; readonly callId: string | null }
  | { readonly type: 'voiceTestRoute' }
  /** A tab: library, words, map, speak, me. */
  | { readonly type: 'tabRoute'; readonly tab: string }
  | { readonly type: 'languagesRoute' }
  | { readonly type: 'plansRoute' }
  | { readonly type: 'importRoute' }
  | { readonly type: 'addWordRoute' }
  | { readonly type: 'placeRoute'; readonly placeId: string }
  | { readonly type: 'videosRoute' }
  /** A null `playlistId` is a single video. */
  | { readonly type: 'videoRoute'; readonly videoId: string; readonly playlistId: string | null }
  | { readonly type: 'playlistRoute'; readonly playlistId: string };

// routes.dart: AppNavigator
/** Moves between screens. Only the shell implements it. */
export interface AppNavigator {
  go(route: AppRoute): void;
  back(): void;
}

// routes.dart: StageExamRoute
/** The exam that ends a stage; `type` is the Dart class name. */
export interface StageExamRoute {
  readonly type: 'stageExamRoute';
  readonly stage: ExamStage;
}

export function stageExamRoute(stage: ExamStage): StageExamRoute {
  return { type: 'stageExamRoute', stage };
}

/** Whether `route` is a stage exam route naming a real stage. */
export function isStageExamRoute(route: { readonly type: string }): route is StageExamRoute {
  return (
    route.type === 'stageExamRoute' &&
    checkLevelFromStageSlug((route as { readonly stage?: unknown }).stage as string) !== null
  );
}
