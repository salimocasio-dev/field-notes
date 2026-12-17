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
import { jsTruthy } from "../yo/checks-inspect.ts";
import { MINUTE_PILLS } from "../yo/me-data.ts";
import {
  levelCheckText,
  minutePillLabel,
  welcomeBack,
  welcomeDone,
  welcomeLevelCheck,
  welcomeNew,
  welcomeNext,
  welcomeP1,
  welcomeP2,
  welcomeP3,
  welcomeP4,
  welcomeSome,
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
  readonly onNew?: () => void;
  readonly onClose: () => void;
}

function stepCount(seen: boolean): number {
  return seen ? HOW_IT_WORKS_STEPS : WELCOME_STEPS;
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
  onUnderstandSome,
  onNew,
}: {
  readonly count: number;
  readonly step: number;
  readonly onUnderstandSome: () => void;
  readonly onNew: () => void;
}) {
  return (
    <div className="profile-stack">
      <WelcomeDots count={count} index={step} />
      <NocheOutlineButton label={welcomeSome} onPress={onUnderstandSome} />
      <NocheNextButton label={welcomeNew} onPress={onNew} />
    </div>
  );
}

function WelcomeStepOne({ seen }: { readonly seen: boolean }) {
  return (
    <div className="profile-stack">
      <p className={`${typeClass("bodyLarge")} profile-text`}>{welcomeP1}</p>
      <p className={`${typeClass("bodyLarge")} profile-text`}>{welcomeP2}</p>
      <p className={`${typeClass("bodyLarge")} profile-text`}>{welcomeP3}</p>
      <p className={`${typeClass("body")} profile-muted`}>{welcomeP4}</p>
      {seen && (
        <div className="profile-stack profile-stack--compact">
          <h3 className={`${typeClass("sheetTitle")} profile-text`}>{welcomeLevelCheck}</h3>
          <p className={`${typeClass("bodyLarge")} profile-text`}>{levelCheckText}</p>
        </div>
      )}
    </div>
  );
}

function WelcomeStepTwo({ progress }: { readonly progress: ProgressStore }) {
  const rawMin = progress.setting("min");
  const selected = typeof rawMin === "number" && MINUTE_PILLS.includes(rawMin) ? rawMin : -1;

  return (
    <div className="profile-stack">
      <p className={`${typeClass("body")} profile-muted`}>{welcomeTimeHelp}</p>
      <div className="profile-segmented" role="radiogroup" aria-label={welcomeTimeTitle}>
        {MINUTE_PILLS.map((minutes) => {
          const isChecked = minutes === selected;
          return (
            <button
              key={minutes}
              type="button"
              role="radio"
              aria-checked={isChecked}
              className={`${typeClass(isChecked ? "buttonStrong" : "button")} profile-segmented__option`}
              onClick={() => {
                progress.setSetting("min", minutes);
              }}
            >
              {minutePillLabel(minutes)}
            </button>
          );
        })}
      </div>
    </div>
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
  const totalSteps = stepCount(seen);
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
      <div className="profile-stack" data-testid={`welcome-step-${String(activeStep)}`}>
        {activeStep > 0 && (
          <div className="profile-align-start">
            <NochePill
              label={welcomeBack}
              leading={<NocheIcon icon="back" size={18} />}
              onPress={() => {
                setStep(activeStep - 1);
              }}
            />
          </div>
        )}

        {activeStep === 0 && <WelcomeStepOne seen={seen} />}
        {activeStep === 1 && <WelcomeStepTwo progress={services.progressStore} />}
        {activeStep >= 2 && <WelcomeStepThree />}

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
        ) : (
          <WelcomeChoiceFooter
            count={totalSteps}
            step={activeStep}
            onUnderstandSome={handleUnderstandSome}
            onNew={handleNew}
          />
        )}
      </div>
    </NocheSheet>
  );
}
