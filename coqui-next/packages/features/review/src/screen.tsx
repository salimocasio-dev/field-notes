import { Mulberry32, supportsAddedWords, type AppRoute } from '@coqui/contracts';
import {
  useAppNavigator, useClipPlayer, useClock, useCourseCatalog, useHaptics, useKeyValueStore, useLanguage,
  usePhoneVoice, useProgressStore, useRng, useSpeechListener,
} from '@coqui/wiring';
import { useMemo } from 'react';
import { reviewContent } from './data';
import { ReviewScreen } from './review-screen';

/** The shell registers this lazy screen for reviewRoute in the app integration lane. */
export function Screen({ route }: { readonly route: AppRoute }) {
  const catalog = useCourseCatalog();
  const progress = useProgressStore();
  const language = useLanguage();
  const navigator = useAppNavigator();
  const clock = useClock();
  const rng = useRng();
  const audio = useClipPlayer();
  const speech = useSpeechListener();
  const phoneVoice = usePhoneVoice();
  const haptics = useHaptics();
  const storage = useKeyValueStore();
  const content = useMemo(() => reviewContent(catalog), [catalog]);
  const services = useMemo(() => content ? {
    ...content, progress, language, clock, rng: new Mulberry32(Math.floor(rng.next() * 0x100000000)),
    audio, speech, phoneVoice, haptics, storage,
  } : null, [content, progress, language, clock, rng, audio, speech, phoneVoice, haptics, storage]);
  if (route.type !== 'reviewRoute') return null;
  return (
    <ReviewScreen services={services}
      onClose={() => { navigator.back(); }}
      onDone={() => { navigator.go({ type: 'tabRoute', tab: 'words' }); }}
      {...(supportsAddedWords(progress) ? { onAddWord: () => { navigator.go({ type: 'addWordRoute' }); } } : {})} />
  );
}
