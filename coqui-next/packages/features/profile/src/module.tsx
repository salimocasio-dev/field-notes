import type { AppRoute } from "@coqui/contracts";
import type { ComponentType } from "react";
import { LanguagesSheet } from "./languages/LanguagesSheet.tsx";
import { PlansScreen } from "./plans/PlansScreen.tsx";
import type { ProfileExtras, ProfileScreenProps } from "./types.ts";
import { YoScreen } from "./yo/YoScreen.tsx";

export interface ProfileAppModule {
  readonly id: string;
  owns(route: AppRoute): boolean;
  load(): Promise<{ readonly Screen: ComponentType<ProfileScreenProps> }>;
}

/** Renders the active `@coqui/feature-profile` screen for `route`. */
export function ProfileScreen({ route, services, extras }: ProfileScreenProps) {
  if (route.type === "plansRoute") {
    return <PlansScreen services={services} extras={extras} />;
  }
  return (
    <>
      <YoScreen services={services} extras={extras} />
      {route.type === "languagesRoute" && (
        <LanguagesSheet services={services} extras={extras} />
      )}
    </>
  );
}

/** Whether `route` belongs to `@coqui/feature-profile`. */
export function ownsProfileRoute(route: AppRoute): boolean {
  return (
    (route.type === "tabRoute" && route.tab === "me") ||
    route.type === "languagesRoute" ||
    route.type === "plansRoute"
  );
}

/** Builds an `@coqui/app`-compatible `AppModule` for the Me tab, Languages, and Plans. */
export function createProfileModule(extras?: ProfileExtras): ProfileAppModule {
  const Screen: ComponentType<ProfileScreenProps> = ({ route, services }) => (
    <ProfileScreen route={route} services={services} extras={extras} />
  );
  return {
    id: "me",
    owns: ownsProfileRoute,
    load: () => Promise.resolve({ Screen }),
  };
}
