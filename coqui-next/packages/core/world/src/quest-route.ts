import { DirectedGraph } from 'graphology';
import { bidirectional } from 'graphology-shortest-path';
import { usableAnchor, type CompiledDefinition, type QuestPortal } from './quest-definition';
import { usablePortal, type QuestObjective, type QuestState } from './quest-model';

export function questDoorTarget(
  definition: CompiledDefinition,
  state: QuestState,
  objective: Extract<QuestObjective, { kind: 'step' }>,
): string | null {
  const graph = new DirectedGraph<{ roomId: string }, { doorId: string }>();
  const key = (roomId: string): string => `room:${roomId}`;
  for (const roomId of definition.rooms.keys()) graph.addNode(key(roomId), { roomId });
  for (const [roomId, room] of definition.rooms) {
    for (const portal of room.portals.values()) {
      const from = key(roomId);
      const to = key(portal.toRoomId);
      if (usablePortal(state, portal) && !graph.hasDirectedEdge(from, to)) {
        graph.addDirectedEdge(from, to, { doorId: portal.anchor.entityId });
      }
    }
  }
  const source = key(state.roomId);
  const toward = (roomId: string): { doorId: string; distance: number } | null => {
    const next = bidirectional(graph, source, key(roomId));
    const neighbor = next?.[1];
    return next === null || neighbor === undefined ? null
      : { doorId: graph.getDirectedEdgeAttribute(source, neighbor, 'doorId'), distance: next.length };
  };
  const { trigger } = objective;
  if (trigger.kind === 'tap' || trigger.kind === 'tapAny' || objective.localDoor === true) {
    const local = objective.anchors.find((anchor) =>
      anchor.kind === 'door' && anchor.roomId === state.roomId && usableAnchor(anchor));
    if (local !== undefined) return local.entityId;
  }
  if (trigger.kind === 'useDoor' || objective.entryDoorId !== undefined) {
    const candidates = trigger.kind === 'useDoor'
      ? objective.anchors.flatMap(({ roomId, entityId }): QuestPortal[] => {
        const portal = definition.rooms.get(roomId)?.portals.get(entityId);
        return portal === undefined ? [] : [portal];
      })
      : [...definition.rooms.values()].flatMap(({ portals }) => [...portals.values()].filter((portal) =>
        portal.toRoomId === objective.targetRoomId && portal.anchor.entityId === objective.entryDoorId));
    let shortest: ReturnType<typeof toward> = null;
    for (const portal of candidates) {
      const { anchor } = portal;
      if (!(objective.localDoor === true ? usableAnchor(anchor) : usablePortal(state, portal))) continue;
      if (anchor.roomId === state.roomId) return anchor.entityId;
      const route = toward(anchor.roomId);
      if (route !== null && (shortest === null || route.distance < shortest.distance)) shortest = route;
    }
    return shortest?.doorId ?? null;
  }
  return state.roomId === objective.targetRoomId ? null : toward(objective.targetRoomId)?.doorId ?? null;
}
