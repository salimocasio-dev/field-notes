import { screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import { NocheProgressBar } from "../src/progress/NocheProgressBar.tsx";
import { renderScreen } from "./render.tsx";

describe("NocheProgressBar", () => {
  it("with a label is a progress bar with a rounded percent", () => {
    renderScreen(<NocheProgressBar value={0.376} label="Reading" />);
    const bar = screen.getByRole("progressbar", { name: "Reading" });
    expect(bar).toHaveAttribute("aria-valuemin", "0");
    expect(bar).toHaveAttribute("aria-valuemax", "100");
    expect(bar).toHaveAttribute("aria-valuenow", "38");
  });

  it("without a label it is hidden from screen readers", () => {
    const { container } = renderScreen(<NocheProgressBar value={0.5} />);
    expect(screen.queryByRole("progressbar")).toBeNull();
    expect(container.querySelector(".noche-progress")).toHaveAttribute("aria-hidden", "true");
  });

  it.each([
    [-1, "0", 0],
    [2, "100", 1],
    [Number.NaN, "0", 0],
    [Number.POSITIVE_INFINITY, "0", 0],
    [Number.NEGATIVE_INFINITY, "0", 0],
    [0.5, "50", 0.5],
  ])("value %s reads %s percent", (value, percent, fraction) => {
    const { container } = renderScreen(<NocheProgressBar value={value} label="x" />);
    expect(screen.getByRole("progressbar")).toHaveAttribute("aria-valuenow", percent);
    expect(container.querySelector<HTMLElement>(".noche-progress")?.style.getPropertyValue("--progress")).toBe(String(fraction));
  });

  it("defaults to the text tone and 8 high, and has a thin form and the other tones", () => {
    const { container } = renderScreen(
      <>
        <NocheProgressBar value={0.1} />
        <NocheProgressBar value={0.1} tone="next" thin />
        <NocheProgressBar value={0.1} tone="listening" />
        <NocheProgressBar value={0.1} tone="right" />
        <NocheProgressBar value={0.1} tone="bar" />
      </>,
    );
    const bars = [...container.querySelectorAll(".noche-progress")];
    expect(bars.map((bar) => bar.getAttribute("data-tone"))).toEqual(["text", "next", "listening", "right", "bar"]);
    expect(bars.map((bar) => bar.getAttribute("data-thin"))).toEqual(["false", "true", "false", "false", "false"]);
  });
});
