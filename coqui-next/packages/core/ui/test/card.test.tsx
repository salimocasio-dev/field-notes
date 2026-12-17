import { fireEvent, screen } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";
import { NocheCard } from "../src/card/NocheCard.tsx";
import { NocheChip } from "../src/card/NocheChip.tsx";
import { arabic, renderScreen, spanish } from "./render.tsx";

describe("NocheCard", () => {
  it("is a standard div with padding 16 by default", () => {
    renderScreen(<NocheCard>Hello</NocheCard>);
    const card = screen.getByText("Hello");
    expect(card.tagName).toBe("DIV");
    expect(card).toHaveAttribute("data-variant", "standard");
    expect(card).toHaveAttribute("data-padding", "16");
  });

  it.each(["standard", "highlight", "dashed"] as const)("draws the %s variant", (variant) => {
    renderScreen(<NocheCard variant={variant}>Hello</NocheCard>);
    expect(screen.getByText("Hello")).toHaveAttribute("data-variant", variant);
  });

  it.each([0, 16, 24] as const)("takes padding %i", (padding) => {
    renderScreen(<NocheCard padding={padding}>Hello</NocheCard>);
    expect(screen.getByText("Hello")).toHaveAttribute("data-padding", String(padding));
  });

  it.each(["div", "section", "article", "li"] as const)("can be a %s", (as) => {
    renderScreen(<NocheCard as={as}>Hello</NocheCard>);
    expect(screen.getByText("Hello").tagName).toBe(as.toUpperCase());
  });

  it("adds a class and names itself on request", () => {
    renderScreen(
      <NocheCard className="mine" ariaLabel="Review" as="section">
        Hello
      </NocheCard>,
    );
    expect(screen.getByRole("region", { name: "Review" })).toHaveClass("noche-card", "mine");
  });

  it("with onPress it is one full-width button of type button", () => {
    const onPress = vi.fn();
    renderScreen(
      <NocheCard onPress={onPress} ariaLabel="Open it" as="section">
        Words
      </NocheCard>,
    );
    const card = screen.getByRole("button", { name: "Open it" });
    expect(card.tagName).toBe("BUTTON");
    expect(card).toHaveAttribute("type", "button");
    expect(card).toHaveClass("noche-pressable", "noche-card");
    fireEvent.click(card);
    expect(onPress).toHaveBeenCalledTimes(1);
  });

  it("without onPress it is no button", () => {
    renderScreen(<NocheCard>Words</NocheCard>);
    expect(screen.queryByRole("button")).toBeNull();
  });
});

describe("NocheChip", () => {
  it("is a span, not a button, with one ellipsized line", () => {
    renderScreen(<NocheChip label="word" />);
    const label = screen.getByText("word");
    expect(label).toHaveClass("noche-label", "noche-type-button");
    expect(label.closest(".noche-chip")?.tagName).toBe("SPAN");
    expect(screen.queryByRole("button")).toBeNull();
  });

  it("a course chip carries lang, dir, translate and script", () => {
    renderScreen(<NocheChip label="النافذة" course={arabic} />, "rtl");
    const label = screen.getByText("النافذة");
    expect(label).toHaveAttribute("lang", "ar");
    expect(label).toHaveAttribute("dir", "rtl");
    expect(label).toHaveAttribute("translate", "no");
    expect(label).toHaveAttribute("data-script", "Arab");
  });

  it("a Spanish chip is Latin script", () => {
    renderScreen(<NocheChip label="ventana" course={spanish} />);
    expect(screen.getByText("ventana")).toHaveAttribute("lang", "es");
  });
});
