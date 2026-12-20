import type { ProgressStore } from "@coqui/contracts";
import {
  NocheIcon,
  NocheNextButton,
  NocheOutlineButton,
  NochePill,
  NocheSheet,
  typeClass,
} from "@coqui/ui";
import type { CoquiServices } from "@coqui/wiring";
import { useEffect, useState } from "react";
import { hasReadyLevelCheck, jsTruthy } from "../yo/checks-inspect.ts";
import { MINUTE_PILLS } from "../yo/me-data.ts";
import { MinutesSegmented } from "../yo/MinutesSegmented.tsx";
import {
  levelCheckText,
  welcomeBack,
  welcomeDone,
  welcomeLevelCheck,
  welcomeNewFor,
  welcomeNext,
  welcomeP1,
  welcomeP2,
  welcomeP3,
  welcomeP4,
  welcomeSomeFor,
  welcomeStartHelp,
  welcomeStartTitle,
  welcomeTimeHelp,
  welcomeTimeTitle,
  welcomeTitle,
} from "../wording.ts";

export const WELCOME_STEPS = 3;
export const HOW_IT_WORKS_STEPS = 2;

export interface WelcomeSheetProps {
  readonly open: boolean;
  readonly services: CoquiServices;
  readonly step?: number;
  readonly onStepChange?: (step: number) => void;
  readonly dismissible?: boolean;
  readonly levelCheckAvailable?: boolean;
  readonly onNew?: () => void;
  readonly onClose: () => void;
}

function stepCount(seen: boolean, levelCheckReady: boolean): number {
  return seen || !levelCheckReady ? HOW_IT_WORKS_STEPS : WELCOME_STEPS;
}

function clampStep(step: number, totalSteps: number): number {
  if (step < 0) return 0;
  if (step >= totalSteps) return totalSteps - 1;
  return step;
}

function stepTitle(currentStep: number): string {
  if (currentStep === 1) return welcomeTimeTitle;
  if (currentStep >= 2) return welcomeStartTitle;
  return welcomeTitle;
}

function WelcomeDots({ count, index }: { readonly count: number; readonly index: number }) {
  return (
    <div className="profile-dots" aria-hidden="true">
      {Array.from({ length: count }, (_, i) => (
        <span
          key={i}
          className={i === index ? "profile-dot profile-dot--active" : "profile-dot"}
        />
      ))}
    </div>
  );
}

function WelcomeNextFooter({
  count,
  step,
  onNext,
}: {
  readonly count: number;
  readonly step: number;
  readonly onNext: () => void;
}) {
  return (
    <div>
      <WelcomeDots count={count} index={step} />
      <NocheNextButton label={welcomeNext} onPress={onNext} />
    </div>
  );
}

function WelcomeDoneFooter({
  count,
  step,
  onDone,
}: {
  readonly count: number;
  readonly step: number;
  readonly onDone: () => void;
}) {
  return (
    <div>
      <WelcomeDots count={count} index={step} />
      <NocheNextButton label={welcomeDone} onPress={onDone} />
    </div>
  );
}

function WelcomeChoiceFooter({
  count,
  step,
  languageName,
  onUnderstandSome,
  onNew,
}: {
  readonly count: number;
  readonly step: number;
  readonly languageName: string;
  readonly onUnderstandSome: () => void;
  readonly onNew: () => void;
}) {
  return (
    <div>
      <WelcomeDots count={count} index={step} />
      <NocheOutlineButton label={welcomeSomeFor(languageName)} onPress={onUnderstandSome} />
      <div className="profile-welcome__primary">
        <NocheNextButton label={welcomeNewFor(languageName)} onPress={onNew} />
      </div>
    </div>
  );
}

function WelcomeStepOne({
  seen,
  levelCheckReady,
}: {
  readonly seen: boolean;
  readonly levelCheckReady: boolean;
}) {
  return (
    <>
      <p className={`${typeClass("bodyLarge")} profile-text`}>{welcomeP1}</p>
      <p className={`${typeClass("bodyLarge")} profile-text`}>{welcomeP2}</p>
      <p className={`${typeClass("bodyLarge")} profile-text`}>{welcomeP3}</p>
      <p className={`${typeClass("body")} profile-muted`}>{welcomeP4}</p>
      {seen && levelCheckReady && (
        <div className="profile-welcome__level-check">
          <h3 className={`${typeClass("sheetTitle")} profile-text`}>{welcomeLevelCheck}</h3>
          <p className={`${typeClass("bodyLarge")} profile-text`}>{levelCheckText}</p>
        </div>
      )}
    </>
  );
}

function WelcomeStepTwo({ progress }: { readonly progress: ProgressStore }) {
  const rawMin = progress.setting("min");
  const selected = typeof rawMin === "number" && MINUTE_PILLS.includes(rawMin) ? rawMin : -1;

  return (
    <>
      <p className={`${typeClass("body")} profile-muted`}>{welcomeTimeHelp}</p>
      <MinutesSegmented
        selected={selected}
        ariaLabel={welcomeTimeTitle}
        onSelect={(minutes) => {
          progress.setSetting("min", minutes);
        }}
      />
    </>
  );
}

function WelcomeStepThree() {
  return <p className={`${typeClass("body")} profile-muted`}>{welcomeStartHelp}</p>;
}

/**
 * Welcome / "How Coquí works" sheet: 3 steps for first-time learners (modal when
 * `dismissible === false`), 2 steps when opened again from Me.
 */
export function WelcomeSheet({
  open,
  services,
  step: controlledStep,
  onStepChange,
  dismissible = true,
  levelCheckAvailable,
  onNew,
  onClose,
}: WelcomeSheetProps) {
  const [internalStep, setInternalStep] = useState(controlledStep ?? 0);
  const [, setVersion] = useState(0);

  useEffect(() => {
    if (!open) return undefined;
    return services.progressStore.changes.subscribe(() => {
      setVersion((v) => v + 1);
    });
  }, [open, services.progressStore]);

  useEffect(() => {
    if (controlledStep !== undefined) {
      setInternalStep(controlledStep);
    }
  }, [controlledStep]);

  const seen = jsTruthy(services.progressStore.setting("bienvenida"));
  const levelCheckReady = hasReadyLevelCheck(
    services.courseCatalog,
    services.language,
    levelCheckAvailable,
  );
  const languageName = services.language.englishName;
  const totalSteps = stepCount(seen, levelCheckReady);
  const activeStep = clampStep(controlledStep ?? internalStep, totalSteps);

  const setStep = (nextStep: number): void => {
    if (onStepChange !== undefined) {
      onStepChange(nextStep);
    } else {
      setInternalStep(nextStep);
    }
  };

  const handleNew = (): void => {
    services.progressStore.setSetting("bienvenida", 1);
    onNew?.();
    onClose();
  };

  const handleUnderstandSome = (): void => {
    services.progressStore.setSetting("bienvenida", 1);
    services.appNavigator.go({ type: "levelCheckRoute" });
    onClose();
  };

  return (
    <NocheSheet
      open={open}
      title={stepTitle(activeStep)}
      dismissible={dismissible}
      onClose={onClose}
    >
      <div className="profile-welcome" data-testid={`welcome-step-${String(activeStep)}`}>
        {activeStep > 0 && (
          <div className="profile-welcome__back">
            <NochePill
              label={welcomeBack}
              leading={<NocheIcon icon="back" size={18} />}
              onPress={() => {
                setStep(activeStep - 1);
              }}
            />
          </div>
        )}

        <div className="profile-welcome__step">
          {activeStep === 0 && <WelcomeStepOne seen={seen} levelCheckReady={levelCheckReady} />}
          {activeStep === 1 && <WelcomeStepTwo progress={services.progressStore} />}
          {activeStep >= 2 && <WelcomeStepThree />}
        </div>

        {activeStep < totalSteps - 1 ? (
          <WelcomeNextFooter
            count={totalSteps}
            step={activeStep}
            onNext={() => {
              setStep(activeStep + 1);
            }}
          />
        ) : seen ? (
          <WelcomeDoneFooter count={totalSteps} step={activeStep} onDone={onClose} />
        ) : levelCheckReady ? (
          <WelcomeChoiceFooter
            count={totalSteps}
            step={activeStep}
            languageName={languageName}
            onUnderstandSome={handleUnderstandSome}
            onNew={handleNew}
          />
        ) : (
          <WelcomeDoneFooter count={totalSteps} step={activeStep} onDone={handleNew} />
        )}
      </div>
    </NocheSheet>
  );
}
