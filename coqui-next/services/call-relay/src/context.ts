import type { CallCatalog } from './catalog.ts';
import type { RelayConfig } from './config.ts';
import type { RelayDeps } from './ports.ts';
import type { Quota } from './quota.ts';

export interface RelayContext {
  readonly config: RelayConfig;
  readonly catalog: CallCatalog;
  readonly deps: RelayDeps;
  readonly quota: Quota;
}
