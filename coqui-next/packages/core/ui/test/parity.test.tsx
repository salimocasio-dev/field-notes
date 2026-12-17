import { screen } from "@testing-library/react";
import path from "node:path";
import { describe, expect, it } from "vitest";
import { nocheDerivedType } from "../src/tokens/type.ts";
import { NocheScreen } from "../src/screen/NocheScreen.tsx";
import { packageRoot, read } from "./files.ts";
import { renderScreen } from "./render.tsx";

const css = (file: string): string => read(path.join(packageRoot, "src", file)).replace(/\/\*[\s\S]*?\*\//g, "");

/** The declarations of the first rule whose selector is exactly `selector`. */
function rule(file: string, selector: string): string {
  const text = css(file);
  const found = text.split("}").find((part) => part.split("{")[0]?.trim() === selector);
  if (found === undefined) throw new Error(`no rule ${selector} in ${file}`);
  return found.split("{")[1] ?? "";
}

describe("one-line labels are not cut", () => {
  const pad = /padding-block:\s*0\.25em/;
  const pull = /margin-block:\s*-0\.25em/;
  it.each([
    ["controls/controls.css", ".noche-label"],
    ["tag/tag.css", ".noche-tag__name"],
    ["sheet/sheet.css", ".noche-sheet__title"],
    ["mic/mic.css", ".noche-mic__word"],
    ["tabbar/tabbar.css", ".noche-tab-bar__label"],
  ])("%s %s has room for tails and accents and keeps its layout size", (file, selector) => {
    const body = rule(file, selector);
    expect(body).toMatch(pad);
    expect(body).toMatch(pull);
  });

  it("the tag's reveal fills the chip, so only the width is clipped", () => {
    expect(rule("tag/tag.css", ".noche-tag__reveal")).toMatch(/align-self:\s*stretch/);
    expect(rule("tag/tag.css", ".noche-tag__clip")).toMatch(/block-size:\s*100%/);
  });
});

describe("the sheet", () => {
  it("slides the surface over pageIn and fades the scrim over move", () => {
    const sheet = css("sheet/sheet.css");
    expect(sheet).toMatch(/\.noche-sheet\[open\] \.noche-sheet__surface \{\s*animation: noche-sheet-in var\(--noche-motion-page-in\) var\(--noche-ease-enter\)/);
    expect(sheet).toMatch(/\.noche-sheet\[open\]::backdrop \{\s*animation: noche-scrim-in var\(--noche-motion-move\) var\(--noche-ease-enter\)/);
  });
});

describe("the root", () => {
  it("draws grayscale text, and a bare form control takes the text style at zero specificity", () => {
    const base = css("tokens/base.css");
    expect(base).toMatch(/-webkit-font-smoothing:\s*antialiased/);
    expect(base).toMatch(/-moz-osx-font-smoothing:\s*grayscale/);
    expect(base).toMatch(/:where\(\.noche-root\) :where\(button, input, select, textarea\) \{\s*color: inherit;\s*font: inherit;\s*\}/);
  });
});

describe("derived type styles", () => {
  it("has the switch row and large segment styles", () => {
    expect(nocheDerivedType.switchLabel).toMatchObject({ weight: 600, size: 15, line: 20 });
    expect(nocheDerivedType.switchSubtitle).toMatchObject({ weight: 500, size: 12, line: 16 });
    expect(nocheDerivedType.segmentLarge).toMatchObject({ weight: 600, size: 16, line: 16 });
    expect(nocheDerivedType.segmentLargeStrong).toMatchObject({ weight: 700, size: 16, line: 16 });
  });

  it("are in the generated style sheet", () => {
    const tokens = css("tokens/tokens.css");
    for (const name of ["switch-label", "switch-subtitle", "segment-large", "segment-large-strong"]) expect(tokens).toContain(`.noche-type-${name} {`);
  });
});

describe("NocheScreen clearsTabBar", () => {
  it("is off by default and marks the screen when on", () => {
    renderScreen(<NocheScreen as="section">Plain</NocheScreen>);
    expect(screen.getByText("Plain")).not.toHaveAttribute("data-clears-tab-bar");
    renderScreen(
      <NocheScreen as="div" clearsTabBar>
        Clear
      </NocheScreen>,
    );
    expect(screen.getByText("Clear")).toHaveAttribute("data-clears-tab-bar", "true");
  });

  it("pads the bottom by the tab bar clearance plus the home bar", () => {
    expect(rule("screen/screen.css", '.noche-screen[data-clears-tab-bar="true"]')).toMatch(
      /padding-block-end:\s*calc\(var\(--noche-size-above-tab-bar\) \+ env\(safe-area-inset-bottom, 0px\)\)/,
    );
  });
});
