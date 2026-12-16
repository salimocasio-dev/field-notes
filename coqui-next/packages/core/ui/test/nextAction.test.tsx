import { act, render, screen } from "@testing-library/react";
import { StrictMode, useState } from "react";
import { describe, expect, it, vi } from "vitest";
import { NocheMapDisc } from "../src/controls/NocheMapDisc.tsx";
import { NocheNextButton } from "../src/controls/NocheNextButton.tsx";
import { NocheRoot } from "../src/screen/NocheRoot.tsx";
import { NocheScreen } from "../src/screen/NocheScreen.tsx";
import { NextActionStore, useNextAction } from "../src/screen/nextAction.ts";
import { NocheSheet } from "../src/sheet/NocheSheet.tsx";

const press = (): void => undefined;

function Claim({ id, wants = true }: { readonly id: string; readonly wants?: boolean }) {
  const granted = useNextAction(wants, id);
  return <span data-testid={id}>{granted ? "orange" : "quiet"}</span>;
}

describe("NextActionStore", () => {
  it("grants the first claim, then hands over in order", () => {
    const store = new NextActionStore();
    const heard = vi.fn();
    store.subscribe(heard);
    const releaseA = store.claim("a");
    const releaseB = store.claim("b");
    const releaseC = store.claim("c");
    expect(store.isGranted("a")).toBe(true);
    expect(store.isGranted("b")).toBe(false);
    expect(store.isBlocked("b")).toBe(true);
    releaseA();
    expect(store.isGranted("b")).toBe(true);
    releaseB();
    expect(store.isGranted("c")).toBe(true);
    releaseC();
    expect(store.isBlocked("c")).toBe(false);
    expect(heard).toHaveBeenCalled();
  });

  it("while nothing has claimed yet, any asker is granted (the first render)", () => {
    const store = new NextActionStore();
    expect(store.isGranted("a")).toBe(true);
    expect(store.isGranted("b")).toBe(true);
    store.claim("a");
    expect(store.isGranted("b")).toBe(false);
  });

  it("a claim made twice is one claim", () => {
    const store = new NextActionStore();
    store.claim("a");
    store.claim("a");
    expect(store.isGranted("a")).toBe(true);
    const release = store.claim("b");
    release();
    expect(store.isGranted("a")).toBe(true);
  });
});

describe("useNextAction", () => {
  it("a lone next button is orange on its very first render", () => {
    const seen: boolean[] = [];
    function Probe() {
      const granted = useNextAction(true, "Probe");
      seen.push(granted);
      return <i />;
    }
    render(
      <NocheRoot>
        <NocheScreen>
          <Probe />
        </NocheScreen>
      </NocheRoot>,
    );
    expect(seen[0]).toBe(true);
    expect(seen.every(Boolean)).toBe(true);
  });

  it("two asks on first render still end with exactly one orange", () => {
    vi.spyOn(console, "error").mockImplementation(() => undefined);
    const { container } = render(
      <NocheRoot>
        <NocheScreen>
          <NocheNextButton label="A" onPress={vi.fn()} />
          <NocheNextButton label="B" onPress={vi.fn()} />
        </NocheScreen>
      </NocheRoot>,
    );
    expect(container.querySelectorAll('[data-look="next"]')).toHaveLength(1);
  });

  it("grants one of two claims on a screen and says so in development", () => {
    const error = vi.spyOn(console, "error").mockImplementation(() => undefined);
    render(
      <NocheScreen>
        <Claim id="first" />
        <Claim id="second" />
      </NocheScreen>,
    );
    expect(screen.getByTestId("first")).toHaveTextContent("orange");
    expect(screen.getByTestId("second")).toHaveTextContent("quiet");
    expect(error).toHaveBeenCalledTimes(1);
    expect(String(error.mock.calls[0]?.[0])).toContain("second");
  });

  it("hands the orange to the next claim when the holder leaves", () => {
    vi.spyOn(console, "error").mockImplementation(() => undefined);
    function Screen() {
      const [showFirst, setShowFirst] = useState(true);
      return (
        <NocheScreen>
          {showFirst && <Claim id="first" />}
          <Claim id="second" />
          <button
            type="button"
            onClick={() => {
              setShowFirst(false);
            }}
          >
            go
          </button>
        </NocheScreen>
      );
    }
    render(<Screen />);
    expect(screen.getByTestId("second")).toHaveTextContent("quiet");
    act(() => {
      screen.getByText("go").click();
    });
    expect(screen.getByTestId("second")).toHaveTextContent("orange");
  });

  it("a claim that stops wanting gives the orange up", () => {
    function Screen({ firstWants }: { readonly firstWants: boolean }) {
      return (
        <NocheScreen>
          <Claim id="first" wants={firstWants} />
          <Claim id="second" />
        </NocheScreen>
      );
    }
    vi.spyOn(console, "error").mockImplementation(() => undefined);
    const { rerender } = render(<Screen firstWants />);
    expect(screen.getByTestId("second")).toHaveTextContent("quiet");
    rerender(<Screen firstWants={false} />);
    expect(screen.getByTestId("first")).toHaveTextContent("quiet");
    expect(screen.getByTestId("second")).toHaveTextContent("orange");
  });

  it("is safe in StrictMode: one orange, and the warning once", () => {
    const error = vi.spyOn(console, "error").mockImplementation(() => undefined);
    render(
      <StrictMode>
        <NocheScreen>
          <Claim id="first" />
          <Claim id="second" />
        </NocheScreen>
      </StrictMode>,
    );
    expect(screen.getByTestId("first")).toHaveTextContent("orange");
    expect(screen.getByTestId("second")).toHaveTextContent("quiet");
    expect(error).toHaveBeenCalledTimes(1);
  });

  it("two screens do not share the orange", () => {
    render(
      <>
        <NocheScreen>
          <Claim id="left" />
        </NocheScreen>
        <NocheScreen>
          <Claim id="right" />
        </NocheScreen>
      </>,
    );
    expect(screen.getByTestId("left")).toHaveTextContent("orange");
    expect(screen.getByTestId("right")).toHaveTextContent("orange");
  });

  it("outside any screen, the page has one orange", () => {
    vi.spyOn(console, "error").mockImplementation(() => undefined);
    render(
      <>
        <Claim id="one" />
        <Claim id="two" />
      </>,
    );
    expect(screen.getByTestId("one")).toHaveTextContent("orange");
    expect(screen.getByTestId("two")).toHaveTextContent("quiet");
  });

  it("a sheet is its own scope, so its orange does not take the page's", () => {
    const error = vi.spyOn(console, "error").mockImplementation(() => undefined);
    render(
      <NocheRoot>
        <NocheScreen>
          <Claim id="page" />
          <NocheSheet open title="Sheet" onClose={press}>
            <Claim id="inside" />
          </NocheSheet>
        </NocheScreen>
      </NocheRoot>,
    );
    expect(screen.getByTestId("page")).toHaveTextContent("orange");
    expect(screen.getByTestId("inside")).toHaveTextContent("orange");
    expect(error).not.toHaveBeenCalled();
  });
});

describe("the real pieces", () => {
  it("a second next button is drawn quiet", () => {
    vi.spyOn(console, "error").mockImplementation(() => undefined);
    render(
      <NocheScreen>
        <NocheNextButton label="One" onPress={press} />
        <NocheNextButton label="Two" onPress={press} />
      </NocheScreen>,
    );
    expect(screen.getByRole("button", { name: "One" })).toHaveAttribute("data-look", "next");
    expect(screen.getByRole("button", { name: "Two" })).toHaveAttribute("data-look", "text");
  });

  it("a disabled next button makes no claim", () => {
    const error = vi.spyOn(console, "error").mockImplementation(() => undefined);
    render(
      <NocheScreen>
        <NocheNextButton label="Off" />
        <NocheNextButton label="On" onPress={press} />
      </NocheScreen>,
    );
    expect(screen.getByRole("button", { name: "Off" })).toHaveAttribute("data-look", "disabled");
    expect(screen.getByRole("button", { name: "On" })).toHaveAttribute("data-look", "next");
    expect(error).not.toHaveBeenCalled();
  });

  it("the Map disc is orange beside the real next action and makes no claim", () => {
    const error = vi.spyOn(console, "error").mockImplementation(() => undefined);
    render(
      <NocheScreen>
        <NocheMapDisc label="Map" onPress={press} />
        <NocheNextButton label="Go" onPress={press} />
        <NocheMapDisc label="Map again" onPress={press} />
      </NocheScreen>,
    );
    expect(screen.getByRole("button", { name: "Go" })).toHaveAttribute("data-look", "next");
    expect(error).not.toHaveBeenCalled();
  });
});
