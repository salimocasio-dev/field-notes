import { act, fireEvent, screen } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";
import { NocheTabBar, nocheTabs } from "../src/tabbar/NocheTabBar.tsx";
import type { NocheTabId } from "../src/tabbar/NocheTabBar.tsx";
import { arabic, renderScreen, spanish } from "./render.tsx";

const names: Readonly<Record<NocheTabId, string>> = { library: "Biblioteca", words: "Palabras", map: "Mapa", speak: "Hablar", me: "Yo" };
const arabicNames: Readonly<Record<NocheTabId, string>> = { library: "المكتبة", words: "الكلمات", map: "الخريطة", speak: "تحدث", me: "أنا" };

describe("NocheTabBar", () => {
  it("lists the five tabs in a fixed order", () => {
    expect(nocheTabs).toEqual(["library", "words", "map", "speak", "me"]);
  });

  it("is an English-named tablist of five tabs, in order, each named by its text", () => {
    renderScreen(<NocheTabBar selected="words" names={names} course={spanish} onSelect={vi.fn()} />);
    expect(screen.getByRole("tablist", { name: "Tabs" })).toBeInTheDocument();
    expect(screen.getAllByRole("tab").map((tab) => tab.textContent)).toEqual(["Biblioteca", "Palabras", "Mapa", "Hablar", "Yo"]);
    expect(screen.getByRole("tab", { name: "Palabras" })).toHaveAttribute("aria-selected", "true");
    expect(screen.getByRole("tab", { name: "Mapa" })).toHaveAttribute("aria-selected", "false");
  });

  it("selecting calls onSelect with the tab id", () => {
    const onSelect = vi.fn();
    renderScreen(<NocheTabBar selected="words" names={names} course={spanish} onSelect={onSelect} />);
    fireEvent.click(screen.getByRole("tab", { name: "Yo" }));
    expect(onSelect).toHaveBeenCalledExactlyOnceWith("me");
    fireEvent.click(screen.getByRole("tab", { name: "Mapa" }));
    expect(onSelect).toHaveBeenLastCalledWith("map");
  });

  it("never mirrors: the bar is ltr even in an rtl interface", () => {
    const { container } = renderScreen(<NocheTabBar selected="me" names={arabicNames} course={arabic} onSelect={vi.fn()} />, "rtl");
    expect(container.querySelector(".noche-tab-bar")).toHaveAttribute("dir", "ltr");
    expect(screen.getAllByRole("tab").map((tab) => tab.getAttribute("data-tab"))).toEqual([...nocheTabs]);
  });

  it("each name carries its own language, direction and script", () => {
    renderScreen(<NocheTabBar selected="me" names={arabicNames} course={arabic} onSelect={vi.fn()} />, "rtl");
    const label = screen.getByText("المكتبة");
    expect(label).toHaveAttribute("lang", "ar");
    expect(label).toHaveAttribute("dir", "rtl");
    expect(label).toHaveAttribute("translate", "no");
    expect(label).toHaveAttribute("data-script", "Arab");
    expect(screen.getByText("أنا")).toHaveClass("noche-type-tab-label-on");
    expect(label).toHaveClass("noche-type-tab-label");
  });

  it("the pill sits under the selected tab and hides on the Map and on no tab", () => {
    const { container, rerender } = renderScreen(<NocheTabBar selected="speak" names={names} course={spanish} onSelect={vi.fn()} />);
    const slot = (): HTMLElement => container.querySelector<HTMLElement>(".noche-tab-bar__pill-slot") as HTMLElement;
    expect(slot()).toHaveAttribute("data-shown", "true");
    expect(slot().style.getPropertyValue("--column")).toBe("3");
    rerender(<NocheTabBar selected="map" names={names} course={spanish} onSelect={vi.fn()} />);
    expect(slot()).toHaveAttribute("data-shown", "false");
    expect(slot().style.getPropertyValue("--column")).toBe("3");
    rerender(<NocheTabBar selected={null} names={names} course={spanish} onSelect={vi.fn()} />);
    expect(slot()).toHaveAttribute("data-shown", "false");
  });

  it("the pill layer is hidden from screen readers, and the metric stands in for the label", () => {
    const { container } = renderScreen(<NocheTabBar selected="words" names={arabicNames} course={arabic} onSelect={vi.fn()} />, "rtl");
    expect(container.querySelector(".noche-tab-bar__pill-layer")).toHaveAttribute("aria-hidden", "true");
    expect(container.querySelector(".noche-tab-bar__metric")?.textContent).toBe("ا");
  });

  it("the metric is a Latin letter for a Latin course", () => {
    const { container } = renderScreen(<NocheTabBar selected="words" names={names} course={spanish} onSelect={vi.fn()} />);
    expect(container.querySelector(".noche-tab-bar__metric")?.textContent).toBe("x");
  });

  it("the Map tab holds the disc", () => {
    const { container } = renderScreen(<NocheTabBar selected="words" names={names} course={spanish} onSelect={vi.fn()} />);
    expect(screen.getByRole("tab", { name: "Mapa" })).toHaveClass("noche-tab-bar__tab--map");
    expect(container.querySelectorAll(".noche-tab-bar__disc")).toHaveLength(1);
    expect(container.querySelectorAll(".noche-tab-bar__icon")).toHaveLength(4);
  });

  describe("keys", () => {
    it("one tab is in the Tab order: the selected one, or the Map when none is", () => {
      const { rerender } = renderScreen(<NocheTabBar selected="speak" names={names} course={spanish} onSelect={vi.fn()} />);
      expect(screen.getAllByRole("tab").map((tab) => tab.getAttribute("tabindex"))).toEqual(["-1", "-1", "-1", "0", "-1"]);
      rerender(<NocheTabBar selected={null} names={names} course={spanish} onSelect={vi.fn()} />);
      expect(screen.getAllByRole("tab").map((tab) => tab.getAttribute("tabindex"))).toEqual(["-1", "-1", "0", "-1", "-1"]);
    });

    const stops = (): (string | null)[] => screen.getAllByRole("tab").map((tab) => tab.getAttribute("tabindex"));

    it("the tab stop follows the focus after arrows, Home and End, and nothing is selected by them", () => {
      const onSelect = vi.fn();
      renderScreen(<NocheTabBar selected="words" names={names} course={spanish} onSelect={onSelect} />);
      const tab = (name: string): HTMLElement => screen.getByRole("tab", { name });
      act(() => { tab("Palabras").focus(); });
      fireEvent.keyDown(tab("Palabras"), { key: "ArrowLeft" });
      expect(stops()).toEqual(["0", "-1", "-1", "-1", "-1"]);
      fireEvent.keyDown(tab("Biblioteca"), { key: "End" });
      expect(stops()).toEqual(["-1", "-1", "-1", "-1", "0"]);
      fireEvent.keyDown(tab("Yo"), { key: "Home" });
      expect(stops()).toEqual(["0", "-1", "-1", "-1", "-1"]);
      expect(onSelect).not.toHaveBeenCalled();
      expect(tab("Palabras")).toHaveAttribute("aria-selected", "true");
    });

    it("when the focus leaves the bar the tab stop goes back to the selected tab", () => {
      renderScreen(
        <>
          <button type="button">outside</button>
          <NocheTabBar selected="words" names={names} course={spanish} onSelect={vi.fn()} />
        </>,
      );
      act(() => { screen.getByRole("tab", { name: "Palabras" }).focus(); });
      fireEvent.keyDown(screen.getByRole("tab", { name: "Palabras" }), { key: "ArrowRight" });
      expect(stops()).toEqual(["-1", "-1", "0", "-1", "-1"]);
      act(() => { screen.getByRole("button", { name: "outside" }).focus(); });
      expect(stops()).toEqual(["-1", "0", "-1", "-1", "-1"]);
    });

    it("moving the focus from one tab to another inside the bar keeps the stop on the focused one", () => {
      renderScreen(<NocheTabBar selected="words" names={names} course={spanish} onSelect={vi.fn()} />);
      act(() => { screen.getByRole("tab", { name: "Yo" }).focus(); });
      expect(stops()).toEqual(["-1", "-1", "-1", "-1", "0"]);
      act(() => { screen.getByRole("tab", { name: "Hablar" }).focus(); });
      expect(stops()).toEqual(["-1", "-1", "-1", "0", "-1"]);
    });

    it("with nothing selected the stop is the Map, follows the focus, and returns to the Map", () => {
      renderScreen(
        <>
          <NocheTabBar selected={null} names={names} course={spanish} onSelect={vi.fn()} />
          <button type="button">outside</button>
        </>,
      );
      expect(stops()).toEqual(["-1", "-1", "0", "-1", "-1"]);
      act(() => { screen.getByRole("tab", { name: "Mapa" }).focus(); });
      fireEvent.keyDown(screen.getByRole("tab", { name: "Mapa" }), { key: "ArrowRight" });
      expect(stops()).toEqual(["-1", "-1", "-1", "0", "-1"]);
      act(() => { screen.getByRole("button", { name: "outside" }).focus(); });
      expect(stops()).toEqual(["-1", "-1", "0", "-1", "-1"]);
    });

    it("arrows, Home and End move the focus only, and wrap, in the drawn order", () => {
      const onSelect = vi.fn();
      renderScreen(<NocheTabBar selected="words" names={names} course={spanish} onSelect={onSelect} />);
      const press = (from: string, key: string): void => {
        fireEvent.keyDown(screen.getByRole("tab", { name: from }), { key });
      };
      press("Palabras", "ArrowRight");
      expect(screen.getByRole("tab", { name: "Mapa" })).toHaveFocus();
      press("Mapa", "ArrowLeft");
      expect(screen.getByRole("tab", { name: "Palabras" })).toHaveFocus();
      press("Palabras", "ArrowLeft");
      press("Biblioteca", "ArrowLeft");
      expect(screen.getByRole("tab", { name: "Yo" })).toHaveFocus();
      press("Yo", "ArrowRight");
      expect(screen.getByRole("tab", { name: "Biblioteca" })).toHaveFocus();
      press("Biblioteca", "End");
      expect(screen.getByRole("tab", { name: "Yo" })).toHaveFocus();
      press("Yo", "Home");
      expect(screen.getByRole("tab", { name: "Biblioteca" })).toHaveFocus();
      expect(onSelect).not.toHaveBeenCalled();
    });

    it("the arrows do not swap in an rtl interface, because the order does not mirror", () => {
      renderScreen(<NocheTabBar selected="words" names={arabicNames} course={arabic} onSelect={vi.fn()} />, "rtl");
      fireEvent.keyDown(screen.getByRole("tab", { name: "الكلمات" }), { key: "ArrowRight" });
      expect(screen.getByRole("tab", { name: "الخريطة" })).toHaveFocus();
    });

    it("other keys are left alone", () => {
      renderScreen(<NocheTabBar selected="words" names={names} course={spanish} onSelect={vi.fn()} />);
      expect(fireEvent.keyDown(screen.getByRole("tab", { name: "Palabras" }), { key: "a" })).toBe(true);
    });
  });
});
