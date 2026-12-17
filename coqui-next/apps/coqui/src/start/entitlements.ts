import { FEATURES, type Entitlements, type Feature, type Plan } from '@coqui/contracts';

// entitlements.dart: ReleaseEntitlements.preBilling. Before billing exists every feature is open,
// and calls only when the build allows them. No prices and no call-minute caps.
export function preBillingEntitlements(callsAllowed: boolean): Entitlements {
  const allowed = new Set<Feature>(
    FEATURES.filter((feature) => feature !== 'calls' || callsAllowed),
  );
  const plan: Plan = callsAllowed ? 'courseAndCalls' : allowed.size > 0 ? 'course' : 'free';
  return Object.freeze({
    plan,
    has: (feature: Feature) => allowed.has(feature),
    changes: { subscribe: () => () => undefined },
    priceOf: () => null,
    callMinutes: () => null,
    buy: () => Promise.resolve(),
    restore: () => Promise.resolve(),
  });
}
