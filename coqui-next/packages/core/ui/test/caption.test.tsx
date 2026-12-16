import { act, fireEvent, screen } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";
import { NocheCaption } from "../src/caption/NocheCaption.tsx";
import type { CaptionWord } from "../src/caption/NocheCaption.tsx";
import { fitCaption, rowsOf, stepsFrom } from "../src/caption/fit.ts";
import { tabbables } from "../src/internal/tabbable.ts";
import { NocheSheet } from "../src/sheet/NocheSheet.tsx";
import { arabic, renderScreen, spanish } from "./render.tsx";

const words: CaptionWord[] = [
  { text: "La", meaning: "the" },
  { text: "casa", meaning: "house" },
  { text: "es" },
  { text: "azul", meaning: "blue" },
];

function caption(extra: Partial<Parameters<typeof NocheCaption>[0]> = {}) {
  return <NocheCaption course={spanish} words={words} {...extra} />;
}

/**
 * Presses Tab the way a browser does: what no handler prevented moves the focus to the next element of
 * the page in document order. Answers false when there is none.
 */
function pressTab(): boolean {
  const from = document.activeElement ?? document.body;
  if (!fireEvent.keyDown(from, { key: "Tab" })) return true;
  const next = tabbables().find((element) => from.compareDocumentPosition(element) & Node.DOCUMENT_POSITION_FOLLOWING);
  act(() => {
    next?.focus();
  });
  return next !== undefined;
}

const nameOf = (element: Element | null): string => element?.getAttribute("aria-label") ?? element?.textContent ?? "";

describe("NocheCaption", () => {
  it("a word with a meaning is a button, a word without is plain text", () => {
    const { container } = renderScreen(caption());
    expect(screen.getAllByRole("button").map((b) => b.textContent)).toEqual(["La", "casa", "azul"]);
    const plain = container.querySelector(".noche-caption__plain");
    expect(plain?.textContent).toBe("es");
    expect(plain?.tagName).toBe("SPAN");
  });

  it("words are separated by real spaces", () => {
    const { container } = renderScreen(caption());
    expect(container.querySelector(".noche-caption")?.textContent.startsWith("La casa es azul")).toBe(true);
  });

  it("carries lang, dir and translate no, and the size", () => {
    const { container } = renderScreen(caption({ size: "prompt" }), "ltr");
    const box = container.querySelector(".noche-caption");
    expect(box).toHaveAttribute("lang", "es");
    expect(box).toHaveAttribute("dir", "ltr");
    expect(box).toHaveAttribute("translate", "no");
    expect(box).toHaveAttribute("data-size", "prompt");
    expect(box).toHaveClass("noche-type-lesson-prompt");
  });

  it("an Arabic caption is rtl", () => {
    const { container } = renderScreen(<NocheCaption course={arabic} words={[{ text: "بيت", meaning: "house" }]} />, "rtl");
    const box = container.querySelector(".noche-caption");
    expect(box).toHaveAttribute("lang", "ar");
    expect(box).toHaveAttribute("dir", "rtl");
  });

  it("every word starts closed", () => {
    renderScreen(caption());
    for (const button of screen.getAllByRole("button")) expect(button).toHaveAttribute("aria-expanded", "false");
    expect(document.querySelector("[data-noche-popover]")).toBeNull();
  });

  it("tapping a word opens its popover with the word and the meaning", () => {
    const onWordTap = vi.fn();
    renderScreen(caption({ onWordTap }));
    fireEvent.click(screen.getByRole("button", { name: "casa" }));
    const popover = document.querySelector("[data-noche-popover]");
    expect(popover).not.toBeNull();
    expect(popover?.textContent).toContain("casa");
    expect(popover?.textContent).toContain("house");
    expect(screen.getByRole("button", { name: "casa" })).toHaveAttribute("aria-expanded", "true");
    expect(onWordTap).toHaveBeenCalledWith(1, words[1]);
  });

  it("the popover's text carries lang, dir and translate", () => {
    renderScreen(<NocheCaption course={arabic} meaningLanguage={{ lang: "en" }} words={[{ text: "بيت", meaning: "house" }]} />, "rtl");
    fireEvent.click(screen.getByRole("button"));
    const word = document.querySelector(".noche-popover__word");
    const meaning = document.querySelector(".noche-popover__meaning");
    expect(word).toHaveAttribute("lang", "ar");
    expect(word).toHaveAttribute("dir", "rtl");
    expect(word).toHaveAttribute("translate", "no");
    expect(meaning).toHaveAttribute("lang", "en");
    expect(meaning).toHaveAttribute("dir", "ltr");
    expect(meaning).toHaveAttribute("translate", "no");
  });

  it("a status line announces the word and its meaning, in their own languages", () => {
    renderScreen(caption());
    const status = screen.getByRole("status");
    expect(status).toBeEmptyDOMElement();
    fireEvent.click(screen.getByRole("button", { name: "azul" }));
    expect(status).toHaveTextContent("azul, blue");
    expect(status.querySelector('[lang="es"]')).not.toBeNull();
    expect(status.querySelector('[lang="en"]')).not.toBeNull();
  });

  it("tapping the same word again closes it", () => {
    const onWordTap = vi.fn();
    renderScreen(caption({ onWordTap }));
    const button = screen.getByRole("button", { name: "La" });
    fireEvent.click(button);
    fireEvent.click(button);
    expect(document.querySelector("[data-noche-popover]")).toBeNull();
    expect(onWordTap).toHaveBeenCalledTimes(2);
  });

  it("tapping another word moves the popover", () => {
    renderScreen(caption());
    fireEvent.click(screen.getByRole("button", { name: "La" }));
    fireEvent.click(screen.getByRole("button", { name: "azul" }));
    expect(document.querySelectorAll("[data-noche-popover]")).toHaveLength(1);
    expect(document.querySelector(".noche-popover__meaning")?.textContent).toBe("blue");
    expect(screen.getByRole("button", { name: "La" })).toHaveAttribute("aria-expanded", "false");
  });

  it("a press outside closes it; a press inside the popover does not", () => {
    renderScreen(
      <>
        <p>Outside</p>
        {caption({ onReplayWord: vi.fn() })}
      </>,
    );
    fireEvent.click(screen.getByRole("button", { name: "La" }));
    fireEvent.pointerDown(document.querySelector(".noche-popover__text") ?? document.body);
    expect(document.querySelector("[data-noche-popover]")).not.toBeNull();
    fireEvent.pointerDown(screen.getByRole("button", { name: "La" }));
    expect(document.querySelector("[data-noche-popover]")).not.toBeNull();
    fireEvent.pointerDown(screen.getByText("Outside"));
    expect(document.querySelector("[data-noche-popover]")).toBeNull();
  });

  it("Escape closes the popover, returns the focus to the word and marks the key as handled", () => {
    renderScreen(caption());
    const button = screen.getByRole("button", { name: "casa" });
    fireEvent.click(button);
    fireEvent.keyDown(document.body, { key: "Escape" });
    expect(document.querySelector("[data-noche-popover]")).toBeNull();
    expect(button).toHaveFocus();
  });

  it("Escape inside a sheet closes the popover and not the sheet", () => {
    const onClose = vi.fn();
    renderScreen(
      <NocheSheet open title="Sheet" onClose={onClose}>
        {caption()}
      </NocheSheet>,
    );
    fireEvent.click(screen.getByRole("button", { name: "casa" }));
    // The popover is drawn in the dialog, so it is not inert.
    expect(document.querySelector("dialog [data-noche-popover]")).not.toBeNull();
    fireEvent.keyDown(document.body, { key: "Escape" });
    document.querySelector("dialog")?.dispatchEvent(new Event("cancel", { cancelable: true }));
    expect(document.querySelector("[data-noche-popover]")).toBeNull();
    expect(onClose).not.toHaveBeenCalled();
  });

  it("different words close it", () => {
    const view = renderScreen(caption());
    fireEvent.click(screen.getByRole("button", { name: "casa" }));
    view.rerender(caption({ words: [{ text: "El", meaning: "the" }, { text: "perro", meaning: "dog" }] }));
    expect(document.querySelector("[data-noche-popover]")).toBeNull();
  });

  it("the same words in a new array keep it open", () => {
    const view = renderScreen(caption());
    fireEvent.click(screen.getByRole("button", { name: "casa" }));
    view.rerender(caption({ words: words.map((word) => ({ ...word })) }));
    expect(document.querySelector("[data-noche-popover]")).not.toBeNull();
  });

  it("another sentence forgets the open word: the first one comes back closed", () => {
    const view = renderScreen(caption());
    fireEvent.click(screen.getByRole("button", { name: "casa" }));
    view.rerender(caption({ words: [{ text: "El", meaning: "the" }, { text: "perro", meaning: "dog" }] }));
    view.rerender(caption());
    expect(document.querySelector("[data-noche-popover]")).toBeNull();
    for (const button of screen.getAllByRole("button")) expect(button).toHaveAttribute("aria-expanded", "false");
    fireEvent.click(screen.getByRole("button", { name: "casa" }));
    expect(screen.getByRole("button", { name: "casa" })).toHaveAttribute("aria-expanded", "true");
    expect(document.querySelector("[data-noche-popover]")).not.toBeNull();
  });

  it("without a replay handler there is no replay button", () => {
    renderScreen(caption());
    fireEvent.click(screen.getByRole("button", { name: "casa" }));
    expect(screen.getAllByRole("button")).toHaveLength(3);
  });

  it("the replay button is named Play again and reports the word", () => {
    const onReplayWord = vi.fn();
    renderScreen(caption({ onReplayWord }));
    fireEvent.click(screen.getByRole("button", { name: "casa" }));
    fireEvent.click(screen.getByRole("button", { name: "Play again" }));
    expect(onReplayWord).toHaveBeenCalledWith(1, words[1]);
  });

  it("opens a word by default and draws its popover", () => {
    renderScreen(caption({ defaultOpenIndex: 3, onReplayWord: vi.fn() }));
    expect(document.querySelector(".noche-popover__meaning")?.textContent).toBe("blue");
  });

  it("the popover is drawn in the nearest root, not the body", () => {
    renderScreen(caption());
    fireEvent.click(screen.getByRole("button", { name: "La" }));
    expect(document.querySelector("[data-noche-root] > [data-noche-popover], [data-noche-root] [data-noche-popover]")).not.toBeNull();
    expect(document.body.querySelector(":scope > [data-noche-popover]")).toBeNull();
  });

  it("is placed with inline physical coordinates", () => {
    renderScreen(caption());
    fireEvent.click(screen.getByRole("button", { name: "La" }));
    const popover = document.querySelector<HTMLElement>("[data-noche-popover]");
    expect(popover?.style.left).not.toBe("");
    expect(popover?.style.top).not.toBe("");
  });

  it("Tab goes from the word to the replay button and on to the next word", () => {
    renderScreen(caption({ onReplayWord: vi.fn() }));
    const casa = screen.getByRole("button", { name: "casa" });
    fireEvent.click(casa);
    casa.focus();
    fireEvent.keyDown(casa, { key: "Tab" });
    const replay = screen.getByRole("button", { name: "Play again" });
    expect(replay).toHaveFocus();
    fireEvent.keyDown(replay, { key: "Tab" });
    expect(screen.getByRole("button", { name: "azul" })).toHaveFocus();
    fireEvent.keyDown(screen.getByRole("button", { name: "azul" }), { key: "Tab", shiftKey: true });
  });

  it("Shift+Tab on the replay button goes back to the word", () => {
    renderScreen(caption({ onReplayWord: vi.fn() }));
    const casa = screen.getByRole("button", { name: "casa" });
    fireEvent.click(casa);
    const replay = screen.getByRole("button", { name: "Play again" });
    replay.focus();
    fireEvent.keyDown(replay, { key: "Tab", shiftKey: true });
    expect(casa).toHaveFocus();
  });

  it("Tab visits the replay button once, right after its word, and moves on without a loop", () => {
    renderScreen(
      <>
        <button type="button">before</button>
        {caption({ onReplayWord: vi.fn() })}
        <button type="button">after</button>
      </>,
    );
    fireEvent.click(screen.getByRole("button", { name: "casa" }));
    screen.getByRole("button", { name: "before" }).focus();
    const visited = [nameOf(document.activeElement)];
    let ended = false;
    for (let step = 0; step < 12 && !ended; step += 1) {
      if (pressTab()) visited.push(nameOf(document.activeElement));
      else ended = true;
    }
    expect(visited).toEqual(["before", "La", "casa", "Play again", "azul", "after"]);
    expect(ended).toBe(true);
  });

  it("in a sheet, Tab from the replay button wraps inside the sheet, never to the page behind", () => {
    renderScreen(
      <>
        <NocheSheet open title="Sheet" onClose={vi.fn()}>
          {caption({ onReplayWord: vi.fn() })}
        </NocheSheet>
        <button type="button">Behind</button>
      </>,
    );
    fireEvent.click(screen.getByRole("button", { name: "azul" }));
    const replay = screen.getByRole("button", { name: "Play again" });
    replay.focus();
    fireEvent.keyDown(replay, { key: "Tab" });
    expect(screen.getByRole("button", { name: "Close" })).toHaveFocus();
  });

  it("in a sheet, Tab from the replay button goes to the control after the caption", () => {
    renderScreen(
      <NocheSheet open title="Sheet" onClose={vi.fn()}>
        {caption({ onReplayWord: vi.fn() })}
        <button type="button">Done</button>
      </NocheSheet>,
    );
    fireEvent.click(screen.getByRole("button", { name: "azul" }));
    const replay = screen.getByRole("button", { name: "Play again" });
    replay.focus();
    fireEvent.keyDown(replay, { key: "Tab" });
    expect(screen.getByRole("button", { name: "Done" })).toHaveFocus();
  });

  // jsdom refuses the focus inside a disabled fieldset, as a browser does inside a hidden group.
  const off = (
    <fieldset disabled>
      <button type="button">Off</button>
    </fieldset>
  );

  it("Tab from the replay button skips a group that refuses the focus and reaches the next control", () => {
    renderScreen(
      <>
        {caption({ onReplayWord: vi.fn() })}
        {off}
        <button type="button">Done</button>
      </>,
    );
    fireEvent.click(screen.getByRole("button", { name: "azul" }));
    const replay = screen.getByRole("button", { name: "Play again" });
    replay.focus();
    expect(fireEvent.keyDown(replay, { key: "Tab" })).toBe(false);
    expect(screen.getByRole("button", { name: "Done" })).toHaveFocus();
  });

  it("in a sheet, Tab from the replay button skips a group that refuses the focus and reaches the next control", () => {
    renderScreen(
      <NocheSheet open title="Sheet" onClose={vi.fn()}>
        {caption({ onReplayWord: vi.fn() })}
        {off}
        <button type="button">Done</button>
      </NocheSheet>,
    );
    fireEvent.click(screen.getByRole("button", { name: "azul" }));
    const replay = screen.getByRole("button", { name: "Play again" });
    replay.focus();
    expect(fireEvent.keyDown(replay, { key: "Tab" })).toBe(false);
    expect(screen.getByRole("button", { name: "Done" })).toHaveFocus();
  });

  it("in a sheet where only a group that refuses the focus follows, Tab from the replay button wraps to Close", () => {
    renderScreen(
      <NocheSheet open title="Sheet" onClose={vi.fn()}>
        {caption({ onReplayWord: vi.fn() })}
        {off}
      </NocheSheet>,
    );
    fireEvent.click(screen.getByRole("button", { name: "azul" }));
    const replay = screen.getByRole("button", { name: "Play again" });
    replay.focus();
    expect(fireEvent.keyDown(replay, { key: "Tab" })).toBe(false);
    expect(screen.getByRole("button", { name: "Close" })).toHaveFocus();
  });

  it.each(["animationend", "animationcancel"])("in a sheet, the popover finds its word again on %s", (type) => {
    renderScreen(
      <NocheSheet open title="Sheet" onClose={vi.fn()}>
        {caption({ defaultOpenIndex: 1 })}
      </NocheSheet>,
    );
    let top = 600;
    const word = screen.getByRole("button", { name: "casa" });
    vi.spyOn(word, "getBoundingClientRect").mockImplementation(() => new DOMRect(100, top, 48, 48));
    const popover = document.querySelector<HTMLElement>("[data-noche-popover]");
    act(() => {
      window.dispatchEvent(new Event("resize"));
    });
    expect(popover?.style.top).toBe("592px");
    top = 300;
    act(() => {
      document.querySelector(".noche-sheet__surface")?.dispatchEvent(new Event(type, { bubbles: true }));
    });
    expect(popover?.style.top).toBe("292px");
  });

  it("a caption of only plain words has no buttons", () => {
    renderScreen(<NocheCaption course={spanish} words={[{ text: "Hola" }, { text: "amigo" }]} />);
    expect(screen.queryAllByRole("button")).toHaveLength(0);
  });

  it("starts with the fit step it has measured", () => {
    const { container } = renderScreen(caption());
    expect(container.querySelector(".noche-caption")).toHaveAttribute("data-fit", "28");
    expect(container.querySelector(".noche-caption")).toHaveAttribute("data-overflow", "false");
  });
});

describe("fitCaption", () => {
  // jsdom has no layout, so the rows are faked: each word gets an offsetTop by the size it is set to.
  function fake(rowsAt: Record<string, number>): HTMLElement {
    const box = document.createElement("div");
    for (let index = 0; index < 6; index += 1) {
      const word = document.createElement("span");
      word.setAttribute("data-word", "");
      Object.defineProperty(word, "offsetTop", {
        get: () => {
          const rows = rowsAt[box.dataset["fit"] ?? ""] ?? 1;
          return (index % rows) * 60;
        },
      });
      box.append(word);
    }
    return box;
  }

  it("steps from the start size down to 14", () => {
    expect(stepsFrom("line")).toEqual([28, 22, 18, 16, 14]);
    expect(stepsFrom("prompt")).toEqual([18, 16, 14]);
    expect(stepsFrom("body")).toEqual([16, 14]);
  });

  it("counts rows by distinct tops", () => {
    const box = fake({ "28": 3 });
    box.dataset["fit"] = "28";
    expect(rowsOf([...box.querySelectorAll<HTMLElement>("[data-word]")])).toBe(3);
  });

  it("keeps the start size when it fits in two rows", () => {
    const box = fake({ "28": 2 });
    expect(fitCaption(box, "line")).toBe(28);
    expect(box.dataset["fit"]).toBe("28");
    expect(box.dataset["overflow"]).toBe("false");
  });

  it("steps down until two rows are enough", () => {
    const box = fake({ "28": 4, "22": 3, "18": 2 });
    expect(fitCaption(box, "line")).toBe(18);
    expect(box.dataset["fit"]).toBe("18");
  });

  it("starts a prompt at 18", () => {
    const box = fake({ "18": 3, "16": 2 });
    expect(fitCaption(box, "prompt")).toBe(16);
  });

  it("at 14 with still too many rows it scrolls inside two rows", () => {
    const box = fake({ "28": 5, "22": 5, "18": 5, "16": 4, "14": 3 });
    expect(fitCaption(box, "line")).toBe(14);
    expect(box.dataset["overflow"]).toBe("true");
  });
});
