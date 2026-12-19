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
import { useRef, useState } from 'react';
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
  const noticeIdRef = useRef(0);
  const [externalNotice, setExternalNotice] = useState<{
    readonly id: number;
    readonly word: string;
  } | null>(null);

  if ((route.type === 'tabRoute' && route.tab === 'words') || route.type === 'addWordRoute') {
    return (
      <>
        <WordsTab
          course={course}
          progress={progress}
          clock={clock}
          clips={clips}
          haptics={haptics}
          nav={nav}
          phoneVoice={phoneVoice}
          wordDictionary={wordDictionary}
          externalNotice={externalNotice}
          {...(stageMax !== undefined ? { stageMax } : {})}
          {...(initialSkill !== undefined ? { initialSkill } : {})}
          {...(imageUrl !== undefined ? { imageUrl } : {})}
        />
        {route.type === 'addWordRoute' && supportsAddedWords(progress) && (
          <AddWordSheet
            course={course}
            progress={progress}
            clock={clock}
            clips={clips}
            haptics={haptics}
            nav={nav}
            phoneVoice={phoneVoice}
            wordDictionary={wordDictionary}
            {...(stageMax !== undefined ? { stageMax } : {})}
            {...(imageUrl !== undefined ? { imageUrl } : {})}
            onAdded={(word) => {
              noticeIdRef.current += 1;
              setExternalNotice({ id: noticeIdRef.current, word });
            }}
          />
        )}
      </>
    );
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
