import path from 'node:path';
import { defineConfig } from 'vite';

// A development page for the screenshot script, not a shipped app. Nothing here builds into dist/.
export default defineConfig({
  root: path.resolve(import.meta.dirname, 'dev/visual'),
  base: './',
  server: { host: '127.0.0.1', port: 0, strictPort: false },
  logLevel: 'warn',
});
