import { makeSkillRecord } from "@coqui/contracts";
import { fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import { WelcomeSheet, YoScreen } from "../src/index.ts";
import { createTestServices } from "./fixtures.ts";

const NOW = Date.UTC(2026, 11, 16, 15, 0, 0);

describe("Me: Speak in stories switch row", () => {
  it("is one switch for the whole row: role, name, description, checked, toggle", async () => {
    const { services, progressStore, haptics } = createTestServices({ nowMs: NOW });
    render(<YoScreen services={services} />);

    const row = await screen.findByRole("switch", { name: "Speak in stories" });
    expect(row).toBe(screen.getByTestId("yo-habla"));
    expect(row.tagName).toBe("BUTTON");
    expect(row).toHaveAttribute("type", "button");
    await waitFor(() => {
      expect(row).toBeEnabled();
    });
    expect(row).toHaveAttribute("aria-checked", "true");

    // The subtitle is the description, not part of the name, and is inside the row.
    const describedBy = row.getAttribute("aria-describedby");
    expect(describedBy).not.toBeNull();
    const subtitle = document.getElementById(describedBy ?? "");
    expect(subtitle).toHaveTextContent("Some of the coquí's lines become your turn");
    expect(row).toContainElement(subtitle);
    expect(within(row).getByText("Speak in stories")).toBeInTheDocument();

    // The track is only a picture.
    expect(row.querySelector(".profile-switch-track")).toHaveAttribute("aria-hidden", "true");

    // Pressing the text anywhere in the row toggles it.
    fireEvent.click(within(row).getByText("Speak in stories"));
    expect(progressStore.setting("habla")).toBe(0);
    expect(row).toHaveAttribute("aria-checked", "false");
    expect(haptics.ticks).toBeGreaterThan(0);

    fireEvent.click(subtitle as HTMLElement);
    expect(progressStore.setting("habla")).toBe(1);
    expect(row).toHaveAttribute("aria-checked", "true");
  });

  it("is disabled, unchecked and does not toggle when speech is unavailable", async () => {
    const { services, progressStore } = createTestServices({ nowMs: NOW, speechAvailable: false });
    render(<YoScreen services={services} />);

    const row = await screen.findByRole("switch", { name: "Speak in stories" });
    await screen.findByTestId("yo-speech-note");
    expect(row).toBeDisabled();
    expect(row).toHaveAttribute("aria-checked", "false");
    fireEvent.click(row);
    expect(progressStore.setting("habla")).not.toBe(0);
    expect(row).toHaveAttribute("aria-checked", "false");
  });
});

describe("Me: skill counters", () => {
  it("says 'No words yet' while the course has no counted words", () => {
    const { services } = createTestServices({ nowMs: NOW });
    render(<YoScreen services={services} />);

    for (const [id, name] of [
      ["me-skill-listening", "Listening"],
      ["me-skill-speaking", "Speaking"],
    ] as const) {
      const row = screen.getByTestId(id);
      expect(row).toHaveTextContent(`${name}No words yet`);
      expect(row).not.toHaveTextContent("0 of 0");
      expect(within(row).getByRole("progressbar")).toHaveAccessibleName("No words yet");
      expect(within(row).getByRole("progressbar")).toHaveAttribute("aria-valuenow", "0");
    }
  });

  it("keeps 'N of M good' once there are words", () => {
    const { services, progressStore } = createTestServices({ nowMs: NOW });
    progressStore.setWord({
      w: "hola",
      primera: 1,
      oida: 1,
      ear: makeSkillRecord({ etapa: 4 }),
      mouth: makeSkillRecord({ etapa: 2 }),
      read: null,
    });
    progressStore.setWord({
      w: "pan",
      primera: 1,
      oida: 1,
      ear: makeSkillRecord({ etapa: 1 }),
      mouth: makeSkillRecord({ etapa: 4 }),
      read: null,
    });
    render(<YoScreen services={services} />);

    const listening = screen.getByTestId("me-skill-listening");
    expect(listening).toHaveTextContent("Listening1 of 2 good");
    expect(within(listening).getByRole("progressbar")).toHaveAccessibleName("1 of 2 words good");
    expect(screen.getByTestId("me-skill-speaking")).toHaveTextContent("Speaking1 of 2 good");
    expect(screen.queryByText("No words yet")).not.toBeInTheDocument();
  });
});

describe("Minutes segmented control", () => {
  it("Me: one radio group of four slots, the chosen one checked", () => {
    const { services, progressStore } = createTestServices({ nowMs: NOW });
    progressStore.setSetting("min", 30);
    render(<YoScreen services={services} />);

    const group = screen.getByRole("radiogroup", { name: "Minutes a day" });
    const radios = within(group).getAllByRole("radio");
    expect(radios.map((radio) => radio.textContent)).toEqual(["15 min", "30 min", "60 min", "120 min"]);
    expect(radios.map((radio) => radio.getAttribute("aria-checked"))).toEqual(["false", "true", "false", "false"]);

    fireEvent.click(within(group).getByRole("radio", { name: "120 min" }));
    expect(progressStore.setting("min")).toBe(120);
    const after = within(screen.getByRole("radiogroup", { name: "Minutes a day" })).getAllByRole("radio");
    expect(after.map((radio) => radio.getAttribute("aria-checked"))).toEqual(["false", "false", "false", "true"]);
  });

  it("Welcome step 2: the same group, the chosen slot follows the setting", () => {
    const { services, progressStore } = createTestServices();
    render(<WelcomeSheet open services={services} step={1} onClose={() => undefined} />);

    const group = screen.getByRole("radiogroup", { name: "How much time a day?" });
    expect(group).toHaveClass("profile-segmented");
    const radios = within(group).getAllByRole("radio");
    expect(radios).toHaveLength(4);
    expect(radios.every((radio) => radio.getAttribute("aria-checked") === "false")).toBe(true);

    fireEvent.click(within(group).getByRole("radio", { name: "60 min" }));
    expect(progressStore.setting("min")).toBe(60);
    expect(within(group).getByRole("radio", { name: "60 min" })).toHaveAttribute("aria-checked", "true");
    expect(within(group).getByRole("radio", { name: "15 min" })).toHaveAttribute("aria-checked", "false");
  });

  it("supports WAI-ARIA roving tabIndex and wrap-around arrow/Home/End navigation", () => {
    const { services, progressStore } = createTestServices({ nowMs: NOW });

    // When none is selected, first slot gets tabIndex=0
    const { unmount } = render(<YoScreen services={services} />);
    const unselectedGroup = screen.getByRole("radiogroup", { name: "Minutes a day" });
    const initialRadios = within(unselectedGroup).getAllByRole("radio");
    expect(initialRadios.map((r) => r.getAttribute("tabindex"))).toEqual(["0", "-1", "-1", "-1"]);
    unmount();

    // When 30 min is selected, second slot gets tabIndex=0 and arrow keys move focus + selection
    progressStore.setSetting("min", 30);
    render(<YoScreen services={services} />);
    const group = screen.getByRole("radiogroup", { name: "Minutes a day" });
    const radios = (): HTMLElement[] => within(group).getAllByRole("radio");
    expect(radios().map((r) => r.getAttribute("tabindex"))).toEqual(["-1", "0", "-1", "-1"]);

    radios()[1]?.focus();
    fireEvent.keyDown(radios()[1] as HTMLElement, { key: "ArrowRight" });
    expect(progressStore.setting("min")).toBe(60);
    expect(document.activeElement).toBe(radios()[2]);
    expect(radios().map((r) => r.getAttribute("tabindex"))).toEqual(["-1", "-1", "0", "-1"]);

    fireEvent.keyDown(radios()[2] as HTMLElement, { key: "ArrowDown" });
    expect(progressStore.setting("min")).toBe(120);
    expect(document.activeElement).toBe(radios()[3]);

    // Wraps around from last to first
    fireEvent.keyDown(radios()[3] as HTMLElement, { key: "ArrowRight" });
    expect(progressStore.setting("min")).toBe(15);
    expect(document.activeElement).toBe(radios()[0]);

    // Wraps around from first to last with ArrowLeft and ArrowUp
    fireEvent.keyDown(radios()[0] as HTMLElement, { key: "ArrowLeft" });
    expect(progressStore.setting("min")).toBe(120);
    expect(document.activeElement).toBe(radios()[3]);

    fireEvent.keyDown(radios()[3] as HTMLElement, { key: "ArrowUp" });
    expect(progressStore.setting("min")).toBe(60);
    expect(document.activeElement).toBe(radios()[2]);

    fireEvent.keyDown(radios()[2] as HTMLElement, { key: "Home" });
    expect(progressStore.setting("min")).toBe(15);
    expect(document.activeElement).toBe(radios()[0]);

    fireEvent.keyDown(radios()[0] as HTMLElement, { key: "End" });
    expect(progressStore.setting("min")).toBe(120);
    expect(document.activeElement).toBe(radios()[3]);
  });
});

describe("Me scroll viewport", () => {
  it("wraps the page in its own scroller and keeps the sheets outside it", () => {
    const { services } = createTestServices({ nowMs: NOW });
    services.progressStore.setSetting("bienvenida", 1);
    render(<YoScreen services={services} />);

    const scroller = screen.getByTestId("me-scroll");
    expect(scroller).toContainElement(screen.getByTestId("yo-screen"));
    expect(scroller).toContainElement(screen.getByTestId("build-number"));

    fireEvent.click(screen.getByRole("button", { name: "How Coquí works" }));
    const dialog = document.querySelector("dialog");
    expect(dialog).not.toBeNull();
    expect(scroller).not.toContainElement(dialog);
  });
});
