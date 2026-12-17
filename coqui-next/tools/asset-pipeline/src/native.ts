import { execFileSync } from "node:child_process";
import { lstatSync, mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { artifactBytes, checkBudget } from "./archive.ts";
import { expect, integer, json, list, object, packageRoot, safePath } from "./io.ts";
import { checkAndroidComponents, nativeSwiftRevision, nativeSwiftVersion } from "./native-notices.ts";
import { verifyRelease } from "./release.ts";

function run(command: string, args: string[]) {
  try {
    return execFileSync(command, args, { encoding: "utf8", maxBuffer: 8 * 1024 * 1024, stdio: ["ignore", "pipe", "pipe"] }).trim();
  } catch (error) {
    const stderr = error instanceof Error && "stderr" in error ? String(error.stderr).trim() : "";
    throw new Error(`${command} ${args[0] ?? ""} failed${stderr ? ": " + stderr : ""}`, { cause: error });
  }
}

export function androidDownloadSize(report: string) {
  const lines = report.trim().split(/\r?\n/);
  const sizes = /^(\d+),(\d+)$/.exec(lines[1] ?? "");
  expect(lines.length === 2 && lines[0] === "MIN,MAX" && sizes, "Unexpected bundletool get-size total output");
  const min = integer(Number(sizes[1]), "bundletool MIN", 1);
  const max = integer(Number(sizes[2]), "bundletool MAX", min);
  checkBudget(max);
  return { min, max };
}

function verifyZip(target: string, artifact: string, dist: string, ...args: string[]) {
  return run("python3", [join(packageRoot, "verify-native-zip.py"), target, artifact, dist, ...args]);
}

export function verifyAndroid(dist: string, artifact: string, bundletool: string, dependencyReport: string) {
  verifyRelease(dist);
  checkAndroidComponents(readFileSync(dependencyReport, "utf8"));
  const stat = lstatSync(artifact);
  expect(artifact.endsWith(".aab") && stat.isFile() && stat.size > 0 && stat.size < 150_000_000,
    "Android verification requires an AAB smaller than 150,000,000 bytes");
  const aab = (command: string, args: string[]) => run("java", ["-jar", bundletool, command, ...args]);
  aab("validate", [`--bundle=${artifact}`]);
  const signatureEntries = integer(Number(run("java", [join(packageRoot, "VerifyAab.java"), artifact])), "signed AAB entries", 1);
  verifyZip("android", artifact, dist);
  const scratch = mkdtempSync(join(tmpdir(), "coqui-native-verify-"));
  try {
    const apks = join(scratch, "starter.apks");
    aab("build-apks", [`--bundle=${artifact}`, `--output=${apks}`]);
    const sizes = androidDownloadSize(aab("get-size", ["total", `--apks=${apks}`]));
    return { aabBytes: stat.size, bundletoolMin: sizes.min, bundletoolMax: sizes.max, signatureEntries };
  } finally {
    rmSync(scratch, { recursive: true, force: true });
  }
}

function checkSwiftResolution(path: string): void {
  const file = object(json(readFileSync(path)), "Swift resolved packages");
  const pins = list(file["pins"], "Swift pins").map((value) => object(value, "Swift pin"));
  const state = pins.length === 1 && pins[0]?.["identity"] === "capacitor-swift-pm"
    ? object(pins[0]["state"], "Capacitor Swift state") : undefined;
  expect(state?.["version"] === nativeSwiftVersion && state["revision"] === nativeSwiftRevision,
    "Resolved Swift dependencies differ from the approved native license inventory");
}

function verifyAppleApp(app: string, simulator: boolean) {
  run("codesign", ["--verify", "--deep", "--strict", ...simulator ? [] : ["-R", "anchor apple generic"], app]);
  const plist = join(app, "Info.plist");
  const platform = run("/usr/libexec/PlistBuddy", ["-c", "Print :CFBundleSupportedPlatforms:0", plist]);
  expect(platform === (simulator ? "iPhoneSimulator" : "iPhoneOS"), `Unexpected Apple app platform: ${platform}`);
  const executable = run("/usr/libexec/PlistBuddy", ["-c", "Print :CFBundleExecutable", plist]);
  const mach = run("xcrun", ["vtool", "-show-build", join(app, safePath(executable))]);
  expect((simulator ? /platform\s+IOSSIMULATOR\b/ : /platform\s+IOS\b/).test(mach), "Mach-O platform does not match the native gate");
  for (const name of ["Capacitor", "Cordova"]) {
    run("codesign", ["--verify", "--strict", join(app, "Frameworks", `${name}.framework`)]);
  }
}

export function verifyIos(dist: string, artifact: string, swiftResolution: string, simulator: boolean) {
  verifyRelease(dist);
  checkSwiftResolution(swiftResolution);
  if (simulator) {
    expect(artifact.endsWith(".app") && lstatSync(artifact).isDirectory(), "Expected a signed simulator .app");
    verifyAppleApp(artifact, true);
    verifyZip("simulator", artifact, dist);
    return { platform: "iOS Simulator", signatureVerified: true };
  }
  expect(artifact.endsWith(".ipa"), "Expected a signed iPhoneOS .ipa");
  const ipaBytes = artifactBytes(artifact);
  const scratch = mkdtempSync(join(tmpdir(), "coqui-native-verify-"));
  try {
    const relativeApp = verifyZip("ios", artifact, dist, scratch);
    verifyAppleApp(join(scratch, safePath(relativeApp)), false);
    return { platform: "iPhoneOS", ipaBytes, signatureVerified: true };
  } finally {
    rmSync(scratch, { recursive: true, force: true });
  }
}
