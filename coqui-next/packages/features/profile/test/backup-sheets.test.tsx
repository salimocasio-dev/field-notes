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

function getDialog(): HTMLDialogElement {
  const dialog = document.querySelector("dialog");
  expect(dialog).not.toBeNull();
  if (dialog === null) throw new Error("expected open dialog");
  return dialog;
}

function assertNonDismissible(onClose: ReturnType<typeof vi.fn>): void {
  const dialog = getDialog();
  expect(screen.queryByRole("button", { name: "Close" })).not.toBeInTheDocument();
  expect(dialog).toHaveAttribute("closedby", "none");
  dialog.dispatchEvent(new Event("cancel", { cancelable: true }));
  fireEvent.pointerDown(dialog);
  fireEvent.click(dialog);
  expect(onClose).not.toHaveBeenCalled();
}

function assertDismissibleClose(onClose: ReturnType<typeof vi.fn>): void {
  const dialog = getDialog();
  expect(dialog).not.toHaveAttribute("closedby");
  fireEvent.click(screen.getByRole("button", { name: "Close" }));
  expect(onClose).toHaveBeenCalledTimes(1);
}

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
    let rejectErase: ((reason?: unknown) => void) | undefined;
    const failingErasePromise = new Promise<void>((_, reject) => {
      rejectErase = reject;
    });

    const progressBackup: ProgressBackup = {
      makeFile: vi.fn(() => Promise.resolve("{}")),
      inspect: vi.fn(),
      restore: vi.fn(() => Promise.resolve()),
      eraseAll: vi
        .fn()
        .mockImplementationOnce(() => erasePromise)
        .mockImplementationOnce(() => failingErasePromise),
    };
    const backupFileSaver: BackupFileSaver = {
      save: vi.fn(() => Promise.resolve("Files")),
    };
    const onClose = vi.fn();

    const firstView = render(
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

    // Idle: Close button is rendered and calls onClose
    assertDismissibleClose(onClose);
    onClose.mockClear();

    fireEvent.click(screen.getByRole("button", { name: "Save a backup file first" }));
    expect(await screen.findByTestId("start-over-status-message")).toHaveTextContent(
      "Saved to Files.",
    );

    fireEvent.click(screen.getByRole("button", { name: "Start over" }));
    expect(screen.getByTestId("start-over-step-2")).toBeInTheDocument();

    fireEvent.click(screen.getByRole("button", { name: "Erase everything" }));
    assertNonDismissible(onClose);

    resolveErase?.();
    await waitFor(() => {
      expect(onClose).toHaveBeenCalledTimes(1);
    });
    firstView.unmount();
    onClose.mockClear();

    // When eraseAll rejects, busy returns to false and Close reappears
    render(
      <StartOverSheet
        open
        services={services}
        extras={{ progressBackup, backupFileSaver }}
        onClose={onClose}
      />,
    );
    fireEvent.click(screen.getByRole("button", { name: "Start over" }));
    fireEvent.click(screen.getByRole("button", { name: "Erase everything" }));
    assertNonDismissible(onClose);

    rejectErase?.(new Error("erase failed"));
    expect(await screen.findByTestId("start-over-error-message")).toBeInTheDocument();
    assertDismissibleClose(onClose);
  });

  it("toggles MoveProgressSheet dismissible state across idle, pending save, completed save, and pending restore", async () => {
    const { services } = createTestServices();
    let resolveMakeFile: ((value: string) => void) | undefined;
    const makeFilePromise = new Promise<string>((resolve) => {
      resolveMakeFile = resolve;
    });
    let resolveRestore: (() => void) | undefined;
    const restorePromise = new Promise<void>((resolve) => {
      resolveRestore = resolve;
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
    const progressBackup: ProgressBackup = {
      makeFile: vi.fn(() => makeFilePromise),
      inspect: vi.fn(() => summary),
      restore: vi.fn(() => restorePromise),
      eraseAll: vi.fn(),
    };
    const backupFileSaver: BackupFileSaver = {
      save: vi.fn(() => Promise.resolve("Files")),
    };
    const backupFilePicker: BackupFilePicker = {
      pickJson: vi.fn(() => Promise.resolve({ name: "coqui.json", text: '{"format":"coqui-progress"}' })),
    };
    const onClose = vi.fn();

    render(
      <MoveProgressSheet
        open
        services={services}
        extras={{ progressBackup, backupFileSaver, backupFilePicker }}
        onClose={onClose}
      />,
    );

    // Idle: Close button is rendered and calls onClose
    assertDismissibleClose(onClose);
    onClose.mockClear();

    // Pending save: non-dismissible (no Close button, closedby="none", cancel/scrim ignored)
    fireEvent.click(screen.getByRole("button", { name: "Save a backup file" }));
    assertNonDismissible(onClose);

    // Save completes while sheet stays open: Close button reappears
    resolveMakeFile?.('{"format":"coqui-progress","version":1}');
    expect(await screen.findByTestId("backup-status-message")).toHaveTextContent(
      "Saved to Files.",
    );
    assertDismissibleClose(onClose);
    onClose.mockClear();

    // Pending restore: non-dismissible while restore is pending
    fireEvent.click(screen.getByRole("button", { name: "Open a backup file" }));
    expect(await screen.findByTestId("backup-restore-confirm-view")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Replace" }));
    assertNonDismissible(onClose);

    resolveRestore?.();
    await waitFor(() => {
      expect(onClose).toHaveBeenCalledTimes(1);
    });
  });
});
