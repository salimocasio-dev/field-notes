import { NocheNextButton, NocheOutlineButton, NocheSheet, typeClass } from "@coqui/ui";
import type { CoquiServices } from "@coqui/wiring";
import { useState } from "react";
import type { ProfileExtras } from "../types.ts";
import {
  backupCancelButton,
  startOverContinueButton,
  startOverEraseEverythingButton,
  startOverEraseItems,
  startOverErrorEraseFailed,
  startOverIntro,
  startOverSaveBackupFirst,
  startOverSecondConfirmBody,
  startOverSecondConfirmTitle,
  startOverTitle,
} from "../wording.ts";
import { runBackupSave } from "./backup-format.ts";

export interface StartOverSheetProps {
  readonly open: boolean;
  readonly services: CoquiServices;
  readonly extras?: ProfileExtras | undefined;
  readonly onClose: () => void;
}

function StartOverStep1View({
  busy,
  statusMessage,
  errorMessage,
  onSaveBackupFirst,
  onContinue,
  onCancel,
}: {
  readonly busy: boolean;
  readonly statusMessage: string | null;
  readonly errorMessage: string | null;
  readonly onSaveBackupFirst: () => void;
  readonly onContinue: () => void;
  readonly onCancel: () => void;
}) {
  return (
    <div className="profile-stack" data-testid="start-over-step-1">
      <p className={`${typeClass("body")} profile-text`}>{startOverIntro}</p>
      <ul className="profile-bullet-list">
        {startOverEraseItems.map((item) => (
          <li key={item} className={typeClass("bodySmall")}>
            {item}
          </li>
        ))}
      </ul>
      {statusMessage !== null && (
        <p className={`${typeClass("body")} profile-text`} data-testid="start-over-status-message">
          {statusMessage}
        </p>
      )}
      {errorMessage !== null && (
        <p
          role="alert"
          className={`${typeClass("body")} profile-text`}
          data-testid="start-over-error-message"
        >
          {errorMessage}
        </p>
      )}
      <div className="profile-stack profile-stack--tight">
        <NocheNextButton
          label={startOverSaveBackupFirst}
          onPress={busy ? undefined : onSaveBackupFirst}
        />
        <NocheOutlineButton
          label={startOverContinueButton}
          onPress={busy ? undefined : onContinue}
        />
        <NocheOutlineButton label={backupCancelButton} onPress={busy ? undefined : onCancel} />
      </div>
    </div>
  );
}

function StartOverStep2View({
  busy,
  errorMessage,
  onConfirmErase,
  onCancel,
}: {
  readonly busy: boolean;
  readonly errorMessage: string | null;
  readonly onConfirmErase: () => void;
  readonly onCancel: () => void;
}) {
  return (
    <div className="profile-stack" data-testid="start-over-step-2">
      <div className="profile-stack profile-stack--compact">
        <p className={`${typeClass("rowTitle")} profile-text`}>{startOverSecondConfirmTitle}</p>
        <p className={`${typeClass("bodySmall")} profile-muted`}>{startOverSecondConfirmBody}</p>
      </div>
      {errorMessage !== null && (
        <p
          role="alert"
          className={`${typeClass("body")} profile-text`}
          data-testid="start-over-error-message"
        >
          {errorMessage}
        </p>
      )}
      <div className="profile-stack profile-stack--tight">
        <NocheNextButton
          label={startOverEraseEverythingButton}
          onPress={busy ? undefined : onConfirmErase}
        />
        <NocheOutlineButton label={backupCancelButton} onPress={busy ? undefined : onCancel} />
      </div>
    </div>
  );
}

/**
 * Two-step "Start over" sheet that offers saving a backup first, then requires
 * explicit confirmation before erasing all device progress.
 */
export function StartOverSheet({ open, services, extras, onClose }: StartOverSheetProps) {
  const [busy, setBusy] = useState(false);
  const [confirmingErase, setConfirmingErase] = useState(false);
  const [statusMessage, setStatusMessage] = useState<string | null>(null);
  const [errorMessage, setErrorMessage] = useState<string | null>(null);

  const handleClose = (): void => {
    if (busy) return;
    setConfirmingErase(false);
    setStatusMessage(null);
    setErrorMessage(null);
    onClose();
  };

  const handleSaveBackupFirst = async (): Promise<void> => {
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

  const handleProceed = (): void => {
    if (busy) return;
    services.haptics.tick();
    setConfirmingErase(true);
    setStatusMessage(null);
    setErrorMessage(null);
  };

  const handleConfirmErase = async (): Promise<void> => {
    if (busy) return;
    const progressBackup = extras?.progressBackup;
    if (progressBackup === undefined) {
      setErrorMessage(startOverErrorEraseFailed);
      return;
    }
    services.haptics.tick();
    setBusy(true);
    setErrorMessage(null);
    try {
      await progressBackup.eraseAll();
      setBusy(false);
      setConfirmingErase(false);
      onClose();
    } catch {
      setBusy(false);
      setErrorMessage(startOverErrorEraseFailed);
    }
  };

  return (
    <NocheSheet open={open} title={startOverTitle} dismissible={!busy} onClose={handleClose}>
      {confirmingErase ? (
        <StartOverStep2View
          busy={busy}
          errorMessage={errorMessage}
          onConfirmErase={() => {
            void handleConfirmErase();
          }}
          onCancel={handleClose}
        />
      ) : (
        <StartOverStep1View
          busy={busy}
          statusMessage={statusMessage}
          errorMessage={errorMessage}
          onSaveBackupFirst={() => {
            void handleSaveBackupFirst();
          }}
          onContinue={handleProceed}
          onCancel={handleClose}
        />
      )}
    </NocheSheet>
  );
}
