import {
  createTownActionLedger, restoreTownActionLedger, type CheckpointableTownActionLedger,
  type TownActionEvent, type TownActionRequest,
} from '@coqui/contracts';
import type { TownKernelCheckpoint } from './kernel-checkpoint';

export class TownKernel {
  readonly #ledger: CheckpointableTownActionLedger;
  readonly #completedStopIds: Set<string>;
  #writing = false;
  #progressDirty = false;

  constructor(private readonly refreshProgress: () => void, checkpoint?: TownKernelCheckpoint) {
    this.#ledger = checkpoint === undefined ? createTownActionLedger() : restoreTownActionLedger(checkpoint.actions);
    this.#completedStopIds = new Set(checkpoint?.completedStopIds);
  }

  write<T>(run: () => T): T {
    if (this.#writing) throw new Error('Reentrant Town world transaction.');
    this.#writing = true;
    try {
      return run();
    } finally {
      try {
        if (this.#progressDirty) this.refreshProgress();
      } finally {
        this.#progressDirty = false;
        this.#writing = false;
      }
    }
  }

  onProgressChanged(): void {
    if (this.#writing) this.#progressDirty = true;
    else this.write(this.refreshProgress);
  }

  openAction(request: TownActionRequest) { return this.write(() => this.#ledger.open(request)); }
  admitAction(event: TownActionEvent) { return this.write(() => this.#ledger.admit(event)); }
  actionStatus(actionId: string) { return this.#ledger.status(actionId); }

  hasCompletedStop(id: string): boolean { return this.#completedStopIds.has(id); }
  markCompletedStop(id: string): void { this.#completedStopIds.add(id); }
  resetCompletedStops(): void { this.#completedStopIds.clear(); }

  checkpoint(): TownKernelCheckpoint {
    return { actions: this.#ledger.checkpoint(), completedStopIds: [...this.#completedStopIds] };
  }
}
