import { act, render, renderHook } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { nocheLoops, nocheMotion } from "../src/motion/motion.ts";
import { prefersReducedMotion, useNocheMotion, useReducedMotion } from "../src/motion/useReducedMotion.ts";
import { mockReducedMotion } from "./media.ts";

afterEach(() => {
  vi.unstubAllGlobals();
});

describe("motion tokens", () => {
  it("normal has the Flutter numbers", () => {
    expect(nocheMotion.normal).toMatchObject({
      press: 90,
      pressBack: 140,
      quick: 140,
      move: 220,
      pageIn: 320,
      pageOut: 200,
      settle: 480,
      stagger: 30,
      nextDelay: 80,
      hop: 200,
      enter: "cubic-bezier(0.2, 0, 0, 1)",
      travel: "cubic-bezier(0.4, 0, 0.2, 1)",
      exit: "cubic-bezier(0.4, 0, 1, 1)",
      row: 8,
      tab: 16,
      page: 24,
      pressScale: 0.97,
      pressScaleDisc: 0.94,
      pressDim: 0.1,
      followAfter: 60,
      swapAfter: 100,
      rowsAfter: 120,
      lockHold: 1400,
      loops: true,
      reduced: false,
    });
    expect(nocheLoops).toEqual({ thinkingCycle: 900, levelCycle: 640 });
  });

  it("reduced has the Flutter numbers: no travel, no press scale, no loops", () => {
    expect(nocheMotion.reduced).toMatchObject({
      press: 140,
      move: 140,
      stagger: 0,
      nextDelay: 0,
      hop: 0,
      row: 0,
      tab: 0,
      page: 0,
      pressScale: 1,
      pressScaleDisc: 1,
      pressDim: 0.1,
      loops: false,
      reduced: true,
    });
  });
});

describe("reduced motion", () => {
  it("is true with no matchMedia: nothing moves", () => {
    expect(prefersReducedMotion()).toBe(true);
    expect(renderHook(() => useReducedMotion()).result.current).toBe(true);
  });

  it("follows the system setting live", () => {
    const media = mockReducedMotion(false);
    const { result } = renderHook(() => ({ reduced: useReducedMotion(), tokens: useNocheMotion() }));
    expect(result.current.reduced).toBe(false);
    expect(result.current.tokens).toBe(nocheMotion.normal);
    act(() => {
      media.set(true);
    });
    expect(result.current.reduced).toBe(true);
    expect(result.current.tokens).toBe(nocheMotion.reduced);
    act(() => {
      media.set(false);
    });
    expect(result.current.reduced).toBe(false);
  });

  it("stops listening when the component goes", () => {
    const media = mockReducedMotion(false);
    const seen: boolean[] = [];
    function Probe() {
      seen.push(useReducedMotion());
      return null;
    }
    const { unmount } = render(<Probe />);
    unmount();
    const before = seen.length;
    media.set(true);
    expect(seen).toHaveLength(before);
  });
});
