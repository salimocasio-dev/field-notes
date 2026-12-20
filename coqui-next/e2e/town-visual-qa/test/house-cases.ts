import type { FamilyHouseStep } from '@coqui/world';
import { FRONT } from './cases.ts';
import type { NamedTarget } from './fixture.ts';

export const GLASS = 'ta_fh_front_drinking_glass';
export const DOOR = 'door_to_living';
const frontDoor = { kind: 'doorway', id: DOOR } as const;
export const checkpoints = {
  arrival: { label: 'Porch arrival', room: FRONT, step: 'q1TapDoor', target: frontDoor },
  window: { label: 'Abuela at the window', room: FRONT, step: 'q1MeetAbuela',
    target: { kind: 'actor', id: 'abuela' } },
  door: { label: 'Open front door', room: FRONT, step: 'q2CloseDoor', target: frontDoor },
  glass: { label: 'Glass in hand', room: FRONT, step: 'q7PickGlass', target: { kind: 'item', id: GLASS } },
  living: { label: 'La sala', room: 'family_house_living', step: 'q9EnterKitchen',
    target: { kind: 'doorway', id: 'door_to_kitchen' } },
  meaning: { label: 'Word meaning', room: FRONT, step: 'q1TapDoor', target: frontDoor },
} as const satisfies Record<string, { label: string; room: string; step: FamilyHouseStep; target: NamedTarget }>;
export type Checkpoint = keyof typeof checkpoints;
export const names = Object.keys(checkpoints) as Checkpoint[];
