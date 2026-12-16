import { validateTownStageSnapshot } from "@coqui/contracts";
import type {
  TownPoint,
  TownStage,
  TownStageCommand,
  TownStageErrorCode,
  TownStageEvent,
  TownStageFactory,
  TownStageOptions,
  TownStageRejectReason,
  TownStageSnapshot,
  TownStageTarget,
  TownStageViewport,
} from "@coqui/contracts";

function finitePoint(point: TownPoint): boolean {
  return Number.isFinite(point.x) && Number.isFinite(point.y);
}

function validated(snapshot: TownStageSnapshot): TownStageSnapshot {
  const problems = validateTownStageSnapshot(snapshot);
  if (problems.length > 0) throw new Error(`Invalid TownStage snapshot: ${problems.join(", ")}`);
  return snapshot;
}

export class FakeTownStage implements TownStage {
  readonly commands: TownStageCommand[] = [];
  canWalkTo: (point: TownPoint) => boolean = () => true;
  private readonly listeners = new Set<(event: TownStageEvent) => void>();
  private currentSnapshot: TownStageSnapshot;
  private currentViewport: TownStageViewport;
  private isActive = true;
  private isDisposed = false;

  constructor(options: TownStageOptions) {
    this.currentSnapshot = validated(options.initial);
    this.currentViewport = options.viewport;
  }

  get snapshot(): TownStageSnapshot { return this.currentSnapshot; }
  get viewport(): TownStageViewport { return this.currentViewport; }
  get active(): boolean { return this.isActive; }
  get disposed(): boolean { return this.isDisposed; }

  apply(snapshot: TownStageSnapshot): void {
    if (!this.isDisposed) this.currentSnapshot = validated(snapshot);
  }

  resize(viewport: TownStageViewport): void {
    if (!this.isDisposed) this.currentViewport = viewport;
  }

  setActive(active: boolean): void {
    if (!this.isDisposed) this.isActive = active;
  }

  dispose(): void {
    this.isDisposed = true;
    this.isActive = false;
  }

  subscribe(listener: (event: TownStageEvent) => void): () => void {
    const subscription = (event: TownStageEvent) => { listener(event); };
    this.listeners.add(subscription);
    return () => { this.listeners.delete(subscription); };
  }

  send(command: TownStageCommand): void {
    this.commands.push(command);
    const { requestId } = command;
    const reason = this.rejectionFor(command);
    this.emit(reason === null
      ? { type: "completed", requestId }
      : { type: "rejected", requestId, reason });
  }

  emitReady(): void {
    if (!this.isDisposed) this.emit({ type: "ready", sceneId: this.snapshot.sceneId });
  }

  emitTap(target: TownStageTarget, point: TownPoint): void {
    if (!this.isDisposed) this.emit({ type: "tap", target, point });
  }

  emitContextLost(): void {
    if (!this.isDisposed) this.emit({ type: "contextLost" });
  }

  emitContextRestored(): void {
    if (!this.isDisposed) this.emit({ type: "contextRestored" });
  }

  emitError(code: TownStageErrorCode, detail: string): void {
    if (!this.isDisposed) this.emit({ type: "error", code, detail });
  }

  private emit(event: TownStageEvent): void {
    for (const listener of [...this.listeners]) listener(event);
  }

  private rejectionFor(command: TownStageCommand): TownStageRejectReason | null {
    if (this.isDisposed) return "disposed";
    if ("actorId" in command && !this.snapshot.actors.some(({ id }) => id === command.actorId)) {
      return "unknownActor";
    }
    if ("target" in command && !this.hasTarget(command.target)) return "unknownTarget";
    if (command.type === "walkTo" && (!finitePoint(command.to) || !this.canWalkTo(command.to))) {
      return "unreachable";
    }
    return null;
  }

  private hasTarget(target: TownStageTarget): boolean {
    if (target.kind === "point") return finitePoint(target.point);
    const { actors, items, doorways } = this.snapshot;
    const views = { actor: actors, item: items, doorway: doorways }[target.kind];
    return views.some(({ id }) => id === target.id);
  }
}

export class FakeTownStageFactory<TMount = unknown> implements TownStageFactory<TMount> {
  readonly creations: {
    readonly mount: TMount;
    readonly options: TownStageOptions;
    readonly stage: FakeTownStage;
  }[] = [];

  create(mount: TMount, options: TownStageOptions): Promise<FakeTownStage> {
    return new Promise((resolve) => {
      const stage = new FakeTownStage(options);
      this.creations.push({ mount, options, stage });
      resolve(stage);
    });
  }
}
