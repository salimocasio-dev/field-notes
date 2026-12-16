import type { AppRoute } from '@coqui/contracts';
import type { ComponentType } from 'react';

export interface ModuleScreenProps {
  readonly route: AppRoute;
}

/** A part of the app that the shell loads when one of its addresses first shows. */
export interface AppModule {
  readonly id: string;
  owns(route: AppRoute): boolean;
  load(): Promise<{ readonly Screen: ComponentType<ModuleScreenProps> }>;
  /** Whether the tab bar shows under it. */
  readonly chrome?: 'tabBar' | 'full';
}
