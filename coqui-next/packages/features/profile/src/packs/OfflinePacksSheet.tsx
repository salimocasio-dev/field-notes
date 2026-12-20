import { NocheOutlineButton, NocheSheet, typeClass } from "@coqui/ui";
import type { CoquiServices } from "@coqui/wiring";
import { useEffect, useState } from "react";
import type { OfflinePackInfo, OfflinePackManager } from "../types.ts";
import {
  formatStorageBytes,
  offlinePackArchiveSizeLabel,
  offlinePackFilesCount,
  offlinePacksActionFailed,
  offlinePacksCancelRemoveButton,
  offlinePacksConfirmRemoveButton,
  offlinePacksDownloadButton,
  offlinePacksEmptyBody,
  offlinePacksEmptyTitle,
  offlinePacksIntro,
  offlinePacksRemoveButton,
  offlinePacksTitle,
  offlinePacksTotalUsageLabel,
  offlinePacksVerifiedLabel,
  offlinePacksVerifyButton,
  offlinePacksVerifyFailed,
  offlinePackStatusLabel,
} from "../wording.ts";
import { DEFAULT_STARTER_PACK } from "./default-packs.ts";

export interface OfflinePacksSheetProps {
  readonly open: boolean;
  readonly services: CoquiServices;
  readonly manager?: OfflinePackManager | undefined;
  readonly onClose: () => void;
}

type LocalVerifyState = "verified" | "failed";

function packStorageUsed(packs: readonly OfflinePackInfo[]): number {
  return packs.reduce((sum, pack) => {
    if (pack.status === "bundled" || pack.status === "installed") {
      return sum + Math.max(0, pack.sizeBytes);
    }
    return sum;
  }, 0);
}

/**
 * Offline packs management sheet (`Yo -> Offline packs`): displays bundled and
 * downloadable language/media packs, compressed pack archive size, download,
 * verify, and two-step confirmed removal.
 */
export function OfflinePacksSheet({ open, services, manager, onClose }: OfflinePacksSheetProps) {
  const [, setVersion] = useState(0);
  const [confirmRemoveId, setConfirmRemoveId] = useState<string | null>(null);
  const [busyId, setBusyId] = useState<string | null>(null);
  const [verifyStates, setVerifyStates] = useState<ReadonlyMap<string, LocalVerifyState>>(
    () => new Map(),
  );
  const [actionErrors, setActionErrors] = useState<Readonly<Record<string, string>>>({});

  useEffect(() => {
    if (!open || manager?.changes === undefined) return undefined;
    return manager.changes.subscribe(() => {
      setVersion((v) => v + 1);
    });
  }, [open, manager]);

  const handleClose = (): void => {
    setConfirmRemoveId(null);
    onClose();
  };

  const setPackError = (packId: string, message: string | null): void => {
    setActionErrors((prev) => {
      if (message === null) {
        return Object.fromEntries(Object.entries(prev).filter(([key]) => key !== packId));
      }
      return { ...prev, [packId]: message };
    });
  };

  const setPackVerifyState = (packId: string, state: LocalVerifyState | null): void => {
    setVerifyStates((prev) => {
      const next = new Map(prev);
      if (state === null) next.delete(packId);
      else next.set(packId, state);
      return next;
    });
  };

  const handleInstall = async (packId: string): Promise<void> => {
    if (manager?.install === undefined || busyId !== null) return;
    services.haptics.tick();
    setBusyId(packId);
    setPackError(packId, null);
    try {
      await manager.install(packId);
      setPackVerifyState(packId, null);
    } catch {
      setPackError(packId, offlinePacksActionFailed);
    } finally {
      setBusyId(null);
    }
  };

  const handleVerify = async (packId: string): Promise<void> => {
    if (manager?.verify === undefined || busyId !== null) return;
    services.haptics.tick();
    setBusyId(packId);
    setPackError(packId, null);
    try {
      const ok = await manager.verify(packId);
      if (ok) {
        setPackVerifyState(packId, "verified");
        setPackError(packId, null);
      } else {
        setPackVerifyState(packId, "failed");
        setPackError(packId, offlinePacksVerifyFailed);
      }
    } catch {
      setPackVerifyState(packId, "failed");
      setPackError(packId, offlinePacksVerifyFailed);
    } finally {
      setBusyId(null);
    }
  };

  const handleConfirmRemove = async (packId: string): Promise<void> => {
    if (manager?.remove === undefined || busyId !== null) return;
    services.haptics.tick();
    setBusyId(packId);
    setConfirmRemoveId(null);
    setPackError(packId, null);
    try {
      await manager.remove(packId);
      setPackVerifyState(packId, null);
    } catch {
      setPackError(packId, offlinePacksActionFailed);
    } finally {
      setBusyId(null);
    }
  };

  const packs = manager?.packs ?? [DEFAULT_STARTER_PACK];
  const totalBytes = packStorageUsed(packs);

  return (
    <NocheSheet open={open} title={offlinePacksTitle} onClose={handleClose}>
      <div className="profile-stack" data-testid="offline-packs-sheet">
        <p className={`${typeClass("bodySmall")} profile-muted`}>{offlinePacksIntro}</p>
        {packs.length > 0 && (
          <p className={`${typeClass("body")} profile-text`} data-testid="offline-packs-total">
            {offlinePacksTotalUsageLabel(totalBytes)}
          </p>
        )}

        <div className="profile-stack profile-stack--tight">
          {packs.length === 0 ? (
            <div className="profile-pack-card" data-testid="offline-packs-empty">
              <span className={`${typeClass("rowTitle")} profile-text`}>
                {offlinePacksEmptyTitle}
              </span>
              <p className={`${typeClass("bodySmall")} profile-muted`}>{offlinePacksEmptyBody}</p>
            </div>
          ) : (
            packs.map((pack) => {
            const isBusy =
              busyId === pack.id || pack.status === "downloading" || pack.status === "verifying";
            const localVerify = verifyStates.get(pack.id);
            const isVerified =
              localVerify === "verified"
                ? true
                : localVerify === "failed"
                  ? false
                  : pack.verified === true;
            const errorText = actionErrors[pack.id] ?? pack.errorMessage;
            const canInstall =
              (pack.status === "available" || pack.status === "error") &&
              manager?.install !== undefined;
            const canVerify =
              (pack.status === "installed" || pack.status === "bundled") &&
              manager?.verify !== undefined;
            const canRemove =
              pack.status === "installed" && pack.removable && manager?.remove !== undefined;
            const isConfirmingRemove = confirmRemoveId === pack.id;

            const baseSizeLabel =
              pack.status === "bundled"
                ? offlinePackArchiveSizeLabel(pack.sizeBytes)
                : formatStorageBytes(pack.sizeBytes);
            const sizeDetail =
              pack.entryCount !== undefined
                ? `${baseSizeLabel} · ${offlinePackFilesCount(pack.entryCount)}`
                : baseSizeLabel;

            return (
              <div
                key={pack.id}
                className="profile-pack-card"
                data-testid={`offline-pack-${pack.id}`}
              >
                <div className="profile-pack-header">
                  <span className={`${typeClass("rowTitle")} profile-text`}>{pack.name}</span>
                  <span className={`${typeClass("bodySmall")} profile-badge`}>
                    {offlinePackStatusLabel(pack.status)}
                  </span>
                </div>
                <p className={`${typeClass("bodySmall")} profile-muted`}>{pack.description}</p>
                <div className="profile-pack-header">
                  <span className={`${typeClass("bodySmall")} profile-muted`}>{sizeDetail}</span>
                  {isVerified && (
                    <span
                      className={`${typeClass("bodySmall")} profile-text`}
                      data-testid={`offline-pack-verified-${pack.id}`}
                    >
                      {offlinePacksVerifiedLabel}
                    </span>
                  )}
                </div>

                {errorText !== undefined && errorText !== "" && (
                  <p role="alert" className={`${typeClass("bodySmall")} profile-text`}>
                    {errorText}
                  </p>
                )}

                {isConfirmingRemove ? (
                  <div className="profile-pack-actions">
                    <NocheOutlineButton
                      label={offlinePacksConfirmRemoveButton}
                      expand={false}
                      onPress={
                        isBusy
                          ? undefined
                          : () => {
                              void handleConfirmRemove(pack.id);
                            }
                      }
                    />
                    <NocheOutlineButton
                      label={offlinePacksCancelRemoveButton}
                      expand={false}
                      onPress={
                        isBusy
                          ? undefined
                          : () => {
                              setConfirmRemoveId(null);
                            }
                      }
                    />
                  </div>
                ) : (
                  (canInstall || canVerify || canRemove) && (
                    <div className="profile-pack-actions">
                      {canInstall && (
                        <NocheOutlineButton
                          label={offlinePacksDownloadButton}
                          expand={false}
                          onPress={
                            isBusy
                              ? undefined
                              : () => {
                                  void handleInstall(pack.id);
                                }
                          }
                        />
                      )}
                      {canVerify && (
                        <NocheOutlineButton
                          label={offlinePacksVerifyButton}
                          expand={false}
                          onPress={
                            isBusy
                              ? undefined
                              : () => {
                                  void handleVerify(pack.id);
                                }
                          }
                        />
                      )}
                      {canRemove && (
                        <NocheOutlineButton
                          label={offlinePacksRemoveButton}
                          expand={false}
                          onPress={
                            isBusy
                              ? undefined
                              : () => {
                                  services.haptics.tick();
                                  setConfirmRemoveId(pack.id);
                                }
                          }
                        />
                      )}
                    </div>
                  )
                )}
              </div>
            );
          })
          )}
        </div>
      </div>
    </NocheSheet>
  );
}
