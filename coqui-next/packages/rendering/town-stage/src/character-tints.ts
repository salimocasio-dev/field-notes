import * as THREE from 'three';
import { getUserData } from './types.ts';

// Source cloth samples (sRGB bytes) from the walking GLBs. Each has one
// diffuse atlas shared by face, hands and outfit. Key only the garment texels;
// multiplying the entire material by the swatch also recolors the child's skin.
const CLOTH_SAMPLES: Readonly<Record<string, readonly [number, number, number]>> = {
  body_child_walking: [234, 189, 28],
  body_kid_dress_walking: [204, 66, 62],
  body_kid_hoodie_walking: [94, 116, 91],
  body_kid_overalls_walking: [30, 83, 153],
  body_casual_skirt_walking: [238, 90, 81],
  body_work_shirt_walking: [13, 29, 64],
  body_apron_walking: [42, 114, 73],
  body_cardigan_walking: [213, 141, 34],
};

// Bind-pose metres. The denim bib and legs share
// a colour, and the charcoal pants are close to neutral shoe highlights.
const BOTTOMS: Readonly<Record<string, {
  rgb: readonly [number, number, number]; waist: number;
}>> = {
  // The apron accent covers the lower green panel, leaving the brown trousers intact.
  body_apron_walking: { rgb: [42, 114, 73], waist: 0.89 },
  body_cardigan_walking: { rgb: [118, 109, 108], waist: 0.77 },
  body_work_shirt_walking: { rgb: [93, 92, 97], waist: 0.76 },
  body_casual_skirt_walking: { rgb: [42, 49, 90], waist: 0.96 },
  body_child_walking: { rgb: [40, 95, 195], waist: 0.40 },
  body_kid_dress_walking: { rgb: [35, 50, 98], waist: 0.42 },
  body_kid_hoodie_walking: { rgb: [62, 62, 66], waist: 0.48 },
  body_kid_overalls_walking: { rgb: [32, 83, 153], waist: 0.48 },
};

// Measured skin sRGB and bind-pose boundaries. Use the unskinned vertex so
// the masks follow the body through walking and gestures, even across the torso.
type SkinProfile = readonly [
  r: number, g: number, b: number, faceBase: number, armX: number,
  legTop: number, shoeTop: number, neckBase?: number,
];
const SKIN: Readonly<Record<string, SkinProfile>> = {
  body_child_walking: [216, 135, 82, 0.68, 0.19, 0.26, 0.11],
  body_kid_dress_walking: [189, 120, 68, 0.83, 0.175, 0, 0.11],
  body_kid_hoodie_walking: [205, 130, 73, 0.86, 0.39, 0, 0.12, 0.81],
  body_kid_overalls_walking: [198, 132, 79, 0.8, 0.20, 0, 0.12],
  body_casual_skirt_walking: [192, 116, 66, 1.29, 0.185, 0.56, 0.115],
  body_work_shirt_walking: [217, 126, 70, 1.36, 0.38, 0, 0.13],
  body_apron_walking: [222, 143, 97, 1.32, 0.34, 0, 0.11],
  body_cardigan_walking: [214, 135, 92, 1.285, 0.47, 0, 0.13],
};

// Full tint, zero tint (linear chromaticity distance), minimum relative brightness.
// Some dark brown hair/shoe texels share the cardigan hue even inside its narrow band.
const CLOTH_MATCH: Readonly<Record<string, THREE.Vector3>> = {
  body_child_walking: new THREE.Vector3(0.04, 0.065, 0),
  body_kid_dress_walking: new THREE.Vector3(0.06, 0.10, 0),
  body_cardigan_walking: new THREE.Vector3(0.03, 0.06, 0.32),
  body_casual_skirt_walking: new THREE.Vector3(0.09, 0.16, 0),
};
const DEFAULT_CLOTH_MATCH = new THREE.Vector3(0.09, 0.20, 0);

export function tintGarment(
  material: THREE.Material,
  meshName: string,
  bodyId: string,
  color: THREE.Color | null,
  accent: THREE.Color | null,
  skin: THREE.Color | null,
): THREE.Material {
  if (!(material instanceof THREE.MeshStandardMaterial)) return material;
  const separate = /shirt|hoodie|dress|cardigan|apron|overalls|garment/i.test(meshName + ' ' + material.name);
  const sample = CLOTH_SAMPLES[bodyId];
  const profile = SKIN[bodyId];
  if (!separate && (!sample || !material.map)) return material;

  const tinted = material.clone();
  getUserData(tinted)['isSharedGlbAsset'] = false;
  if (!material.map || !sample || !profile) {
    if (!color) return material;
    tinted.color.copy(color);
    return tinted;
  }

  // Preserve the atlas shading. Compare chromaticity so folds and shadows
  // stay part of the garment. Uniforms let all actors share the shader.
  const source = new THREE.Color().fromArray(sample).multiplyScalar(1 / 255).convertSRGBToLinear();
  const [r, g, b, faceBase, armX, legTop, shoeTop, neckBase = faceBase] = profile;
  const skinSource = new THREE.Color(r, g, b).multiplyScalar(1 / 255).convertSRGBToLinear();
  const bottom = BOTTOMS[bodyId];
  const bottomSource = bottom
    ? new THREE.Color().fromArray(bottom.rgb).multiplyScalar(1 / 255).convertSRGBToLinear()
    : source;
  tinted.onBeforeCompile = (shader) => {
    shader.uniforms['skinSource'] = { value: skinSource };
    shader.uniforms['skinTint'] = { value: skin ?? skinSource };
    shader.uniforms['limits'] = { value: new THREE.Vector4(faceBase, armX, legTop, shoeTop) };
    shader.uniforms['neckBase'] = { value: neckBase };
    shader.uniforms['enabledTints'] = { value: new THREE.Vector3(Number(!!skin), Number(!!color), Number(!!accent)) };
    shader.uniforms['bottomSource'] = { value: bottomSource };
    shader.uniforms['bottomTint'] = { value: accent ?? bottomSource };
    shader.uniforms['waist'] = { value: bottom?.waist ?? 0 };
    shader.vertexShader = `varying float restHeight, restX;
${shader.vertexShader}`.replace('#include <begin_vertex>', `
      #include <begin_vertex>
      restHeight = position.y;
      restX = position.x;
    `);
    shader.uniforms['clothSource'] = { value: source };
    shader.uniforms['clothTint'] = { value: color ?? source };
    shader.uniforms['clothMatch'] = { value: CLOTH_MATCH[bodyId] ?? DEFAULT_CLOTH_MATCH };
    shader.fragmentShader = `varying float restHeight, restX;
uniform float waist, neckBase;
uniform vec4 limits;
uniform vec3 skinSource, skinTint, enabledTints;
uniform vec3 bottomSource, bottomTint, clothSource, clothTint, clothMatch;
${shader.fragmentShader}`.replace('#include <map_fragment>', `
      #include <map_fragment>
      vec3 texel = diffuseColor.rgb;
      bool bottom = waist > 0.0 && restHeight < waist;
      vec3 source = bottom ? bottomSource : clothSource;
      float strength = length(texel) / length(source);
      float error = distance(texel / max(length(texel), 0.001), normalize(source));
      float mask = (1.0 - smoothstep(clothMatch.x, clothMatch.y, error)) * step(clothMatch.z, strength);
      if (bottom) mask = 1.0 - smoothstep(0.105, 0.19, error);
      mask *= bottom ? enabledTints.z : enabledTints.y;
      if (bottom && restHeight < limits.w) mask = 0.0;
      bool face = restHeight > limits.x + 0.06 || (restHeight > limits.x && abs(restX) < 0.13);
      if (face) mask = 0.0;
      // The hoodie's V exposes skin below the chin. Keep cloth tint active
      // here until the texel matches skin, so the collar still takes color.
      bool neck = restHeight > neckBase && abs(restX) < 0.055;
      bool leg = restHeight > limits.w && restHeight < limits.z;
      if (leg || face || neck || abs(restX) > limits.y) {
        // Leave dark eye, brow and mouth detail intact. Feather both
        // chromaticity and luminance edges rather than flattening shadows.
        float shade = length(texel) / length(skinSource);
        float skinError = distance(texel / max(length(texel), 0.001), normalize(skinSource));
        float weight = (1.0 - smoothstep(0.09, 0.175, skinError))
          * smoothstep(leg ? 0.11 : 0.34, leg ? 0.24 : 0.58, shade);
        // Warm fabrics and skin share a narrow hue range at sleeve edges.
        // Assign each texel to one material before applying either swatch.
        if (!face && !leg && error < skinError) weight = 0.0;
        if (weight > 0.0) mask = 0.0;
        diffuseColor.rgb = mix(texel, skinTint * shade, weight * enabledTints.x);
      }
      if (mask > 0.0) diffuseColor.rgb = mix(texel, (bottom ? bottomTint : clothTint) * min(strength, 1.3), mask);
    `);
  };
  return tinted;
}
