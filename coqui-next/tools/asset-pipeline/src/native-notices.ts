import { digest, expect, json, object, packageRoot, read, releaseNoticeRoot, repo, string } from "./io.ts";
import type { Asset } from "./content.ts";
import type { Component } from "./licenses.ts";

const android = Object.entries(object(json(read(packageRoot, "android-runtime.json")), "Android runtime license catalog"))
  .map(([coordinate, value]) => ({ coordinate, license: string(value, coordinate) }));
export const nativeSwiftVersion = "8.6.3";
export const nativeSwiftRevision = "e2c1be47d0dfe249c2f1659a54c9dc0875beaf64";

export function checkAndroidComponents(report: string): void {
  expect(report.trim().split(/\r?\n/).sort().join("\n") === android.map(({ coordinate }) => coordinate).sort().join("\n"),
    "Android runtime artifacts differ from the approved native license inventory");
}

function androidId(coordinate: string) {
  return "android-" + coordinate.replaceAll(":", "-");
}

const native = [
  { id: "capacitor-android", name: "@capacitor/android", version: "8.6.3", license: "MIT", scope: "Capacitor Android host code" },
  { id: "capacitor-ios", name: "capacitor-swift-pm", version: nativeSwiftVersion, license: "MIT", scope: "Capacitor iOS framework" },
  { id: "cordova-ios", name: "Capacitor Cordova compatibility framework", version: nativeSwiftVersion, license: "Apache-2.0", scope: "Cordova iOS code bundled by Capacitor" },
  { id: "public-suffix-list", name: "Public Suffix List", license: "MPL-2.0", scope: "Public suffix resource shipped by OkHttp" },
] as const satisfies readonly Component[];

export function nativeComponents(): Component[] {
  return [
    ...native,
    ...android.map(({ coordinate, license }) => ({
      id: androidId(coordinate), name: coordinate.slice(0, coordinate.lastIndexOf(":")),
      version: coordinate.slice(coordinate.lastIndexOf(":") + 1), license, scope: "Resolved Gradle Android runtime artifact",
    })),
  ];
}

const texts = [
  ["Apache-2.0-native.txt", "cordova-ios", "cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30"],
  ["NOTICE-cordova-android.txt", "android-org.apache.cordova-framework-14.0.1", "e94707080ab2781d5ba4ceac999f31db2539d2477783287969c52580b9fa84b0"],
  ["NOTICE-cordova-ios.txt", "cordova-ios", "26a222224bcd2277143ea1317b55c3258b5748d3eee7e768ee89c0eff544cf6a"],
  ["BSD-3-Clause-protobuf.txt", "android-androidx.datastore-datastore-preferences-external-protobuf-1.1.7", "6e5e117324afd944dcf67f36cf329843bc1a92229a8cd9bb573d7a83130fea7d"],
  ["MIT-capacitor-swift-pm.md", "capacitor-ios", "48f126b6311bd8e86b56bb3d2c5105a7999e9c348c2ceca7e60e397e7b5f41de"],
  ["NOTICE-okhttp-publicsuffix.txt", "public-suffix-list", "8a9c58fbded5ea3474315e4a9824ca8b1486098a1a03e897e0b19419d5e1876a"],
  ["MPL-2.0.txt", "public-suffix-list", "fab3dd6bdab226f1c08630b1dd917e11fcb4ec5e1e020e2c16f83a0a13863e85"],
] as const;

export function nativeNotices(): Asset[] {
  const licenses = texts.map(([file, component, sha256]) => {
    const bytes = read(repo, releaseNoticeRoot + file);
    expect(digest(bytes) === sha256, `Pinned native notice changed: ${file}`);
    return { path: "notices/" + file, bytes, component };
  });
  const androidRows = android.map(({ coordinate, license }) => {
    const file = license === "BSD-3-Clause" ? "BSD-3-Clause-protobuf.txt" : "Apache-2.0-native.txt";
    return `- ${coordinate} ([${license}](${file}))`;
  });
  const bytes = Buffer.from([
    "# Coquí native software notices", "",
    "- Capacitor Android 8.6.3 ([MIT](MIT-capacitor.txt))",
    "- Capacitor iOS 8.6.3 ([MIT](MIT-capacitor-swift-pm.md))",
    "- iOS Cordova compatibility code ([Apache-2.0](Apache-2.0-native.txt), [notice](NOTICE-cordova-ios.txt))",
    "- Apache Cordova Android ([notice](NOTICE-cordova-android.txt))",
    "- Public Suffix List in OkHttp ([MPL-2.0](MPL-2.0.txt), [notice](NOTICE-okhttp-publicsuffix.txt))",
    "", "## Android runtime artifacts", "", ...androidRows, "",
  ].join("\n"));
  return [...licenses, { path: "notices/native-software.md", component: "coqui-app", bytes }];
}
