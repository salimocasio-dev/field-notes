"""Compare the embedded production web tree byte for byte with the verified release."""
import filecmp
import hashlib
from pathlib import Path, PurePosixPath
import stat
import sys
from zipfile import ZipFile


def compare_zip(archive, prefix, dist):
    expected = {file.relative_to(dist).as_posix(): file for file in dist.rglob("*") if file.is_file()}
    found = set()
    for entry in archive.infolist():
        if not entry.filename.startswith(prefix) or entry.is_dir():
            continue
        relative = entry.filename.removeprefix(prefix)
        if relative not in expected or relative in found:
            raise ValueError(f"Uncredited or duplicate embedded web file: {relative}")
        found.add(relative)
        with archive.open(entry) as embedded, expected[relative].open("rb") as original:
            if hashlib.file_digest(embedded, "sha256").digest() != hashlib.file_digest(original, "sha256").digest():
                raise ValueError(f"Embedded web file differs from release: {relative}")
    if missing := expected.keys() - found:
        raise ValueError(f"Missing embedded web files: {', '.join(sorted(missing))}")


def extract_ios(archive, target):
    seen = set()
    # Reject paths and entry types that could write outside the private extraction directory.
    for entry in archive.infolist():
        path = PurePosixPath(entry.filename)
        mode = entry.external_attr >> 16
        if (not path.parts or path.is_absolute() or ".." in path.parts or "\\" in entry.filename
                or str(path) in seen or stat.S_IFMT(mode) not in (0, stat.S_IFREG, stat.S_IFDIR)):
            raise ValueError(f"Unsafe IPA archive entry: {entry.filename}")
        seen.add(str(path))
    # Device apps contain regular files and directories. Limit expanded bytes before extraction.
    if sum(entry.file_size for entry in archive.infolist()) > 1_000_000_000:
        raise ValueError("Expanded IPA exceeds the verifier limit")
    archive.extractall(target)
    for entry in archive.infolist():
        if not entry.is_dir():
            # Preserve executable modes for codesign's checks.
            permissions = (entry.external_attr >> 16) & 0o777
            if permissions:
                (target / entry.filename).chmod(permissions)


def main():
    platform, artifact, dist, *tail = sys.argv[1:]
    dist = Path(dist)
    if platform == "simulator":
        public = Path(artifact) / "public"
        # dircmp gained its shallow option after Python 3.12. Hash the files directly.
        expected = {p.relative_to(dist) for p in dist.rglob("*") if p.is_file()}
        actual = {p.relative_to(public) for p in public.rglob("*") if p.is_file()}
        if expected != actual or any(not filecmp.cmp(dist / p, public / p, shallow=False) for p in expected):
            raise ValueError("Simulator web tree differs from release")
        return
    with ZipFile(artifact) as archive:
        names = archive.namelist()
        if platform == "android":
            if "BundleConfig.pb" not in names or "base/manifest/AndroidManifest.xml" not in names:
                raise ValueError("Expected an Android App Bundle")
            prefixes = {name.split("/assets/public/", 1)[0] for name in names if "/assets/public/" in name}
            if prefixes != {"base"}:
                raise ValueError("Expected the web starter tree in the AAB base module")
            compare_zip(archive, "base/assets/public/", dist)
        elif platform == "ios":
            apps = {"/".join(name.split("/")[:2]) for name in names
                    if name.startswith("Payload/") and len(name.split("/")) >= 3 and name.split("/")[1].endswith(".app")}
            if len(apps) != 1:
                raise ValueError("Expected exactly one main Payload .app")
            app = apps.pop()
            compare_zip(archive, f"{app}/public/", dist)
            extract_ios(archive, Path(tail[0]))
            print(app)
        else:
            raise ValueError(f"Unknown native platform: {platform}")


if __name__ == "__main__":
    main()
