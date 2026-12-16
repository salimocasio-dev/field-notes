import assert from "node:assert/strict";
import { test } from "node:test";
import { inspectModel, webpSize } from "../src/glb.ts";

function webp(width: number, height: number): Buffer {
  const bytes = Buffer.alloc(26);
  bytes.write("RIFF", 0);
  bytes.writeUInt32LE(bytes.length - 8, 4);
  bytes.write("WEBPVP8L", 8);
  bytes.writeUInt32LE(5, 16);
  bytes[20] = 0x2f;
  bytes.writeUInt32LE((width - 1) | (height - 1) << 14, 21);
  return bytes;
}

function fixture({ width = 8, compressed = true, badStream = false, instances = 1 } = {}): Buffer {
  const image = webp(width, 5);
  const extensions = compressed ? ["EXT_meshopt_compression", "EXT_texture_webp"] : ["EXT_texture_webp"];
  const ext = { EXT_meshopt_compression: { buffer: 0, byteOffset: 28, byteLength: 4, byteStride: 12, count: 3, mode: "ATTRIBUTES" } };
  const instanceExt = { EXT_meshopt_compression: { ...ext.EXT_meshopt_compression, count: instances } };
  const scene = {
    asset: { version: "2.0" },
    extensionsRequired: extensions,
    buffers: [{ byteLength: 32 }, { byteLength: 36 + instances * 12 }],
    bufferViews: [
      { buffer: 0, byteLength: image.length },
      { buffer: 1, byteLength: 36, extensions: ext },
      { buffer: 1, byteOffset: 36, byteLength: instances * 12, extensions: instanceExt },
    ],
    accessors: [
      { bufferView: 1, componentType: 5126, count: 3, type: "VEC3", min: [0, 0, 0], max: [1, 1, 1] },
      { bufferView: 2, componentType: 5126, count: instances, type: "VEC3" },
    ],
    images: [{ bufferView: 0, mimeType: "image/webp" }],
    textures: [{ extensions: { EXT_texture_webp: { source: 0 } } }],
    meshes: [{ primitives: [{ attributes: { POSITION: 0 } }] }],
    nodes: [{ name: "A", mesh: 0, extensions: { EXT_mesh_gpu_instancing: { attributes: { TRANSLATION: 1 } } } }, { mesh: 0 }],
    scenes: [{ nodes: [0, 1] }],
  };
  const data = JSON.stringify(scene);
  const padded = data.padEnd(Math.ceil(data.length / 4) * 4, " ");
  const header = Buffer.alloc(28 + padded.length + 32);
  header.writeUInt32LE(0x46546c67, 0);
  header.writeUInt32LE(2, 4);
  header.writeUInt32LE(header.length, 8);
  header.writeUInt32LE(padded.length, 12);
  header.writeUInt32LE(0x4e4f534a, 16);
  header.write(padded, 20);
  header.writeUInt32LE(32, 20 + padded.length);
  header.writeUInt32LE(0x004e4942, 24 + padded.length);
  image.copy(header, 28 + padded.length);
  header[56 + padded.length] = badStream ? 0 : 0xa0;
  return header;
}

void test("WebP checks actual RIFF and frame headers", () => {
  assert.deepEqual(webpSize(webp(512, 43)), [512, 43]);
  assert.throws(() => webpSize(Buffer.from("image/webp")), /container/);
  const corrupted = webp(40, 40);
  corrupted[20] = 0;
  assert.throws(() => webpSize(corrupted), /VP8L frame/);
});

void test("GLB accounts for repeated nodes and GPU-instanced triangles", () => {
  const result = inspectModel(fixture({ width: 512, instances: 3 }));
  assert.equal(result.triangles, 4);
  assert.deepEqual(result.textures, [[512, 5]]);
});

void test("GLB rejects oversized WebP, absent Meshopt, malformed streams and truncation", () => {
  assert.throws(() => inspectModel(fixture({ width: 513 })), /exceeds 512/);
  assert.throws(() => inspectModel(fixture({ compressed: false })), /require Meshopt/);
  assert.throws(() => inspectModel(fixture({ badStream: true })), /stream header/);
  assert.throws(() => inspectModel(fixture().subarray(0, -1)), /Invalid GLB/);
});
