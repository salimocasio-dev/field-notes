import { box3, box3FromCenter, vec3 } from '../helpers.ts';
import type { ScenePropPlacement, Vec3, WorldBox3 } from '../types.ts';
import { archProp } from './family-house-shared.ts';

function centerBottom(box: WorldBox3): Vec3 {
  return vec3((box.minX + box.maxX) * 0.5, box.minY, (box.minZ + box.maxZ) * 0.5);
}

interface StaticArchOptions {
  readonly surfaceGroup?: string;
  readonly displayKind?: 'architecture' | 'easel' | 'custom_sculpt';
  readonly position?: Vec3;
}

function staticArch(
  id: string,
  hitBox: WorldBox3,
  options: StaticArchOptions = {},
): ScenePropPlacement {
  return archProp({
    id,
    touchAreaId: null,
    itemId: null,
    ...(options.displayKind !== undefined ? { displayKind: options.displayKind } : {}),
    position: options.position ?? centerBottom(hitBox),
    ...(options.surfaceGroup !== undefined ? { surfaceGroup: options.surfaceGroup } : {}),
    hitBox,
    walkTo: null,
  });
}

export function buildFrontPorchArchitecture(
  porchY: number,
  facadeZ: number,
): readonly ScenePropPlacement[] {
  return [
    staticArch('front_facade_left_pier', box3(-3.6, porchY, facadeZ - 0.14, -2.84, 2.52, facadeZ + 0.14)),
    staticArch('front_facade_mid_pier', box3(-1.38, porchY, facadeZ - 0.14, -0.66, 2.52, facadeZ + 0.14)),
    staticArch('front_facade_right_pier', box3(0.66, porchY, facadeZ - 0.14, 3.6, 2.52, facadeZ + 0.14)),
    staticArch('front_facade_window_apron', box3(-2.84, porchY, facadeZ - 0.14, -1.38, 1.2, facadeZ + 0.14)),
    staticArch('front_facade_upper_lintel', box3(-3.6, 2.52, -2.32, 3.6, 3.68, -2.18)),
    staticArch('front_porch_steps', box3(-0.92, 0, 0.18, 0.92, porchY, 0.58)),
    staticArch('front_balcony_rail_left', box3(-3.52, porchY, -0.06, -0.94, 0.78, 0.14)),
    staticArch('front_balcony_rail_right', box3(0.94, porchY, -0.06, 3.52, 0.78, 0.14)),
    staticArch('front_porch_carport_roof', box3(-3.58, 3.64, -2.34, 3.58, 3.88, -1.88)),
    staticArch('front_porch_lantern_light', box3FromCenter(0.78, 2.26, facadeZ + 0.22, 0.2, 0.34, 0.2)),
    staticArch('front_entry_mat', box3FromCenter(0, porchY, -1.45, 1.08, 0.02, 0.52)),
  ];
}

export function buildLivingArchitecture(): readonly ScenePropPlacement[] {
  return [
    staticArch('living_caribbean_rug', box3FromCenter(-0.3, 0, -0.35, 3.6, 0.018, 2.4)),
    staticArch('living_entry_mat', box3FromCenter(0, 0, 3.12, 1.24, 0.018, 0.56)),
  ];
}

export function buildKitchenArchitecture(counterY: number): readonly ScenePropPlacement[] {
  return [
    staticArch(
      'kitchen_porcelain_sink',
      box3(0.11, counterY, -3.44, 0.79, counterY + 0.18, -3.26),
      { surfaceGroup: 'kitchen_counter_main' },
    ),
    staticArch(
      'kitchen_upper_cabinet',
      box3(-1.28, 1.92, -3.46, 0.58, 2.64, -3.08),
      { surfaceGroup: 'kitchen_north_wall' },
    ),
    staticArch('kitchen_entry_mat', box3FromCenter(0, 0, 3.05, 1.18, 0.018, 0.54)),
  ];
}

export function buildBedroomArchitecture(): readonly ScenePropPlacement[] {
  return [
    staticArch('bedroom_woven_rug', box3FromCenter(0.25, 0, 0.35, 3.1, 0.018, 2.2)),
    staticArch('bedroom_entry_mat', box3FromCenter(0, 0, 2.84, 1.18, 0.018, 0.52)),
    staticArch(
      'bedroom_shelf_plant',
      box3FromCenter(0.46, 1.78, -3.14, 0.16, 0.24, 0.16),
      { surfaceGroup: 'bedroom_wall_shelf' },
    ),
  ];
}

export function buildBathroomArchitecture(
  vanityX: number,
  vanityY: number,
  vanityZ: number,
): readonly ScenePropPlacement[] {
  const sinkBox = box3(vanityX - 0.16, vanityY, vanityZ - 0.14, vanityX + 0.16, vanityY + 0.18, vanityZ + 0.16);
  return [
    staticArch('bath_shower_glass_front', box3(-3.22, 0.15, -1.22, -2.18, 2.12, -1.16)),
    staticArch(
      'bath_wall_mirror',
      box3(vanityX - 0.57, 1.44, -3.18, vanityX + 0.57, 2.32, -3.1),
      { surfaceGroup: 'bath_north_wall' },
    ),
    staticArch(
      'bath_sconce_light_l',
      box3(vanityX - 0.81, 1.7, -3.18, vanityX - 0.67, 2.02, -3.06),
      { surfaceGroup: 'bath_north_wall' },
    ),
    staticArch(
      'bath_sconce_light_r',
      box3(vanityX + 0.67, 1.7, -3.18, vanityX + 0.81, 2.02, -3.06),
      { surfaceGroup: 'bath_north_wall' },
    ),
    archProp({
      id: 'bath_vanity_sink',
      touchAreaId: 'bathroom_sink',
      itemId: null,
      position: centerBottom(sinkBox),
      surfaceGroup: 'bath_vanity',
      hitBox: sinkBox,
      walkTo: vec3(0.32, 0, -1.78),
      faceTarget: vec3(vanityX, 0.96, vanityZ + 0.08),
    }),
    staticArch('bath_woven_mat', box3FromCenter(-2.05, 0, -0.42, 1.15, 0.014, 0.72)),
    staticArch('bath_entry_mat', box3FromCenter(0, 0, 2.74, 1.15, 0.018, 0.5)),
  ];
}

export function buildPatioArchitecture(
  smallBallCenter: Vec3,
  smallBallApproach: Vec3,
): readonly ScenePropPlacement[] {
  return [
    archProp({
      id: 'patio_ball_small',
      touchAreaId: 'patio_ball_small',
      itemId: null,
      displayKind: 'custom_sculpt',
      position: smallBallCenter,
      hitBox: box3FromCenter(smallBallCenter.x, 0, smallBallCenter.z, 0.36, 0.36, 0.36),
      walkTo: smallBallApproach,
      faceTarget: smallBallCenter,
    }),
    staticArch(
      'patio_festoon_light_1',
      box3FromCenter(-1.6, 2.15, -3.48, 0.18, 0.18, 0.18),
      { surfaceGroup: 'patio_north_wall' },
    ),
    staticArch(
      'patio_festoon_light_2',
      box3FromCenter(0, 2.15, -3.48, 0.18, 0.18, 0.18),
      { surfaceGroup: 'patio_north_wall' },
    ),
    staticArch(
      'patio_festoon_light_3',
      box3FromCenter(1.8, 2.15, -3.48, 0.18, 0.18, 0.18),
      { surfaceGroup: 'patio_north_wall' },
    ),
    staticArch('patio_entry_mat', box3FromCenter(0, 0, 2.62, 1.24, 0.018, 0.54)),
  ];
}
