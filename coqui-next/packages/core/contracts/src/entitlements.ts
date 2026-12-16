import type { Subscribable } from './subscribable';

// entitlements.dart: Plan
export const PLANS = ['free', 'course', 'courseAndCalls'] as const;
export type Plan = (typeof PLANS)[number];

// entitlements.dart: Feature
export const FEATURES = ['calls', 'everyPlace', 'library'] as const;
export type Feature = (typeof FEATURES)[number];

// entitlements.dart: Entitlements
export interface Entitlements {
  readonly plan: Plan;
  has(feature: Feature): boolean;
  readonly changes: Subscribable<void>;
  priceOf(plan: Plan): string | null;
  callMinutes(plan: Plan): number | null;
  buy(plan: Plan): Promise<void>;
  restore(): Promise<void>;
}

// entitlements.dart: AllowAllEntitlements
/** Before billing exists: every feature is open, no prices or call-minute caps. */
export const ALLOW_ALL_ENTITLEMENTS: Entitlements = Object.freeze({
  plan: 'courseAndCalls',
  has: () => true,
  changes: { subscribe: () => () => undefined },
  priceOf: () => null,
  callMinutes: () => null,
  buy: () => Promise.resolve(),
  restore: () => Promise.resolve(),
});
