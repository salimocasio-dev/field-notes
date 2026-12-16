// routes.dart: AppRoute. StageExamRoute carries a check.dart type and is not ported.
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
