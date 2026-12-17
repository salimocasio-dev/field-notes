import {
  INSTALL_HINT_SHOWN_KEY,
  type LocalDayKey,
} from "@coqui/contracts";
import {
  CourseText,
  NocheIcon,
  NocheIconButton,
  NocheOutlineButton,
  NochePill,
  NocheScreen,
  typeClass,
} from "@coqui/ui";
import type { CoquiServices } from "@coqui/wiring";
import { useEffect, useRef, useState } from "react";
import { AboutSheet } from "../about/AboutSheet.tsx";
import { MoveProgressSheet } from "../backup/MoveProgressSheet.tsx";
import { StartOverSheet } from "../backup/StartOverSheet.tsx";
import { OfflinePacksSheet } from "../packs/OfflinePacksSheet.tsx";
import { toCourseLanguage, useWiringServices } from "../services.tsx";
import type { ProfileExtras, ProfileServicesProps } from "../types.ts";
import { WelcomeSheet } from "../welcome/WelcomeSheet.tsx";
import { jsTruthy } from "./checks-inspect.ts";
import {
  aboutRow,
  installHint,
  installHintDismissLabel,
  languageChipAriaLabel,
  meAllLanguages,
  meBuildLabel,
  meHowCoquiWorks,
  meListening,
  meMinutesStudied,
  mePlaceProgressLabel,
  meReading,
  meReadingNote,
  meReadingOpenNote,
  meSkillGoodLabel,
  meSkillGoodSemanticLabel,
  meSpeaking,
  meTitle,
  minutePillLabel,
  offlinePacksTitle,
  startOverTitle,
  backupMoveTitle,
  yoLevelCheck,
  yoMinutesADay,
  yoPlanSized,
  yoSpeakInStories,
  yoSpeakInStoriesHelp,
  yoSpeechNote,
  yoSpeechUnavailable,
  yoStart,
} from "../wording.ts";
import { buildMeViewData, MINUTE_PILLS } from "./me-data.ts";
import { StudyBarChart } from "./StudyBarChart.tsx";

const INSTALL_HINT_SPACE = "yo";
const INSTALL_HINT_SPACE_KEY = "installHintShown";

export interface YoScreenProps extends ProfileServicesProps {
  readonly howItWorksStep?: number;
  readonly aboutOpen?: boolean;
  readonly minutesOn?: (dayKey: LocalDayKey) => number;
  readonly stageMax?: number;
  readonly level?: string;
  readonly utcOffsetMinutes?: number;
}

function SkillProgressRow({
  label,
  good,
  total,
  fraction,
  testId,
}: {
  readonly label: string;
  readonly good: number;
  readonly total: number;
  readonly fraction: number;
  readonly testId: string;
}) {
  const percent = Math.round(fraction * 100);
  return (
    <div className="profile-skill-row" data-testid={testId}>
      <span className={`${typeClass("button")} profile-text`}>{label}</span>
      <div
        className="profile-progress-track"
        role="progressbar"
        aria-valuemin={0}
        aria-valuemax={100}
        aria-valuenow={percent}
        aria-label={meSkillGoodSemanticLabel(good, total)}
      >
        <div className="profile-progress-fill" style={{ inlineSize: `${String(percent)}%` }} />
      </div>
      <span className={`${typeClass("button")} profile-text`} dir="ltr">
        {meSkillGoodLabel(good, total)}
      </span>
    </div>
  );
}

function YoScreenView({
  services,
  extras,
  howItWorksStep,
  aboutOpen = false,
  minutesOn,
  stageMax,
  level,
  utcOffsetMinutes,
}: {
  readonly services: CoquiServices;
  readonly extras?: ProfileExtras | undefined;
  readonly howItWorksStep?: number | undefined;
  readonly aboutOpen?: boolean | undefined;
  readonly minutesOn?: ((dayKey: LocalDayKey) => number) | undefined;
  readonly stageMax?: number | undefined;
  readonly level?: string | undefined;
  readonly utcOffsetMinutes?: number | undefined;
}) {
  const [, setVersion] = useState(0);
  const [speechAvailable, setSpeechAvailable] = useState<boolean | null>(null);
  const [showSpeechNote, setShowSpeechNote] = useState(false);
  const [showInstallHint, setShowInstallHint] = useState(false);
  const [howOpen, setHowOpen] = useState(howItWorksStep !== undefined);
  const [howStep, setHowStep] = useState(howItWorksStep ?? 0);
  const [aboutSheetOpen, setAboutSheetOpen] = useState(aboutOpen);
  const [moveSheetOpen, setMoveSheetOpen] = useState(false);
  const [startOverSheetOpen, setStartOverSheetOpen] = useState(false);
  const [packsSheetOpen, setPacksSheetOpen] = useState(false);

  const speechCheckSeq = useRef(0);
  const notaPageDay = useRef<string | null>(null);
  const installHintChecked = useRef(false);

  useEffect(() => {
    const bump = (): void => {
      setVersion((v) => v + 1);
    };
    const unsubs: (() => void)[] = [
      services.progressStore.changes.subscribe(bump),
      services.townEngine.changes.subscribe(bump),
    ];
    if (extras?.progressStores !== undefined) {
      unsubs.push(extras.progressStores.changes.subscribe(bump));
    }
    if (extras?.offlinePacks?.changes !== undefined) {
      unsubs.push(extras.offlinePacks.changes.subscribe(bump));
    }
    return () => {
      for (const unsub of unsubs) unsub();
    };
  }, [
    services.progressStore,
    services.townEngine,
    extras?.progressStores,
    extras?.offlinePacks,
  ]);

  useEffect(() => {
    if (installHintChecked.current) return;
    installHintChecked.current = true;
    const info = services.appInfo;
    if (!(info.isWeb && info.isIos && !info.installed)) return;
    const space = extras?.storageSpace?.(INSTALL_HINT_SPACE);
    const store = space ?? services.keyValueStore;
    const key = space !== undefined ? INSTALL_HINT_SPACE_KEY : INSTALL_HINT_SHOWN_KEY;
    if (store.read(key) !== null) return;
    setShowInstallHint(true);
    void store.write(key, "1").catch(() => undefined);
  }, [services.appInfo, services.keyValueStore, extras]);

  useEffect(() => {
    let active = true;

    const checkSpeech = async (): Promise<void> => {
      const seq = speechCheckSeq.current + 1;
      speechCheckSeq.current = seq;
      let available: boolean;
      try {
        available = await services.speechListener.available();
      } catch {
        available = false;
      }
      if (!active || seq !== speechCheckSeq.current) return;

      let showNote = false;
      if (!available) {
        const todayUtc = new Date(services.clock.nowMs()).toISOString().slice(0, 10);
        if (notaPageDay.current !== todayUtc) {
          if (services.progressStore.setting("notaHabla") !== todayUtc) {
            services.progressStore.setSetting("notaHabla", todayUtc);
            notaPageDay.current = todayUtc;
            showNote = true;
          }
        } else {
          showNote = true;
        }
      }

      setSpeechAvailable(available);
      setShowSpeechNote(showNote);
    };

    void checkSpeech();
    const unsub = services.progressStore.changes.subscribe(() => {
      void checkSpeech();
    });

    return () => {
      active = false;
      unsub();
    };
  }, [services.speechListener, services.progressStore, services.clock]);

  const data = buildMeViewData({
    progress: services.progressStore,
    course: services.courseCatalog,
    language: services.language,
    nowMs: services.clock.nowMs(),
    progressStores: extras?.progressStores,
    townPack: extras?.townPack,
    townEngine: services.townEngine,
    minutesOn,
    stageMax,
    level,
    utcOffsetMinutes,
  });

  const canSpeak = speechAvailable === true;
  const speakEnabled = canSpeak && services.progressStore.setting("habla") !== 0;
  const hasBackup = extras?.progressBackup !== undefined;
  const currentPlace = data.currentPlace;

  return (
    <NocheScreen>
      <div className="profile-page" data-testid="yo-screen">
        <header className="profile-header">
          <h1 className={`${typeClass("pageTitle")} profile-header__title`}>{meTitle}</h1>
          <NochePill
            label={meHowCoquiWorks}
            onPress={() => {
              services.haptics.tick();
              setHowStep(0);
              setHowOpen(true);
            }}
          />
        </header>

        <div className="profile-section profile-stack">
          {showInstallHint && (
            <div className="profile-card profile-card--install-hint" data-testid="install-hint">
              <p className={`${typeClass("body")} profile-card__grow`}>{installHint}</p>
              <NocheIconButton
                icon="close"
                iconSize={20}
                label={installHintDismissLabel}
                onPress={() => {
                  setShowInstallHint(false);
                }}
              />
            </div>
          )}

          <section className="profile-card" data-testid="me-stats-card">
            <div className="profile-stats-top">
              <div className="profile-stats-figure" dir="ltr">
                <span className={`${typeClass("statNumber")} profile-stats-number`} data-testid="me-total-minutes">
                  {data.totalMinutes}
                </span>
                <div className="profile-stats-caption">
                  <span className={`${typeClass("button")} profile-text`}>{meMinutesStudied}</span>
                  <span className={`${typeClass("body")} profile-muted`}>{meAllLanguages}</span>
                </div>
              </div>

              {data.streak > 0 && (
                <div className="profile-streak" data-testid="me-streak" dir="ltr">
                  <NocheIcon icon="flame" size={18} />
                  <span className={typeClass("rowTitle")}>{data.streakLabel}</span>
                </div>
              )}
            </div>

            <StudyBarChart
              items={data.weekBars}
              goal={data.goalMinutes}
              semanticLabel={data.weekChartSemanticLabel}
            />
          </section>

          <section className="profile-card" data-testid="me-language-card">
            <div className="profile-language-header">
              <button
                type="button"
                className="profile-language-chip"
                data-testid="me-language-chip"
                aria-label={languageChipAriaLabel(data.language.englishName)}
                onClick={() => {
                  services.haptics.tick();
                  services.appNavigator.go({ type: "languagesRoute" });
                }}
              >
                <span className={typeClass("rowTitle")}>{data.language.englishName}</span>
                <NocheIcon icon="chevronDown" size={16} />
              </button>

              {currentPlace !== null && (
                <div className="profile-place-summary">
                  <span
                    className={`${typeClass("rowTitle")} profile-text`}
                    dir="ltr"
                    data-testid="me-place-progress"
                  >
                    {mePlaceProgressLabel({
                      level: data.level,
                      placeNumber: currentPlace.n,
                      placeTotal: data.placeTotal,
                    })}
                  </span>
                  <CourseText
                    course={toCourseLanguage(data.language)}
                    type="body"
                    className="profile-muted"
                  >
                    {currentPlace.name}
                  </CourseText>
                </div>
              )}
            </div>

            {data.placeDashes.length > 0 && (
              <div
                className={
                  data.placeDashes.length > 10
                    ? "profile-dashes profile-dashes--dense"
                    : "profile-dashes"
                }
                role="img"
                aria-label={data.placeDashesSemanticLabel}
                data-testid="me-place-dashes"
              >
                {data.placeDashes.map((state, index) => (
                  <span
                    key={index}
                    className={
                      state === "current"
                        ? "profile-dash profile-dash--current"
                        : state === "done"
                          ? "profile-dash profile-dash--done"
                          : "profile-dash"
                    }
                    data-dash-state={state}
                  />
                ))}
              </div>
            )}

            <div className="profile-skills">
              <SkillProgressRow
                label={meListening}
                good={data.listeningGood}
                total={data.totalWords}
                fraction={data.listeningFraction}
                testId="me-skill-listening"
              />
              <SkillProgressRow
                label={meSpeaking}
                good={data.speakingGood}
                total={data.totalWords}
                fraction={data.speakingFraction}
                testId="me-skill-speaking"
              />
              <div className="profile-reading-row" data-testid="me-skill-reading">
                <span className={`${typeClass("button")} profile-text`}>{meReading}</span>
                <span className={`${typeClass("body")} profile-muted`}>
                  {data.tracksReading ? meReadingOpenNote : meReadingNote}
                </span>
              </div>
            </div>
          </section>

          <section className="profile-stack profile-stack--compact">
            <h2 className={`${typeClass("label")} profile-section-label`}>{yoMinutesADay}</h2>
            <div
              className="profile-segmented"
              role="radiogroup"
              aria-label={yoMinutesADay}
              data-testid="yo-minutes-segmented"
            >
              {MINUTE_PILLS.map((minutes) => {
                const selected = data.selectedMinutePill === minutes;
                return (
                  <button
                    key={minutes}
                    type="button"
                    role="radio"
                    aria-checked={selected}
                    className={`${typeClass(selected ? "buttonStrong" : "button")} profile-segmented__option`}
                    onClick={() => {
                      services.progressStore.setSetting("min", minutes);
                      services.haptics.tick();
                    }}
                  >
                    {minutePillLabel(minutes)}
                  </button>
                );
              })}
            </div>
            <p className={`${typeClass("bodySmall")} profile-muted`} data-testid="yo-minutes-help">
              {yoPlanSized}
            </p>
          </section>

          <section className="profile-card profile-card--compact">
            <div className="profile-switch-row">
              <div className="profile-stack profile-stack--compact">
                <span className={`${typeClass("rowTitle")} profile-text`}>
                  {yoSpeakInStories}
                </span>
                <span className={`${typeClass("bodySmall")} profile-muted`}>
                  {speechAvailable === false && !showSpeechNote
                    ? yoSpeechUnavailable
                    : yoSpeakInStoriesHelp}
                </span>
              </div>
              <button
                type="button"
                role="switch"
                aria-checked={speakEnabled}
                aria-label={yoSpeakInStories}
                disabled={!canSpeak}
                data-testid="yo-habla"
                className="profile-switch-button"
                onClick={() => {
                  services.progressStore.setSetting("habla", speakEnabled ? 0 : 1);
                  services.haptics.tick();
                }}
              >
                <span className="profile-switch-thumb" aria-hidden="true" />
              </button>
            </div>

            {showSpeechNote && (
              <p className={`${typeClass("bodySmall")} profile-muted`} data-testid="yo-speech-note">
                {yoSpeechNote}
              </p>
            )}

            <div className="profile-settings-divider">
              <div className="profile-stack profile-stack--compact">
                <span className={`${typeClass("rowTitle")} profile-text`}>{yoLevelCheck}</span>
                <span className={`${typeClass("bodySmall")} profile-muted`}>
                  {data.levelCheckHelp}
                </span>
              </div>
              <NocheOutlineButton
                label={yoStart}
                expand={false}
                onPress={() => {
                  services.haptics.tick();
                  services.appNavigator.go({ type: "levelCheckRoute" });
                }}
              />
            </div>
          </section>

          {hasBackup && (
            <>
              <button
                type="button"
                className="profile-action-row"
                data-testid="yo-move-progress-row"
                onClick={() => {
                  services.haptics.tick();
                  setMoveSheetOpen(true);
                }}
              >
                <span className={typeClass("rowTitle")}>{backupMoveTitle}</span>
                <span className={`${typeClass("rowTitle")} profile-chevron`} aria-hidden="true">
                  ›
                </span>
              </button>

              <button
                type="button"
                className="profile-action-row"
                data-testid="yo-start-over-row"
                onClick={() => {
                  services.haptics.tick();
                  setStartOverSheetOpen(true);
                }}
              >
                <span className={typeClass("rowTitle")}>{startOverTitle}</span>
                <span className={`${typeClass("rowTitle")} profile-chevron`} aria-hidden="true">
                  ›
                </span>
              </button>
            </>
          )}

          <button
            type="button"
            className="profile-action-row"
            data-testid="yo-offline-packs-row"
            onClick={() => {
              services.haptics.tick();
              setPacksSheetOpen(true);
            }}
          >
            <span className={typeClass("rowTitle")}>{offlinePacksTitle}</span>
            <span className={`${typeClass("rowTitle")} profile-chevron`} aria-hidden="true">
              ›
            </span>
          </button>

          <button
            type="button"
            className="profile-action-row"
            data-testid="about-row"
            onClick={() => {
              services.haptics.tick();
              setAboutSheetOpen(true);
            }}
          >
            <span className={typeClass("rowTitle")}>{aboutRow}</span>
            <span className={`${typeClass("rowTitle")} profile-chevron`} aria-hidden="true">
              ›
            </span>
          </button>

          <p className={`${typeClass("tabLabel")} profile-footer-build`} dir="ltr" data-testid="build-number">
            {meBuildLabel(services.appInfo.build)}
          </p>
        </div>

        <WelcomeSheet
          open={howOpen}
          services={services}
          step={howStep}
          onStepChange={setHowStep}
          dismissible={jsTruthy(services.progressStore.setting("bienvenida"))}
          onClose={() => {
            setHowOpen(false);
          }}
        />

        <MoveProgressSheet
          open={moveSheetOpen}
          services={services}
          extras={extras}
          onClose={() => {
            setMoveSheetOpen(false);
          }}
        />

        <StartOverSheet
          open={startOverSheetOpen}
          services={services}
          extras={extras}
          onClose={() => {
            setStartOverSheetOpen(false);
          }}
        />

        <OfflinePacksSheet
          open={packsSheetOpen}
          services={services}
          manager={extras?.offlinePacks}
          onClose={() => {
            setPacksSheetOpen(false);
          }}
        />

        <AboutSheet
          open={aboutSheetOpen}
          services={services}
          extras={extras}
          onClose={() => {
            setAboutSheetOpen(false);
          }}
        />
      </div>
    </NocheScreen>
  );
}

function YoScreenFromWiring(props: Omit<YoScreenProps, "services">) {
  const services = useWiringServices();
  return <YoScreenView {...props} services={services} />;
}

/**
 * The Noche Me tab: header ("Me" + "How Coquí works"), stats card with 7-day
 * minutes bar chart, language card with place dashes and skill bars, "Minutes a day"
 * control, settings ("Speak in stories", "Level check"), backup/erase, offline packs,
 * About/Licenses/Dictionary export, and build footer.
 */
export function YoScreen({ services, ...rest }: YoScreenProps) {
  if (services !== undefined) {
    return <YoScreenView {...rest} services={services} />;
  }
  return <YoScreenFromWiring {...rest} />;
}
