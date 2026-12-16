import { act, fireEvent, render, screen } from "@testing-library/react";
import { StrictMode } from "react";
import { describe, expect, it, vi } from "vitest";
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
