import type { Asset } from "./content.ts";
import { parseGlb } from "./glb.ts";
import { digest, expect, fingerprint, integer, list, object } from "./io.ts";

export class TownBlobs {
  private readonly payloads = new Map<string, Asset>();
  private readonly directory: string;
  private referencedBytes = 0;
  private references = 0;

  constructor(directory = "blobs") {
    this.directory = directory;
  }

  add(bytes: Buffer, component: string) {
    const sha256 = digest(bytes);
    const existing = this.payloads.get(sha256);
    this.referencedBytes += bytes.length;
    this.references++;
    if (existing) {
      expect(existing.bytes.equals(bytes), "Workshop blob hash collision");
      if (component !== existing.component) existing.component = "town-workshop";
    } else {
      this.payloads.set(sha256, { path: `${this.directory}/${sha256}`, component, bytes });
    }
    return sha256;
  }

  get(sha256: string) {
    const entry = this.payloads.get(sha256);
    expect(entry && digest(entry.bytes) === sha256, "Missing or corrupt workshop blob");
    return entry.bytes;
  }

  assets() {
    return [...this.payloads.values()].sort((a, b) => a.path.localeCompare(b.path, "en"));
  }

  measurements() {
    const bytes = this.assets().reduce((sum, asset) => sum + asset.bytes.length, 0);
    return { references: this.references, referencedBytes: this.referencedBytes, blobs: this.payloads.size,
      bytes, savedBytes: this.referencedBytes - bytes };
  }
}

export function splitTownGlb(bytes: Buffer, blobs: TownBlobs, component: string) {
  const { data, bin } = parseGlb(bytes);
  const binOffset = bin.byteOffset - bytes.byteOffset;
  const boundaries = new Set([0, binOffset, bytes.length]);
  for (const entry of list(data["bufferViews"], "buffer views")) {
    const view = object(entry, "buffer view");
    const ext = object(view["extensions"] ?? {}, "buffer view extensions")["EXT_meshopt_compression"];
    const stored = ext === undefined ? view : object(ext, "Meshopt buffer view");
    expect(stored["buffer"] === 0, "Expected stored GLB buffer");
    const start = binOffset + integer(stored["byteOffset"] ?? 0, "slice offset");
    const size = integer(stored["byteLength"], "slice length", 1);
    expect(start + size <= bytes.length, "Out-of-bounds GLB slice");
    boundaries.add(start);
    boundaries.add(start + size);
  }
  const sorted = [...boundaries].sort((a, b) => a - b);
  const slices = sorted.slice(1).map((end, index) => blobs.add(bytes.subarray(sorted[index], end), component));
  const assembly = { ...fingerprint(bytes), slices };
  expect(assembleTownGlb(assembly, (hash) => blobs.get(hash)).equals(bytes), "Town GLB reassembly changed bytes");
  return assembly;
}

export function assembleTownGlb(assembly: ReturnType<typeof splitTownGlb>, lookup: (sha256: string) => Buffer): Buffer {
  const bytes = Buffer.concat(assembly.slices.map((sha256) => {
    const slice = lookup(sha256);
    expect(digest(slice) === sha256, "Invalid Town GLB assembly slice");
    return slice;
  }));
  expect(bytes.length === assembly.bytes && digest(bytes) === assembly.sha256, "Corrupt reassembled Town GLB");
  return bytes;
}
