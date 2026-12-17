import { act, fireEvent, render, screen } from "@testing-library/react";
import { StrictMode } from "react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { NocheRoot } from "../src/screen/NocheRoot.tsx";
import { NocheScreen } from "../src/screen/NocheScreen.tsx";
import { NocheNextButton } from "../src/controls/NocheNextButton.tsx";
import { NocheSheet, nocheSheetDragToClose } from "../src/sheet/NocheSheet.tsx";
import { markEscapeHandled } from "../src/internal/escape.ts";
import { arabic, renderScreen } from "./render.tsx";

function sheet(onClose = vi.fn(), extra: { open?: boolean } = {}) {
  return (
    <>
      <button type="button">Opener</button>
      <NocheSheet open={extra.open ?? true} title="Words" onClose={onClose}>
        <p>Inside</p>
        <NocheNextButton label="Done" onPress={vi.fn()} />
      </NocheSheet>
    </>
  );
}

function dialog(): HTMLDialogElement {
  const element = document.querySelector("dialog");
  if (!element) throw new Error("no dialog");
  return element;
}

describe("NocheSheet", () => {
  it("renders nothing while closed", () => {
    renderScreen(sheet(vi.fn(), { open: false }));
    expect(document.querySelector("dialog")).toBeNull();
  });

  it("opens as a modal dialog labelled by its title", () => {
    renderScreen(sheet());
    expect(dialog()).toHaveAttribute("open");
    expect(dialog()).toHaveAttribute("data-modal", "true");
    expect(dialog().getAttribute("aria-labelledby")).toBe(screen.getByRole("heading", { name: "Words" }).id);
    expect(screen.getByText("Inside")).toBeInTheDocument();
  });

  it("is a screen of its own", () => {
    renderScreen(sheet());
    expect(dialog()).toHaveAttribute("data-screen");
  });

  it("the close button is named Close and closes", () => {
    const onClose = vi.fn();
    renderScreen(sheet(onClose));
    fireEvent.click(screen.getByRole("button", { name: "Close" }));
    expect(onClose).toHaveBeenCalledTimes(1);
  });

  it("a different close label is used", () => {
    renderScreen(
      <NocheSheet open title="Words" onClose={vi.fn()} closeLabel="Shut">
        x
      </NocheSheet>,
    );
    expect(screen.getByRole("button", { name: "Shut" })).toBeInTheDocument();
  });

  it("Escape (the dialog's cancel) asks to close and does not close it itself", () => {
    const onClose = vi.fn();
    renderScreen(sheet(onClose));
    const cancel = new Event("cancel", { cancelable: true });
    dialog().dispatchEvent(cancel);
    expect(cancel.defaultPrevented).toBe(true);
    expect(onClose).toHaveBeenCalledTimes(1);
    expect(dialog()).toHaveAttribute("open");
  });

  it("an Escape that closed a popover does not close the sheet", () => {
    const onClose = vi.fn();
    renderScreen(sheet(onClose));
    markEscapeHandled();
    dialog().dispatchEvent(new Event("cancel", { cancelable: true }));
    expect(onClose).not.toHaveBeenCalled();
  });

  it("a press and its click on the scrim close; the pointerup alone does not", () => {
    const onClose = vi.fn();
    renderScreen(sheet(onClose));
    fireEvent.pointerDown(dialog());
    fireEvent.pointerUp(dialog());
    expect(onClose).not.toHaveBeenCalled();
    fireEvent.click(dialog());
    expect(onClose).toHaveBeenCalledTimes(1);
  });

  it("a click on the scrim that did not begin on it does not close", () => {
    const onClose = vi.fn();
    renderScreen(sheet(onClose));
    fireEvent.click(dialog());
    expect(onClose).not.toHaveBeenCalled();
  });

  it("a close event while still mounted and shut (a second Escape in Chrome) asks to close", () => {
    const onClose = vi.fn();
    renderScreen(sheet(onClose));
    dialog().removeAttribute("open");
    dialog().dispatchEvent(new Event("close"));
    expect(onClose).toHaveBeenCalledTimes(1);
  });

  it("a close event while the dialog is open does not close", () => {
    const onClose = vi.fn();
    renderScreen(sheet(onClose));
    dialog().dispatchEvent(new Event("close"));
    expect(onClose).not.toHaveBeenCalled();
  });

  it("unmounting, and a StrictMode remount, do not report a close", () => {
    const onClose = vi.fn();
    const view = render(
      <StrictMode>
        <NocheRoot>
          <NocheScreen>{sheet(onClose)}</NocheScreen>
        </NocheRoot>
      </StrictMode>,
    );
    expect(dialog()).toHaveAttribute("open");
    expect(onClose).not.toHaveBeenCalled();
    view.unmount();
    expect(onClose).not.toHaveBeenCalled();
  });

  it("a press that starts inside and ends on the scrim does not close", () => {
    const onClose = vi.fn();
    renderScreen(sheet(onClose));
    fireEvent.pointerDown(screen.getByText("Inside"));
    fireEvent.pointerUp(dialog());
    fireEvent.click(dialog());
    expect(onClose).not.toHaveBeenCalled();
  });

  it("a press inside the sheet does not close", () => {
    const onClose = vi.fn();
    renderScreen(sheet(onClose));
    fireEvent.pointerDown(screen.getByText("Inside"));
    fireEvent.pointerUp(screen.getByText("Inside"));
    expect(onClose).not.toHaveBeenCalled();
  });

  it("a drag of the handle down past 72 px closes", () => {
    const onClose = vi.fn();
    const { container } = renderScreen(sheet(onClose));
    const grab = container.ownerDocument.querySelector(".noche-sheet__grab");
    if (!grab) throw new Error("no grab");
    expect(nocheSheetDragToClose).toBe(72);
    fireEvent.pointerDown(grab, { clientY: 100 });
    fireEvent.pointerMove(window, { clientY: 150 });
    const surface = document.querySelector<HTMLElement>(".noche-sheet__surface");
    expect(surface?.style.transform).toBe("translateY(50px)");
    fireEvent.pointerMove(window, { clientY: 180 });
    fireEvent.pointerUp(window);
    expect(onClose).toHaveBeenCalledTimes(1);
    expect(surface?.style.transform).toBe("");
  });

  it("a short drag springs back and does not close", () => {
    const onClose = vi.fn();
    renderScreen(sheet(onClose));
    const grab = document.querySelector(".noche-sheet__grab");
    if (!grab) throw new Error("no grab");
    fireEvent.pointerDown(grab, { clientY: 100 });
    fireEvent.pointerMove(window, { clientY: 160 });
    fireEvent.pointerUp(window);
    expect(onClose).not.toHaveBeenCalled();
  });

  it("dragging up does not move the sheet", () => {
    renderScreen(sheet());
    const grab = document.querySelector(".noche-sheet__grab");
    if (!grab) throw new Error("no grab");
    fireEvent.pointerDown(grab, { clientY: 100 });
    fireEvent.pointerMove(window, { clientY: 40 });
    expect(document.querySelector<HTMLElement>(".noche-sheet__surface")?.style.transform).toBe("");
  });

  it("a press on the close button is not the start of a drag", () => {
    const onClose = vi.fn();
    renderScreen(sheet(onClose));
    fireEvent.pointerDown(screen.getByRole("button", { name: "Close" }), { clientY: 100 });
    fireEvent.pointerMove(window, { clientY: 300 });
    fireEvent.pointerUp(window);
    expect(onClose).not.toHaveBeenCalled();
  });

  it("uses the latest onClose for a drag that started earlier", () => {
    const first = vi.fn();
    const second = vi.fn();
    const view = renderScreen(sheet(first));
    const grab = document.querySelector(".noche-sheet__grab");
    if (!grab) throw new Error("no grab");
    fireEvent.pointerDown(grab, { clientY: 0 });
    view.rerender(sheet(second));
    fireEvent.pointerMove(window, { clientY: 200 });
    fireEvent.pointerUp(window);
    expect(first).not.toHaveBeenCalled();
    expect(second).toHaveBeenCalledTimes(1);
  });

  it("returns the focus to the opener when it goes away", () => {
    const view = renderScreen(sheet(vi.fn(), { open: false }));
    const opener = screen.getByRole("button", { name: "Opener" });
    opener.focus();
    view.rerender(sheet(vi.fn(), { open: true }));
    screen.getByText("Inside").focus();
    view.rerender(sheet(vi.fn(), { open: false }));
    expect(document.querySelector("dialog")).toBeNull();
    expect(opener).toHaveFocus();
  });

  it("is its own scope for the one orange: the page and the sheet can each have one", () => {
    const error = vi.spyOn(console, "error").mockImplementation(() => undefined);
    const { container } = renderScreen(
      <>
        <NocheNextButton label="Page" onPress={vi.fn()} />
        <NocheSheet open title="Words" onClose={vi.fn()}>
          <NocheNextButton label="Sheet" onPress={vi.fn()} />
        </NocheSheet>
      </>,
    );
    expect(error).not.toHaveBeenCalled();
    expect(container.querySelectorAll('[data-look="next"]')).toHaveLength(2);
    expect(screen.getByRole("button", { name: "Sheet" })).toHaveAttribute("data-look", "next");
  });

  it("a title in the course language carries lang, dir and translate", () => {
    renderScreen(
      <NocheSheet open title="x" titleCourse={arabic} onClose={vi.fn()}>
        y
      </NocheSheet>,
      "rtl",
    );
    const heading = screen.getByRole("heading");
    expect(heading).toHaveAttribute("lang", "ar");
    expect(heading).toHaveAttribute("dir", "rtl");
    expect(heading).toHaveAttribute("translate", "no");
  });

  it("an English title has no lang of its own", () => {
    renderScreen(sheet());
    expect(screen.getByRole("heading")).not.toHaveAttribute("lang");
  });

  it("closing and reopening works", () => {
    const view = renderScreen(sheet(vi.fn(), { open: true }));
    act(() => {
      view.rerender(sheet(vi.fn(), { open: false }));
    });
    act(() => {
      view.rerender(sheet(vi.fn(), { open: true }));
    });
    expect(dialog()).toHaveAttribute("open");
  });
});

function fixedSheet(onClose = vi.fn(), extra: { open?: boolean; dismissible?: boolean | undefined } = {}) {
  return (
    <>
      <button type="button">Opener</button>
      <NocheSheet open={extra.open ?? true} dismissible={extra.dismissible} title="Words" onClose={onClose}>
        <p>Inside</p>
        <NocheNextButton label="Done" onPress={vi.fn()} />
      </NocheSheet>
    </>
  );
}

function grab(): Element {
  const element = document.querySelector(".noche-sheet__grab");
  if (!element) throw new Error("no grab");
  return element;
}

function forceClose(): void {
  dialog().close();
}

describe("NocheSheet dismissible", () => {
  // The Escape test above leaves a mark that lasts 100 ms: move the clock well past it.
  beforeEach(() => {
    vi.spyOn(performance, "now").mockReturnValue(1e9);
  });
  afterEach(() => {
    vi.restoreAllMocks();
  });

  it.each([undefined, true])("dismissible %s: close button, no closedby, and every way out closes", (value) => {
    const onClose = vi.fn();
    renderScreen(fixedSheet(onClose, { dismissible: value }));
    expect(screen.getByRole("button", { name: "Close" })).toBeInTheDocument();
    expect(dialog()).not.toHaveAttribute("closedby");
    expect(grab()).not.toHaveClass("noche-sheet__grab--fixed");
    dialog().dispatchEvent(new Event("cancel", { cancelable: true }));
    expect(onClose).toHaveBeenCalledTimes(1);
    fireEvent.pointerDown(dialog());
    fireEvent.click(dialog());
    expect(onClose).toHaveBeenCalledTimes(2);
    fireEvent.pointerDown(grab(), { clientY: 0 });
    fireEvent.pointerMove(window, { clientY: 100 });
    fireEvent.pointerUp(window);
    expect(onClose).toHaveBeenCalledTimes(3);
  });

  it("false: no close button, closedby none, still modal and labelled by its title", () => {
    renderScreen(fixedSheet(vi.fn(), { dismissible: false }));
    expect(screen.queryByRole("button", { name: "Close" })).toBeNull();
    expect(dialog()).toHaveAttribute("closedby", "none");
    expect(dialog()).toHaveAttribute("data-modal", "true");
    const heading = screen.getByRole("heading", { name: "Words" });
    expect(dialog().getAttribute("aria-labelledby")).toBe(heading.id);
    // Focusable only once the focus has to land on it, so it never takes the opening focus.
    expect(heading).not.toHaveAttribute("tabindex");
    expect(grab()).toHaveClass("noche-sheet__grab--fixed");
  });

  it("false: cancel is prevented, asks nothing, and the dialog stays open", () => {
    const onClose = vi.fn();
    renderScreen(fixedSheet(onClose, { dismissible: false }));
    const cancel = new Event("cancel", { cancelable: true });
    dialog().dispatchEvent(cancel);
    expect(cancel.defaultPrevented).toBe(true);
    expect(onClose).not.toHaveBeenCalled();
    expect(dialog()).toHaveAttribute("open");
  });

  it("false: a press and click on the scrim do not close", () => {
    const onClose = vi.fn();
    renderScreen(fixedSheet(onClose, { dismissible: false }));
    fireEvent.pointerDown(dialog());
    fireEvent.click(dialog());
    expect(onClose).not.toHaveBeenCalled();
    expect(dialog()).toHaveAttribute("open");
  });

  it("false: a drag past 72 px neither moves the sheet nor closes it", () => {
    const onClose = vi.fn();
    renderScreen(fixedSheet(onClose, { dismissible: false }));
    fireEvent.pointerDown(grab(), { clientY: 0 });
    fireEvent.pointerMove(window, { clientY: 150 });
    expect(document.querySelector<HTMLElement>(".noche-sheet__surface")?.style.transform).toBe("");
    fireEvent.pointerUp(window);
    expect(onClose).not.toHaveBeenCalled();
    expect(dialog()).toHaveAttribute("open");
  });

  it("false: a forced native close shows it again as modal, quietly, with the focus back", () => {
    const onClose = vi.fn();
    renderScreen(fixedSheet(onClose, { dismissible: false }));
    const done = screen.getByRole("button", { name: "Done" });
    done.focus();
    forceClose();
    expect(dialog()).toHaveAttribute("open");
    expect(dialog()).toHaveAttribute("data-modal", "true");
    expect(onClose).not.toHaveBeenCalled();
    expect(done).toHaveFocus();
  });

  it("false: the focus goes back even when showModal itself moves it to the first control", () => {
    const prototype: { showModal: (this: HTMLDialogElement) => void } = HTMLDialogElement.prototype;
    const original = prototype.showModal;
    vi.spyOn(HTMLDialogElement.prototype, "showModal").mockImplementation(function showModal(this: HTMLDialogElement) {
      original.call(this);
      const heading = this.querySelector<HTMLElement>("h2");
      if (heading) {
        heading.tabIndex = -1;
        heading.focus();
      }
    });
    renderScreen(fixedSheet(vi.fn(), { dismissible: false }));
    const done = screen.getByRole("button", { name: "Done" });
    done.focus();
    forceClose();
    expect(done).toHaveFocus();
  });

  it("false: a close event after the open attribute was removed shows it again with the focus back", () => {
    const onClose = vi.fn();
    renderScreen(fixedSheet(onClose, { dismissible: false }));
    const done = screen.getByRole("button", { name: "Done" });
    done.focus();
    dialog().removeAttribute("open");
    done.blur();
    dialog().dispatchEvent(new Event("close"));
    expect(dialog()).toHaveAttribute("open");
    expect(dialog()).toHaveAttribute("data-modal", "true");
    expect(onClose).not.toHaveBeenCalled();
    expect(done).toHaveFocus();
  });

  it("false: repeated forced closes each show it again", () => {
    const onClose = vi.fn();
    renderScreen(fixedSheet(onClose, { dismissible: false }));
    const done = screen.getByRole("button", { name: "Done" });
    done.focus();
    for (let count = 0; count < 4; count += 1) {
      forceClose();
      expect(dialog()).toHaveAttribute("open");
      expect(done).toHaveFocus();
    }
    expect(onClose).not.toHaveBeenCalled();
  });

  it("true to false while the close button has focus: the button goes and the title takes the focus", () => {
    const onClose = vi.fn();
    const view = renderScreen(fixedSheet(onClose));
    screen.getByRole("button", { name: "Close" }).focus();
    view.rerender(fixedSheet(onClose, { dismissible: false }));
    expect(screen.queryByRole("button", { name: "Close" })).toBeNull();
    expect(screen.getByRole("heading", { name: "Words" })).toHaveFocus();
    expect(onClose).not.toHaveBeenCalled();
  });

  it("true to false while focus is on a control inside: the focus stays there", () => {
    const view = renderScreen(fixedSheet());
    const done = screen.getByRole("button", { name: "Done" });
    done.focus();
    view.rerender(fixedSheet(vi.fn(), { dismissible: false }));
    expect(done).toHaveFocus();
  });

  it("true to false in mid-drag: the offset goes at once, a further move does nothing, and no close follows", () => {
    const onClose = vi.fn();
    const view = renderScreen(fixedSheet(onClose));
    const surface = (): HTMLElement | null => document.querySelector<HTMLElement>(".noche-sheet__surface");
    fireEvent.pointerDown(grab(), { clientY: 0 });
    fireEvent.pointerMove(window, { clientY: 100 });
    expect(surface()?.style.transform).toBe("translateY(100px)");
    view.rerender(fixedSheet(onClose, { dismissible: false }));
    expect(surface()?.style.transform).toBe("");
    fireEvent.pointerMove(window, { clientY: 150 });
    expect(surface()?.style.transform).toBe("");
    fireEvent.pointerUp(window);
    expect(onClose).not.toHaveBeenCalled();
    view.rerender(fixedSheet(onClose, { dismissible: true }));
    expect(surface()?.style.transform).toBe("");
    fireEvent.pointerUp(window);
    expect(onClose).not.toHaveBeenCalled();
  });

  it("a scrim press begun while fixed does not close once the sheet turns dismissible", () => {
    const onClose = vi.fn();
    const view = renderScreen(fixedSheet(onClose, { dismissible: false }));
    fireEvent.pointerDown(dialog());
    view.rerender(fixedSheet(onClose, { dismissible: true }));
    fireEvent.click(dialog());
    expect(onClose).not.toHaveBeenCalled();
  });

  function busySheet(busy: boolean, dismissible: boolean) {
    return (
      <NocheSheet open dismissible={dismissible} title="Words" onClose={vi.fn()}>
        <button type="button" disabled={busy}>Act</button>
        <button type="button">Other</button>
      </NocheSheet>
    );
  }

  it("a focused button disabled in the same render as the flip to fixed: the focus goes to the title", () => {
    const view = renderScreen(busySheet(false, true));
    screen.getByRole("button", { name: "Act" }).focus();
    view.rerender(busySheet(true, false));
    expect(screen.getByRole("heading", { name: "Words" })).toHaveFocus();
  });

  it("a focused control that stays usable keeps the focus in both directions", () => {
    const view = renderScreen(busySheet(false, true));
    const other = screen.getByRole("button", { name: "Other" });
    other.focus();
    view.rerender(busySheet(true, false));
    expect(other).toHaveFocus();
    view.rerender(busySheet(false, true));
    expect(other).toHaveFocus();
  });

  it("a flip to dismissible while the title has the focus keeps it there", () => {
    const view = renderScreen(fixedSheet(vi.fn(), { dismissible: false }));
    const heading = screen.getByRole("heading", { name: "Words" });
    heading.tabIndex = -1;
    heading.focus();
    view.rerender(fixedSheet(vi.fn(), { dismissible: true }));
    expect(heading).toHaveFocus();
  });

  it("a forced close made while fixed is undone when the sheet turns dismissible, before its event", () => {
    const onClose = vi.fn();
    const view = renderScreen(fixedSheet(onClose, { dismissible: false }));
    // A browser queues the close event; hold the stub's synchronous one back to show the order.
    const dispatch = vi.spyOn(dialog(), "dispatchEvent").mockImplementation(() => true);
    dialog().close();
    dispatch.mockRestore();
    expect(dialog()).not.toHaveAttribute("open");
    view.rerender(fixedSheet(onClose, { dismissible: true }));
    expect(dialog()).toHaveAttribute("open");
    dialog().dispatchEvent(new Event("close"));
    expect(onClose).not.toHaveBeenCalled();
    expect(dialog()).toHaveAttribute("open");
  });

  it("opening not dismissible does not move the focus by itself", () => {
    renderScreen(fixedSheet(vi.fn(), { dismissible: false }));
    expect(screen.getByRole("heading", { name: "Words" })).not.toHaveFocus();
  });

  it("true to false with a drag under way: letting go does not close", () => {
    const onClose = vi.fn();
    const view = renderScreen(fixedSheet(onClose));
    fireEvent.pointerDown(grab(), { clientY: 0 });
    fireEvent.pointerMove(window, { clientY: 150 });
    view.rerender(fixedSheet(onClose, { dismissible: false }));
    fireEvent.pointerUp(window);
    expect(onClose).not.toHaveBeenCalled();
    expect(dialog()).toHaveAttribute("open");
    expect(document.querySelector<HTMLElement>(".noche-sheet__surface")?.style.transform).toBe("");
  });

  it("false to true brings the close button back, and Escape closes again", () => {
    const onClose = vi.fn();
    const view = renderScreen(fixedSheet(onClose, { dismissible: false }));
    view.rerender(fixedSheet(onClose, { dismissible: true }));
    expect(screen.getByRole("button", { name: "Close" })).toBeInTheDocument();
    expect(dialog()).not.toHaveAttribute("closedby");
    dialog().dispatchEvent(new Event("cancel", { cancelable: true }));
    expect(onClose).toHaveBeenCalledTimes(1);
  });

  it("false: setting open to false closes it, returns the focus and reports nothing", () => {
    const onClose = vi.fn();
    const view = renderScreen(fixedSheet(onClose, { open: false, dismissible: false }));
    const opener = screen.getByRole("button", { name: "Opener" });
    opener.focus();
    view.rerender(fixedSheet(onClose, { open: true, dismissible: false }));
    screen.getByRole("button", { name: "Done" }).focus();
    view.rerender(fixedSheet(onClose, { open: false, dismissible: false }));
    expect(document.querySelector("dialog")).toBeNull();
    expect(opener).toHaveFocus();
    expect(onClose).not.toHaveBeenCalled();
  });

  it("false: a StrictMode remount and an unmount are quiet", () => {
    const onClose = vi.fn();
    const view = render(
      <StrictMode>
        <NocheRoot>
          <NocheScreen>{fixedSheet(onClose, { dismissible: false })}</NocheScreen>
        </NocheRoot>
      </StrictMode>,
    );
    expect(dialog()).toHaveAttribute("open");
    expect(dialog()).toHaveAttribute("data-modal", "true");
    view.unmount();
    expect(document.querySelector("dialog")).toBeNull();
    expect(onClose).not.toHaveBeenCalled();
  });
});
