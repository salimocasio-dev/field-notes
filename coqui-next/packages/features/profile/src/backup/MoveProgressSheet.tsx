import { BackupFileError, type BackupSummary } from "@coqui/contracts";
import { NocheNextButton, NocheOutlineButton, NocheSheet, typeClass } from "@coqui/ui";
import type { CoquiServices } from "@coqui/wiring";
import { useRef, useState, type ChangeEvent } from "react";
import type { ProfileExtras } from "../types.ts";
import {
  backupCancelButton,
  backupErrorForReason,
  backupMoveIntro,
  backupMoveTitle,
  backupOpenButton,
  backupReplaceButton,
  backupReplacePrompt,
  backupSaveButton,
  formatBackupSummary,
} from "../wording.ts";
import { knownLanguageNames, runBackupSave } from "./backup-format.ts";

export interface MoveProgressSheetProps {
  readonly open: boolean;
  readonly services: CoquiServices;
  readonly extras?: ProfileExtras | undefined;
  readonly onClose: () => void;
}

function RestoreConfirmView({
  summaryText,
  busy,
  onConfirm,
  onCancel,
}: {
  readonly summaryText: string;
  readonly busy: boolean;
  readonly onConfirm: () => void;
  readonly onCancel: () => void;
}) {
  return (
    <div className="profile-stack" data-testid="backup-restore-confirm-view">
      <div className="profile-card profile-card--ground">
        <p className={`${typeClass("body")} profile-text`} data-testid="backup-restore-summary">
          {summaryText}
        </p>
      </div>
      <p className={`${typeClass("rowTitle")} profile-text`} data-testid="backup-restore-prompt">
        {backupReplacePrompt}
      </p>
      <div className="profile-stack profile-stack--tight">
        <NocheNextButton label={backupReplaceButton} onPress={busy ? undefined : onConfirm} />
        <NocheOutlineButton label={backupCancelButton} onPress={busy ? undefined : onCancel} />
      </div>
    </div>
  );
}

function MoveProgressMainView({
  busy,
  statusMessage,
  errorMessage,
  onSave,
  onOpen,
}: {
  readonly busy: boolean;
  readonly statusMessage: string | null;
  readonly errorMessage: string | null;
  readonly onSave: () => void;
  readonly onOpen: () => void;
}) {
  return (
    <div className="profile-stack" data-testid="move-progress-sheet">
      <p className={`${typeClass("bodySmall")} profile-muted`}>{backupMoveIntro}</p>
      <div className="profile-stack profile-stack--tight">
        <NocheNextButton label={backupSaveButton} onPress={busy ? undefined : onSave} />
        <NocheOutlineButton label={backupOpenButton} onPress={busy ? undefined : onOpen} />
      </div>
      {statusMessage !== null && (
        <p className={`${typeClass("body")} profile-text`} data-testid="backup-status-message">
          {statusMessage}
        </p>
      )}
      {errorMessage !== null && (
        <p
          role="alert"
          className={`${typeClass("body")} profile-text`}
          data-testid="backup-error-message"
        >
          {errorMessage}
        </p>
      )}
    </div>
  );
}

/**
 * "Move my progress" sheet for saving a `coqui-progress` backup file or
 * inspecting and restoring a backup file from another device.
 */
export function MoveProgressSheet({ open, services, extras, onClose }: MoveProgressSheetProps) {
  const [busy, setBusy] = useState(false);
  const [statusMessage, setStatusMessage] = useState<string | null>(null);
  const [errorMessage, setErrorMessage] = useState<string | null>(null);
  const [pendingText, setPendingText] = useState<string | null>(null);
  const [pendingSummary, setPendingSummary] = useState<BackupSummary | null>(null);
  const fileInputRef = useRef<HTMLInputElement>(null);

  const handleClose = (): void => {
    if (busy) return;
    setStatusMessage(null);
    setErrorMessage(null);
    setPendingText(null);
    setPendingSummary(null);
    onClose();
  };

  const inspectBackupText = (text: string): void => {
    const progressBackup = extras?.progressBackup;
    if (progressBackup === undefined) {
      setErrorMessage(backupErrorForReason("damaged"));
      return;
    }
    try {
      const summary = progressBackup.inspect(text);
      setPendingText(text);
      setPendingSummary(summary);
      setErrorMessage(null);
      setStatusMessage(null);
    } catch (error: unknown) {
      if (error instanceof BackupFileError) {
        setErrorMessage(backupErrorForReason(error.reason));
      } else {
        setErrorMessage(backupErrorForReason("damaged"));
      }
    }
  };

  const handleSaveBackup = async (): Promise<void> => {
    if (busy) return;
    services.haptics.tick();
    setBusy(true);
    setStatusMessage(null);
    setErrorMessage(null);
    const result = await runBackupSave(services, extras);
    setBusy(false);
    setStatusMessage(result.status);
    setErrorMessage(result.error);
  };

  const handleOpenBackup = async (): Promise<void> => {
    if (busy) return;
    services.haptics.tick();
    const picker = extras?.backupFilePicker;
    if (picker === undefined) {
      fileInputRef.current?.click();
      return;
    }
    setBusy(true);
    setStatusMessage(null);
    setErrorMessage(null);
    try {
      const picked = await picker.pickJson();
      setBusy(false);
      if (picked === null) return;
      inspectBackupText(picked.text);
    } catch {
      setBusy(false);
      setErrorMessage(backupErrorForReason("damaged"));
    }
  };

  const handleFileInputChange = async (event: ChangeEvent<HTMLInputElement>): Promise<void> => {
    const file = event.target.files?.[0];
    event.target.value = "";
    if (file === undefined) return;
    setBusy(true);
    setStatusMessage(null);
    setErrorMessage(null);
    try {
      const text = await file.text();
      setBusy(false);
      inspectBackupText(text);
    } catch {
      setBusy(false);
      setErrorMessage(backupErrorForReason("damaged"));
    }
  };

  const handleCancelRestore = (): void => {
    if (busy) return;
    services.haptics.tick();
    setPendingText(null);
    setPendingSummary(null);
    setErrorMessage(null);
  };

  const handleConfirmRestore = async (): Promise<void> => {
    if (busy || pendingText === null) return;
    const progressBackup = extras?.progressBackup;
    if (progressBackup === undefined) return;
    services.haptics.tick();
    setBusy(true);
    setErrorMessage(null);
    try {
      await progressBackup.restore(pendingText);
      setBusy(false);
      setPendingText(null);
      setPendingSummary(null);
      onClose();
    } catch (error: unknown) {
      setBusy(false);
      setPendingText(null);
      setPendingSummary(null);
      if (error instanceof BackupFileError) {
        setErrorMessage(backupErrorForReason(error.reason));
      } else {
        setErrorMessage(backupErrorForReason("writeFailed"));
      }
    }
  };

  return (
    <NocheSheet open={open} title={backupMoveTitle} dismissible={!busy} onClose={handleClose}>
      <input
        ref={fileInputRef}
        type="file"
        accept=".json,application/json"
        className="profile-file-input"
        aria-hidden="true"
        tabIndex={-1}
        data-testid="backup-file-input"
        onChange={(event) => {
          void handleFileInputChange(event);
        }}
      />
      {pendingSummary !== null ? (
        <RestoreConfirmView
          summaryText={formatBackupSummary(
            pendingSummary,
            knownLanguageNames(services, extras),
          )}
          busy={busy}
          onConfirm={() => {
            void handleConfirmRestore();
          }}
          onCancel={handleCancelRestore}
        />
      ) : (
        <MoveProgressMainView
          busy={busy}
          statusMessage={statusMessage}
          errorMessage={errorMessage}
          onSave={() => {
            void handleSaveBackup();
          }}
          onOpen={() => {
            void handleOpenBackup();
          }}
        />
      )}
    </NocheSheet>
  );
}
