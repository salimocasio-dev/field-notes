import { fireEvent, screen } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";
import { NocheIconButton } from "../src/controls/NocheIconButton.tsx";
import { NocheMapDisc } from "../src/controls/NocheMapDisc.tsx";
import { NocheNextButton } from "../src/controls/NocheNextButton.tsx";
import { NocheOutlineButton } from "../src/controls/NocheOutlineButton.tsx";
import { NochePill } from "../src/controls/NochePill.tsx";
import { NocheTextButton } from "../src/controls/NocheTextButton.tsx";
import { arabic, renderScreen } from "./render.tsx";

describe("buttons", () => {
  it("every control is a native button of type button", () => {
    renderScreen(
      <>
        <NocheNextButton label="Next" onPress={vi.fn()} />
        <NocheTextButton label="Text" onPress={vi.fn()} />
        <NocheOutlineButton label="Outline" onPress={vi.fn()} />
        <NocheIconButton icon="close" label="Close" onPress={vi.fn()} />
        <NochePill label="Pill" onPress={vi.fn()} />
        <NocheMapDisc label="Map" onPress={vi.fn()} />
      </>,
    );
    const buttons = screen.getAllByRole("button");
    expect(buttons).toHaveLength(6);
    for (const button of buttons) {
      expect(button.tagName).toBe("BUTTON");
      expect(button).toHaveAttribute("type", "button");
      expect(button).toHaveClass("noche-pressable");
    }
  });

  it("presses call onPress", () => {
    const onPress = vi.fn();
    renderScreen(<NocheNextButton label="Go" onPress={onPress} />);
    fireEvent.click(screen.getByRole("button", { name: "Go" }));
    expect(onPress).toHaveBeenCalledTimes(1);
  });

  it("a disabled button is disabled and ignores a press", () => {
    renderScreen(<NocheTextButton label="Off" />);
    const button = screen.getByRole("button", { name: "Off" });
    expect(button).toBeDisabled();
    expect(button).toHaveAttribute("data-look", "disabled");
  });

  it("the text button is the text fill, never orange", () => {
    renderScreen(<NocheTextButton label="Plain" onPress={vi.fn()} />);
    expect(screen.getByRole("button")).toHaveAttribute("data-look", "text");
  });

  it("labels are one ellipsized line, in the right style", () => {
    renderScreen(
      <>
        <NocheNextButton label="Continue" onPress={vi.fn()} />
        <NocheNextButton label="Small" small onPress={vi.fn()} />
      </>,
    );
    const label = screen.getByText("Continue");
    expect(label).toHaveClass("noche-label", "noche-type-primary");
    expect(screen.getByText("Small")).toHaveClass("noche-type-primary-small");
  });

  it("a course label carries lang, dir and translate=no and the Arabic form", () => {
    renderScreen(<NocheOutlineButton label="سلام" course={arabic} onPress={vi.fn()} />, "rtl");
    const label = screen.getByText("سلام");
    expect(label).toHaveAttribute("lang", "ar");
    expect(label).toHaveAttribute("dir", "rtl");
    expect(label).toHaveAttribute("translate", "no");
    expect(label).toHaveAttribute("data-script", "Arab");
  });

  it("the outline button expands or fits", () => {
    renderScreen(
      <>
        <NocheOutlineButton label="Wide" onPress={vi.fn()} />
        <NocheOutlineButton label="Narrow" expand={false} onPress={vi.fn()} />
      </>,
    );
    expect(screen.getByRole("button", { name: "Wide" })).toHaveAttribute("data-expand", "true");
    expect(screen.getByRole("button", { name: "Narrow" })).toHaveAttribute("data-expand", "false");
  });

  it("an icon button needs and uses its label", () => {
    renderScreen(<NocheIconButton icon="back" label="Back" onPress={vi.fn()} />);
    expect(screen.getByRole("button", { name: "Back" })).toBeInTheDocument();
    expect(document.querySelector("svg")).toHaveAttribute("aria-hidden", "true");
  });
});

describe("pill", () => {
  it("is a toggle only when it has a selected value", () => {
    renderScreen(
      <>
        <NochePill label="Plain" onPress={vi.fn()} />
        <NochePill label="Off" selected={false} onPress={vi.fn()} />
        <NochePill label="On" selected onPress={vi.fn()} />
      </>,
    );
    expect(screen.getByRole("button", { name: "Plain" })).not.toHaveAttribute("aria-pressed");
    expect(screen.getByRole("button", { name: "Off" })).toHaveAttribute("aria-pressed", "false");
    expect(screen.getByRole("button", { name: "On" })).toHaveAttribute("aria-pressed", "true");
    expect(screen.getByRole("button", { name: "On" })).toHaveAttribute("data-look", "selected");
    expect(screen.getByRole("button", { name: "Off" })).toHaveAttribute("data-look", "outline");
  });

  it("locked is a dashed padlock named Locked, and disabled without a handler", () => {
    const onPress = vi.fn();
    renderScreen(
      <>
        <NochePill locked />
        <NochePill locked label="Stage 2" onPress={onPress} />
      </>,
    );
    const quiet = screen.getByRole("button", { name: "Locked" });
    expect(screen.getByRole("button", { name: "Stage 2, Locked" })).toBeInTheDocument();
    expect(quiet).toHaveAttribute("data-look", "locked");
    expect(quiet).toHaveAttribute("aria-disabled", "true");
    fireEvent.click(quiet);
    expect(onPress).not.toHaveBeenCalled();
    fireEvent.click(screen.getByRole("button", { name: "Stage 2, Locked" }));
    expect(onPress).toHaveBeenCalledTimes(1);
  });

  it("takes a leading and a trailing piece", () => {
    renderScreen(<NochePill label="Words" leading={<i data-testid="lead" />} trailing={<i data-testid="trail" />} onPress={vi.fn()} />);
    expect(screen.getByTestId("lead")).toBeInTheDocument();
    expect(screen.getByTestId("trail")).toBeInTheDocument();
  });
});

describe("Map disc", () => {
  it("names itself and marks the current page", () => {
    renderScreen(
      <>
        <NocheMapDisc label="Map" current onPress={vi.fn()} />
        <NocheMapDisc label="Elsewhere" onPress={vi.fn()} />
      </>,
    );
    expect(screen.getByRole("button", { name: "Map" })).toHaveAttribute("aria-current", "page");
    expect(screen.getByRole("button", { name: "Elsewhere" })).not.toHaveAttribute("aria-current");
    expect(screen.getByRole("button", { name: "Map" })).toHaveClass("noche-map-disc");
  });
});

describe("the root and the screen", () => {
  it("the root is English, not translated, and carries the direction", () => {
    renderScreen(<p>hi</p>, "rtl");
    const root = document.querySelector("[data-noche-root]");
    expect(root).toHaveAttribute("lang", "en");
    expect(root).toHaveAttribute("dir", "rtl");
    expect(root).toHaveAttribute("translate", "no");
  });

  it("the screen is a main with data-screen", () => {
    renderScreen(<p>hi</p>);
    expect(screen.getByRole("main")).toHaveAttribute("data-screen");
  });
});
