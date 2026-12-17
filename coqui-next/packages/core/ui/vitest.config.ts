import { defineConfig } from "vitest/config";

export default defineConfig({
  test: {
    environment: "jsdom",
    include: ["test/**/*.test.{ts,tsx}"],
    setupFiles: ["test/setup.ts"],
    restoreMocks: true,
    // The files that drive a real Chrome must not share a busy machine: they time out and steal focus.
    fileParallelism: false,
    hookTimeout: 30_000,
  },
});
