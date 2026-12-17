import { fireEvent, screen } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";
import { NocheSectionLabel } from "../src/rows/NocheSectionLabel.tsx";
import { NocheSwitchRow } from "../src/rows/NocheSwitchRow.tsx";
import { arabic, renderScreen, spanish } from "./render.tsx";

describe("NocheSwitchRow", () => {
  it("is one switch button named by its label and described by its subtitle", () => {
    renderScreen(<NocheSwitchRow label="Read aloud" subtitle="The voice follows" checked onChange={vi.fn()} />);
    const row = screen.getByRole("switch", { name: "Read aloud" });
    expect(row.tagName).toBe("BUTTON");
    expect(row).toHaveAttribute("type", "button");
    expect(row).toHaveAttribute("aria-checked", "true");
    expect(row).toHaveAccessibleDescription("The voice follows");
    expect(screen.getAllByRole("switch")).toHaveLength(1);
  });

  it("has no description without a subtitle", () => {
    renderScreen(<NocheSwitchRow label="Read aloud" checked={false} onChange={vi.fn()} />);
    const row = screen.getByRole("switch");
    expect(row).not.toHaveAttribute("aria-describedby");
    expect(row).toHaveAttribute("aria-checked", "false");
    expect(row).toHaveAttribute("data-subtitle", "false");
  });

  it("a press anywhere on the row asks for the opposite", () => {
    const onChange = vi.fn();
    const { rerender } = renderScreen(<NocheSwitchRow label="Read aloud" checked={false} onChange={onChange} />);
    fireEvent.click(screen.getByText("Read aloud"));
    expect(onChange).toHaveBeenLastCalledWith(true);
    rerender(<NocheSwitchRow label="Read aloud" checked onChange={onChange} />);
    fireEvent.click(screen.getByRole("switch"));
    expect(onChange).toHaveBeenLastCalledWith(false);
  });

  it("is disabled without onChange and says nothing when pressed", () => {
    renderScreen(<NocheSwitchRow label="Read aloud" checked />);
    const row = screen.getByRole("switch");
    expect(row).toBeDisabled();
    fireEvent.click(row);
    expect(row).toHaveAttribute("aria-checked", "true");
  });

  it("draws the top line unless asked not to", () => {
    renderScreen(
      <>
        <NocheSwitchRow label="One" checked={false} onChange={vi.fn()} />
        <NocheSwitchRow label="Two" checked={false} showTopBorder={false} onChange={vi.fn()} />
      </>,
    );
    expect(screen.getByRole("switch", { name: "One" })).toHaveAttribute("data-top-border", "true");
    expect(screen.getByRole("switch", { name: "Two" })).toHaveAttribute("data-top-border", "false");
  });

  it("uses the switch text styles", () => {
    renderScreen(<NocheSwitchRow label="Read aloud" subtitle="The voice follows" checked onChange={vi.fn()} />);
    expect(screen.getByText("Read aloud")).toHaveClass("noche-type-switch-label");
    expect(screen.getByText("The voice follows")).toHaveClass("noche-type-switch-subtitle");
  });

  it("a course label and subtitle carry their language", () => {
    renderScreen(<NocheSwitchRow label="قراءة" subtitle="الصوت" course={arabic} checked onChange={vi.fn()} />, "rtl");
    for (const text of ["قراءة", "الصوت"]) {
      const node = screen.getByText(text);
      expect(node).toHaveAttribute("lang", "ar");
      expect(node).toHaveAttribute("dir", "rtl");
      expect(node).toHaveAttribute("translate", "no");
      expect(node).toHaveAttribute("data-script", "Arab");
    }
  });

  it("two rows do not share ids", () => {
    renderScreen(
      <>
        <NocheSwitchRow label="One" subtitle="a" checked onChange={vi.fn()} />
        <NocheSwitchRow label="Two" subtitle="b" checked onChange={vi.fn()} />
      </>,
    );
    expect(screen.getByRole("switch", { name: "Two" })).toHaveAccessibleDescription("b");
    expect(screen.getByRole("switch", { name: "One" })).toHaveAccessibleDescription("a");
  });
});

describe("NocheSectionLabel", () => {
  it("is a level 2 heading by default with a 16 px gap below", () => {
    renderScreen(<NocheSectionLabel label="Today" />);
    const heading = screen.getByRole("heading", { level: 2, name: "Today" });
    expect(heading).toHaveClass("noche-type-label", "noche-section-label");
    expect(heading).toHaveStyle({ marginBlockEnd: "16px" });
  });

  it.each(["h3", "div", "span"] as const)("can be a %s", (as) => {
    renderScreen(<NocheSectionLabel label="Today" as={as} bottomGap={4} />);
    const node = screen.getByText("Today");
    expect(node.tagName).toBe(as.toUpperCase());
    expect(node).toHaveStyle({ marginBlockEnd: "4px" });
  });

  it("puts the trailing piece beside the heading, outside it", () => {
    renderScreen(<NocheSectionLabel label="Today" trailing={<button type="button">More</button>} bottomGap={8} />);
    const heading = screen.getByRole("heading", { name: "Today" });
    const more = screen.getByRole("button", { name: "More" });
    expect(heading).not.toContainElement(more);
    expect(heading.parentElement).toBe(more.parentElement);
    expect(heading.parentElement).toHaveClass("noche-section-row");
    expect(heading.parentElement).toHaveStyle({ marginBlockEnd: "8px" });
  });

  it("course text carries its language", () => {
    renderScreen(<NocheSectionLabel label="Hoy" course={spanish} />);
    expect(screen.getByRole("heading")).toHaveAttribute("lang", "es");
    expect(screen.getByRole("heading")).toHaveAttribute("translate", "no");
  });
});
