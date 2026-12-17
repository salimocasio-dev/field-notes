import { supportsAddedWords, type AppRoute } from '@coqui/contracts';
import {
  useAppNavigator,
  useClipPlayer,
  useClock,
  useCourseCatalog,
  useHaptics,
  usePhoneVoice,
  useProgressStore,
  useWordDictionary,
} from '@coqui/wiring';
import { AddWordSheet } from './add-box.tsx';
import type { WordImageUrl } from './word-parts.tsx';
import { WordsTab } from './words-tab.tsx';
import type { WordsSkill } from './words-view.ts';

export interface WordsScreenProps {
  readonly route: AppRoute;
  readonly stageMax?: number;
  readonly initialSkill?: WordsSkill;
  readonly imageUrl?: WordImageUrl;
}

export function WordsScreen({ route, stageMax, initialSkill, imageUrl }: WordsScreenProps) {
  const course = useCourseCatalog();
  const progress = useProgressStore();
  const wordDictionary = useWordDictionary();
  const clock = useClock();
  const haptics = useHaptics();
  const clips = useClipPlayer();
  const phoneVoice = usePhoneVoice();
  const nav = useAppNavigator();

  if (route.type === 'tabRoute' && route.tab === 'words') {
    return (
      <WordsTab
        course={course}
        progress={progress}
        clock={clock}
        clips={clips}
        haptics={haptics}
        nav={nav}
        phoneVoice={phoneVoice}
        wordDictionary={wordDictionary}
        {...(stageMax !== undefined ? { stageMax } : {})}
        {...(initialSkill !== undefined ? { initialSkill } : {})}
        {...(imageUrl !== undefined ? { imageUrl } : {})}
      />
    );
  }

  if (route.type === 'addWordRoute') {
    return supportsAddedWords(progress) ? (
      <AddWordSheet
        course={course}
        progress={progress}
        clock={clock}
        clips={clips}
        haptics={haptics}
        nav={nav}
        phoneVoice={phoneVoice}
        wordDictionary={wordDictionary}
        {...(imageUrl !== undefined ? { imageUrl } : {})}
      />
    ) : null;
  }

  return null;
}

export const wordsModule = {
  id: 'words',
  owns(route: AppRoute): boolean {
    return (route.type === 'tabRoute' && route.tab === 'words') || route.type === 'addWordRoute';
  },
  load() {
    return Promise.resolve({ Screen: WordsScreen });
  },
} as const;
