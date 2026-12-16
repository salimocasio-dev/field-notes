import type { TownLayout, TownRoomDoorway, TownRoomLayout } from '@coqui/contracts';

export const TOWN_OVERLAY_SCHEMA_VERSION = 1 as const;

export interface TownDoorwayOverlayEntry {
  readonly roomId: string;
  readonly buildingId: string;
  readonly doorway: TownRoomDoorway;
}

export interface TownDoorwayOverlayPair {
  readonly id: string;
  readonly buildingId: string;
  readonly from: TownDoorwayOverlayEntry;
  readonly to: TownDoorwayOverlayEntry;
}

export interface TownDoorwayOverlaySet {
  readonly schemaVersion: typeof TOWN_OVERLAY_SCHEMA_VERSION;
  readonly pairs: readonly TownDoorwayOverlayPair[];
  readonly entries: readonly TownDoorwayOverlayEntry[];
  readonly byRoomId: Readonly<Record<string, readonly TownRoomDoorway[]>>;
}

export interface ActiveTownTopology {
  readonly layout: TownLayout;
  readonly rooms: Readonly<Record<string, TownRoomLayout>>;
  readonly excludedBuildingIds: readonly string[];
  readonly excludedRoomIds: readonly string[];
  readonly appliedOverlayCount: number;
}

export type TopologyValidationCode =
  | 'E_RETIRED_FORT_PRESENT'
  | 'E_MISSING_BUILDING_NODE'
  | 'E_MISSING_STREET_NODE'
  | 'E_DISCONNECTED_TOWN_MAP'
  | 'E_MISSING_ENTRY_ROOM'
  | 'E_UNKNOWN_BUILDING'
  | 'E_DUPLICATE_DOORWAY_ID'
  | 'E_INVALID_DOORWAY_TARGET'
  | 'E_CROSS_BUILDING_DOORWAY'
  | 'E_NON_RECIPROCAL_DOORWAY'
  | 'E_DOORWAY_OUT_OF_BOUNDS'
  | 'E_DOORWAY_RECT_OVERLAP'
  | 'E_OVERLAY_TOUCH_AREA_OVERLAP'
  | 'E_MISSING_DOORWAY_SIGN'
  | 'E_COLMADO_EXIT_INCOMPATIBLE'
  | 'E_UNREACHABLE_FROM_ENTRY'
  | 'E_NO_RETURN_TO_TOWN_MAP'
  | 'E_INVALID_OVERLAY_PAIR'
  | 'E_ROOM_KEY_MISMATCH'
  | 'E_DUPLICATE_ENTITY_ID';

export interface TopologyValidationIssue {
  readonly code: TopologyValidationCode;
  readonly message: string;
  readonly buildingId?: string;
  readonly roomId?: string;
  readonly doorwayId?: string;
  readonly targetId?: string;
}

export interface BuildingTopologyReport {
  readonly buildingId: string;
  readonly entryRoomId: string;
  readonly roomIds: readonly string[];
  readonly reachableRoomIds: readonly string[];
  readonly unreachableRoomIds: readonly string[];
  readonly roomsReturningToMap: readonly string[];
  readonly trappedRoomIds: readonly string[];
}

export interface TownTopologySummary {
  readonly activeBuildingCount: number;
  readonly activeRoomCount: number;
  readonly totalDoorwayCount: number;
  readonly roomEdgeCount: number;
  readonly townMapExitCount: number;
  readonly buildingReports: Readonly<Record<string, BuildingTopologyReport>>;
}

export interface TownTopologyValidationOptions {
  readonly signs?: Readonly<Record<string, string>>;
  readonly requireReciprocalRoomDoorways?: boolean;
  readonly requireColmadoDoorCompatibility?: boolean;
}

export interface TownTopologyValidationResult {
  readonly ok: boolean;
  readonly issues: readonly TopologyValidationIssue[];
  readonly summary: TownTopologySummary;
}
