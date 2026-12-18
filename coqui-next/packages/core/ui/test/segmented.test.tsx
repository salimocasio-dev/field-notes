import { fireEvent, screen } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";
import { NocheSegmented } from "../src/segmented/NocheSegmented.tsx";
import type { NocheSegmentOption } from "../src/segmented/NocheSegmented.tsx";
import { arabic, renderScreen } from "./render.tsx";

const three: readonly NocheSegmentOption<string>[] = [
  { value: "a", label: "Alpha" },
  { value: "b", label: "Beta" },
  { value: "c", label: "Gamma" },
];

describe("NocheSegmented roles", () => {
  it("is a radiogroup of radios by default, named by ariaLabel", () => {
    renderScreen(<NocheSegmented options={three} selected="b" onChange={vi.fn()} ariaLabel="Speed" />);
    expect(screen.getByRole("radiogroup", { name: "Speed" })).toBeInTheDocument();
    expect(screen.getAllByRole("radio")).toHaveLength(3);
    expect(screen.getByRole("radio", { name: "Beta" })).toHaveAttribute("aria-checked", "true");
    expect(screen.getByRole("radio", { name: "Alpha" })).toHaveAttribute("aria-checked", "false");
    for (const radio of screen.getAllByRole("radio")) expect(radio).toHaveAttribute("type", "button");
  });

  it("is a tablist of tabs with aria-selected", () => {
    renderScreen(<NocheSegmented options={three} selected="c" role="tablist" onChange={vi.fn()} ariaLabel="Skills" />);
    expect(screen.getByRole("tablist", { name: "Skills" })).toBeInTheDocument();
    expect(screen.getByRole("tab", { name: "Gamma" })).toHaveAttribute("aria-selected", "true");
    expect(screen.getByRole("tab", { name: "Alpha" })).toHaveAttribute("aria-selected", "false");
    expect(screen.getByRole("tab", { name: "Alpha" })).not.toHaveAttribute("aria-checked");
  });

  it("an icon option is named by its ariaLabel", () => {
    renderScreen(
      <NocheSegmented
        options={[
          { value: 1, icon: "lineSpacingTight", ariaLabel: "Tight" },
          { value: 2, icon: "lineSpacingLoose", ariaLabel: "Loose", iconSize: 18 },
        ]}
        selected={1}
        onChange={vi.fn()}
        ariaLabel="Spacing"
      />,
    );
    expect(screen.getByRole("radio", { name: "Tight" })).toBeInTheDocument();
    expect(screen.getByRole("radio", { name: "Loose" }).querySelector("svg")).toHaveAttribute("width", "18");
    expect(screen.getByRole("radio", { name: "Tight" }).querySelector("svg")).toHaveAttribute("width", "22");
    expect(screen.getByRole("radio", { name: "Tight" })).toHaveAttribute("data-labelled", "false");
  });

  it("an option with a label and an icon draws both", () => {
    renderScreen(<NocheSegmented options={[{ value: "a", label: "Listening", icon: "headphones" }]} selected="a" onChange={vi.fn()} ariaLabel="x" />);
    const radio = screen.getByRole("radio", { name: "Listening" });
    expect(radio.querySelector("svg")).not.toBeNull();
    expect(radio).toHaveAttribute("data-labelled", "true");
  });
});

describe("NocheSegmented look", () => {
  it("selected is strong, the others plain, muted ones say so", () => {
    renderScreen(
      <NocheSegmented
        options={[
          { value: "a", label: "Alpha" },
          { value: "b", label: "Beta", muted: true },
        ]}
        selected="a"
        onChange={vi.fn()}
        ariaLabel="x"
      />,
    );
    expect(screen.getByText("Alpha")).toHaveClass("noche-type-button-strong");
    expect(screen.getByText("Beta")).toHaveClass("noche-type-button");
    expect(screen.getByRole("radio", { name: "Beta" })).toHaveAttribute("data-muted", "true");
    expect(screen.getByRole("radio", { name: "Alpha" })).toHaveAttribute("data-muted", "false");
  });

  it("large uses the 16 px styles", () => {
    renderScreen(<NocheSegmented options={three} selected="a" large onChange={vi.fn()} ariaLabel="x" />);
    expect(screen.getByText("Alpha")).toHaveClass("noche-type-segment-large-strong");
    expect(screen.getByText("Beta")).toHaveClass("noche-type-segment-large");
  });

  it("compact is marked, and the thumb sits at the selected index of the count", () => {
    const { container } = renderScreen(<NocheSegmented options={three} selected="c" compact onChange={vi.fn()} ariaLabel="x" />);
    expect(screen.getByRole("radiogroup")).toHaveAttribute("data-compact", "true");
    const track = container.querySelector<HTMLElement>(".noche-segmented__track");
    expect(track?.style.getPropertyValue("--segment-index")).toBe("2");
    expect(track?.style.getPropertyValue("--segment-count")).toBe("3");
    expect(container.querySelectorAll(".noche-segmented__thumb")).toHaveLength(1);
  });

  it("draws no thumb when nothing is selected, and the first option is the tab stop", () => {
    const { container } = renderScreen(<NocheSegmented options={three} selected="zzz" onChange={vi.fn()} ariaLabel="x" />);
    expect(container.querySelector(".noche-segmented__thumb")).toBeNull();
    expect(screen.getByRole("radio", { name: "Alpha" })).toHaveAttribute("tabindex", "0");
    expect(screen.getByRole("radio", { name: "Beta" })).toHaveAttribute("tabindex", "-1");
  });

  it("course text carries its language", () => {
    renderScreen(<NocheSegmented options={[{ value: "a", label: "بطيء", course: arabic }]} selected="a" onChange={vi.fn()} ariaLabel="x" />, "rtl");
    const label = screen.getByText("بطيء");
    expect(label).toHaveAttribute("lang", "ar");
    expect(label).toHaveAttribute("dir", "rtl");
    expect(label).toHaveAttribute("data-script", "Arab");
  });
});

describe("NocheSegmented choosing", () => {
  it("one option is in the Tab order: the selected one", () => {
    renderScreen(<NocheSegmented options={three} selected="b" onChange={vi.fn()} ariaLabel="x" />);
    expect(screen.getAllByRole("radio").map((radio) => radio.getAttribute("tabindex"))).toEqual(["-1", "0", "-1"]);
  });

  it("a click on another option calls onChange, and on the selected one does not", () => {
    const onChange = vi.fn();
    renderScreen(<NocheSegmented options={three} selected="b" onChange={onChange} ariaLabel="x" />);
    fireEvent.click(screen.getByRole("radio", { name: "Beta" }));
    expect(onChange).not.toHaveBeenCalled();
    fireEvent.click(screen.getByRole("radio", { name: "Gamma" }));
    expect(onChange).toHaveBeenCalledExactlyOnceWith("c");
  });

  it("works with numbers", () => {
    const onChange = vi.fn();
    renderScreen(
      <NocheSegmented
        options={[5, 10].map((value) => ({ value, label: String(value) }))}
        selected={5}
        onChange={onChange}
        ariaLabel="Minutes"
      />,
    );
    fireEvent.click(screen.getByRole("radio", { name: "10" }));
    expect(onChange).toHaveBeenCalledWith(10);
  });

  function press(key: string, from = "Beta"): void {
    fireEvent.keyDown(screen.getByRole("radio", { name: from }), { key });
  }

  it("arrow keys, Home and End move the focus and the selection, and wrap round", () => {
    const onChange = vi.fn();
    renderScreen(<NocheSegmented options={three} selected="b" onChange={onChange} ariaLabel="x" />);
    press("ArrowRight");
    expect(onChange).toHaveBeenLastCalledWith("c");
    expect(screen.getByRole("radio", { name: "Gamma" })).toHaveFocus();
    press("ArrowLeft");
    expect(onChange).toHaveBeenLastCalledWith("a");
    press("ArrowLeft", "Alpha");
    expect(onChange).toHaveBeenLastCalledWith("c");
    press("ArrowRight", "Gamma");
    expect(onChange).toHaveBeenLastCalledWith("a");
    press("Home");
    expect(onChange).toHaveBeenLastCalledWith("a");
    press("End");
    expect(onChange).toHaveBeenLastCalledWith("c");
    expect(screen.getByRole("radio", { name: "Gamma" })).toHaveFocus();
  });

  it("Up is previous and Down is next in a radiogroup only", () => {
    const onChange = vi.fn();
    const { rerender } = renderScreen(<NocheSegmented options={three} selected="b" onChange={onChange} ariaLabel="x" />);
    press("ArrowDown");
    expect(onChange).toHaveBeenLastCalledWith("c");
    press("ArrowUp");
    expect(onChange).toHaveBeenLastCalledWith("a");
    onChange.mockClear();
    rerender(<NocheSegmented options={three} selected="b" role="tablist" onChange={onChange} ariaLabel="x" />);
    fireEvent.keyDown(screen.getByRole("tab", { name: "Beta" }), { key: "ArrowDown" });
    fireEvent.keyDown(screen.getByRole("tab", { name: "Beta" }), { key: "ArrowUp" });
    expect(onChange).not.toHaveBeenCalled();
  });

  it("Left and Right swap in a mirrored row", () => {
    const onChange = vi.fn();
    renderScreen(<NocheSegmented options={three} selected="b" onChange={onChange} ariaLabel="x" />, "rtl");
    // jsdom has no style sheets for dir, so the computed direction is given on the element itself.
    screen.getByRole("radiogroup").style.direction = "rtl";
    press("ArrowRight");
    expect(onChange).toHaveBeenLastCalledWith("a");
    press("ArrowLeft");
    expect(onChange).toHaveBeenLastCalledWith("c");
  });

  it("other keys do nothing and are not stopped; a key already selected does not call onChange", () => {
    const onChange = vi.fn();
    renderScreen(<NocheSegmented options={[{ value: "a", label: "Only" }]} selected="a" onChange={onChange} ariaLabel="x" />);
    const only = screen.getByRole("radio", { name: "Only" });
    expect(fireEvent.keyDown(only, { key: "x" })).toBe(true);
    fireEvent.keyDown(only, { key: "ArrowRight" });
    fireEvent.keyDown(only, { key: "Home" });
    expect(onChange).not.toHaveBeenCalled();
  });
});
