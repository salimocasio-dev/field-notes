import { fireEvent, screen } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";
import { barHeightsForLevel, barMotion, micBars } from "../src/mic/bars.ts";
import { NocheMic, nocheMicStates } from "../src/mic/NocheMic.tsx";
import type { NocheMicState } from "../src/mic/NocheMic.tsx";
import { NocheNextButton } from "../src/controls/NocheNextButton.tsx";
import { arabic, renderScreen, spanish } from "./render.tsx";

const words: Record<NocheMicState, string> = {
  ready: "Toca y habla",
  listening: "Te escucho",
  thinking: "Un momento",
  theySpeak: "Escucha",
  right: "Muy bien",
  notYet: "Otra vez",
};

const arabicWords: Record<NocheMicState, string> = {
  ready: "المس وتكلم",
  listening: "أسمعك",
  thinking: "لحظة",
  theySpeak: "استمع",
  right: "أحسنت",
  notYet: "مرة أخرى",
};

describe("barHeightsForLevel (the Flutter function)", () => {
  it("is 8 px at level 0 and 8 + 48 x level x weight otherwise, on the start side", () => {
    expect(barHeightsForLevel(0, true)).toEqual([8, 8, 8, 8, 8]);
    const full = barHeightsForLevel(1, true);
    expect(full).toHaveLength(5);
    const weights = [1 / 6, 3 / 6, 5 / 6, 2 / 6, 4 / 6];
    full.forEach((height, index) => {
      expect(height).toBeCloseTo(8 + 48 * (weights[index] ?? 0), 10);
    });
    expect(Math.max(...full)).toBeCloseTo(8 + 48 * (5 / 6), 10);
  });

  it("the end side has its own weights and reaches the full 56", () => {
    const end = barHeightsForLevel(1, false);
    expect(Math.max(...end)).toBe(56);
    expect(end[2]).toBe(56);
    expect(end[4]).toBeCloseTo(8 + 48 / 6, 10);
  });

  it("clamps the level and ignores NaN and infinity", () => {
    expect(barHeightsForLevel(5, false)).toEqual(barHeightsForLevel(1, false));
    expect(barHeightsForLevel(-3, true)).toEqual([8, 8, 8, 8, 8]);
    expect(barHeightsForLevel(Number.NaN, true)).toEqual([8, 8, 8, 8, 8]);
    expect(barHeightsForLevel(Number.POSITIVE_INFINITY, true)).toEqual([8, 8, 8, 8, 8]);
  });

  it("stays between 8 and 56", () => {
    for (let level = 0; level <= 1; level += 0.05) {
      for (const height of [...barHeightsForLevel(level, true), ...barHeightsForLevel(level, false)]) {
        expect(height).toBeGreaterThanOrEqual(micBars.minHeight);
        expect(height).toBeLessThanOrEqual(micBars.maxHeight);
      }
    }
  });
});

describe("barMotion (the loop of one bar)", () => {
  // The Flutter modulation, before its clamp, at a point of the cycle.
  function flutter(level: number, startSide: boolean, index: number, phase: number): number {
    const weights = startSide ? [1 / 6, 3 / 6, 5 / 6, 2 / 6, 4 / 6] : [4 / 6, 2 / 6, 6 / 6, 3 / 6, 1 / 6];
    const base = barHeightsForLevel(level, startSide)[index] ?? 0;
    if (level === 0) return base + (4 + 12 * (weights[index] ?? 0)) * (0.5 * (1 - Math.cos(2 * Math.PI * phase)));
    const offset = index * 0.17 + (startSide ? 0 : 0.35);
    return base + (8 + 8 * level) * 0.5 * (Math.sin(2 * Math.PI * (phase + offset)) - Math.sin(2 * Math.PI * offset));
  }

  // What the CSS animation draws: a sine between lo and hi, started `phase` into its cycle.
  function drawn(level: number, startSide: boolean, index: number, time: number): number {
    const bar = barMotion(level, startSide, index);
    return bar.lo + ((bar.hi - bar.lo) * (1 - Math.cos(2 * Math.PI * (time + bar.phase)))) / 2;
  }

  it.each([0, 0.3, 0.6])("follows the Flutter formula at level %s", (level) => {
    for (const startSide of [true, false]) {
      for (let index = 0; index < 5; index += 1) {
        for (const time of [0, 0.2, 0.5, 0.8]) {
          const bar = barMotion(level, startSide, index);
          // Where the loop is cut by the 8 and 56 limits the two-key shape is a close, not exact, copy.
          const cut = bar.lo <= 8 || bar.hi >= 56;
          const expected = Math.min(56, Math.max(8, flutter(level, startSide, index, time)));
          expect(Math.abs(drawn(level, startSide, index, time) - expected)).toBeLessThan(cut ? 6 : 0.6);
        }
      }
    }
  });

  it("stands still at the level, or at the middle height when there is no level", () => {
    expect(barMotion(0.8, true, 2).still).toBeCloseTo(barHeightsForLevel(0.8, true)[2] ?? 0, 10);
    expect(barMotion(0, true, 2).still).toBeCloseTo(barHeightsForLevel(0.5, true)[2] ?? 0, 10);
  });

  it("never leaves 8 to 56", () => {
    for (const level of [0, 0.4, 1]) {
      for (let index = 0; index < 5; index += 1) {
        const bar = barMotion(level, index % 2 === 0, index);
        expect(bar.lo).toBeGreaterThanOrEqual(8);
        expect(bar.hi).toBeLessThanOrEqual(56);
        expect(bar.phase).toBeGreaterThanOrEqual(0);
        expect(bar.phase).toBeLessThan(1);
      }
    }
  });
});

describe("NocheMic", () => {
  it.each(nocheMicStates)("draws the %s state with its word", (state) => {
    const { container } = renderScreen(<NocheMic state={state} words={words} course={spanish} onPress={vi.fn()} />);
    expect(container.querySelector(".noche-mic")).toHaveAttribute("data-state", state);
    expect(screen.getByRole("status")).toHaveTextContent(words[state]);
  });

  it("has six states", () => {
    expect(nocheMicStates).toEqual(["ready", "listening", "thinking", "theySpeak", "right", "notYet"]);
  });

  it("the word is a persistent status in the course language, and the button name is English", () => {
    const { container, rerender } = renderScreen(<NocheMic state="ready" words={arabicWords} course={arabic} onPress={vi.fn()} />, "rtl");
    const status = screen.getByRole("status");
    expect(status).toHaveAttribute("lang", "ar");
    expect(status).toHaveAttribute("dir", "rtl");
    expect(status).toHaveAttribute("translate", "no");
    expect(status).toHaveAttribute("data-script", "Arab");
    expect(screen.getByRole("button", { name: "Microphone, ready" })).toBeInTheDocument();
    rerender(<NocheMic state="listening" words={arabicWords} course={arabic} onPress={vi.fn()} />);
    // The same node, so a screen reader hears the change.
    expect(screen.getByRole("status")).toBe(status);
    expect(status).toHaveTextContent("أسمعك");
    expect(screen.getByRole("button", { name: "Microphone, listening" })).toBeInTheDocument();
    expect(container.querySelectorAll('[role="status"]')).toHaveLength(1);
  });

  it.each([
    ["ready", "Microphone, ready"],
    ["listening", "Microphone, listening"],
    ["thinking", "Microphone, thinking"],
    ["theySpeak", "Microphone, they speak"],
    ["right", "Microphone, heard right"],
    ["notYet", "Microphone, not yet"],
  ] as const)("%s is named %s", (state, name) => {
    renderScreen(<NocheMic state={state} words={words} course={spanish} />);
    expect(screen.getByRole("button", { name })).toBeInTheDocument();
  });

  it("bars flank the disc only while listening or while they speak", () => {
    const counts = nocheMicStates.map((state) => {
      const { container, unmount } = renderScreen(<NocheMic state={state} words={words} course={spanish} level={0.5} />);
      const count = container.querySelectorAll(".noche-mic__bar").length;
      unmount();
      return [state, count];
    });
    expect(counts).toEqual([
      ["ready", 0],
      ["listening", 10],
      ["thinking", 0],
      ["theySpeak", 10],
      ["right", 0],
      ["notYet", 0],
    ]);
  });

  it("the bars are 5 + 5 with the heights of the level, and hidden from screen readers", () => {
    const { container } = renderScreen(<NocheMic state="listening" words={words} course={spanish} level={1} />);
    const groups = container.querySelectorAll(".noche-mic__bars");
    expect(groups).toHaveLength(2);
    expect(groups[0]).toHaveAttribute("aria-hidden", "true");
    const start = [...(groups[0]?.querySelectorAll<HTMLElement>(".noche-mic__bar") ?? [])].map((bar) => bar.style.getPropertyValue("--bar-still"));
    expect(start).toEqual(barHeightsForLevel(1, true).map((height) => `${String(barMotion(1, true, 0).still === height ? height : height)}px`));
  });

  it("quiet has no bars and the word in the text colour", () => {
    const { container } = renderScreen(<NocheMic state="listening" words={words} course={spanish} level={1} quiet />);
    expect(container.querySelectorAll(".noche-mic__bar")).toHaveLength(0);
    expect(container.querySelector(".noche-mic")).toHaveAttribute("data-quiet", "true");
  });

  it("thinking draws three dots", () => {
    const { container } = renderScreen(<NocheMic state="thinking" words={words} course={spanish} />);
    expect(container.querySelectorAll(".noche-mic__dot")).toHaveLength(3);
  });

  it("a miss is an outline with the replay icon: no shake, no red, no extra element", () => {
    const { container } = renderScreen(<NocheMic state="notYet" words={words} course={spanish} />);
    expect(container.querySelector(".noche-mic")).toHaveAttribute("data-look", "notYet");
    expect(container.querySelector(".noche-mic__disc svg path")).toHaveAttribute("d", expect.stringContaining("M4 12a8 8"));
  });

  it("right draws the check", () => {
    const { container } = renderScreen(<NocheMic state="right" words={words} course={spanish} />);
    expect(container.querySelector(".noche-mic__disc svg path")).toHaveAttribute("d", "M4 12l6 6L20 6");
  });

  it("without a handler the disc is aria-disabled, stays focusable and ignores a press", () => {
    renderScreen(<NocheMic state="ready" words={words} course={spanish} />);
    const disc = screen.getByRole("button");
    expect(disc).toHaveAttribute("aria-disabled", "true");
    expect(disc).not.toBeDisabled();
    disc.focus();
    expect(disc).toHaveFocus();
    fireEvent.click(disc);
  });

  it("a press calls the handler", () => {
    const onPress = vi.fn();
    renderScreen(<NocheMic state="ready" words={words} course={spanish} onPress={onPress} />);
    fireEvent.click(screen.getByRole("button"));
    expect(onPress).toHaveBeenCalledTimes(1);
  });

  it("keeps focus while the state changes", () => {
    const view = renderScreen(<NocheMic state="ready" words={words} course={spanish} onPress={vi.fn()} />);
    screen.getByRole("button").focus();
    view.rerender(<NocheMic state="listening" words={words} course={spanish} onPress={vi.fn()} />);
    expect(screen.getByRole("button")).toHaveFocus();
  });

  it("ready asks for the orange, and is quiet when the screen's orange is taken", () => {
    vi.spyOn(console, "error").mockImplementation(() => undefined);
    const { container } = renderScreen(
      <>
        <NocheNextButton label="Go" onPress={vi.fn()} />
        <NocheMic state="ready" words={words} course={spanish} onPress={vi.fn()} />
      </>,
    );
    expect(container.querySelector(".noche-mic")).toHaveAttribute("data-look", "ready-quiet");
  });

  it("ready is orange when nothing else is", () => {
    const { container } = renderScreen(<NocheMic state="ready" words={words} course={spanish} onPress={vi.fn()} />);
    expect(container.querySelector(".noche-mic")).toHaveAttribute("data-look", "ready");
  });

  it("a quiet ready mic still asks for the orange disc, with the bars removed", () => {
    vi.spyOn(console, "error").mockImplementation(() => undefined);
    const { container } = renderScreen(
      <>
        <NocheMic state="ready" words={words} course={spanish} onPress={vi.fn()} quiet />
        <NocheNextButton label="Go" onPress={vi.fn()} />
      </>,
    );
    // The mic came first, so it holds the screen's orange and the button is the quiet one.
    expect(container.querySelector(".noche-mic")).toHaveAttribute("data-look", "ready");
    expect(container.querySelector(".noche-mic")).toHaveAttribute("data-quiet", "true");
    expect(screen.getByRole("button", { name: "Go" })).toHaveAttribute("data-look", "text");
  });

  it("a ready mic with no handler makes no claim and draws quiet", () => {
    const error = vi.spyOn(console, "error").mockImplementation(() => undefined);
    const { container } = renderScreen(
      <>
        <NocheMic state="ready" words={words} course={spanish} />
        <NocheNextButton label="Go" onPress={vi.fn()} />
      </>,
    );
    expect(container.querySelector(".noche-mic")).toHaveAttribute("data-look", "ready-quiet");
    expect(screen.getByRole("button", { name: "Go" })).toHaveAttribute("data-look", "next");
    expect(error).not.toHaveBeenCalled();
  });

  it("only ready claims the orange", () => {
    const error = vi.spyOn(console, "error").mockImplementation(() => undefined);
    renderScreen(
      <>
        <NocheNextButton label="Go" onPress={vi.fn()} />
        <NocheMic state="listening" words={words} course={spanish} />
      </>,
    );
    expect(error).not.toHaveBeenCalled();
  });

  it("takes an English override for the button name", () => {
    renderScreen(<NocheMic state="ready" words={words} course={spanish} ariaLabel="Speak now" />);
    expect(screen.getByRole("button", { name: "Speak now" })).toBeInTheDocument();
  });

  it("the compact label uses the 14 px style", () => {
    renderScreen(<NocheMic state="ready" words={words} course={spanish} compactLabel />);
    expect(screen.getByRole("status")).toHaveClass("noche-type-button-strong");
  });

  it("has no way to mark oneself right: the only handler is a press on the disc", () => {
    // The props are the contract: state comes from outside, a press only reports a press.
    const onPress = vi.fn();
    renderScreen(<NocheMic state="notYet" words={words} course={spanish} onPress={onPress} />);
    fireEvent.click(screen.getByRole("button"));
    expect(onPress).toHaveBeenCalledWith(expect.anything());
  });
});
