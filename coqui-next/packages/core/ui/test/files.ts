import { readdirSync, readFileSync } from "node:fs";
import path from "node:path";

export const packageRoot = path.resolve(import.meta.dirname, "..");

/** Every file under `dir` (relative to the package) with one of the extensions. */
export function filesUnder(dir: string, extensions: readonly string[]): string[] {
  const out: string[] = [];
  const walk = (current: string): void => {
    for (const entry of readdirSync(current, { withFileTypes: true })) {
      const full = path.join(current, entry.name);
      if (entry.isDirectory()) walk(full);
      else if (extensions.some((extension) => entry.name.endsWith(extension))) out.push(full);
    }
  };
  walk(path.join(packageRoot, dir));
  return out.sort();
}

export function read(file: string): string {
  return readFileSync(file, "utf8");
}

export function rel(file: string): string {
  return path.relative(packageRoot, file);
}
