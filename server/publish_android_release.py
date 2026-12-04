"""Publish a pre-verified signed APK to the Android update directory."""

import argparse
import hashlib
import os
import shutil
import tempfile
from pathlib import Path

from android_updates import AndroidRelease, read_latest, release_dir


def digest(file: Path) -> str:
    with file.open("rb") as source:
        return hashlib.file_digest(source, "sha256").hexdigest()


def stage(root: Path, source: Path, release: AndroidRelease) -> None:
    destination = root / release.filename
    if destination.is_symlink() or destination.exists():
        if destination.is_symlink() or digest(destination) != release.sha256:
            raise ValueError("this version already has a different APK")
    else:
        with tempfile.NamedTemporaryFile(dir=root, delete=False) as temporary:
            package = Path(temporary.name)
        try:
            shutil.copyfile(source, package)
            if package.stat().st_size != release.size or digest(package) != release.sha256:
                raise ValueError("APK changed during publication")
            package.chmod(0o644)
            os.replace(package, destination)
        finally:
            package.unlink(missing_ok=True)

    with tempfile.NamedTemporaryFile(dir=root, delete=False) as temporary:
        manifest = Path(temporary.name)
    try:
        manifest.write_text(release.model_dump_json() + "\n", encoding="utf-8")
        manifest.chmod(0o644)
        os.replace(manifest, root / "latest.json")
    finally:
        manifest.unlink(missing_ok=True)


def main():
    import fcntl

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("apk", type=Path)
    parser.add_argument("--version", required=True)
    parser.add_argument("--build", type=int, required=True)
    parser.add_argument("--sha256", required=True, help="digest from the signed release verification")
    parser.add_argument("--notes-file", type=Path, required=True)
    parser.add_argument("--release-dir", type=Path, default=release_dir())
    args = parser.parse_args()
    release = AndroidRelease(
        version=args.version,
        build=args.build,
        abi="arm64-v8a",
        size=args.apk.stat().st_size,
        sha256=args.sha256.lower(),
        notes=args.notes_file.read_text(encoding="utf-8").strip(),
    )
    if digest(args.apk) != release.sha256:
        parser.error("APK SHA-256 does not match the verified release")
    root = args.release_dir
    root.mkdir(parents=True, exist_ok=True, mode=0o755)
    with (root / ".publish.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        try:
            previous = read_latest(root)
        except FileNotFoundError:
            previous = None
        if previous is not None and previous.build >= release.build and previous != release:
            parser.error("build must increase for each new Android release")
        stage(root, args.apk, release)
    print(f"Published {release.filename} (build {release.build}, sha256 {release.sha256})")


if __name__ == "__main__":
    main()
