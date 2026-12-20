import type { TownActionLedgerCheckpoint } from '@coqui/contracts';

export interface TownKernelCheckpoint {
  readonly actions: TownActionLedgerCheckpoint;
  readonly completedStopIds: readonly string[];
}
