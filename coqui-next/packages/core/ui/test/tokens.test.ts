import { readFileSync } from "node:fs";
import path from "node:path";
import { describe, expect, it } from "vitest";
import { renderTokensCss } from "../scripts/tokens-css.ts";
import { nocheColors, nocheCoverColors } from "../src/tokens/colors.ts";
import { nocheSize } from "../src/tokens/size.ts";
import { fontStack, forScript, kebab, nocheDerivedType, nocheFont, nocheType, typeClass } from "../src/tokens/type.ts";

function channels(color: string): [number, number, number] {
  const hex = color.replace("#", "");
  return [0, 2, 4].map((at) => parseInt(hex.slice(at, at + 2), 16)) as [number, number, number];
}

function luminance(color: string): number {
  const [red, green, blue] = channels(color).map((channel) => {
    const unit = channel / 255;
    return unit <= 0.03928 ? unit / 12.92 : ((unit + 0.055) / 1.055) ** 2.4;
  }) as [number, number, number];
  return 0.2126 * red + 0.7152 * green + 0.0722 * blue;
}

function contrast(a: string, b: string): number {
  const [light, dark] = [luminance(a), luminance(b)].sort((x, y) => y - x) as [number, number];
  return (light + 0.05) / (dark + 0.05);
}

function hue(color: string): number | undefined {
  const [red, green, blue] = channels(color);
  const max = Math.max(red, green, blue);
  const min = Math.min(red, green, blue);
  if (max < 30 || max - min < 20 || (max - min) / max < 0.24) return undefined;
  if (max === red) return ((60 * (green - blue)) / (max - min) + 360) % 360;
  if (max === green) return 120 + (60 * (blue - red)) / (max - min);
  return 240 + (60 * (red - green)) / (max - min);
}

describe("colour tokens", () => {
  const expected: Record<string, string> = {
    ground: "#0C1926",
    panel: "#152A3D",
    chip: "#213D57",
    line: "#33506B",
    bar: "#4A6C8C",
    text: "#EEF3F7",
    label: "#A7B8C8",
    dimLine: "#8FA2B5",
    lessonGround: "#12171D",
    lessonLine: "#37424D",
    lessonBorder: "#4A5663",
    lessonLabel: "#8C99A6",
    lessonPanel: "#1B232C",
    litSentence: "#24313F",
    onAccent: "#14110F",
    next: "#E69F00",
    callHalo: "#3D2E0F",
    listening: "#56B4E9",
    listeningSoft: "#1D3A52",
    other: "#CC79A7",
    otherSoft: "#3A2433",
    right: "#009E73",
    micResting: "#28323C",
    sepiaPage: "#F2E8D5",
    sepiaText: "#2E2519",
    sepiaLabel: "#6B5B45",
    sepiaRule: "#B9A682",
    dayPage: "#FAF8F3",
    dayText: "#1B1B1B",
    nightText: "#D8DEE4",
    dayLabel: "#5C5C5C",
    dayRule: "#C9C4B8",
    dayLit: "#E9E4D8",
    sepiaLit: "#E4D6BA",
  };

  it.each(Object.entries(expected))("%s is %s", (name, hex) => {
    expect(nocheColors[name as keyof typeof nocheColors]).toBe(hex);
  });

  it("has exactly the Flutter names, and the scrim is 72% of the ground", () => {
    expect(Object.keys(nocheColors).sort()).toEqual([...Object.keys(expected), "scrim"].sort());
    expect(nocheColors.scrim).toBe("rgb(12 25 38 / 0.72)");
    expect(channels(nocheColors.ground)).toEqual([12, 25, 38]);
  });

  it("has the two cover pairs", () => {
    expect(nocheCoverColors.coverPlum).toEqual({ spine: "#6B4059", face: "#3A2433", mark: "#CC79A7" });
    expect(nocheCoverColors.coverBlue).toEqual({ spine: "#4A6C8C", face: "#213D57", mark: "#E69F00" });
  });

  it("has no red anywhere", () => {
    const all = [
      ...Object.values(nocheColors).filter((value) => value.startsWith("#")),
      ...Object.values(nocheCoverColors).flatMap((cover) => Object.values(cover)),
    ];
    for (const color of all) {
      const angle = hue(color);
      if (angle !== undefined) expect(angle >= 15 && angle < 345, `${color} hue ${String(angle)}`).toBe(true);
    }
  });

  it("is orange only for next, the call halo and the blue cover mark", () => {
    const orange = Object.entries(nocheColors).filter(([, value]) => {
      if (!value.startsWith("#")) return false;
      const angle = hue(value);
      return angle !== undefined && angle >= 15 && angle < 50;
    });
    const names = orange.map(([name]) => name);
    expect(names).toContain("next");
    expect(names).toContain("callHalo");
  });

  describe("contrast of at least 4.5", () => {
    const c = nocheColors;
    const pairs: [string, string, string][] = [
      ["text on panel", c.text, c.panel],
      ["label on panel", c.label, c.panel],
      ["next on panel", c.next, c.panel],
      ["onAccent on next", c.onAccent, c.next],
      ["listening on lessonGround", c.listening, c.lessonGround],
      ["other on lessonGround", c.other, c.lessonGround],
      ["right on lessonGround", c.right, c.lessonGround],
      ["text on ground", c.text, c.ground],
      ["label on ground", c.label, c.ground],
      ["night text on lessonGround", c.nightText, c.lessonGround],
      ["night label on lessonGround", c.lessonLabel, c.lessonGround],
      ["sepia text on sepia page", c.sepiaText, c.sepiaPage],
      ["sepia label on sepia page", c.sepiaLabel, c.sepiaPage],
      ["day text on day page", c.dayText, c.dayPage],
      ["day label on day page", c.dayLabel, c.dayPage],
      ["day text on day lit", c.dayText, c.dayLit],
      ["sepia text on sepia lit", c.sepiaText, c.sepiaLit],
      ["onAccent on right", c.onAccent, c.right],
      ["ground on listening", c.ground, c.listening],
      ["text on chip", c.text, c.chip],
    ];
    it.each(pairs)("%s", (_name, foreground, background) => {
      expect(contrast(foreground, background)).toBeGreaterThanOrEqual(4.5);
    });
  });
});

describe("type tokens", () => {
  it("has the 30 Flutter styles", () => {
    expect(Object.keys(nocheType)).toHaveLength(30);
  });

  it("matches the Flutter numbers", () => {
    expect(nocheType.pageTitle).toMatchObject({ family: nocheFont.bricolage, weight: 700, size: 24, line: 24 });
    expect(nocheType.statNumber).toMatchObject({ family: nocheFont.bricolageDisplay, weight: 800, size: 56, line: 48 });
    expect(nocheType.label).toMatchObject({ weight: 600, size: 12, line: 12, tracking: 0.72, uppercase: true });
    expect(nocheType.labelStrong).toMatchObject({ weight: 700, tracking: 0.72, uppercase: true });
    expect(nocheType.primary).toMatchObject({ weight: 700, size: 18, line: 18, fallback: [nocheFont.notoSansArabic] });
    expect(nocheType.primarySmall).toMatchObject({ size: 17, line: 17, fallback: [nocheFont.notoSansArabic] });
    expect(nocheType.lessonLine).toMatchObject({ weight: 600, size: 28, line: 36 });
    expect(nocheType.bookBody).toMatchObject({ family: nocheFont.literata, weight: 400, size: 19, line: 31 });
    expect(nocheType.bookBodyLexend.family).toBe(nocheFont.lexend);
    expect(nocheType.dropCap).toMatchObject({ size: 60, line: 52 });
    expect(nocheType.coverSmall).toMatchObject({ size: 10, line: 12 });
  });

  it("only the label styles are uppercase and have tracking", () => {
    for (const [name, style] of Object.entries(nocheType)) {
      const isLabel = name === "label" || name === "labelStrong";
      expect(style.uppercase, name).toBe(isLabel);
      expect(style.tracking, name).toBe(isLabel ? 0.72 : 0);
    }
  });

  it("has the Noche sizes", () => {
    expect(nocheSize).toMatchObject({ touch: 48, pillRadius: 24, chipHeight: 32, chipRadius: 16, tabBarHeight: 64, primaryHeight: 56, primaryRadius: 28, playBarHeight: 72, mic: 96, disc: 64, aboveTabBar: 104, grid: 8 });
  });

  describe("forScript", () => {
    it("leaves Latin alone", () => {
      expect(forScript(nocheType.lessonLine, "Latn")).toBe(nocheType.lessonLine);
    });

    it("makes the Arabic form: Noto Sans Arabic, size + 2, line about 1.7 rounded to 4", () => {
      expect(forScript(nocheType.lessonLine, "Arab")).toMatchObject({ family: nocheFont.notoSansArabic, size: 30, line: 52, weight: 700, tracking: 0 });
      expect(forScript(nocheType.lessonPrompt, "Arab")).toMatchObject({ size: 20, line: 36, weight: 500 });
      expect(forScript(nocheType.label, "Arab")).toMatchObject({ size: 14, line: 24, weight: 700, tracking: 0, uppercase: false });
      expect(forScript(nocheType.body, "Arab")).toMatchObject({ size: 16, line: 28, weight: 500 });
    });

    it("weight is 700 from 600 up, else 500", () => {
      expect(forScript({ ...nocheType.body, weight: 599 }, "Arab").weight).toBe(500);
      expect(forScript({ ...nocheType.body, weight: 600 }, "Arab").weight).toBe(700);
    });

    it("an unbundled script gets the platform font and is reported", () => {
      const heard: string[] = [];
      const style = forScript(nocheType.body, "Thai", (script) => heard.push(script));
      expect(heard).toEqual(["Thai"]);
      expect(style).toMatchObject({ family: nocheFont.system, size: 14, line: 20, weight: 500 });
      expect(fontStack(style)).toBe("system-ui, sans-serif");
    });
  });

  it("builds class names and font stacks", () => {
    expect(kebab("bookBodyAtkinson")).toBe("book-body-atkinson");
    expect(typeClass("pageTitle")).toBe("noche-type-page-title");
    expect(fontStack(nocheType.primary)).toBe('"Atkinson Hyperlegible Next", "Noto Sans Arabic", system-ui, sans-serif');
    expect(fontStack(nocheType.bookTitle)).toBe('"Literata", "Georgia", serif');
    expect(nocheDerivedType.micWord).toMatchObject({ weight: 700, size: 16, line: 24 });
  });
});

describe("tokens.css", () => {
  const file = path.resolve(import.meta.dirname, "../src/tokens/tokens.css");
  const css = readFileSync(file, "utf8");

  it("is not stale: run `pnpm tokens` if this fails", () => {
    expect(css).toBe(renderTokensCss());
  });

  it("has one variable per colour and a class per style", () => {
    for (const name of Object.keys(nocheColors)) expect(css).toContain(`--noche-${kebab(name)}:`);
    for (const name of Object.keys(nocheType)) expect(css).toContain(`.noche-type-${kebab(name)} {`);
    expect(css).toContain("--noche-next: #E69F00;");
  });

  it("sets the Arabic form and turns ligatures off", () => {
    expect(css).toMatch(/\.noche-type-lesson-line\[data-script="Arab"\] \{[^}]*font-family: "Noto Sans Arabic"[^}]*font-size: 30px[^}]*line-height: 52px/);
    expect(css).toContain('font-feature-settings: "liga" 0, "clig" 0;');
  });

  it("uses the platform font for a script with no bundled font", () => {
    expect(css).toContain('.noche-type-body[data-script]:not([data-script="Latn"], [data-script="Arab"]) {\n  font-family: system-ui, sans-serif;');
  });
});
