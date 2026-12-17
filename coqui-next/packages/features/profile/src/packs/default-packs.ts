import type { OfflinePackInfo } from "../types.ts";

/** Measured compressed starter archive size in `coqui-next/assets/manifests/starter-assets.json`. */
export const STARTER_PACK_SIZE_BYTES = 18_462_859;

/** Entry count in `coqui-next/assets/manifests/starter-assets.json`. */
export const STARTER_PACK_ENTRY_COUNT = 775;

/** Default bundled starter offline pack shown when no `OfflinePackManager` is supplied. */
export const DEFAULT_STARTER_PACK: OfflinePackInfo = Object.freeze({
  id: "starter-es",
  name: "Spanish starter pack",
  description: "Family house town, offline dictionary, UI fonts, and Day-1 audio.",
  languageCode: "es",
  sizeBytes: STARTER_PACK_SIZE_BYTES,
  entryCount: STARTER_PACK_ENTRY_COUNT,
  status: "bundled",
  removable: false,
});
