import { createHash } from "node:crypto";
import { existsSync, readdirSync, readFileSync } from "node:fs";
import path from "node:path";
import { describe, expect, it } from "vitest";
import { nocheFont, nocheType } from "../src/tokens/type.ts";
import { packageRoot, read } from "./files.ts";

interface FontEntry {
  readonly file: string;
  readonly family: string;
  readonly weight: number;
  readonly style: string;
  readonly sha256: string;
  readonly license: string;
  readonly spdx: string;
  readonly upstream: string;
}

const fonts = path.join(packageRoot, "fonts");
const manifest = JSON.parse(read(path.join(fonts, "manifest.json"))) as { spdx: string; files: FontEntry[] };

// The name table of a TrueType file, as strings by name id (Windows platform, UTF-16BE).
function nameTable(file: string): Map<number, string> {
  const bytes = readFileSync(file);
  const tables = bytes.readUInt16BE(4);
  let start = -1;
  for (let index = 0; index < tables; index += 1) {
    const record = 12 + index * 16;
    if (bytes.toString("latin1", record, record + 4) === "name") start = bytes.readUInt32BE(record + 8);
  }
  expect(start).toBeGreaterThan(0);
  const count = bytes.readUInt16BE(start + 2);
  const strings = start + bytes.readUInt16BE(start + 4);
  const names = new Map<number, string>();
  for (let index = 0; index < count; index += 1) {
    const record = start + 6 + index * 12;
    if (bytes.readUInt16BE(record) !== 3) continue;
    const length = bytes.readUInt16BE(record + 8);
    const offset = bytes.readUInt16BE(record + 10);
    names.set(bytes.readUInt16BE(record + 6), Buffer.from(bytes.subarray(strings + offset, strings + offset + length)).swap16().toString("utf16le"));
  }
  return names;
}

describe("the bundled fonts", () => {
  it("are 16 fonts, no Roboto, and the manifest lists every one", () => {
    const onDisk = readdirSync(fonts).filter((name) => name.endsWith(".ttf")).sort();
    expect(onDisk).toHaveLength(16);
    expect(manifest.files.map((entry) => entry.file).sort()).toEqual(onDisk);
    expect(onDisk.some((name) => /roboto/i.test(name))).toBe(false);
    expect(manifest.spdx).toBe("OFL-1.1");
  });

  it.each(manifest.files.map((entry) => [entry.file, entry] as const))("%s matches its manifest line", (_file, entry) => {
    const bytes = readFileSync(path.join(fonts, entry.file));
    expect(createHash("sha256").update(bytes).digest("hex")).toBe(entry.sha256);
    expect(entry.spdx).toBe("OFL-1.1");
    expect(entry.upstream).toMatch(/^https:\/\/github\.com\/google\/fonts\/tree\/[0-9a-f]{40}\/ofl\//);
  });

  it.each(manifest.files.map((entry) => [entry.file, entry] as const))("%s carries its licence", (_file, entry) => {
    const licence = read(path.join(fonts, entry.license));
    expect(licence).toContain("SIL OPEN FONT LICENSE Version 1.1");
    const names = nameTable(path.join(fonts, entry.file));
    // The font's own copyright line (name id 0) is the copyright line of its licence file.
    // Years and a trailing "with Reserved Font Name" clause are left out: upstream's Lexend font says 2019
    // where its licence file says 2018, and the licence file adds the reserved name.
    const flat = (text: string): string =>
      text
        .replace(/\s+/g, " ")
        .replace(/\b(19|20)\d\d(-(19|20)\d\d)?\b/g, "")
        .replace(/,? with Reserved Font Name.*$/, "")
        .replace(/\s+/g, " ")
        .trim();
    const copyright = flat(names.get(0) ?? "");
    const licenceLine = flat(licence.split("\n").find((line) => line.startsWith("Copyright")) ?? "");
    expect(copyright, "name id 0 exists").not.toBe("");
    expect(licenceLine.startsWith(copyright) || copyright.startsWith(licenceLine), `${copyright} vs ${licenceLine}`).toBe(true);
    // The licence text names the same project as that line.
    const url = /https:\/\/github\.com\/[\w./-]+/.exec(names.get(0) ?? "")?.[0];
    expect(url, "copyright line names a project").toBeDefined();
    expect(licence).toContain(url ?? "");
    // The licence description (id 13) and URL (id 14) are not in these subsets; when one is, it says OFL.
    const description = names.get(13);
    if (description !== undefined) expect(description).toMatch(/SIL Open Font License/i);
  });

  it("has the five licence files, each used", () => {
    const licences = readdirSync(fonts).filter((name) => name.startsWith("LICENSE-"));
    expect(licences).toHaveLength(5);
    expect(new Set(manifest.files.map((entry) => entry.license))).toEqual(new Set(licences));
  });
});

describe("fonts.css", () => {
  const css = read(path.join(packageRoot, "src/tokens/fonts.css"));
  const faces = [...css.matchAll(/@font-face\s*\{([^}]*)\}/g)].map((match) => match[1] ?? "");

  it("declares every font file once, with a file that exists", () => {
    const urls = faces.map((face) => /url\("([^"]+)"\)/.exec(face)?.[1] ?? "");
    expect(urls).toHaveLength(manifest.files.length);
    for (const url of urls) {
      expect(existsSync(path.resolve(packageRoot, "src/tokens", url)), url).toBe(true);
    }
    expect(new Set(urls.map((url) => path.basename(url)))).toEqual(new Set(manifest.files.map((entry) => entry.file)));
  });

  it("matches the manifest family, weight and style, and swaps", () => {
    for (const face of faces) {
      const file = path.basename(/url\("([^"]+)"\)/.exec(face)?.[1] ?? "");
      const entry = manifest.files.find((candidate) => candidate.file === file);
      expect(face).toContain(`font-family: "${entry?.family ?? "?"}"`);
      expect(face).toContain(`font-weight: ${String(entry?.weight ?? 0)}`);
      expect(face).toContain(`font-style: ${entry?.style ?? "?"}`);
      expect(face).toContain("font-display: swap");
    }
  });

  it("loads nothing from the network", () => {
    expect(css).not.toMatch(/https?:|@import|\/\//);
  });

  it("serves Literata Italic as the italic of Literata", () => {
    expect(css).toMatch(/font-family: "Literata";\s*font-style: italic/);
  });

  it("is used: every family is in a style or the Arabic form", () => {
    const used = new Set<string>([nocheFont.notoSansArabic]);
    for (const style of Object.values(nocheType)) used.add(style.family);
    for (const entry of manifest.files) expect(used, entry.family).toContain(entry.family);
  });
});
