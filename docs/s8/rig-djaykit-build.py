"""Build-only helpers for the DJ Rig djaykit OSC executable."""

from hashlib import sha256
from importlib.metadata import distribution
from pathlib import Path
from shutil import copyfile
import sys

COMMIT = "77d517c9ae77aa5e6d38f9ff0fcd494532b7b8fb"
# SHA-256 of sorted (POSIX path, NUL, binary SHA-256 of contents) records from
# the trusted export of prime-optimal/djaykit at COMMIT. Local venv/caches aren't input.
SNAPSHOT = "8750e083a5805a248fe89acf8f1a09c528b000f91f11d0104dbdc20dd26befaf"


def stage(source, destination):
    package = source / "djaykit"
    if not package.is_dir() or package.is_symlink():
        raise SystemExit(f"DJAYKIT_SOURCE is not a djaykit source snapshot: {source}")

    inputs = [source / "pyproject.toml", source / "uv.lock"]
    for path in package.rglob("*"):
        if "__pycache__" in path.relative_to(package).parts:
            continue
        if path.is_symlink() or not (path.is_file() or path.is_dir()):
            raise SystemExit(f"unexpected djaykit source entry: {path}")
        if path.is_file():
            inputs.append(path)

    digest = sha256()
    for path in sorted(inputs):
        if not path.is_file() or path.is_symlink():
            raise SystemExit(f"missing or non-regular djaykit source entry: {path}")
        name = path.relative_to(source)
        data = path.read_bytes()
        digest.update(name.as_posix().encode() + b"\0" + sha256(data).digest())
        if path.is_relative_to(package):
            staged = destination / name
            staged.parent.mkdir(parents=True, exist_ok=True)
            staged.write_bytes(data)

    if digest.hexdigest() != SNAPSHOT:
        raise SystemExit(f"DJAYKIT_SOURCE does not match the pinned djaykit snapshot ({COMMIT})")


def notices(destination):
    # Include the bootloader exception and wheel notices, including for build packages
    # whose code a PyInstaller hook may collect into the frozen executable.
    for name in (
        "altgraph", "macholib", "packaging", "pyinstaller", "pyinstaller-hooks-contrib",
        "setuptools", "websockets",
    ):
        package = distribution(name)
        files = [
            f for f in package.files or ()
            if f.name.lower().startswith(("license", "copying", "notice"))
        ]
        if not files:
            raise SystemExit(f"wheel lacks license notices: {name}")
        for file in files:
            target = destination / f"{name}-{package.version}" / file
            target.parent.mkdir(parents=True, exist_ok=True)
            copyfile(file.locate(), target)
    (destination / "DjayKitSource.txt").write_text(
        f"DjayKit OSC producer\nSource: prime-optimal/djaykit @ {COMMIT}\n",
        encoding="utf-8",
    )


if __name__ == "__main__":
    action, *arguments = sys.argv[1:]
    {"stage": stage, "notices": notices}[action](*map(Path, arguments))
