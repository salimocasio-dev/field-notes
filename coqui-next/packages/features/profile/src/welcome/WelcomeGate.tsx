import type { CoquiServices } from "@coqui/wiring";
import { useEffect, useRef, useState, type ReactNode } from "react";
import { useWiringServices } from "../services.tsx";
import type { ProfileServicesProps } from "../types.ts";
import { jsTruthy } from "../yo/checks-inspect.ts";
import { WelcomeSheet } from "./WelcomeSheet.tsx";

export interface WelcomeGateProps extends ProfileServicesProps {
  readonly initialStep?: number;
  readonly children: ReactNode;
}

function WelcomeGateContent({
  services,
  initialStep = 0,
  children,
}: {
  readonly services: CoquiServices;
  readonly initialStep?: number;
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
        onNew={() => {
          services.progressStore.setSetting("bienvenida", 1);
        }}
        onClose={() => undefined}
      />
    </>
  );
}

function WelcomeGateFromWiring({ initialStep, children }: Omit<WelcomeGateProps, "services" | "extras">) {
  const services = useWiringServices();
  return (
    <WelcomeGateContent services={services} {...(initialStep !== undefined ? { initialStep } : {})}>
      {children}
    </WelcomeGateContent>
  );
}

/**
 * Wraps the app shell and presents the non-dismissible first-time welcome
 * sheet whenever `progressStore.setting('bienvenida')` is falsy.
 */
export function WelcomeGate({ services, initialStep, children }: WelcomeGateProps) {
  if (services !== undefined) {
    return (
      <WelcomeGateContent
        services={services}
        {...(initialStep !== undefined ? { initialStep } : {})}
      >
        {children}
      </WelcomeGateContent>
    );
  }
  return (
    <WelcomeGateFromWiring {...(initialStep !== undefined ? { initialStep } : {})}>
      {children}
    </WelcomeGateFromWiring>
  );
}
