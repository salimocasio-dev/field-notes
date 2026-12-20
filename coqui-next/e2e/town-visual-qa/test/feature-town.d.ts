// Vite resolves the workspace feature package. These are the public exports the QA hosts consume.
declare module '@coqui/feature-town' {
  import type { CharacterAppearance, TownPack, TownStageAssetResolver } from '@coqui/contracts';
  import type { ComponentType } from 'react';
  export const DEFAULT_KID_APPEARANCE: CharacterAppearance;
  // The creator catalog the second saved profile (proof profile b) is built from.
  export const KID_BODIES: readonly { readonly id: string; readonly label: string }[];
  export const HAIR_STYLES: readonly { readonly id: string; readonly label: string }[];
  export const SKIN_TONE_SWATCHES: readonly { readonly id: string; readonly label: string }[];
  export const HAIR_COLOR_SWATCHES: readonly { readonly id: string; readonly label: string }[];
  export const PRIMARY_COLOR_SWATCHES: readonly { readonly id: string; readonly label: string }[];
  export const TownRoomScreen: ComponentType<{
    pack: TownPack;
    packCode: string;
    assets: TownStageAssetResolver;
    active: boolean;
    onOpenMap: () => void;
    onOpenCloset: () => void;
    onStartStageExam: () => void;
    onStartGrowUp: () => void;
  }>;
}
