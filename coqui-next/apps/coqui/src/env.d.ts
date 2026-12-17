/** Whether this build carries the 3D models of the starter pack. Set by Vite. */
declare const __COQUI_MODELS__: boolean;
/** The build's name, as written into a backup. Set by Vite. */
declare const __COQUI_BUILD__: string;
/** Whether this build was made with the asset pipeline's starter pack. Set by Vite. */
declare const __COQUI_STARTER__: boolean;
/** Whether this build holds the level check's recordings. Set by Vite. */
declare const __COQUI_CHECK_AUDIO__: readonly string[];
/** The audio indexes (`historia/audio/(<dialect>/)?(ready|marcas).json`) this build holds. Set by Vite. */
declare const __COQUI_AUDIO_INDEXES__: readonly string[];
/** Whether this build holds the pipeline's notices (`notices/README.md`). Set by Vite. */
declare const __COQUI_NOTICES__: boolean;
/** The call server's token address (`COQUI_CALL_TOKEN_URL`), checked by the build; null when unset. */
declare const __COQUI_CALL_TOKEN_URL__: string | null;
/** Whether the build offers the optional media packs from its own origin (`COQUI_OPTIONAL_MEDIA=self`). */
declare const __COQUI_OPTIONAL_MEDIA__: boolean;

interface Window {
  /** Android's back button asks this; false means "leave the app". */
  coquiNativeBack?: () => boolean;
  /** Developer builds only: the Gate C torture run. */
  coquiGateC?: (clipId: string, locale?: string) => Promise<unknown>;
}
