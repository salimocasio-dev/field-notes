import { render } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import { nocheIcons, nocheTouchApp, svgCircle, svgRect } from "../src/icons/icons.ts";
import { NocheIcon } from "../src/icons/NocheIcon.tsx";

describe("icons", () => {
  it("has the 33 board icons", () => {
    expect(Object.keys(nocheIcons)).toHaveLength(33);
    for (const [name, icon] of Object.entries(nocheIcons)) {
      expect(icon.viewBox, name).toBe(24);
      expect(icon.shapes.length, name).toBeGreaterThan(0);
    }
  });

  it("only the back chevron mirrors", () => {
    const mirrored = Object.entries(nocheIcons).filter(([, icon]) => icon.matchTextDirection).map(([name]) => name);
    expect(mirrored).toEqual(["back"]);
  });

  it("draws the Flutter strokes", () => {
    expect(nocheIcons.map.strokeWidth).toBe(2.2);
    expect(nocheIcons.close.strokeWidth).toBe(2.5);
    expect(nocheIcons.check.strokeWidth).toBe(3.5);
    expect(nocheIcons.play.shapes[0]).toMatchObject({ fill: true, stroke: false });
    expect(nocheIcons.bookmark.shapes[0]).toMatchObject({ fill: true, stroke: true });
    expect(nocheTouchApp.shapes[0]?.fill).toBe(true);
  });

  it("builds rect and circle path data", () => {
    expect(svgRect(9, 3, 6, 11, 3)).toBe("M12 3H12A3 3 0 0 1 15 6V11A3 3 0 0 1 12 14H12A3 3 0 0 1 9 11V6A3 3 0 0 1 12 3Z");
    expect(svgCircle(12, 8, 4)).toBe("M8 8A4 4 0 1 0 16 8A4 4 0 1 0 8 8Z");
  });

  it("draws an inline svg in currentColor, hidden from screen readers", () => {
    const { container } = render(<NocheIcon icon="lock" size={20} />);
    const svg = container.querySelector("svg");
    expect(svg).toHaveAttribute("aria-hidden", "true");
    expect(svg).toHaveAttribute("width", "20");
    expect(svg).toHaveAttribute("viewBox", "0 0 24 24");
    expect(svg).toHaveAttribute("stroke", "currentColor");
    expect(svg).toHaveAttribute("focusable", "false");
    expect(container.querySelectorAll("path")).toHaveLength(2);
  });

  it("can carry a name", () => {
    const { getByRole } = render(<NocheIcon icon="speaker" label="Hear it" />);
    expect(getByRole("img", { name: "Hear it" })).toBeInTheDocument();
  });

  it("marks only the mirrored icon, and a stroke override works", () => {
    const { container } = render(
      <>
        <NocheIcon icon="back" />
        <NocheIcon icon="check" strokeWidth={3} />
      </>,
    );
    const svgs = container.querySelectorAll("svg");
    expect(svgs[0]?.parentElement).toHaveAttribute("data-mirror", "true");
    expect(svgs[1]?.parentElement).not.toHaveAttribute("data-mirror");
    expect(svgs[1]?.querySelector("path")).toHaveAttribute("stroke-width", "3");
  });

  it("a filled icon draws no stroke", () => {
    const { container } = render(<NocheIcon icon="play" />);
    expect(container.querySelector("path")).toHaveAttribute("stroke", "none");
    expect(container.querySelector("path")).toHaveAttribute("fill", "currentColor");
  });
});
