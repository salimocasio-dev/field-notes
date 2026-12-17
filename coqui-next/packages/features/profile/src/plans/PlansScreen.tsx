import { NocheIconButton, NocheScreen, typeClass } from "@coqui/ui";
import type { CoquiServices } from "@coqui/wiring";
import { useEffect, useState } from "react";
import { useWiringServices } from "../services.tsx";
import type { ProfileServicesProps } from "../types.ts";
import {
  plansAvailabilityBody,
  plansBackLabel,
  plansTitle,
  plansUnavailableTitle,
} from "../wording.ts";

function PlansScreenView({ services }: { readonly services: CoquiServices }) {
  const [, setVersion] = useState(0);

  useEffect(() => {
    return services.entitlements.changes.subscribe(() => {
      setVersion((v) => v + 1);
    });
  }, [services.entitlements]);

  const handleBack = (): void => {
    services.haptics.tick();
    services.appNavigator.back();
  };

  return (
    <NocheScreen>
      <div className="profile-page" data-testid="plans-screen">
        <div className="profile-back-bar">
          <NocheIconButton icon="back" label={plansBackLabel} onPress={handleBack} />
          <h1 className={`${typeClass("pageTitle")} profile-header__title`}>{plansTitle}</h1>
        </div>
        <div className="profile-section profile-stack">
          <section
            className="profile-card profile-stack profile-stack--compact"
            data-testid="plans-unavailable-card"
          >
            <h2 className={`${typeClass("sheetTitle")} profile-text`}>{plansUnavailableTitle}</h2>
            <p className={`${typeClass("bodyLarge")} profile-muted`}>
              {plansAvailabilityBody(services.entitlements)}
            </p>
          </section>
        </div>
      </div>
    </NocheScreen>
  );
}

function PlansScreenFromWiring() {
  const services = useWiringServices();
  return <PlansScreenView services={services} />;
}

/**
 * Pre-billing Plans placeholder screen (`PlansRoute`).
 * Shows a single calm card with honest availability copy and zero purchase CTAs.
 */
export function PlansScreen({ services }: ProfileServicesProps) {
  if (services !== undefined) {
    return <PlansScreenView services={services} />;
  }
  return <PlansScreenFromWiring />;
}
