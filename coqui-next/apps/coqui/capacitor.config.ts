import type { CapacitorConfig } from '@capacitor/cli';

// The id the Flutter app already uses, so an update keeps the learner's data.
const config: CapacitorConfig = {
  appId: 'dev.salimocasio.coqui',
  appName: 'Coquí',
  webDir: 'dist',
  includePlugins: ['@coqui/platform'],
  ios: {
    contentInset: 'never',
  },
};

export default config;
