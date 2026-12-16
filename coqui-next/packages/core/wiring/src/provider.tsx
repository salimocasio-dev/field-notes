import type {
  AppInfo,
  AppNavigator,
  BookFileStore,
  ClipPlayer,
  Clock,
  CourseCatalog,
  Entitlements,
  ExternalUrlOpener,
  Haptics,
  KeyValueStore,
  Language,
  PhoneVoice,
  ProgressStore,
  Rng,
  SpeechListener,
  TownEngine,
  TownStageFactory,
  WordDictionary,
} from "@coqui/contracts";
import { createContext, useContext } from "react";
import type { PropsWithChildren } from "react";

export interface CoquiServices {
  readonly courseCatalog: CourseCatalog;
  readonly language: Language;
  readonly appNavigator: AppNavigator;
  readonly entitlements: Entitlements;
  readonly wordDictionary: WordDictionary;
  readonly progressStore: ProgressStore;
  readonly townEngine: TownEngine;
  readonly keyValueStore: KeyValueStore;
  readonly clock: Clock;
  readonly rng: Rng;
  readonly haptics: Haptics;
  readonly appInfo: AppInfo;
  readonly clipPlayer: ClipPlayer;
  readonly speechListener: SpeechListener;
  readonly phoneVoice: PhoneVoice;
  readonly externalUrlOpener: ExternalUrlOpener;
  readonly bookFileStore: BookFileStore;
  readonly townStageFactory: TownStageFactory<HTMLElement>;
}

export type CoquiProviderProps = PropsWithChildren<{ readonly services: CoquiServices }>;

function requiredContext<T>(name: string) {
  const Context = createContext<T | undefined>(undefined);
  Context.displayName = name;

  function useRequired(): T {
    const service = useContext(Context);
    if (service === undefined) {
      throw new Error(`use${name} requires a CoquiProvider with ${name}.`);
    }
    return service;
  }

  return [Context, useRequired] as const;
}

const [CourseContext, useCourseCatalog] = requiredContext<CourseCatalog>("CourseCatalog");
const [LanguageContext, useLanguage] = requiredContext<Language>("Language");
const [NavigatorContext, useAppNavigator] = requiredContext<AppNavigator>("AppNavigator");
const [EntitlementsContext, useEntitlements] = requiredContext<Entitlements>("Entitlements");
const [DictionaryContext, useWordDictionary] = requiredContext<WordDictionary>("WordDictionary");
const [ProgressContext, useProgressStore] = requiredContext<ProgressStore>("ProgressStore");
const [WorldContext, useTownEngine] = requiredContext<TownEngine>("TownEngine");
const [KeyValueContext, useKeyValueStore] = requiredContext<KeyValueStore>("KeyValueStore");
const [ClockContext, useClock] = requiredContext<Clock>("Clock");
const [RngContext, useRng] = requiredContext<Rng>("Rng");
const [HapticsContext, useHaptics] = requiredContext<Haptics>("Haptics");
const [AppInfoContext, useAppInfo] = requiredContext<AppInfo>("AppInfo");
const [ClipPlayerContext, useClipPlayer] = requiredContext<ClipPlayer>("ClipPlayer");
const [SpeechContext, useSpeechListener] = requiredContext<SpeechListener>("SpeechListener");
const [PhoneVoiceContext, usePhoneVoice] = requiredContext<PhoneVoice>("PhoneVoice");
const [ExternalUrlContext, useExternalUrlOpener] =
  requiredContext<ExternalUrlOpener>("ExternalUrlOpener");
const [BookFileContext, useBookFileStore] = requiredContext<BookFileStore>("BookFileStore");
const [StageFactoryContext, useTownStageFactory] =
  requiredContext<TownStageFactory<HTMLElement>>("TownStageFactory");

export {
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
};

function PlatformProviders({ services, children }: CoquiProviderProps) {
  return (
    <KeyValueContext value={services.keyValueStore}>
      <ClockContext value={services.clock}>
        <RngContext value={services.rng}>
          <HapticsContext value={services.haptics}>
            <AppInfoContext value={services.appInfo}>
              <ClipPlayerContext value={services.clipPlayer}>
                <SpeechContext value={services.speechListener}>
                  <PhoneVoiceContext value={services.phoneVoice}>
                    <ExternalUrlContext value={services.externalUrlOpener}>
                      <BookFileContext value={services.bookFileStore}>
                        {children}
                      </BookFileContext>
                    </ExternalUrlContext>
                  </PhoneVoiceContext>
                </SpeechContext>
              </ClipPlayerContext>
            </AppInfoContext>
          </HapticsContext>
        </RngContext>
      </ClockContext>
    </KeyValueContext>
  );
}

/** Makes caller-owned services available independently by identity. */
export function CoquiProvider({ services, children }: CoquiProviderProps) {
  return (
    <CourseContext value={services.courseCatalog}>
      <LanguageContext value={services.language}>
        <NavigatorContext value={services.appNavigator}>
          <EntitlementsContext value={services.entitlements}>
            <DictionaryContext value={services.wordDictionary}>
              <ProgressContext value={services.progressStore}>
                <WorldContext value={services.townEngine}>
                  <StageFactoryContext value={services.townStageFactory}>
                    <PlatformProviders services={services}>{children}</PlatformProviders>
                  </StageFactoryContext>
                </WorldContext>
              </ProgressContext>
            </DictionaryContext>
          </EntitlementsContext>
        </NavigatorContext>
      </LanguageContext>
    </CourseContext>
  );
}
