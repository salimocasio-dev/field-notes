// @vitest-environment node
import react from '@vitejs/plugin-react';
import { build, type Plugin, type Rolldown } from 'vite';
import { describe, expect, it } from 'vitest';

import { featureEntrySideEffects } from '../vite/features.ts';

// One class from each feature's own stylesheet, and an export the app really takes from it.
const FEATURES = [
  { name: 'check', cls: 'check-screen', use: 'createCheckModule' },
  { name: 'library', cls: 'library-home', use: 'LibraryScreen' },
  { name: 'profile', cls: 'profile-page', use: 'createProfileModule' },
  { name: 'review', cls: 'review-screen', use: 'Screen' },
  { name: 'speaking', cls: 'coqui-speak-shell', use: 'createSpeakingModule' },
  { name: 'town', cls: 'town-entry-host', use: 'createTownModule' },
  { name: 'video', cls: 'coqui-video-page', use: 'createVideoModule' },
  { name: 'words', cls: 'words-root', use: 'wordsModule' },
] as const;

const ENTRY = 'virtual:features';

/** A page that uses one export of each feature, as the app does. */
const entry = (): Plugin => ({
  name: 'test-entry',
  resolveId: (id) => (id === ENTRY ? `\0${ENTRY}` : null),
  load: (id) =>
    id === `\0${ENTRY}`
      ? FEATURES.map(
          ({ name, use }) =>
            `import { ${use} as f_${name} } from '@coqui/feature-${name}';\nglobalThis.__${name} = f_${name};`,
        ).join('\n')
      : null,
});

async function builtCss(plugins: Plugin[]): Promise<string> {
  const result = await build({
    configFile: false,
    logLevel: 'silent',
    root: process.cwd(),
    plugins: [react(), entry(), ...plugins],
    build: {
      write: false,
      assetsInlineLimit: 0,
      rolldownOptions: { input: ENTRY },
    },
  });
  const outputs = (Array.isArray(result) ? result : [result]) as Rolldown.RolldownOutput[];
  return outputs
    .flatMap((one) => one.output)
    .filter((file): file is Rolldown.OutputAsset => file.type === 'asset' && file.fileName.endsWith('.css'))
    .map((file) => String(file.source))
    .join('\n');
}

describe('the stylesheets of the features in a production build', () => {
  it('are all in the built CSS', { timeout: 60_000 }, async () => {
    const css = await builtCss([featureEntrySideEffects()]);
    for (const { name, cls } of FEATURES) {
      expect(css, `${name}: .${cls}`).toContain(`.${cls}`);
    }
  });

  it('are not, for a feature whose package leaves its entry out of sideEffects, without the plugin', { timeout: 60_000 }, async () => {
    const css = await builtCss([]);
    // The reason for the plugin: Me's stylesheet is imported from its entry file alone.
    expect(css).not.toContain('.profile-page');
  });
});
