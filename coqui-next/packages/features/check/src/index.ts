import type { AppRoute, KeyValueStore, TownPack } from '@coqui/contracts';
import type { LoadedStageExam } from '@coqui/content';
import type { ReactElement } from 'react';
import type { PictureResolver } from './components.tsx';
import type { CheckTest } from './models.ts';

export type {
  CheckAnswerKey, CheckItem, CheckOption, CheckPaper, CheckPassage, CheckTask, CheckTaskKind,
  CheckTest, LevelCheckTest, StageExamTest,
} from './models.ts';
export { parseCheckTest } from './models.ts';
export type { PictureResolver } from './components.tsx';

export type StageExamRoute = { readonly type: 'stageExamRoute'; readonly stage: 'a1' };
export type CheckRoute = AppRoute | StageExamRoute;

/** JSON transport shape before check defaults and invariants are applied. */
export interface CheckFormInput {
  readonly id: string;
  readonly languageCode: string;
  readonly kind: string;
  readonly papers: readonly unknown[];
  readonly stage?: string;
}
export interface CheckModuleOptions {
  readonly levelCheck?: CheckTest | CheckFormInput | null;
  readonly stageExam?: CheckTest | CheckFormInput | LoadedStageExam | null;
  readonly levelSoundTestClipId?: string;
  readonly stageSoundTestClipId?: string;
  readonly pictureUrl?: PictureResolver;
  readonly storage?: KeyValueStore;
  readonly townPack?: TownPack;
}
export interface CheckModule {
  readonly id: string;
  readonly chrome: 'full';
  owns(route: CheckRoute): boolean;
  load(): Promise<{ readonly Screen: (props: { readonly route: CheckRoute }) => ReactElement }>;
}

export function createCheckModule(options: CheckModuleOptions = {}): CheckModule {
  return {
    id: 'check',
    chrome: 'full',
    owns: (route) => route.type === 'levelCheckRoute' || route.type === 'stageExamRoute',
    load: async () => {
      const { makeCheckScreen } = await import('./module-screen.tsx');
      return { Screen: makeCheckScreen(options) };
    },
  };
}
