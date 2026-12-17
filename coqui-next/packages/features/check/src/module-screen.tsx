import type { ProgressStore } from '@coqui/contracts';
import {
  useAppNavigator, useClipPlayer, useClock, useCourseCatalog, useKeyValueStore,
  useLanguage, useProgressStore, useRng, useSpeechListener, useStorageSpace, useTownPack,
} from '@coqui/wiring';
import { useMemo, useState } from 'react';
import { CheckFrame } from './components.tsx';
import { LevelFlow, StageFlow } from './flows.tsx';
import type { CheckModuleOptions, CheckRoute } from './index.ts';
import { parseCheckTest, type CheckTest } from './models.ts';
import { CheckStore } from './store.ts';
import { copy } from './wording.ts';

function readTest(input: unknown): CheckTest | null {
  try { return parseCheckTest(input); } catch { return null; }
}
const storeIds = new WeakMap<ProgressStore, number>();
let nextStoreId = 0;
function progressIdentity(store: ProgressStore): number {
  const known = storeIds.get(store);
  if (known !== undefined) return known;
  const id = nextStoreId++;
  storeIds.set(store, id);
  return id;
}

export function makeCheckScreen(options: CheckModuleOptions) {
  const level = readTest(options.levelCheck);
  const loaded = options.stageExam != null && 'test' in options.stageExam ? options.stageExam : undefined;
  // Flutter filters out unrecorded papers before exposing an exam. A sitting
  // needs all four, so a missing recording must block entry before any clock starts.
  const exam = loaded !== undefined && loaded.missingRecordedClipIds.length > 0
    ? null : readTest(loaded?.test ?? options.stageExam);
  const examSound = options.stageSoundTestClipId ?? loaded?.soundTestClipId ?? undefined;
  const picture = options.pictureUrl ?? (() => null);

  return function CheckScreen({ route }: { readonly route: CheckRoute }) {
    const language = useLanguage();
    const progress = useProgressStore();
    const course = useCourseCatalog();
    const keyValue = useKeyValueStore();
    // CoquiStorage adds 'coqui.' and the trailing dot. Keep the shared Flutter
    // space so restored stage_exam_session_<testId> records remain visible.
    const checkStorage = useStorageSpace('feature_check');
    const townPack = useTownPack();
    const scoped = options.storage ?? checkStorage;
    const navigator = useAppNavigator();
    const clock = useClock();
    const rng = useRng();
    const clipPlayer = useClipPlayer();
    const speechListener = useSpeechListener();
    const [storageError, setStorageError] = useState(false);
    const store = useMemo(() => new CheckStore(progress, scoped ?? keyValue, language.code,
      scoped === undefined ? `feature_check_${language.code}_` : '', () => { setStorageError(true); }),
    [progress, keyValue, scoped, language.code]);
    const services = { language, course, clock, rng, store, town: options.townPack ?? townPack };
    const audio = { clipPlayer, speechListener };
    const common = { services, audio, navigator, picture, storageError };
    const isExam = route.type === 'stageExamRoute';
    if (isExam && exam?.kind === 'stageExam' && exam.stage === route.stage && exam.languageCode === language.code &&
        (examSound?.trim() || !exam.papers.some((paper) => paper.requiresAudioCheck))) {
      return <StageFlow key={`${exam.id}-${String(progressIdentity(progress))}`} {...common} test={exam}
        soundClip={examSound} />;
    }
    if (route.type === 'levelCheckRoute' && level?.kind === 'levelCheck' && level.languageCode === language.code) {
      return <LevelFlow key={`${level.id}-${String(progressIdentity(progress))}`} {...common} test={level} soundClip={options.levelSoundTestClipId} />;
    }
    return <CheckFrame title={isExam ? copy.exam : copy.level} back={() => { navigator.back(); }}><p>{copy.unavailable}</p></CheckFrame>;
  };
}
