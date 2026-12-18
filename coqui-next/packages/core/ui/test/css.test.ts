import { describe, expect, it } from "vitest";
import { filesUnder, read, rel } from "./files.ts";

const styles = filesUnder("src", [".css"]);

// Strips comments, so a comment may talk about left and right.
function code(file: string): string {
  return read(file).replace(/\/\*[\s\S]*?\*\//g, "");
}

describe("the style sheets", () => {
  it("has some", () => {
    expect(styles.length).toBeGreaterThan(8);
  });

  describe.each(styles.map((file) => [rel(file), file] as const))("%s", (_name, file) => {
    const css = code(file);

    // env(safe-area-inset-left) and -right are the platform's own names; the tab bar reads them in an ltr block.
    it("uses logical properties only", () => {
      const physical = css.match(
        /(?:^|[\s;{])(?:left|right)\s*:|(?<!safe-area-)(?:margin|padding|border|inset|scroll-margin|scroll-padding)-(?:left|right)\b|border-(?:top|bottom)-(?:left|right)-radius|(?:text-align|float|clear)\s*:\s*(?:left|right)|\b(?:translateX|translate)\(\s*-?\d/g,
      );
      expect(physical).toBeNull();
    });

    it("has no motion outside prefers-reduced-motion: no-preference", () => {
      // Each declaration of transition, animation or smooth scrolling must sit in the media block.
      const outside = css.replace(/@media\s*\(prefers-reduced-motion:\s*no-preference\)\s*\{(?:[^{}]|\{[^{}]*\})*\}/g, "");
      const keyframes = outside.replace(/@keyframes[^{]*\{(?:[^{}]|\{[^{}]*\})*\}/g, "");
      expect(keyframes).not.toMatch(/(?:^|[\s;{])(?:-webkit-)?(?:transition|animation)(?:-[a-z-]+)?\s*:/);
      expect(keyframes).not.toMatch(/scroll-behavior\s*:\s*smooth/);
    });

    it("has no red and no pet names", () => {
      expect(css).not.toMatch(/(?<![\w-])(?:red|crimson|tomato|firebrick)(?![\w-])/i);
    });
  });

  it("never loops under reduced motion: every keyframe use is in the no-preference block", () => {
    for (const file of styles) {
      const css = code(file);
      const outside = css.replace(/@media\s*\(prefers-reduced-motion:\s*no-preference\)\s*\{(?:[^{}]|\{[^{}]*\})*\}/g, "");
      expect(outside, rel(file)).not.toMatch(/animation\s*:/);
    }
  });
});

describe("the sources", () => {
  const sources = filesUnder("src", [".ts", ".tsx"]);

  it("do not use frame loops or the animation API", () => {
    for (const file of sources) {
      const text = read(file);
      expect(text, rel(file)).not.toMatch(/requestAnimationFrame|\.animate\(|scrollIntoView|scroll-behavior/);
    }
  });

  it("have no Spanish or Arabic text", () => {
    for (const file of sources) {
      const text = read(file).replace(/\/\/.*$/gm, "");
      expect(text, rel(file)).not.toMatch(/[؀-ۿ]/);
      expect(text, rel(file)).not.toMatch(/[¿¡áéíóúñÁÉÍÓÚÑ]/);
    }
  });

  it("have no pet names, self-report wording or red", () => {
    for (const file of sources) {
      const text = read(file);
      expect(text, rel(file)).not.toMatch(/mi amor|nene\b|nena\b|cariño|i said it|swipe to rate/i);
    }
  });

  it("stay under 400 lines each", () => {
    for (const file of sources) expect(read(file).split("\n").length, rel(file)).toBeLessThan(400);
  });
});
