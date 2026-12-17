import type { CapacitorConfig } from '@capacitor/cli';

// The id the Flutter app already uses, so an update keeps the learner's data.
const config: CapacitorConfig = {
  appId: 'dev.salimocasio.coqui',
  appName: 'Coquí',
  webDir: 'dist',
  includePlugins: ['@coqui/platform'],
  // The Noche ground behind the page, so nothing flashes white.
  backgroundColor: '#0C1926',
  plugins: {
    // The app is dark whatever the phone's theme is: light marks in the system bars.
    SystemBars: { style: 'DARK' },
  },
  ios: {
    contentInset: 'never',
  },
};

export default config;
