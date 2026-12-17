import { createHash } from "node:crypto";
import { lstatSync, mkdirSync, readFileSync, realpathSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { dirname, isAbsolute, join, relative, resolve, sep } from "node:path";

export const repo = resolve(import.meta.dirname, "../../../..");
export const packageRoot = resolve(import.meta.dirname, "..");
export const manifestRoot = "coqui-next/assets/manifests/";
export const noticeRoot = "coqui-next/assets/notices/";
export const releaseNoticeRoot = "coqui-next/assets/packs/starter-notices/";

export function expect(condition: unknown, message: string): asserts condition {
  if (!condition) throw new Error(message);
}

export function object(value: unknown, label: string): Record<string, unknown> {
  expect(value !== null && typeof value === "object" && !Array.isArray(value), `Expected object: ${label}`);
  return value as Record<string, unknown>;
}

export function list(value: unknown, label: string): unknown[] {
  expect(Array.isArray(value), `Expected array: ${label}`);
  return value;
}

export function string(value: unknown, label: string): string {
  expect(typeof value === "string" && value.length > 0, `Expected string: ${label}`);
  return value;
}

export function integer(value: unknown, label: string, min = 0): number {
  expect(typeof value === "number" && Number.isSafeInteger(value) && value >= min, `Invalid integer: ${label}`);
  return value;
}

export function at<T>(values: readonly T[], index: unknown, label: string): T {
  const value = values[integer(index, label)];
  expect(value !== undefined, `Missing indexed entry: ${label}`);
  return value;
}

export function json(input: Buffer): unknown {
  return JSON.parse(input.toString("utf8"));
}

export function encode(value: unknown): Buffer {
  return Buffer.from(JSON.stringify(value, null, 2) + "\n");
}

export function encodeManifest(value: Record<string, unknown>, compact: readonly string[], groupSize = 1): Buffer {
  const fields = Object.entries(value).map(([key, field]) => {
    const name = `  ${JSON.stringify(key)}: `;
    if (!compact.includes(key)) return name + JSON.stringify(field, null, 2).replaceAll("\n", "\n  ");
    const rows = list(field, key);
    const lines: string[] = [];
    for (let index = 0; index < rows.length; index += groupSize) {
      lines.push("    " + rows.slice(index, index + groupSize).map((row) => JSON.stringify(row)).join(", "));
    }
    return name + "[\n" + lines.join(",\n") + "\n  ]";
  });
  return Buffer.from("{\n" + fields.join(",\n") + "\n}\n");
}

export function digest(bytes: Buffer, algorithm: "sha256" | "sha1" = "sha256"): string {
  return createHash(algorithm).update(bytes).digest("hex");
}

export interface Fingerprint {
  bytes: number;
  sha256: string;
  sha1: string;
}

export function fingerprint(bytes: Buffer): Fingerprint {
  return { bytes: bytes.length, sha256: digest(bytes), sha1: digest(bytes, "sha1") };
}

export function parseFingerprint(value: unknown, label: string, minBytes = 1): Fingerprint {
  const data = object(value, label);
  const sha256 = string(data["sha256"], label);
  const sha1 = string(data["sha1"], label);
  expect(/^[a-f0-9]{64}$/.test(sha256) && /^[a-f0-9]{40}$/.test(sha1), `Invalid checksums: ${label}`);
  return { bytes: integer(data["bytes"], label, minBytes), sha256, sha1 };
}

export function safePath(path: string): string {
  expect(path.split("/").every((part) => /^[\w.-]+$/.test(part) && part !== "." && part !== ".."), `Unsafe relative path: ${path}`);
  return path;
}

export function outsideRepo(path: string): string {
  const absolute = resolve(path);
  // Resolve the existing ancestor too, so an external symlink cannot direct writes into the checkout.
  let ancestor = absolute;
  for (;;) {
    try {
      lstatSync(ancestor);
      break;
    } catch (error) {
      if (!isMissing(error)) throw error;
      ancestor = dirname(ancestor);
    }
  }
  const actual = resolve(realpathSync(ancestor), relative(ancestor, absolute));
  const fromRepo = relative(realpathSync(repo), actual);
  expect(isAbsolute(fromRepo) || fromRepo === ".." || fromRepo.startsWith(`..${sep}`), "Private staging and optimizer paths must be outside the checkout");
  return actual;
}

export function read(root: string, path: string): Buffer {
  const fullPath = join(root, safePath(path));
  expect(lstatSync(fullPath).isFile(), `Expected regular file: ${path}`);
  const fromRoot = relative(realpathSync(root), realpathSync(fullPath));
  expect(fromRoot === path.split("/").join(sep), `Unexpected symlink: ${path}`);
  return readFileSync(fullPath);
}

export function isMissing(error: unknown): boolean {
  return error instanceof Error && "code" in error && error.code === "ENOENT";
}

export function write(root: string, path: string, bytes: Buffer): void {
  const target = join(root, safePath(path));
  mkdirSync(dirname(target), { recursive: true });
  const temporary = `${target}.tmp-${String(process.pid)}`;
  try {
    writeFileSync(temporary, bytes, { flag: "wx" });
    renameSync(temporary, target);
  } finally {
    rmSync(temporary, { force: true });
  }
}
