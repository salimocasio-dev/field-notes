// Vite resolves the workspace feature package. These are the two public exports the QA host consumes.
declare module '@coqui/feature-town' {
  import type { CharacterAppearance, TownPack, TownStageAssetResolver } from '@coqui/contracts';
  import type { ComponentType } from 'react';
  export const DEFAULT_KID_APPEARANCE: CharacterAppearance;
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
