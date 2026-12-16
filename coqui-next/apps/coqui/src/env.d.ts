/** Whether this build carries the 3D models of the starter pack. Set by Vite. */
declare const __COQUI_MODELS__: boolean;
/** The build's name, as written into a backup. Set by Vite. */
declare const __COQUI_BUILD__: string;

interface Window {
  /** Android's back button asks this; false means "leave the app". */
  coquiNativeBack?: () => boolean;
  /** Developer builds only: the Gate C torture run. */
  coquiGateC?: (clipId: string, locale?: string) => Promise<unknown>;
}
