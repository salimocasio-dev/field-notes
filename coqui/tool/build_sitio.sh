#!/usr/bin/env bash
# Builds the web app as the live site wants it, into a folder.
#
#   bash tool/build_sitio.sh <out dir>          (from anywhere; it moves to coqui/ itself)
#   COQUI_BUILD=12 bash tool/build_sitio.sh <out dir>
#
# The workflow .github/workflows/coqui-sitio.yml calls this script, so the workflow and a person
# on this machine run the same steps. The workflow then puts <out dir> into app/ at the repo root.
#
# COQUI_BUILD is the build number the app shows ("build 12"). Without it the app shows "build dev".
# <out dir> must not exist, or be empty.
#
# What it does, in order:
#   1. flutter pub get at coqui/
#   2. flutter build web --release, served from /field-notes/app/, CanvasKit from our own site
#      (never from gstatic), the build number compiled in, --pwa-strategy=none so Flutter's
#      cache-first service worker is never registered
#   3. fails if the build's config (in flutter_bootstrap.js) names a renderer other than
#      canvaskit or a compile target other than dart2js: the next step drops the files of the
#      other kinds, so a Flutter whose default changed must not go through silently
#   4. takes out what the site must not carry: flutter_service_worker.js, .last_build_id, the
#      source maps and the debug symbols, and the skwasm, wimp and webparagraph CanvasKit
#      variants (a dart2js + CanvasKit build loads only canvaskit/ and canvaskit/chromium/)
#   5. adds a minimal network-only PWA service worker (sw.js + CSP-clean sw-register.js loaded
#      by index.html) and explicit "id": "/field-notes/app/" in manifest.json so Android Chrome
#      offers standalone "Install app" (WebAPK) without caching stale builds
#   6. fails if anything in the result would be dropped by GitHub Pages (Jekyll drops every name
#      that starts with "_" or "."), if a file starts with Jekyll front matter, if
#      flutter_service_worker.js is left or flutter_bootstrap.js/index.html registers a service
#      worker inline, if sw.js, sw-register.js or manifest.json's id is missing, if canvaskit/
#      holds anything but the four files kept, or if the base path or the build number did not
#      get in
set -euo pipefail

[ $# -eq 1 ] && [ -n "$1" ] || { echo "usage: bash tool/build_sitio.sh <out dir>" >&2; exit 2; }
out="$(python3 -I -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "$1")"
build="${COQUI_BUILD:-dev}"
[[ "$build" =~ ^([0-9]+|dev)$ ]] || { echo "COQUI_BUILD must be a number or 'dev', not '$build'" >&2; exit 2; }
if [ -e "$out" ] && [ -n "$(ls -A "$out" 2>/dev/null)" ]; then
  echo "$out exists and is not empty. Remove it first." >&2
  exit 2
fi

cd "$(dirname "${BASH_SOURCE[0]}")/.."

step() { printf '\n== %s\n' "$*"; }
fail() { echo "build_sitio: $*" >&2; exit 1; }

step "flutter pub get"
flutter pub get

step "generate shared scene lists"
dart run tool/make_scenes.dart

step "flutter build web (build $build)"
# --no-web-resources-cdn: CanvasKit comes from our own site, never from gstatic.
# --pwa-strategy=none: no service worker (a hidden option of this Flutter; it also leaves the
#   service worker settings out of flutter_bootstrap.js, so nothing registers one).
(cd app && flutter build web --release \
  --base-href /field-notes/app/ \
  --no-web-resources-cdn \
  --pwa-strategy=none \
  --dart-define=COQUI_BUILD="$build" \
  -o "$out")

step "the build is dart2js + CanvasKit"
# flutter_bootstrap.js holds `_flutter.buildConfig = {...};`. Every build it lists that names a
# renderer or a compile target must name canvaskit and dart2js (an entry that names neither is
# fine), and one entry must name both. The loader starts with no settings (checked below), so
# it cannot be asked for the skwasm or webparagraph variants either.
python3 -I - "$out/flutter_bootstrap.js" <<'PY' || fail "the build is not dart2js + CanvasKit; the next step would drop files it needs"
import json, re, sys
src = open(sys.argv[1], encoding="utf-8").read()
m = re.search(r"_flutter\.buildConfig\s*=\s*", src)
if not m:
    sys.exit("no _flutter.buildConfig in flutter_bootstrap.js")
cfg, _ = json.JSONDecoder().raw_decode(src, m.end())
builds = cfg.get("builds") or []
print("buildConfig builds:", json.dumps(builds), "useLocalCanvasKit:", cfg.get("useLocalCanvasKit"))
bad = [b for b in builds if b.get("renderer", "canvaskit") != "canvaskit" or b.get("compileTarget", "dart2js") != "dart2js"]
if bad:
    sys.exit("builds that are not dart2js + canvaskit: %s" % json.dumps(bad))
if not any(b.get("renderer") == "canvaskit" and b.get("compileTarget") == "dart2js" for b in builds):
    sys.exit("no build entry names dart2js + canvaskit")
if cfg.get("useLocalCanvasKit") is not True:
    sys.exit("useLocalCanvasKit is not true: CanvasKit would come from gstatic")
PY

step "take out what the site must not carry"
# The tool still writes flutter_service_worker.js (empty with --pwa-strategy=none).
rm -f "$out/flutter_service_worker.js" "$out/.last_build_id"
find "$out" -type f \( -name '*.map' -o -name '*.symbols' \) -delete
# CanvasKit variants a dart2js + CanvasKit build never loads: skwasm and wimp belong to the other
# renderer; webparagraph is loaded only when the loader is given preferWebParagraph (it is not).
rm -rf "$out"/canvaskit/skwasm* "$out"/canvaskit/wimp* "$out/canvaskit/webparagraph"
# A script's last line may point at a source map that is no longer there.
python3 -I - "$out" <<'PY'
import pathlib, re, sys
pat = re.compile(rb"(?m)^//# sourceMappingURL=[^\r\n]*\.map(?:\r?\n|$)")
for p in pathlib.Path(sys.argv[1]).rglob("*.js"):
    if p.is_file():
        b = p.read_bytes()
        nb = pat.sub(b"", b)
        if nb != b:
            p.write_bytes(nb)
PY

step "add network-only PWA service worker for Android WebAPK install"
cat > "$out/sw.js" <<'EOF'
// Network-only service worker so Android Chrome mints a standalone WebAPK
// ("Install app") without caching stale builds on testers' phones.
self.addEventListener('install', () => {
  self.skipWaiting();
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches
      .keys()
      .then((keys) => Promise.all(keys.map((key) => caches.delete(key))))
      .then(() => self.clients.claim()),
  );
});

self.addEventListener('fetch', (event) => {
  if (event.request.mode === 'navigate') {
    event.respondWith(
      fetch(event.request).catch(
        () =>
          new Response('Offline — connect to the internet to open Coquí.', {
            status: 503,
            headers: { 'content-type': 'text/plain; charset=utf-8' },
          }),
      ),
    );
  }
});
EOF

cat > "$out/sw-register.js" <<'EOF'
if ('serviceWorker' in navigator) {
  window.addEventListener('load', () => {
    navigator.serviceWorker.register('sw.js').catch(() => {});
  });
}
EOF

python3 -I - "$out" <<'PY' || fail "could not wire sw-register.js or manifest id"
import json, pathlib, sys

out = pathlib.Path(sys.argv[1])

html_path = out / "index.html"
html = html_path.read_text(encoding="utf-8")
tag = '<script src="sw-register.js" defer></script>'
if tag in html:
    sys.exit("index.html already loads sw-register.js")
if html.count("</body>") != 1:
    sys.exit(f"expected exactly one </body> in index.html, found {html.count('</body>')}")
html = html.replace("</body>", f"  {tag}\n</body>", 1)
if html.count(tag) != 1:
    sys.exit("sw-register.js script tag count in index.html is not 1")
html_path.write_text(html, encoding="utf-8")

manifest_path = out / "manifest.json"
manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
if not isinstance(manifest, dict) or "start_url" not in manifest:
    sys.exit("manifest.json has no start_url")
ordered = {}
for k, v in manifest.items():
    if k == "id":
        continue
    if k == "start_url":
        ordered["id"] = "/field-notes/app/"
    ordered[k] = v
manifest_path.write_text(
    json.dumps(ordered, indent=2, ensure_ascii=False) + "\n",
    encoding="utf-8",
)
PY

step "check the result"
# Pages runs Jekyll, which drops every file and folder whose name starts with "_" or ".".
dropped="$(find "$out" -mindepth 1 \( -name '_*' -o -name '.*' \))"
[ -z "$dropped" ] || fail "names that GitHub Pages would drop:
$dropped"
# A file that starts with "---" is read by Jekyll as front matter.
while IFS= read -r -d '' f; do
  ! head -c 4 "$f" | cmp -s - <(printf -- '---\n') || fail "starts with Jekyll front matter: $f"
done < <(find "$out" -type f -print0)
[ ! -e "$out/flutter_service_worker.js" ] || fail "flutter_service_worker.js is left"
# canvaskit/ holds exactly what is loaded: the full variant (Safari, Firefox) and the Chromium one.
kept="canvaskit/canvaskit.js
canvaskit/canvaskit.wasm
canvaskit/chromium/canvaskit.js
canvaskit/chromium/canvaskit.wasm"
[ "$(cd "$out" && find canvaskit -type f | LC_ALL=C sort)" = "$kept" ] \
  || fail "canvaskit/ does not hold exactly the four files kept; it holds: $(cd "$out" && find canvaskit -type f | LC_ALL=C sort | tr '\n' ' ')"
# Flutter's cache-first service worker must stay disabled: the bootstrap starts the loader with
# no settings (_flutter.loader.load();), and index.html has no inline serviceWorker script.
[ "$(grep -c '_flutter\.loader\.load(' "$out/flutter_bootstrap.js")" = 1 ] \
  && grep -q '_flutter\.loader\.load();' "$out/flutter_bootstrap.js" \
  || fail "flutter_bootstrap.js starts the loader with settings (Flutter's service worker would be registered)"
! grep -q 'navigator.serviceWorker' "$out/index.html" \
  || fail "index.html registers a service worker inline"
[ -f "$out/sw.js" ] && [ -f "$out/sw-register.js" ] || fail "sw.js or sw-register.js is missing"
grep -q '<script src="sw-register.js" defer></script>' "$out/index.html" \
  && [ "$(grep -Fc '<script src="sw-register.js" defer></script>' "$out/index.html")" = 1 ] \
  || fail "index.html does not load sw-register.js"
grep -q '"id": "/field-notes/app/"' "$out/manifest.json" || fail "manifest.json has no explicit id"
grep -q '<base href="/field-notes/app/">' "$out/index.html" || fail "index.html has the wrong base href"
grep -q "build $build" "$out/main.dart.js" || fail "main.dart.js does not hold 'build $build'"
[ -f "$out/manifest.json" ] && [ -f "$out/icons/Icon-192.png" ] && [ -f "$out/icons/Icon-512.png" ] \
  && [ -f "$out/icons/Icon-maskable-192.png" ] && [ -f "$out/icons/Icon-maskable-512.png" ] \
  && [ -f "$out/favicon.png" ] || fail "the manifest or an icon is missing"

printf '\n== built %s files, %s, in %s\n' \
  "$(find "$out" -type f | wc -l | tr -d ' ')" "$(du -sh "$out" | cut -f1)" "$out"
