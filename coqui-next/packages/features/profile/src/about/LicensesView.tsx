import { NocheIcon, NochePill, typeClass } from "@coqui/ui";
import type { LicenseNoticeEntry } from "../types.ts";
import {
  aboutLicensesBack,
  licensesCopyrightLabel,
  licensesNoticeToggleLabel,
  licensesSourceLabel,
  licensesSummaryLine,
} from "../wording.ts";
import { BUNDLED_SPDX_NOTICES, SPDX_DOCUMENT_META } from "./spdx-notices.ts";

export interface LicensesViewProps {
  readonly notices?: readonly LicenseNoticeEntry[] | undefined;
  readonly onBack: () => void;
}

/**
 * Offline SPDX third-party license and attribution browser (`Yo -> About -> Licenses`).
 * Renders all bundled component notices with zero network calls.
 */
export function LicensesView({ notices, onBack }: LicensesViewProps) {
  const entries = notices ?? BUNDLED_SPDX_NOTICES;

  return (
    <div className="profile-stack" data-testid="licenses-view">
      <div className="profile-align-start">
        <NochePill
          label={aboutLicensesBack}
          leading={<NocheIcon icon="back" size={18} />}
          onPress={onBack}
        />
      </div>

      <p className={`${typeClass("bodySmall")} profile-muted`} data-testid="licenses-summary">
        {licensesSummaryLine(entries.length, SPDX_DOCUMENT_META.spdxVersion)}
      </p>

      <div className="profile-stack profile-stack--tight">
        {entries.map((entry) => (
          <article
            key={entry.id}
            className="profile-pack-card"
            data-testid={`license-entry-${entry.id}`}
          >
            <div className="profile-pack-header">
              <h3 className={`${typeClass("rowTitle")} profile-text`}>
                {entry.version !== undefined ? `${entry.name} ${entry.version}` : entry.name}
              </h3>
              <span className={`${typeClass("bodySmall")} profile-badge`}>{entry.license}</span>
            </div>

            <p className={`${typeClass("bodySmall")} profile-muted`}>
              {entry.scope} · {entry.spdxId}
            </p>

            {entry.copyright !== undefined && entry.copyright !== "NOASSERTION" && (
              <p className={`${typeClass("bodySmall")} profile-muted`}>
                {licensesCopyrightLabel}: {entry.copyright}
              </p>
            )}

            {entry.source !== undefined && entry.source !== "NOASSERTION" && (
              <p className={`${typeClass("bodySmall")} profile-muted`}>
                {licensesSourceLabel}: {entry.source}
              </p>
            )}

            {entry.noticeFiles.map((file) => (
              <details key={file.fileName} className="profile-notice-details">
                <summary className={`${typeClass("button")} profile-notice-summary`}>
                  {licensesNoticeToggleLabel}: {file.fileName}
                </summary>
                <pre
                  className={`${typeClass("bodySmall")} profile-notice-pre`}
                  data-testid={`license-notice-text-${entry.id}-${file.fileName}`}
                >
                  {file.text}
                </pre>
              </details>
            ))}
          </article>
        ))}
      </div>
    </div>
  );
}
