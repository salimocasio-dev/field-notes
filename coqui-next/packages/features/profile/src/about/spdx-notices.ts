import type { LicenseNoticeEntry } from "../types.ts";
import {
  CONTENT_SPDX_NOTICES,
  VERBATIM_DICTIONARY_NOTICE_MD,
} from "./notices/content-notices.ts";
import { SOFTWARE_SPDX_NOTICES } from "./notices/software-notices.ts";

export interface SpdxDocumentMeta {
  readonly spdxVersion: string;
  readonly dataLicense: string;
  readonly spdxId: string;
  readonly name: string;
  readonly documentNamespace: string;
  readonly created: string;
  readonly creators: readonly string[];
}

export const SPDX_DOCUMENT_META: SpdxDocumentMeta = Object.freeze({
  spdxVersion: "SPDX-2.3",
  dataLicense: "CC0-1.0",
  spdxId: "SPDXRef-DOCUMENT",
  name: "Coqui Town starter asset provenance",
  documentNamespace:
    "https://spdx.org/spdxdocs/coqui-town-starter-688694150c322565da620e20956b62c71de7caf7a77c298be93d606ee71e745d",
  created: "2026-12-16T00:00:00Z",
  creators: Object.freeze(["Organization: Coqui", "Tool: @coqui/asset-pipeline-0.0.0"]),
});

export const BUNDLED_SPDX_NOTICES: readonly LicenseNoticeEntry[] = Object.freeze([
  ...CONTENT_SPDX_NOTICES,
  ...SOFTWARE_SPDX_NOTICES,
]);

export { VERBATIM_DICTIONARY_NOTICE_MD };
