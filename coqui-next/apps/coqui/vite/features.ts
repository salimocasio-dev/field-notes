import type { Plugin } from 'vite';

/**
 * The entry file of a feature package, `packages/features/<name>/src/index.ts`. It may do
 * something besides export: Me imports its stylesheet there. The package's `sideEffects` lists only
 * `**\/*.css`, so a build that drops "unused" entries would drop the stylesheet with them.
 */
export const FEATURE_ENTRY = /\/packages\/features\/[a-z-]+\/src\/index\.tsx?$/u;

/**
 * Counts the entry file of every `@coqui/feature-*` package as having side effects, from the app's
 * side and without touching the package. A package's own `sideEffects` field is applied by the
 * bundler's resolver and beats the `treeshake` option, so the module is marked as it is loaded.
 */
export function featureEntrySideEffects(): Plugin {
  return {
    name: 'coqui-feature-entries',
    transform: {
      filter: { id: FEATURE_ENTRY },
      handler: () => ({ moduleSideEffects: true }),
    },
  };
}
