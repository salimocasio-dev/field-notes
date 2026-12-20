import { SPANISH } from "@coqui/contracts";
import { act, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import { YoScreen } from "../src/index.ts";
import {
  createTestServices,
  FakeCourseCatalog,
  makeReadyCheckCatalog,
  makeTestTownPack,
  makeUnreadyCheckCatalog,
} from "./fixtures.ts";

describe("YoScreen", () => {
  it("renders stats, chart, language card, minute pills, Speak in stories, and Level check", async () => {
    const { services, progressStore, navigator, haptics } = createTestServices({
      nowMs: Date.UTC(2026, 11, 16, 15, 0, 0),
      levelCheckReady: true,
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

  it("hides Level check row when unready via empty levelItems, CheckCatalog levelCheck: null, or extras.levelCheckAvailable: false", () => {
    // 1. Empty levelItems (non-CheckCatalog)
    const emptyCatalogServices = createTestServices({
      courseCatalog: new FakeCourseCatalog(SPANISH),
    });
    const { unmount: u1 } = render(<YoScreen services={emptyCatalogServices.services} />);
    expect(screen.queryByTestId("yo-level-check")).not.toBeInTheDocument();
    u1();

    // 2. CheckCatalog with levelCheck: null
    const nullCheckServices = createTestServices({
      courseCatalog: makeUnreadyCheckCatalog(SPANISH),
    });
    const { unmount: u2 } = render(<YoScreen services={nullCheckServices.services} />);
    expect(screen.queryByTestId("yo-level-check")).not.toBeInTheDocument();
    u2();

    // 3. Explicit extras.levelCheckAvailable: false overrides ready catalog
    const readyServices = createTestServices({
      courseCatalog: makeReadyCheckCatalog(SPANISH),
    });
    render(<YoScreen services={readyServices.services} extras={{ levelCheckAvailable: false }} />);
    expect(screen.queryByTestId("yo-level-check")).not.toBeInTheDocument();
  });

  it("updates Level check button label across Start, Continue, and View states", () => {
    const { services, progressStore } = createTestServices({ levelCheckReady: true });
    const { unmount } = render(<YoScreen services={services} />);

    const row = () => screen.getByTestId("yo-level-check");
    expect(within(row()).getByRole("button", { name: "Start" })).toBeInTheDocument();

    // In progress -> Continue
    act(() => {
      progressStore.setRawChecks({
        inProgress: {
          reading: {
            skill: "reading",
            testId: "lvl-read-1",
            taskIndex: 0,
            itemIndex: 0,
            answers: {},
            elapsedSeconds: 5,
            startedAtMs: 1000,
            updatedAtMs: 2000,
          },
        },
      });
    });
    expect(within(row()).getByRole("button", { name: "Continue" })).toBeInTheDocument();

    // Partial skills -> Continue
    act(() => {
      progressStore.setRawChecks({
        skills: {
          reading: { skill: "reading", points: 40, level: "a2", completedAtMs: 1000 },
        },
      });
    });
    expect(within(row()).getByRole("button", { name: "Continue" })).toBeInTheDocument();

    // All 4 skills completed -> View
    act(() => {
      progressStore.setRawChecks({
        skills: {
          reading: { skill: "reading", points: 40, level: "a2", completedAtMs: 1000 },
          listening: { skill: "listening", points: 45, level: "b1", completedAtMs: 2000 },
          writing: { skill: "writing", points: 42, level: "a2", completedAtMs: 3000 },
          speaking: { skill: "speaking", points: 48, level: "b1", completedAtMs: 4000 },
        },
      });
    });
    expect(within(row()).getByRole("button", { name: "View" })).toBeInTheDocument();

    // Legacy completed (nivel.historias) -> View
    act(() => {
      progressStore.setRawChecks(undefined);
      progressStore.setLevelResult({ historias: 3, cefr: "A2" });
    });
    expect(within(row()).getByRole("button", { name: "View" })).toBeInTheDocument();
    unmount();
  });
});
