import type { TownStageSnapshot } from '@coqui/contracts';
import { ActorKinetics, type ActorKineticsContext } from './actor-kinetics.ts';
import type { RoomNavController, StageNavPortal } from './nav-locomotion.ts';
import {
  activeNavObstacles,
  descriptorNavController,
  isBakedNav,
  navObstacleSignature,
} from './nav-obstacles.ts';
import { PropStateVisuals } from './prop-state-visuals.ts';
import type { BuiltScene } from './room-builder.ts';
import type { StageSceneDescriptor, StageSceneObstacle } from './types.ts';

/** What the Living Town layer needs from the stage that owns it. */
export interface LivingTownHost extends ActorKineticsContext {
  descriptor(): StageSceneDescriptor | null;
  builtScene(): BuiltScene | null;
  nav(): RoomNavController | null;
  setNav(controller: RoomNavController): void;
  /** The portals and locked doors the descriptor nav controller is built with. */
  navInputs(): { readonly portals: readonly StageNavPortal[]; readonly lockedDoorIds: Iterable<string> };
}

/**
 * The stage's Living Town layer (LT06): reactive turns and gaze (`kinetics`), npc boxes that
 * block the nav mesh only while their npc stands in them, and persistent prop looks. The stage
 * calls these hooks; none of them runs a frame loop of its own.
 */
export class LivingTown {
  readonly kinetics: ActorKinetics;
  private readonly host: LivingTownHost;
  private propVisuals: PropStateVisuals | null = null;
  private navSignature = '';
  private bakedNav = false;

  constructor(host: LivingTownHost) {
    this.host = host;
    this.kinetics = new ActorKinetics(host);
  }

  /** A room was built: fresh prop looks, and the nav mesh's npc boxes start out absent. */
  onRoomBuilt(descriptor: StageSceneDescriptor, resolvedNavMesh: Parameters<typeof isBakedNav>[1]): void {
    this.propVisuals?.dispose();
    this.propVisuals = new PropStateVisuals();
    this.bakedNav = isBakedNav(descriptor, resolvedNavMesh);
    this.navSignature = '';
  }

  /** The obstacles the first nav mesh of a room is built with: the static ones. */
  initialObstacles(descriptor: StageSceneDescriptor): readonly StageSceneObstacle[] {
    return activeNavObstacles(descriptor, this.host.actors);
  }

  /** The room is going away: pending turns are rejected, prop looks disposed. */
  onRoomCleared(): void {
    this.kinetics.rejectAll('unknownActor');
    this.propVisuals?.dispose();
    this.propVisuals = null;
  }

  onDispose(): void {
    this.kinetics.rejectAll('disposed');
    this.propVisuals?.dispose();
    this.propVisuals = null;
  }

  /** The snapshot was applied: prop looks follow its `propStates`, the nav mesh its npc boxes. */
  reconcile(snapshot: TownStageSnapshot, reducedMotion: boolean): void {
    const built = this.host.builtScene();
    const descriptor = this.host.descriptor();
    if (built && descriptor) this.propVisuals?.reconcile(snapshot.propStates, built, descriptor, reducedMotion);
    this.syncNav();
  }

  /** Once per frame, after the walk simulation. */
  frame(simDt: number, elapsedSec: number, reducedMotion: boolean): void {
    this.propVisuals?.update(simDt, elapsedSec, reducedMotion);
    this.syncNav();
  }

  /** The prop looks of the current room, for tests. */
  propVisualsDebug(): ReturnType<PropStateVisuals['debugState']> | null {
    return this.propVisuals?.debugState() ?? null;
  }

  /** Rebuilds the descriptor nav mesh when the set of standing npc boxes changed. */
  syncNav(): void {
    const descriptor = this.host.descriptor();
    if (!descriptor || this.bakedNav || !this.host.nav()) return;
    const signature = navObstacleSignature(descriptor, this.host.actors);
    if (signature !== this.navSignature) {
      this.rebuildNav(descriptor, activeNavObstacles(descriptor, this.host.actors), signature);
    }
  }

  /**
   * Before `actorId` walks: its own box leaves the nav mesh, so it never starts inside it.
   * Returns the obstacles in force for that walk.
   */
  prepareWalk(actorId: string): readonly StageSceneObstacle[] | undefined {
    const descriptor = this.host.descriptor();
    if (!descriptor) return undefined;
    const obstacles = activeNavObstacles(descriptor, this.host.actors, actorId);
    if (!this.bakedNav && this.host.nav()) {
      const signature = navObstacleSignature(descriptor, this.host.actors, actorId);
      if (signature !== this.navSignature) this.rebuildNav(descriptor, obstacles, signature);
    }
    return obstacles;
  }

  private rebuildNav(
    descriptor: StageSceneDescriptor,
    obstacles: readonly StageSceneObstacle[],
    signature: string,
  ): void {
    const { portals, lockedDoorIds } = this.host.navInputs();
    const controller = descriptorNavController(descriptor, obstacles, portals, lockedDoorIds);
    this.host.setNav(controller);
    this.navSignature = signature;
    for (const actor of this.host.actors.values()) {
      if (actor.navOffMeshCrossing === null) {
        actor.navNodeRef = controller.findNearestWalkable(actor.position, 0.35)?.nodeRef ?? null;
      }
    }
  }
}
