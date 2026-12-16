import path from "node:path";
import { defineConfig } from "vite";

// The gallery is a development page, not a shipped app: it builds into dist/ so CI proves it compiles.
export default defineConfig({
  root: path.resolve(import.meta.dirname, "dev/gallery"),
  base: "./",
  build: {
    outDir: path.resolve(import.meta.dirname, "dist"),
    emptyOutDir: true,
  },
});
