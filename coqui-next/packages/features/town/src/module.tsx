import type { AppRoute, TownPack, TownStageAssetResolver } from '@coqui/contracts';
import type { A1StageExamHandoff } from '@coqui/world';
import type { ComponentType } from 'react';
import { TownEntryScreen } from './town-entry-screen.tsx';
import './town.css';

export interface TownModuleScreenProps {
  readonly route: AppRoute;
}

export interface TownModuleOptions {
  readonly pack?: TownPack;
  readonly assets?: TownStageAssetResolver;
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
  pack,
  assets,
  onStartStageExam,
}: TownModuleScreenProps & TownModuleOptions) {
  return (
    <TownEntryScreen
      route={route}
      pack={pack}
      assets={assets}
      onStartStageExam={onStartStageExam}
    />
  );
}

export function createTownModule(options: TownModuleOptions = {}): TownAppModule {
  const Screen: ComponentType<TownModuleScreenProps> = ({ route }) => (
    <TownEntryScreen
      route={route}
      pack={options.pack}
      assets={options.assets}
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
