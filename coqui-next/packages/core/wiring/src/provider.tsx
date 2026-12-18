import type { LoadedFamilyHouseQuests, LoadedTownPack } from "@coqui/content";
import { UNAVAILABLE_CALL_SESSION } from "@coqui/contracts";
import type {
  AppInfo,
  AppNavigator,
  BackupFileSaver,
  BookFileStore,
  CallSession,
  ClipPlayer,
  Clock,
  CourseCatalog,
  Entitlements,
  ExternalUrlOpener,
  Haptics,
  ImportFilePicker,
  KeyValueStore,
  Language,
  PhoneVoice,
  ProgressBackup,
  ProgressStore,
  ProgressStoreCollection,
  Rng,
  SpeechListener,
  TownEngine,
  TownStageFactory,
  VideoShelfSource,
  WebPageFetcher,
  WordDictionary,
} from "@coqui/contracts";
import type { AppIntent, CredentialStore, MicCapture, NativeHttpGet } from "@coqui/platform";
import { createContext, useContext, useMemo } from "react";
import type { PropsWithChildren } from "react";
import type { CaptionClient, IsolatedYouTubeWebViewBridge } from "./video-services.ts";

/** Delivers incoming app intents to the feature taking them. */
export interface IntentInbox {
  take(listener: (intent: AppIntent) => void): () => void;
}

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
  readonly progressBackup?: ProgressBackup;
  readonly backupFileSaver?: BackupFileSaver;
  readonly webPageFetcher?: WebPageFetcher;
  readonly progressStores?: ProgressStoreCollection;
  readonly storageSpace?: (name: string) => KeyValueStore;
  readonly nativeHttpGet?: NativeHttpGet;
  readonly credentials?: CredentialStore;
  readonly microphone?: MicCapture;
  readonly townPack?: LoadedTownPack;
  readonly familyHouseQuests?: LoadedFamilyHouseQuests;
  readonly intents?: IntentInbox;
  readonly videoShelf?: VideoShelfSource;
  readonly callSession?: CallSession;
  readonly filePicker?: ImportFilePicker;
  readonly captionClient?: CaptionClient;
  readonly isolatedYouTubeBridge?: IsolatedYouTubeWebViewBridge;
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

function optionalContext<T>(name: string) {
  // An omitted service is undefined. Null marks the absence of a provider.
  const Context = createContext<T | undefined | null>(null);
  Context.displayName = name;

  function useOptional(): T | undefined {
    const service = useContext(Context);
    if (service === null) {
      throw new Error(`use${name} requires a CoquiProvider with ${name}.`);
    }
    return service;
  }

  return [Context, useOptional] as const;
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
const [ProgressBackupContext, useProgressBackup] = optionalContext<ProgressBackup>("ProgressBackup");
const [BackupFileSaverContext, useBackupFileSaver] =
  optionalContext<BackupFileSaver>("BackupFileSaver");
const [WebPageFetcherContext, useWebPageFetcher] = optionalContext<WebPageFetcher>("WebPageFetcher");
const [ProgressStoresContext, useProgressStores] =
  optionalContext<ProgressStoreCollection>("ProgressStores");
const [StorageSpaceContext, useStorageSpaceResolver] =
  optionalContext<(name: string) => KeyValueStore>("StorageSpace");
const [NativeHttpGetContext, useNativeHttpGet] = optionalContext<NativeHttpGet>("NativeHttpGet");
const [CredentialsContext, useCredentials] = optionalContext<CredentialStore>("Credentials");
const [MicrophoneContext, useMicrophone] = optionalContext<MicCapture>("Microphone");
const [TownPackContext, useTownPack] = optionalContext<LoadedTownPack>("TownPack");
const [FamilyHouseQuestsContext, useFamilyHouseQuests] =
  optionalContext<LoadedFamilyHouseQuests>("FamilyHouseQuests");
const [IntentsContext, useIntents] = optionalContext<IntentInbox>("Intents");
const [VideoShelfContext, useOptionalVideoShelf] = optionalContext<VideoShelfSource>("VideoShelf");
const [CallSessionContext, useOptionalCallSession] = optionalContext<CallSession>("CallSession");
const [FilePickerContext, useFilePicker] = optionalContext<ImportFilePicker>("FilePicker");
const [CaptionClientContext, useCaptionClient] = optionalContext<CaptionClient>("CaptionClient");
const [IsolatedYouTubeBridgeContext, useIsolatedYouTubeBridge] =
  optionalContext<IsolatedYouTubeWebViewBridge>("IsolatedYouTubeBridge");

export {
  useAppInfo,
  useAppNavigator,
  useBackupFileSaver,
  useBookFileStore,
  useCaptionClient,
  useClipPlayer,
  useClock,
  useCourseCatalog,
  useCredentials,
  useEntitlements,
  useExternalUrlOpener,
  useFamilyHouseQuests,
  useFilePicker,
  useHaptics,
  useIntents,
  useIsolatedYouTubeBridge,
  useKeyValueStore,
  useLanguage,
  useMicrophone,
  useNativeHttpGet,
  usePhoneVoice,
  useProgressBackup,
  useProgressStore,
  useProgressStores,
  useRng,
  useSpeechListener,
  useTownEngine,
  useTownPack,
  useTownStageFactory,
  useWebPageFetcher,
  useWordDictionary,
};

/** Resolves a named store using the shell's scoped storage function. */
export function useStorageSpace(name: string): KeyValueStore | undefined {
  const storageSpace = useStorageSpaceResolver();
  return useMemo(() => storageSpace?.(name), [storageSpace, name]);
}

export function useVideoShelf(): VideoShelfSource | null {
  return useOptionalVideoShelf() ?? null;
}

export function useCallSession(): CallSession {
  return useOptionalCallSession() ?? UNAVAILABLE_CALL_SESSION;
}

function OptionalServiceProviders({ services, children }: CoquiProviderProps) {
  return (
    <ProgressBackupContext value={services.progressBackup}>
      <BackupFileSaverContext value={services.backupFileSaver}>
        <WebPageFetcherContext value={services.webPageFetcher}>
          <ProgressStoresContext value={services.progressStores}>
            <StorageSpaceContext value={services.storageSpace}>
              <NativeHttpGetContext value={services.nativeHttpGet}>
                <CredentialsContext value={services.credentials}>
                  <MicrophoneContext value={services.microphone}>
                    <TownPackContext value={services.townPack}>
                      <FamilyHouseQuestsContext value={services.familyHouseQuests}>
                        <IntentsContext value={services.intents}>{children}</IntentsContext>
                      </FamilyHouseQuestsContext>
                    </TownPackContext>
                  </MicrophoneContext>
                </CredentialsContext>
              </NativeHttpGetContext>
            </StorageSpaceContext>
          </ProgressStoresContext>
        </WebPageFetcherContext>
      </BackupFileSaverContext>
    </ProgressBackupContext>
  );
}

function MediaServiceProviders({ services, children }: CoquiProviderProps) {
  return (
    <VideoShelfContext value={services.videoShelf}>
      <CallSessionContext value={services.callSession}>
        <FilePickerContext value={services.filePicker}>
          <CaptionClientContext value={services.captionClient}>
            <IsolatedYouTubeBridgeContext value={services.isolatedYouTubeBridge}>
              {children}
            </IsolatedYouTubeBridgeContext>
          </CaptionClientContext>
        </FilePickerContext>
      </CallSessionContext>
    </VideoShelfContext>
  );
}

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
                    <PlatformProviders services={services}>
                      <OptionalServiceProviders services={services}>
                        <MediaServiceProviders services={services}>{children}</MediaServiceProviders>
                      </OptionalServiceProviders>
                    </PlatformProviders>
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
