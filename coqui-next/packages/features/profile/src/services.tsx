import type { Language } from "@coqui/contracts";
import type { CourseLanguage } from "@coqui/ui";
import type { CoquiServices } from "@coqui/wiring";
import {
  useAppInfo,
  useAppNavigator,
  useBookFileStore,
  useClipPlayer,
  useClock,
  useCourseCatalog,
  useEntitlements,
  useExternalUrlOpener,
  useHaptics,
  useKeyValueStore,
  useLanguage,
  usePhoneVoice,
  useProgressStore,
  useRng,
  useSpeechListener,
  useTownEngine,
  useTownStageFactory,
  useWordDictionary,
} from "@coqui/wiring";

/** Reads all `CoquiServices` from the enclosing `CoquiProvider`. */
export function useWiringServices(): CoquiServices {
  const courseCatalog = useCourseCatalog();
  const language = useLanguage();
  const appNavigator = useAppNavigator();
  const entitlements = useEntitlements();
  const wordDictionary = useWordDictionary();
  const progressStore = useProgressStore();
  const townEngine = useTownEngine();
  const keyValueStore = useKeyValueStore();
  const clock = useClock();
  const rng = useRng();
  const haptics = useHaptics();
  const appInfo = useAppInfo();
  const clipPlayer = useClipPlayer();
  const speechListener = useSpeechListener();
  const phoneVoice = usePhoneVoice();
  const externalUrlOpener = useExternalUrlOpener();
  const bookFileStore = useBookFileStore();
  const townStageFactory = useTownStageFactory();

  return {
    courseCatalog,
    language,
    appNavigator,
    entitlements,
    wordDictionary,
    progressStore,
    townEngine,
    keyValueStore,
    clock,
    rng,
    haptics,
    appInfo,
    clipPlayer,
    speechListener,
    phoneVoice,
    externalUrlOpener,
    bookFileStore,
    townStageFactory,
  };
}

/** Adapts `@coqui/contracts` `Language` to `@coqui/ui` `CourseLanguage`. */
export function toCourseLanguage(language: Language): CourseLanguage {
  return {
    lang: language.code,
    dir: language.direction,
    script: language.script,
  };
}
