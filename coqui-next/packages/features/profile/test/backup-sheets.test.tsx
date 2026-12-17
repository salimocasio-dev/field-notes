import {
  BackupFileError,
  type BackupFileSaver,
  type BackupSummary,
  type ProgressBackup,
} from "@coqui/contracts";
import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";
import {
  formatBackupSummary,
  MoveProgressSheet,
  StartOverSheet,
  YoScreen,
  type BackupFilePicker,
} from "../src/index.ts";
import { createTestServices } from "./fixtures.ts";

describe("MoveProgressSheet & StartOverSheet", () => {
  it("formats BackupSummary deterministically in UTC", () => {
    const summary: BackupSummary = {
      made: Date.UTC(2026, 11, 8, 18, 3, 0),
      build: "412",
      wordsByLanguage: { es: 120, fr: 1 },
      streakDays: 7,
      totalMinutes: 135,
      bookCount: 2,
      savedVideoCount: 1,
    };
    expect(formatBackupSummary(summary)).toBe(
      "From Dec 8, 2026 (UTC). Spanish: 120 words. French: 1 word. 7-day streak. 2 h 15 min. 2 books. 1 video.",
    );
  });

  it("saves backup, handles cancel & write error, inspects and restores, and maps all BackupFileError reasons", async () => {
    const { services } = createTestServices({
      nowMs: Date.UTC(2026, 11, 16, 15, 0, 0),
    });

    const summary: BackupSummary = {
      made: Date.UTC(2026, 11, 8, 18, 3, 0),
      build: "412",
      wordsByLanguage: { es: 42 },
      streakDays: 5,
      totalMinutes: 60,
      bookCount: 1,
      savedVideoCount: 0,
    };

    const inspectMock = vi.fn(() => summary);
    const restoreMock = vi.fn(() => Promise.resolve());
    const progressBackup: ProgressBackup = {
      makeFile: vi.fn(() => Promise.resolve('{"format":"coqui-progress","version":1}')),
      inspect: inspectMock,
      restore: restoreMock,
      eraseAll: vi.fn(() => Promise.resolve()),
    };

    const backupFileSaver: BackupFileSaver = {
      save: vi
        .fn()
        .mockResolvedValueOnce("Downloads")
        .mockResolvedValueOnce(null)
        .mockRejectedValueOnce(new Error("disk full")),
    };

    const backupFilePicker: BackupFilePicker = {
      pickJson: vi
        .fn()
        .mockResolvedValueOnce({ name: "coqui.json", text: '{"format":"coqui-progress"}' })
        .mockResolvedValueOnce({ name: "bad.json", text: "not json" })
        .mockResolvedValueOnce({ name: "new.json", text: '{"version":9}' })
        .mockResolvedValueOnce({ name: "corrupt.json", text: "{}" })
        .mockResolvedValueOnce({ name: "fail.json", text: "{}" }),
    };

    render(
      <YoScreen
        services={services}
        extras={{ progressBackup, backupFileSaver, backupFilePicker }}
      />,
    );

    fireEvent.click(screen.getByTestId("yo-move-progress-row"));
    expect(screen.getByTestId("move-progress-sheet")).toBeInTheDocument();

    // Save success
    fireEvent.click(screen.getByRole("button", { name: "Save a backup file" }));
    expect(await screen.findByTestId("backup-status-message")).toHaveTextContent(
      "Saved to Downloads.",
    );

    // Cancel save (returns null) -> clears previous status without error
    fireEvent.click(screen.getByRole("button", { name: "Save a backup file" }));
    await waitFor(() => {
      expect(screen.queryByTestId("backup-status-message")).not.toBeInTheDocument();
    });

    // Save error
    fireEvent.click(screen.getByRole("button", { name: "Save a backup file" }));
    expect(await screen.findByTestId("backup-error-message")).toHaveTextContent(
      "Coquí could not save it. Nothing was changed.",
    );

    // Open & confirm restore
    fireEvent.click(screen.getByRole("button", { name: "Open a backup file" }));
    expect(await screen.findByTestId("backup-restore-confirm-view")).toBeInTheDocument();
    expect(screen.getByTestId("backup-restore-summary")).toHaveTextContent(
      "From Dec 8, 2026 (UTC). Spanish: 42 words. 5-day streak. 1 h. 1 book. 0 videos.",
    );

    fireEvent.click(screen.getByRole("button", { name: "Replace" }));
    expect(restoreMock).toHaveBeenCalledTimes(1);
    await waitFor(() => {
      expect(screen.queryByTestId("backup-restore-confirm-view")).not.toBeInTheDocument();
    });

    // Reopen and verify all 4 BackupFileError reasons
    fireEvent.click(screen.getByTestId("yo-move-progress-row"));
    inspectMock
      .mockImplementationOnce(() => {
        throw new BackupFileError("notBackup");
      })
      .mockImplementationOnce(() => {
        throw new BackupFileError("newerVersion");
      })
      .mockImplementationOnce(() => {
        throw new BackupFileError("damaged");
      })
      .mockImplementationOnce(() => {
        throw new BackupFileError("writeFailed");
      });

    fireEvent.click(screen.getByRole("button", { name: "Open a backup file" }));
    expect(await screen.findByTestId("backup-error-message")).toHaveTextContent(
      "This is not a Coquí backup file.",
    );

    fireEvent.click(screen.getByRole("button", { name: "Open a backup file" }));
    expect(await screen.findByTestId("backup-error-message")).toHaveTextContent(
      "This file is from a newer Coquí. Update the app first.",
    );

    fireEvent.click(screen.getByRole("button", { name: "Open a backup file" }));
    expect(await screen.findByTestId("backup-error-message")).toHaveTextContent(
      "This file is damaged. Nothing was changed.",
    );

    fireEvent.click(screen.getByRole("button", { name: "Open a backup file" }));
    expect(await screen.findByTestId("backup-error-message")).toHaveTextContent(
      "Coquí could not save it. Nothing was changed.",
    );
  });

  it("stays non-dismissible while busy and completes two-step Start over flow", async () => {
    const { services } = createTestServices();
    let resolveErase: (() => void) | undefined;
    const erasePromise = new Promise<void>((resolve) => {
      resolveErase = resolve;
    });

    const progressBackup: ProgressBackup = {
      makeFile: vi.fn(() => Promise.resolve("{}")),
      inspect: vi.fn(),
      restore: vi.fn(() => Promise.resolve()),
      eraseAll: vi
        .fn()
        .mockImplementationOnce(() => erasePromise)
        .mockRejectedValueOnce(new Error("erase failed")),
    };
    const backupFileSaver: BackupFileSaver = {
      save: vi.fn(() => Promise.resolve("Files")),
    };
    const onClose = vi.fn();

    const { unmount } = render(
      <StartOverSheet
        open
        services={services}
        extras={{ progressBackup, backupFileSaver }}
        onClose={onClose}
      />,
    );

    expect(screen.getByTestId("start-over-step-1")).toBeInTheDocument();
    expect(screen.getByText("Every language's words")).toBeInTheDocument();
    expect(screen.getByText("Settings")).toBeInTheDocument();

    fireEvent.click(screen.getByRole("button", { name: "Save a backup file first" }));
    expect(await screen.findByTestId("start-over-status-message")).toHaveTextContent(
      "Saved to Files.",
    );

    fireEvent.click(screen.getByRole("button", { name: "Start over" }));
    expect(screen.getByTestId("start-over-step-2")).toBeInTheDocument();

    fireEvent.click(screen.getByRole("button", { name: "Erase everything" }));
    // Busy: close button does not dismiss
    fireEvent.click(screen.getByRole("button", { name: "Close" }));
    expect(onClose).not.toHaveBeenCalled();

    resolveErase?.();
    await waitFor(() => {
      expect(onClose).toHaveBeenCalledTimes(1);
    });
    unmount();

    // MoveProgressSheet stays non-dismissible while busy
    const slowRestore = new Promise<void>(() => undefined);
    const slowBackup: ProgressBackup = {
      makeFile: vi.fn(() => slowRestore as unknown as Promise<string>),
      inspect: vi.fn(),
      restore: vi.fn(),
      eraseAll: vi.fn(),
    };
    const onMoveClose = vi.fn();
    render(
      <MoveProgressSheet
        open
        services={services}
        extras={{ progressBackup: slowBackup, backupFileSaver }}
        onClose={onMoveClose}
      />,
    );
    fireEvent.click(screen.getByRole("button", { name: "Save a backup file" }));
    fireEvent.click(screen.getByRole("button", { name: "Close" }));
    expect(onMoveClose).not.toHaveBeenCalled();
  });
});
