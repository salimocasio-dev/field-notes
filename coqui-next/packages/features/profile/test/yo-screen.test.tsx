import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import { YoScreen } from "../src/index.ts";
import { createTestServices, makeTestTownPack } from "./fixtures.ts";

describe("YoScreen", () => {
  it("renders stats, chart, language card, minute pills, Speak in stories, and Level check", async () => {
    const { services, progressStore, navigator, haptics } = createTestServices({
      nowMs: Date.UTC(2026, 11, 16, 15, 0, 0),
    });
    progressStore.totalMinutes = 75;
    progressStore.currentStreak = 3;
    progressStore.setSetting("min", 30);

    render(
      <YoScreen
        services={services}
        extras={{ townPack: makeTestTownPack() }}
        utcOffsetMinutes={0}
      />,
    );

    expect(screen.getByRole("heading", { name: "Me" })).toBeInTheDocument();
    expect(screen.getByTestId("me-total-minutes")).toHaveTextContent("75");
    expect(screen.getByTestId("me-streak")).toHaveTextContent("3 days");
    expect(screen.getByTestId("me-place-progress")).toHaveTextContent("A1 · place 1 of 3");
    expect(screen.getByTestId("me-skill-reading")).toHaveTextContent("Open now. Counts from A2.");
    expect(screen.getByTestId("build-number")).toHaveTextContent("build 412");

    // Pre-billing honesty: no Plans / billing / upgrade row in Me
    expect(screen.queryByText("Plans")).not.toBeInTheDocument();

    // Backup rows hidden when progressBackup is not supplied
    expect(screen.queryByTestId("yo-move-progress-row")).not.toBeInTheDocument();
    expect(screen.queryByTestId("yo-start-over-row")).not.toBeInTheDocument();

    // Minutes a day updates setting and triggers haptics
    fireEvent.click(screen.getByRole("radio", { name: "60 min" }));
    expect(progressStore.setting("min")).toBe(60);
    expect(haptics.ticks).toBeGreaterThan(0);

    // Speak in stories toggles when speech is available
    const speakSwitch = await screen.findByTestId("yo-habla");
    await waitFor(() => {
      expect(speakSwitch).not.toBeDisabled();
    });
    expect(speakSwitch).toHaveAttribute("aria-checked", "true");
    fireEvent.click(speakSwitch);
    expect(progressStore.setting("habla")).toBe(0);

    // Level check navigates to levelCheckRoute
    fireEvent.click(screen.getByRole("button", { name: "Start" }));
    expect(navigator.history).toContainEqual({ type: "levelCheckRoute" });

    // Language chip navigates to languagesRoute
    fireEvent.click(screen.getByTestId("me-language-chip"));
    expect(navigator.history).toContainEqual({ type: "languagesRoute" });
  });

  it("shows speech-unavailable once-a-day note and persists notaHabla", async () => {
    const { services, progressStore } = createTestServices({
      nowMs: Date.UTC(2026, 11, 16, 15, 0, 0),
      speechAvailable: false,
    });

    render(<YoScreen services={services} />);

    const note = await screen.findByTestId("yo-speech-note");
    expect(note).toHaveTextContent("Speaking in stories isn't available on this device right now.");
    expect(progressStore.setting("notaHabla")).toBe("2026-12-16");
    expect(screen.getByTestId("yo-habla")).toBeDisabled();
  });

  it("shows one-time iOS browser install hint and dismisses cleanly", async () => {
    const { services, host } = createTestServices({
      appInfo: { isWeb: true, isIos: true, installed: false },
    });

    const { unmount } = render(<YoScreen services={services} />);

    const hint = await screen.findByTestId("install-hint");
    expect(hint).toHaveTextContent("To install: Share, then Add to Home Screen");
    expect(host.keyValueStore.read("coqui.yo.installHintShown")).toBe("1");

    fireEvent.click(screen.getByRole("button", { name: "Close" }));
    expect(screen.queryByTestId("install-hint")).not.toBeInTheDocument();

    unmount();
    render(<YoScreen services={services} />);
    expect(screen.queryByTestId("install-hint")).not.toBeInTheDocument();
  });

  it("opens How Coquí works, Offline packs, and About sheets", () => {
    const { services } = createTestServices();
    services.progressStore.setSetting("bienvenida", 1);

    render(<YoScreen services={services} />);

    fireEvent.click(screen.getByRole("button", { name: "How Coquí works" }));
    expect(screen.getByTestId("welcome-step-0")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Close" }));

    fireEvent.click(screen.getByTestId("yo-offline-packs-row"));
    expect(screen.getByTestId("offline-packs-sheet")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Close" }));

    fireEvent.click(screen.getByTestId("about-row"));
    expect(screen.getByTestId("about-sheet")).toBeInTheDocument();
  });
});
