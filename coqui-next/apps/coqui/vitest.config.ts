import { defineConfig } from 'vitest/config';

export default defineConfig({
  define: {
    __COQUI_MODELS__: 'false',
    __COQUI_BUILD__: JSON.stringify('test'),
  },
  test: {
    environment: 'jsdom',
    include: ['test/**/*.test.{ts,tsx}'],
    restoreMocks: true,
  },
});
