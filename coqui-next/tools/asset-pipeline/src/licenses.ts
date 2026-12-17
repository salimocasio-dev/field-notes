import { digest, expect, fingerprint, noticeRoot, read, repo } from "./io.ts";
import type { Fingerprint } from "./io.ts";
import { fontFamilies } from "./content.ts";
import type { Asset } from "./content.ts";

const meshyTerms = "https://www.meshy.ai/terms-of-use";
const meshyOwnership = "https://help.meshy.ai/en/articles/10137554-what-is-the-ownership-of-the-generated-models";
const meshy = "LicenseRef-Coqui-Meshy-Paid-Output";
const meshyText = "Coquí’s owner identifies these models as outputs created on a paid Meshy plan for commercial use. Paid subscribers retain ownership of qualifying private outputs, subject to Meshy’s terms and rights in any input materials. This records the project's provenance and grants no public redistribution permission.";
const noAssertion = "NOASSERTION";

export interface Component {
  id: string;
  name: string;
  license: string;
  scope: string;
  copyright?: string;
  version?: string;
  source?: string;
}
const components: Component[] = [
  { id: "dictionary", name: "Coquí offline Spanish dictionary", license: "CC-BY-SA-4.0", scope: "Starter dictionary and its attribution", copyright: "Wiktionary contributors, Hermit Dave / FrequencyWords and Coquí contributors", source: "https://creativecommons.org/licenses/by-sa/4.0/" },
  ...fontFamilies.map(({ id, name }) => ({ id, name, license: "OFL-1.1", scope: "Bundled UI font family" })),
  { id: "models", name: "Coquí Town paid Meshy outputs", license: meshy, scope: "Private starter models", source: meshyOwnership },
  { id: "town", name: "Coquí family-house room and dialogue data", license: noAssertion, scope: "Canonical Town data" },
  { id: "day-one-audio", name: "Coquí Day-1 recorded Spanish audio", license: noAssertion, scope: "Canonical Town MP3s" },
  { id: "three", name: "Three.js", version: "0.187.0", license: "MIT", scope: "Locked renderer library", copyright: "Copyright © 2010-2026 three.js authors", source: "https://registry.npmjs.org/three/-/three-0.187.0.tgz" },
  { id: "capacitor", name: "@capacitor/core", version: "8.6.3", license: "MIT", scope: "Locked shell bridge", copyright: "Copyright (c) 2017-present Drifty Co.", source: "https://registry.npmjs.org/@capacitor/core/-/core-8.6.3.tgz" },
  { id: "meshoptimizer", name: "meshoptimizer / gltfpack", version: "1.0", license: "MIT", scope: "Offline geometry optimizer", copyright: "Copyright (c) 2016-2025 Arseny Kapoulkine", source: "https://github.com/zeux/meshoptimizer/releases/tag/v1.0" },
  { id: "meshopt-decoder", name: "MeshoptDecoder", version: "1.1", license: "MIT", scope: "Decoder vendored in the locked Three.js release", copyright: "Copyright (c) 2016-2026 Arseny Kapoulkine", source: "https://github.com/zeux/meshoptimizer/tree/v1.1" },
  { id: "libwebp", name: "libwebp", version: "1.6.0", license: "BSD-3-Clause", scope: "Offline gltfpack WebP encoder", copyright: "Copyright (c) 2010, Google Inc.", source: "https://github.com/webmproject/libwebp/tree/1.6.0" },
  { id: "basis-universal", name: "Basis Universal", license: "Apache-2.0", scope: "Offline gltfpack image support", copyright: "Copyright (C) 2019-2024 Binomial LLC", source: "https://github.com/zeux/basis_universal/tree/88e813c46b3ff42e56ef947b3fa11eeee7a504b0" },
  { id: "eslint-scope", name: "eslint-scope", version: "9.1.2", license: "BSD-2-Clause", scope: "Workspace lint tooling", copyright: "JS Foundation and other contributors; Yusuke Suzuki and other contributors", source: "https://registry.npmjs.org/eslint-scope/-/eslint-scope-9.1.2.tgz" },
  { id: "typescript", name: "TypeScript", version: "6.0.3", license: "Apache-2.0", scope: "Workspace typecheck tooling", copyright: "Microsoft Corporation", source: "https://registry.npmjs.org/typescript/-/typescript-6.0.3.tgz" },
];

const thirdParty = [
  ["Apache-2.0-basis-universal.txt", "basis-universal", "c71d239df91726fc519c6eb72d318ec65820627232b2f796219e87dcf35d0ab4"],
  ["Apache-2.0-typescript.txt", "typescript", "a7d00bfd54525bc694b6e32f64c7ebcf5e6b7ae3657be5cc12767bce74654a47"],
  ["BSD-2-Clause-eslint-scope.txt", "eslint-scope", "d3a724e2ed749f172ff70b62a1d0631b7d4b0ea273782365a3464d4e2d6b6dbd"],
  ["BSD-3-Clause-libwebp.txt", "libwebp", "5aec868f669e384a22372a4e8a1a6cd7d44c64cd451f960ca69cc170d1e13acf"],
  ["CC-BY-SA-4.0.txt", "dictionary", "28a9529c7d0bb4dc51f4bf5c116a3d16ef247a052f7591466768ddf563fd1cf5"],
  ["MIT-capacitor.txt", "capacitor", "9c6ebf3e5ab832ba4d5af38f340978e1fedbfee6e3d23662dfdb8917a9d864dd"],
  ["MIT-meshopt-decoder.txt", "meshopt-decoder", "f03037ca7bad1e3eb7f4a63fa6084a8baabd5ba30d3c239a9a7f35705d873e26"],
  ["MIT-meshoptimizer.txt", "meshoptimizer", "e4a26033e3551fb2722888949fbb41e77aee628e8e8f04dcffeee301aa7e5634"],
  ["MIT-three.txt", "three", "8b378ebe60e2fe500158cb0ac71cb5e8b7d92953c2abcc63a0eb90499653b5bc"],
  ["PATENTS-libwebp.txt", "libwebp", "cc3273e0694ea5896145e0677699b53471b03ea43021ddc50e7923fbb9f5023c"],
  ["ThirdPartyNoticeText-typescript.txt", "typescript", "1af3c68039c57e539422da82a4faada506ce6d0ea6f90e0b699d02dbcdb7a90c"],
] as const;

export function pinnedNotices(): Asset[] {
  return thirdParty.map(([file, component, sha256]) => {
    const bytes = read(repo, noticeRoot + file);
    expect(digest(bytes) === sha256, `Pinned third-party notice has changed: ${file}`);
    return { path: "notices/" + file, component, bytes };
  });
}

export function noticeIndex(notices: Asset[]): Asset[] {
  const table = components.map(({ id, name, license, scope, source }) => {
    const files = notices.filter((asset) => asset.component === id).map(({ path }) => {
      const file = path.slice("notices/".length);
      return `[${file}](${file})`;
    }).join(", ");
    return `| ${name} | ${license} | ${scope} | ${files || "—"}${source ? ` · [Source](${source})` : ""} |`;
  });
  const index = [
    "# Coquí asset notices", "",
    "The dictionary attribution and font licenses are included verbatim. The offline optimizer and workspace tools are identified for build provenance. The app’s final bundled software and native notices are assembled with the release.", "",
    "| Component | SPDX license | Scope | Offline terms and sources |",
    "| --- | --- | --- | --- |", ...table, "",
  ].join("\n");
  return [{ path: "notices/README.md", component: "town", bytes: Buffer.from(index) }];
}

export function meshyNotice(): Asset {
  return {
    path: "notices/paid-meshy-output.md",
    component: "models",
    bytes: Buffer.from(`# Paid Meshy outputs\n\n${meshyText}\n\n[Meshy terms](${meshyTerms}) · [Meshy ownership guidance](${meshyOwnership})\n`),
  };
}

export interface AssetDigest extends Fingerprint {
  path: string;
  component: string;
}

export function identify(asset: Asset): AssetDigest {
  return { path: asset.path, component: asset.component, ...fingerprint(asset.bytes) };
}

interface ReleaseSpdx {
  name: string;
  components: Component[];
  bundled: ReadonlyMap<string, readonly string[]>;
}

export function spdx(inventory: AssetDigest[], release?: ReleaseSpdx) {
  const all = [...components, ...(release?.components ?? [])];
  const name = release?.name ?? "Coqui Town starter asset provenance";
  const packages = all.map((entry) => {
    const assets = inventory.filter((item) => item.component === entry.id);
    const analyzed = assets.length > 0;
    return {
      SPDXID: `SPDXRef-Package-${entry.id}`,
      name: entry.name,
      ...(entry.version ? { versionInfo: entry.version } : {}),
      downloadLocation: entry.source ?? noAssertion,
      filesAnalyzed: analyzed,
      ...(analyzed ? {
        packageVerificationCode: { packageVerificationCodeValue: digest(Buffer.from(assets.map((asset) => asset.sha1).sort().join("")), "sha1") },
        licenseInfoFromFiles: [noAssertion],
      } : {}),
      licenseConcluded: entry.license,
      licenseDeclared: entry.license,
      copyrightText: entry.copyright ?? noAssertion,
      comment: analyzed && assets.every((asset) => asset.path.startsWith("notices/"))
        ? `${entry.scope}. The files analyzed here are its staged notice files.` : entry.scope,
    };
  });
  const sourceFiles = inventory.map((asset) => {
    const component = all.find((item) => item.id === asset.component);
    expect(component, `Missing SPDX component for ${asset.path}`);
    const SPDXID = "SPDXRef-File-" + digest(Buffer.from(asset.path));
    return {
      SPDXID, fileName: "./" + asset.path,
      checksums: [
        { algorithm: "SHA1", checksumValue: asset.sha1 },
        { algorithm: "SHA256", checksumValue: asset.sha256 },
      ],
      licenseConcluded: asset.path.startsWith("notices/") ? noAssertion : component.license,
      licenseInfoInFiles: [noAssertion],
      copyrightText: asset.path.startsWith("notices/") ? noAssertion : component.copyright ?? noAssertion,
    };
  });
  const id = digest(Buffer.from(JSON.stringify({ packages, files: sourceFiles, meshyText })));
  return {
    spdxVersion: "SPDX-2.3",
    dataLicense: "CC0-1.0",
    SPDXID: "SPDXRef-DOCUMENT",
    name,
    documentNamespace: `https://spdx.org/spdxdocs/coqui-town-starter-${id}`,
    creationInfo: { created: "2026-12-16T00:00:00Z", creators: ["Organization: Coqui", "Tool: @coqui/asset-pipeline-0.0.0"] },
    packages,
    files: sourceFiles,
    relationships: [
      ...packages.map(({ SPDXID }) => ({ spdxElementId: "SPDXRef-DOCUMENT", relationshipType: "DESCRIBES", relatedSpdxElement: SPDXID })),
      ...sourceFiles.map((file, index) => {
        const asset = inventory[index];
        expect(asset, "SPDX file has no associated inventory entry");
        return {
          spdxElementId: `SPDXRef-Package-${asset.component}`, relationshipType: "CONTAINS", relatedSpdxElement: file.SPDXID,
        };
      }),
      ...["meshoptimizer", "libwebp", "basis-universal"].map((id) => ({
        spdxElementId: `SPDXRef-Package-${id}`, relationshipType: "BUILD_TOOL_OF", relatedSpdxElement: "SPDXRef-Package-models",
      })),
      ...sourceFiles.flatMap(({ SPDXID }, index) => (release?.bundled.get(inventory[index]?.path ?? "") ?? []).map((id) => {
        expect(all.some((component) => component.id === id), `Unknown bundled SPDX component: ${id}`);
        return { spdxElementId: SPDXID, relationshipType: "GENERATED_FROM", relatedSpdxElement: `SPDXRef-Package-${id}` };
      })),
    ],
    hasExtractedLicensingInfos: [{ licenseId: meshy, name: "Coqui paid Meshy output terms", extractedText: meshyText, seeAlsos: [meshyTerms, meshyOwnership] }],
  };
}
