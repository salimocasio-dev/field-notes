import * as THREE from 'three';
import {
  acceleratedRaycast,
  computeBoundsTree,
  disposeBoundsTree,
  MeshBVH,
  type SerializedBVH,
} from 'three-mesh-bvh';
import type { DisposableRegistry } from './materials.ts';
import { getUserData, HITBOX_LAYER, isInstancedMesh, isMesh, isSkinnedMesh } from './types.ts';

let extensionsInstalled = false;

/**
 * Installs `three-mesh-bvh` prototype extensions onto `THREE.BufferGeometry`
 * and `THREE.Mesh` idempotently.
 */
export function installMeshBvhExtensions(): void {
  if (
    extensionsInstalled &&
    THREE.Mesh.prototype.raycast === acceleratedRaycast &&
    THREE.BufferGeometry.prototype.computeBoundsTree === computeBoundsTree &&
    THREE.BufferGeometry.prototype.disposeBoundsTree === disposeBoundsTree
  ) {
    return;
  }
  THREE.BufferGeometry.prototype.computeBoundsTree = computeBoundsTree;
  THREE.BufferGeometry.prototype.disposeBoundsTree = disposeBoundsTree;
  THREE.Mesh.prototype.raycast = acceleratedRaycast;
  extensionsInstalled = true;
}

function isInterleavedAttr(
  attr: THREE.BufferAttribute | THREE.InterleavedBufferAttribute,
): attr is THREE.InterleavedBufferAttribute {
  return (
    attr instanceof THREE.InterleavedBufferAttribute ||
    ('isInterleavedBufferAttribute' in attr &&
      (attr as { readonly isInterleavedBufferAttribute?: unknown })
        .isInterleavedBufferAttribute === true)
  );
}

/**
 * Returns true if any vertex attribute on the geometry is interleaved.
 */
export function hasInterleavedAttributes(geometry: THREE.BufferGeometry): boolean {
  for (const attr of Object.values(geometry.attributes)) {
    if (isInterleavedAttr(attr)) {
      return true;
    }
  }
  return false;
}

function allocateTypedArrayLike(source: THREE.TypedArray, length: number): THREE.TypedArray {
  if (source instanceof Float32Array) return new Float32Array(length);
  if (source instanceof Float64Array) return new Float64Array(length);
  if (source instanceof Uint16Array) return new Uint16Array(length);
  if (source instanceof Int16Array) return new Int16Array(length);
  if (source instanceof Uint8Array) return new Uint8Array(length);
  if (source instanceof Int8Array) return new Int8Array(length);
  if (source instanceof Uint8ClampedArray) return new Uint8ClampedArray(length);
  if (source instanceof Uint32Array) return new Uint32Array(length);
  if (source instanceof Int32Array) return new Int32Array(length);
  return new Float32Array(length);
}

function copyInterleavedAttribute(
  attr: THREE.InterleavedBufferAttribute,
): THREE.BufferAttribute {
  const { itemSize, count, normalized, offset, data } = attr;
  const src = data.array;
  const stride = data.stride;
  const dst = allocateTypedArrayLike(src, count * itemSize);

  for (let i = 0; i < count; i += 1) {
    const srcBase = i * stride + offset;
    const dstBase = i * itemSize;
    for (let k = 0; k < itemSize; k += 1) {
      dst[dstBase + k] = src[srcBase + k] ?? 0;
    }
  }

  return new THREE.BufferAttribute(dst, itemSize, normalized);
}

/**
 * Produces a non-interleaved copy of `geometry`, replacing every
 * `InterleavedBufferAttribute` with a plain `THREE.BufferAttribute` while
 * preserving index, draw groups, name, and userData.
 */
export function deinterleaveBufferGeometry(
  geometry: THREE.BufferGeometry,
): THREE.BufferGeometry {
  const out = new THREE.BufferGeometry();
  out.name = geometry.name;
  out.userData = { ...geometry.userData };

  if (geometry.index) {
    out.setIndex(geometry.index.clone());
  }

  for (const group of geometry.groups) {
    out.addGroup(group.start, group.count, group.materialIndex);
  }

  for (const [name, attr] of Object.entries(geometry.attributes)) {
    if (isInterleavedAttr(attr)) {
      out.setAttribute(name, copyInterleavedAttribute(attr));
    } else {
      out.setAttribute(name, attr.clone());
    }
  }

  if (geometry.boundingBox) {
    out.boundingBox = geometry.boundingBox.clone();
  }
  if (geometry.boundingSphere) {
    out.boundingSphere = geometry.boundingSphere.clone();
  }

  return out;
}

export function isGeometryOffCenter(geometry: THREE.BufferGeometry): {
  readonly offCenter: boolean;
  readonly center: THREE.Vector3;
} {
  if (!geometry.hasAttribute('position')) {
    return { offCenter: false, center: new THREE.Vector3(0, 0, 0) };
  }
  const pos = geometry.getAttribute('position');
  if (pos.count === 0) {
    return { offCenter: false, center: new THREE.Vector3(0, 0, 0) };
  }
  geometry.computeBoundingBox();
  const box = geometry.boundingBox;
  if (!box || box.isEmpty()) {
    return { offCenter: false, center: new THREE.Vector3(0, 0, 0) };
  }
  const center = new THREE.Vector3();
  box.getCenter(center);
  const offCenter =
    Math.abs(center.x) > 1e-5 || Math.abs(center.y) > 1e-5 || Math.abs(center.z) > 1e-5;
  return { offCenter, center };
}

/**
 * Shifts `mesh.position` by the transformed geometry center offset and
 * counter-offsets every direct child in mesh-local space so child world
 * positions remain invariant.
 */
export function applyCenterOffsetToMeshAndChildren(
  mesh: THREE.Mesh,
  center: THREE.Vector3,
): void {
  const worldShift = center.clone().multiply(mesh.scale).applyQuaternion(mesh.quaternion);
  mesh.position.add(worldShift);
  for (const child of mesh.children) {
    child.position.sub(center);
  }
}

/**
 * Centers non-skinned, non-instanced mesh geometry around `(0, 0, 0)` and shifts
 * `mesh.position` (plus direct children in local space) so world-space placement stays exact.
 */
export function centerGeometryForMesh(mesh: THREE.Mesh): THREE.Vector3 {
  if (isSkinnedMesh(mesh) || isInstancedMesh(mesh)) {
    return new THREE.Vector3(0, 0, 0);
  }
  const { offCenter, center } = isGeometryOffCenter(mesh.geometry);
  if (!offCenter) {
    return new THREE.Vector3(0, 0, 0);
  }
  disposeGeometryBoundsTree(mesh.geometry);
  mesh.geometry.center();
  applyCenterOffsetToMeshAndChildren(mesh, center);
  return center;
}

export function geometryTriangleCount(geometry: THREE.BufferGeometry): number {
  if (!geometry.hasAttribute('position')) return 0;
  const pos = geometry.getAttribute('position');
  if (pos.count === 0) return 0;
  if (geometry.index) {
    return Math.floor(geometry.index.count / 3);
  }
  return Math.floor(pos.count / 3);
}

/**
 * Prepares a `THREE.Mesh` for `three-mesh-bvh` accelerated raycasting:
 * installs BVH prototype extensions, de-interleaves any interleaved vertex
 * attributes, centers non-skinned geometry, and attaches or deserializes `MeshBVH`.
 */
export function prepareMeshForBvh(
  mesh: THREE.Mesh,
  options?: {
    readonly serializedBvh?: SerializedBVH;
    readonly registry?: DisposableRegistry;
  },
): MeshBVH | null {
  installMeshBvhExtensions();

  if (geometryTriangleCount(mesh.geometry) <= 0) {
    return null;
  }

  if (hasInterleavedAttributes(mesh.geometry)) {
    const oldGeo = mesh.geometry;
    const wasShared = getUserData(oldGeo)['isSharedGlbAsset'] === true;
    const nextGeo = deinterleaveBufferGeometry(oldGeo);
    getUserData(nextGeo)['isSharedGlbAsset'] = false;
    mesh.geometry = nextGeo;
    options?.registry?.trackGeometry(nextGeo);
    if (!wasShared) {
      disposeGeometryBoundsTree(oldGeo);
      oldGeo.dispose();
    }
  }

  if (isSkinnedMesh(mesh)) {
    return null;
  }

  if (!isInstancedMesh(mesh)) {
    const { offCenter } = isGeometryOffCenter(mesh.geometry);
    if (offCenter) {
      if (getUserData(mesh.geometry)['isSharedGlbAsset'] === true) {
        const cloned = mesh.geometry.clone();
        getUserData(cloned)['isSharedGlbAsset'] = false;
        mesh.geometry = cloned;
        options?.registry?.trackGeometry(cloned);
      }
      centerGeometryForMesh(mesh);
    }
  }

  if (options?.serializedBvh) {
    mesh.geometry.boundsTree = MeshBVH.deserialize(options.serializedBvh, mesh.geometry);
  } else if (!(mesh.geometry.boundsTree instanceof MeshBVH)) {
    mesh.geometry.computeBoundsTree();
  }

  return mesh.geometry.boundsTree instanceof MeshBVH ? mesh.geometry.boundsTree : null;
}

export function serializeMeshBvh(geometry: THREE.BufferGeometry): SerializedBVH | null {
  if (!(geometry.boundsTree instanceof MeshBVH)) {
    return null;
  }
  return MeshBVH.serialize(geometry.boundsTree);
}

export function deserializeMeshBvh(
  data: SerializedBVH,
  geometry: THREE.BufferGeometry,
): MeshBVH {
  const bvh = MeshBVH.deserialize(data, geometry);
  geometry.boundsTree = bvh;
  return bvh;
}

export function disposeGeometryBoundsTree(geometry: THREE.BufferGeometry): void {
  if (!geometry.boundsTree) return;
  if (typeof geometry.disposeBoundsTree === 'function') {
    geometry.disposeBoundsTree();
  } else {
    delete geometry.boundsTree;
  }
}

export function verifyMeshBvhCompliance(root: THREE.Object3D): {
  readonly ok: boolean;
  readonly issues: readonly string[];
  readonly bvhMeshCount: number;
} {
  const issues: string[] = [];
  let bvhMeshCount = 0;

  root.traverse((obj) => {
    if (!isMesh(obj) || isSkinnedMesh(obj)) return;
    if (!obj.layers.isEnabled(HITBOX_LAYER)) return;

    const label = obj.name || 'unnamed_mesh';
    if (hasInterleavedAttributes(obj.geometry)) {
      issues.push(`[bvh] Mesh "${label}" on HITBOX_LAYER retains interleaved attributes`);
    }

    if (geometryTriangleCount(obj.geometry) > 0) {
      if (!(obj.geometry.boundsTree instanceof MeshBVH)) {
        issues.push(`[bvh] Mesh "${label}" on HITBOX_LAYER is missing MeshBVH boundsTree`);
      } else {
        bvhMeshCount += 1;
      }
    }

    if (obj.geometry.hasAttribute('position') && obj.geometry.getAttribute('position').count > 0) {
      obj.geometry.computeBoundingBox();
      const box = obj.geometry.boundingBox;
      if (box && !box.isEmpty()) {
        const center = new THREE.Vector3();
        box.getCenter(center);
        if (
          Math.abs(center.x) > 1e-3 ||
          Math.abs(center.y) > 1e-3 ||
          Math.abs(center.z) > 1e-3
        ) {
          issues.push(
            `[bvh] Mesh "${label}" bounding box is off-center (${center.x.toFixed(4)}, ${center.y.toFixed(4)}, ${center.z.toFixed(4)})`,
          );
        }
      }
    }
  });

  return { ok: issues.length === 0, issues, bvhMeshCount };
}
