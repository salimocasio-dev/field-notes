// Dev server config for the visual host. capture.mjs starts it programmatically.
import { resolve } from 'node:path';
import react from '@vitejs/plugin-react';
import { defineConfig } from 'vite';
import { SCRATCH } from './lib.mjs';

const root = resolve(import.meta.dirname, 'host');
export default defineConfig({
  root,
  plugins: [react()],
  server: { host: '127.0.0.1', port: 0, strictPort: false, fs: { strict: false } },
  logLevel: 'warn',
  clearScreen: false,
  cacheDir: resolve(SCRATCH, 'vite-cache'),
});
