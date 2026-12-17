import type { AppRoute } from '@coqui/contracts';
import type { ComponentType } from 'react';

import type { ShellRoute } from '../nav/routes.ts';
import type { Host } from '../start/host.ts';
import type { CoquiRun } from '../start/start.ts';

export interface ModuleScreenProps {
  readonly route: ShellRoute;
}

/** Where a part sends the learner: the shell's navigator. */
export interface ModuleNavigator {
  go(route: ShellRoute): void;
  back(): void;
}

/** What a part is made from when its address first shows: one run of the app and its host. */
export interface ModuleContext {
  readonly run: CoquiRun;
  readonly host: Host;
  readonly navigator: ModuleNavigator;
}

/**
 * How the shell lays a part out. By default a part fills the screen's height and its content
 * scrolls behind the tab bar (it pads its own end), it sits in a 480px column, and it has its own
 * side margins.
 */
export interface ModuleLayout {
  /** The shell ends the screen above the tab bar: for a part that leaves no room for it itself. */
  readonly aboveBar?: boolean;
  /** Edge to edge, with no column: for the Town. */
  readonly bleed?: boolean;
  /** The shell gives the part 16px at its left and right: for a part that has none of its own. */
  readonly sideMargins?: boolean;
}

/** A part of the app that the shell loads when one of its addresses first shows. */
export interface AppModule {
  readonly id: string;
  /**
   * Static: the router asks it before any run exists. Written as a switch over every route type,
   * so that a new route type fails to compile until each part says whether it owns it.
   */
  owns(route: ShellRoute): boolean;
  load(context: ModuleContext): Promise<{ readonly Screen: ComponentType<ModuleScreenProps> }>;
  /** Whether the tab bar shows under it. */
  readonly chrome?: 'tabBar' | 'full';
  readonly layout?: ModuleLayout;
}

/** A feature's screens take `AppRoute`: the stage exam is the check part's alone. */
export function isAppRoute(route: ShellRoute): route is AppRoute {
  return route.type !== 'stageExamRoute';
}
