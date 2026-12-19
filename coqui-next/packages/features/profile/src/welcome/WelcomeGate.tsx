import type { CoquiServices } from "@coqui/wiring";
import { useEffect, useRef, useState, type ReactNode } from "react";
import { useWiringServices } from "../services.tsx";
import type { ProfileServicesProps } from "../types.ts";
import { jsTruthy } from "../yo/checks-inspect.ts";
import { WelcomeSheet } from "./WelcomeSheet.tsx";

export interface WelcomeGateProps extends ProfileServicesProps {
  readonly initialStep?: number;
  readonly levelCheckAvailable?: boolean;
  readonly children: ReactNode;
}

function WelcomeGateContent({
  services,
  initialStep = 0,
  levelCheckAvailable,
  children,
}: {
  readonly services: CoquiServices;
  readonly initialStep?: number;
  readonly levelCheckAvailable?: boolean;
  readonly children: ReactNode;
}) {
  const isUnseen = (): boolean => !jsTruthy(services.progressStore.setting("bienvenida"));
  const [needed, setNeeded] = useState<boolean>(isUnseen);
  const [step, setStep] = useState<number>(initialStep);
  const prevNeeded = useRef(needed);

  useEffect(() => {
    const sync = (): void => {
      const nextNeeded = isUnseen();
      if (nextNeeded && !prevNeeded.current) {
        setStep(0);
      }
      prevNeeded.current = nextNeeded;
      setNeeded(nextNeeded);
    };
    sync();
    return services.progressStore.changes.subscribe(sync);
  }, [services.progressStore]);

  return (
    <>
      {children}
      <WelcomeSheet
        open={needed}
        services={services}
        step={step}
        onStepChange={setStep}
        dismissible={false}
        {...(levelCheckAvailable !== undefined ? { levelCheckAvailable } : {})}
        onNew={() => {
          services.progressStore.setSetting("bienvenida", 1);
        }}
        onClose={() => undefined}
      />
    </>
  );
}

function WelcomeGateFromWiring({
  initialStep,
  levelCheckAvailable,
  children,
}: Omit<WelcomeGateProps, "services" | "extras">) {
  const services = useWiringServices();
  return (
    <WelcomeGateContent
      services={services}
      {...(initialStep !== undefined ? { initialStep } : {})}
      {...(levelCheckAvailable !== undefined ? { levelCheckAvailable } : {})}
    >
      {children}
    </WelcomeGateContent>
  );
}

/**
 * Wraps the app shell and presents the non-dismissible first-time welcome
 * sheet whenever `progressStore.setting('bienvenida')` is falsy.
 */
export function WelcomeGate({
  services,
  extras,
  initialStep,
  levelCheckAvailable,
  children,
}: WelcomeGateProps) {
  const resolvedLevelCheck = levelCheckAvailable ?? extras?.levelCheckAvailable;
  if (services !== undefined) {
    return (
      <WelcomeGateContent
        services={services}
        {...(initialStep !== undefined ? { initialStep } : {})}
        {...(resolvedLevelCheck !== undefined ? { levelCheckAvailable: resolvedLevelCheck } : {})}
      >
        {children}
      </WelcomeGateContent>
    );
  }
  return (
    <WelcomeGateFromWiring
      {...(initialStep !== undefined ? { initialStep } : {})}
      {...(resolvedLevelCheck !== undefined ? { levelCheckAvailable: resolvedLevelCheck } : {})}
    >
      {children}
    </WelcomeGateFromWiring>
  );
}
