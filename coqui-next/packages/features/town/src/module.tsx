import type { AppRoute, TownPack, TownStageAssetResolver } from '@coqui/contracts';
import type { A1StageExamHandoff } from '@coqui/world';
import type { ComponentType } from 'react';
import { TownEntryScreen } from './town-entry-screen.tsx';
import './town.css';

export interface TownModuleScreenProps {
  readonly route: AppRoute;
  /** False pauses the scene, audio and timers while the screen stays mounted. Default true. */
  readonly active?: boolean;
}

export interface TownModuleOptions {
  readonly pack?: TownPack;
  readonly assets?: TownStageAssetResolver;
  /** See `TownEntryScreenProps.previewModels`. */
  readonly previewModels?: boolean;
  readonly onStartStageExam?: (handoff: A1StageExamHandoff) => void;
}

export interface TownAppModule {
  readonly id: 'town';
  readonly chrome: 'tabBar';
  owns(route: AppRoute): boolean;
  load(): Promise<{ readonly Screen: ComponentType<TownModuleScreenProps> }>;
}

export function ownsTownRoute(route: AppRoute): boolean {
  if (route.type === 'placeRoute') return true;
  if (route.type === 'tabRoute') {
    return route.tab === 'town' || route.tab === 'map';
  }
  return false;
}

export function TownScreen({
  route,
  active = true,
  pack,
  assets,
  previewModels,
  onStartStageExam,
}: TownModuleScreenProps & TownModuleOptions) {
  return (
    <TownEntryScreen
      route={route}
      active={active}
      pack={pack}
      assets={assets}
      previewModels={previewModels}
      onStartStageExam={onStartStageExam}
    />
  );
}

export function createTownModule(options: TownModuleOptions = {}): TownAppModule {
  const Screen: ComponentType<TownModuleScreenProps> = ({ route, active = true }) => (
    <TownEntryScreen
      route={route}
      active={active}
      pack={options.pack}
      assets={options.assets}
      previewModels={options.previewModels}
      onStartStageExam={options.onStartStageExam}
    />
  );
  return {
    id: 'town',
    chrome: 'tabBar',
    owns: ownsTownRoute,
    load: () => Promise.resolve({ Screen }),
  };
}
