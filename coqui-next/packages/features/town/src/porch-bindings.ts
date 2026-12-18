// Data only (no imports from the scene package) so tests can mock the scene lookup with it.

export interface FamilyHouseRoomTarget {
  readonly id: string;
  readonly itemId: string | null;
  readonly interactionAnchorId?: string;
  readonly sceneAnchorPropId?: string;
  readonly spotKey?: string;
  readonly offsetX?: number;
  /**
   * True when the target IS its anchor scene prop: the stage reports the anchor's own id, so no
   * separate (box) item is spawned for it and taps on the anchor resolve to this target's id.
   */
  readonly bindsToAnchorProp?: true;
}

/** The four front-porch targets that bind to the real 3D prop they sit on. One shared table. */
export const FAMILY_HOUSE_FRONT_PORCH_BINDINGS: readonly (FamilyHouseRoomTarget & {
  readonly sceneAnchorPropId: string;
  readonly bindsToAnchorProp: true;
})[] = [
  {
    id: 'porch_side_table',
    itemId: 'item_table',
    sceneAnchorPropId: 'front_bistro_table',
    bindsToAnchorProp: true,
  },
  {
    id: 'plant_big_planter',
    itemId: 'adj_big',
    sceneAnchorPropId: 'decor_porch_plant',
    bindsToAnchorProp: true,
  },
  {
    id: 'plant_small_pot_1',
    itemId: 'adj_small',
    sceneAnchorPropId: 'decor_street_planter_l',
    bindsToAnchorProp: true,
  },
  {
    id: 'plant_small_pot_2',
    itemId: 'adj_small',
    sceneAnchorPropId: 'decor_street_planter_r',
    bindsToAnchorProp: true,
  },
];

