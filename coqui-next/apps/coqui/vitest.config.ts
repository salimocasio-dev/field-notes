import { defineConfig } from 'vitest/config';

export default defineConfig({
  define: {
    __COQUI_MODELS__: 'false',
    __COQUI_BUILD__: JSON.stringify('test'),
    __COQUI_STARTER__: 'false',
    __COQUI_CHECK_AUDIO__: '[]',
    __COQUI_AUDIO_INDEXES__: '[]',
    __COQUI_NOTICES__: 'false',
    __COQUI_CALL_TOKEN_URL__: 'null',
    __COQUI_OPTIONAL_MEDIA__: 'false',
  },
  test: {
    environment: 'jsdom',
    include: ['test/**/*.test.{ts,tsx}'],
    globalSetup: ['./test/family-house-global-setup.ts'],
    setupFiles: ['./test/setup.ts'],
    restoreMocks: true,
  },
});
