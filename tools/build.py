"""Build the Obelisk Pilot r2modman ZIP and macOS disk image."""

import argparse
import hashlib
import json
import os
import plistlib
import re
import shutil
import struct
import subprocess
import sys
import tarfile
import tempfile
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

try:
    import tomllib
except ImportError:  # Python 3.9 and 3.10
    tomllib = None

ROOT = Path(__file__).resolve().parents[1]
PACKAGING = ROOT / "packaging"
CACHE = ROOT / ".build/cache"
APP = "Obelisk Pilot"
R2MODMAN_ZIP = "Obelisk-Pilot-r2modman.zip"
MACOS_DMG = "Obelisk-Pilot-macOS.dmg"
LOVELY_VERSION = "0.10.0"
LOVELY = f"https://github.com/ethangreen-dev/lovely-injector/releases/download/v{LOVELY_VERSION}"
ARCHIVES = {
    "lovely-aarch64-apple-darwin.tar.gz": "77aeab72adb4e89a5ff6f4df17c4035236d047f46f7513092b042b1558302436",
    "lovely-x86_64-apple-darwin.tar.gz": "0c9e08cac8837b500290a4106221da364ce3610bc0d4a927ba02d6c48e84cf5a",
}
WEIGHTS = {
    "obelisk-1.1": "32bbeec026331fee8e58eb59802ed8440b8541da02951ec58cc65ee1ce3802c2",
}
RUNTIME_FILES = (
    "bootstrap.lua",
    "controller.lua",
    "game/actions.lua",
    "game/execute.lua",
    "game/history.lua",
    "game/records.lua",
    "game/restart.lua",
    "game/stats.lua",
    "hud.lua",
    "lovely.toml",
    "models/balatronet.lua",
    "models/catalog.lua",
    "models/cest.lua",
    "models/hand.lua",
    "models/profiles.lua",
    "settings.lua",
    "ui/geometry.lua",
    "ui/marks.lua",
    "ui/paint.lua",
    "ui/panels.lua",
    "worker.lua",
)


def _legacy_version(text):
    """Accept only the project's simple, first-table manifest on older Python."""
    lines = (line.partition("#")[0].strip() for line in text.splitlines())
    fields = filter(None, lines)
    if next(fields, None) != "[manifest]":
        return None
    version = None
    for line in fields:
        if line.startswith("["):
            break
        if re.fullmatch(r"(?:priority\s*=\s*-?[0-9]+|dump_lua\s*=\s*(?:true|false))", line):
            continue
        match = re.fullmatch(r"""version\s*=\s*(["'])([0-9.]+)\1""", line)
        if not match or version is not None:
            return None
        version = match[2]
    return version


def release_version(manifest, ref=""):
    """Use the version shipped in every copy of the mod, including source checkouts."""
    text = manifest.decode("utf-8")
    if tomllib is None:
        version = _legacy_version(text)
    else:
        try:
            table = tomllib.loads(text).get("manifest")
        except tomllib.TOMLDecodeError as exc:
            raise SystemExit(f"Invalid Pilot/lovely.toml: {exc}") from exc
        version = table.get("version") if isinstance(table, dict) else None
    number = r"(?:0|[1-9][0-9]*)"
    if not isinstance(version, str) or not re.fullmatch(rf"{number}\.{number}\.{number}", version):
        raise SystemExit(
            'Expected version = "MAJOR.MINOR.PATCH" in the [manifest] table of Pilot/lovely.toml.'
        )
    if ref.startswith("refs/tags/") and ref != f"refs/tags/v{version}":
        tag = ref.removeprefix("refs/tags/")
        raise SystemExit(f"Release tag {tag} does not match Pilot/lovely.toml. Expected v{version}.")
    return version


def digest(data):
    return hashlib.sha256(data).hexdigest()


def verified(path, expected):
    if not path.is_file():
        raise SystemExit(f"Missing required file: {path}")
    data = path.read_bytes()
    if digest(data) != expected:
        raise SystemExit(f"SHA-256 mismatch: {path}")
    return data


def download(name):
    """Cache only verified loader archives. Never extract a whole third-party tree."""
    path = CACHE / name
    if not path.exists():
        CACHE.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=CACHE) as scratch:
            part = Path(scratch) / name
            subprocess.run(
                [
                    "curl",
                    "--proto",
                    "=https",
                    "--fail",
                    "--silent",
                    "--show-error",
                    "--location",
                    "--retry",
                    "3",
                    "--max-time",
                    "120",
                    "--output",
                    part,
                    f"{LOVELY}/{name}",
                ],
                check=True,
            )
            verified(part, ARCHIVES[name])
            part.replace(path)
    else:
        verified(path, ARCHIVES[name])
    return path


def mod_files():
    """Allow only the runtime and pinned weights, even from a developer checkout."""
    source = ROOT.resolve() / "Pilot"
    inventory = dict.fromkeys(RUNTIME_FILES)
    inventory.update({f"weights/{name}.bin": value for name, value in WEIGHTS.items()})
    files = {}
    for name, expected in inventory.items():
        path = source / name
        if path.resolve() != path:
            raise SystemExit(f"Unexpected mod source path: {path}")
        if not path.is_file():
            raise SystemExit(f"Missing required file: {path}")
        files[name] = verified(path, expected) if expected is not None else path.read_bytes()
    return files


def archive(path, files):
    """Use stable order, permissions and timestamps on every build host."""
    with ZipFile(path, "w") as out:
        for name, data in sorted(files.items()):
            entry = ZipInfo(name)
            entry.create_system = 3
            entry.external_attr = 0o100644 << 16
            out.writestr(entry, data, compress_type=ZIP_DEFLATED, compresslevel=6)
    with ZipFile(path) as result:
        if sorted(result.namelist()) != sorted(files) or any(
            result.read(name) != data for name, data in files.items()
        ):
            raise SystemExit(f"Archive validation failed: {path}")


def r2modman(files, work, version):
    """r2modman creates the team-package directory itself."""
    resources = PACKAGING / "r2modman"
    icon = (resources / "icon.png").read_bytes()
    if not icon.startswith(b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR" + struct.pack(">II", 256, 256)):
        raise SystemExit("Thunderstore requires a 256 x 256 PNG icon.")
    manifest = {
        "name": APP.replace(" ", "_"),
        "version_number": version,
        "website_url": "https://github.com/obelisk6767/obelisk-pilot",
        "description": (
            "An offline AI assistant for Balatro. Preview a move, play it with one key, "
            "or let Obelisk 1.1 play the run on your CPU."
        ),
        "dependencies": [f"Thunderstore-lovely-{LOVELY_VERSION}"],
    }
    package = {
        **files,
        "icon.png": icon,
        "manifest.json": (json.dumps(manifest, indent=2) + "\n").encode("utf-8"),
        "README.md": (resources / "README.md").read_bytes(),
    }
    path = work / R2MODMAN_ZIP
    archive(path, package)
    return path


def mac_icon(work, destination):
    iconset = work / "Pilot.iconset"
    iconset.mkdir()
    for size in (16, 32, 128, 256, 512):
        for suffix, scale in (("", 1), ("@2x", 2)):
            image = iconset / f"icon_{size}x{size}{suffix}.png"
            subprocess.run(
                ["sips", "-Z", str(size * scale), ROOT / "docs/icon.png", "--out", image],
                check=True,
                stdout=subprocess.DEVNULL,
            )
    subprocess.run(["iconutil", "-c", "icns", iconset, "-o", destination], check=True)


def mac_app(files, work, version):
    app = work / "image" / f"{APP}.app"
    contents = app / "Contents"
    resources = contents / "Resources"
    binary = contents / "MacOS/Pilot"
    loader = contents / "Frameworks/liblovely.dylib"
    for directory in (binary.parent, loader.parent, resources):
        directory.mkdir(parents=True)
    for name, data in files.items():
        target = resources / "Pilot" / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
    shutil.copyfile(PACKAGING / "macos/LICENSE-Lovely.md", resources / "LICENSE-Lovely.md")
    mac_icon(work, resources / "Pilot.icns")
    (contents / "Info.plist").write_bytes(
        plistlib.dumps(
            {
                "CFBundleExecutable": binary.name,
                "CFBundleIdentifier": "io.github.obelisk6767.obelisk-pilot",
                "CFBundleName": APP,
                "CFBundleIconFile": "Pilot.icns",
                "CFBundlePackageType": "APPL",
                "CFBundleShortVersionString": version,
                "CFBundleVersion": version,
                "LSMinimumSystemVersion": "11.0",
                "LSUIElement": True,
            }
        )
    )

    slices = []
    for arch in ("aarch64", "x86_64"):
        path = work / f"lovely-{arch}.dylib"
        with tarfile.open(download(f"lovely-{arch}-apple-darwin.tar.gz")) as release:
            path.write_bytes(release.extractfile("liblovely.dylib").read())
        slices.append(path)
    subprocess.run(["lipo", "-create", *slices, "-output", loader], check=True)
    subprocess.run(
        [
            "clang",
            "-arch",
            "arm64",
            "-arch",
            "x86_64",
            "-mmacosx-version-min=11.0",
            "-Wall",
            "-Wextra",
            "-Werror",
            "-O2",
            "-fobjc-arc",
            "-framework",
            "Cocoa",
            PACKAGING / "macos/main.m",
            "-o",
            binary,
        ],
        check=True,
    )
    for path in (loader, binary):
        archs = subprocess.check_output(["lipo", "-archs", path], text=True).split()
        if set(archs) != {"arm64", "x86_64"}:
            raise SystemExit(f"Expected a universal macOS binary: {path}")
    for path in (loader, app):
        subprocess.run(["codesign", "--force", "--sign", "-", "--timestamp=none", path], check=True)
    subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
    return app


def macos(files, work, version):
    app = mac_app(files, work, version)
    subprocess.run(
        [sys.executable, ROOT / "tests/launcher.py", app / "Contents/MacOS/Pilot", version], check=True
    )
    (app.parent / "Applications").symlink_to("/Applications", target_is_directory=True)
    image = work / MACOS_DMG
    subprocess.run(
        [
            "hdiutil",
            "create",
            "-quiet",
            "-volname",
            APP,
            "-srcfolder",
            app.parent,
            "-fs",
            "HFS+",
            "-format",
            "UDZO",
            image,
        ],
        check=True,
    )
    subprocess.run(["hdiutil", "verify", "-quiet", image], check=True)
    return image


def publish(output, artifacts):
    """Keep verified packages from earlier builds in the same output directory."""
    output.mkdir(parents=True, exist_ok=True)
    manifest = output / "SHA256SUMS"
    hashes = {artifact.name: digest(artifact.read_bytes()) for artifact in artifacts}
    previous = manifest.read_text(encoding="ascii").splitlines() if manifest.is_file() else []
    # Only check known local names. Never follow a path supplied by a manifest.
    for name in (R2MODMAN_ZIP, MACOS_DMG):
        path = output / name
        if name in hashes or not path.is_file():
            continue
        if path.is_symlink():
            raise SystemExit(f"Unexpected symlink in build output: {path}")
        checksum = digest(path.read_bytes())
        if f"{checksum}  {name}" not in previous:
            raise SystemExit(f"Unverified package: {path}. Rebuild it or use an empty --output folder.")
        hashes[name] = checksum

    lines = "".join(f"{hashes[name]}  {name}\n" for name in sorted(hashes))
    with tempfile.TemporaryDirectory(dir=output) as scratch:
        stage = Path(scratch)
        for artifact in artifacts:
            target = stage / artifact.name
            shutil.copyfile(artifact, target)
            verified(target, hashes[artifact.name])
        checksums = stage / manifest.name
        checksums.write_bytes(lines.encode("ascii"))
        for artifact in artifacts:
            (stage / artifact.name).replace(output / artifact.name)
        checksums.replace(manifest)
    print(lines, end="")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "target",
        choices=["r2modman", "macos", "all", "run"],
        nargs="?",
        default="macos" if sys.platform == "darwin" else "r2modman",
        help="Defaults to macos on a Mac and r2modman elsewhere. Use run to play from a Mac checkout.",
    )
    parser.add_argument("--output", type=Path, default=ROOT / "dist")
    parser.add_argument(
        "--check", action="store_true", help="Validate the run target without launching Balatro"
    )
    args = parser.parse_args()
    if args.check and args.target != "run":
        parser.error("--check applies to the run target")
    if args.target != "r2modman" and sys.platform != "darwin":
        parser.error("This target requires macOS. Use 'r2modman' to build the ZIP here.")

    files = mod_files()
    version = release_version(files["lovely.toml"], os.environ.get("GITHUB_REF", ""))
    print(f"Building {APP} {version}")
    with tempfile.TemporaryDirectory(prefix="obelisk-") as scratch:
        work = Path(scratch).resolve()
        if args.target == "run":
            binary = mac_app(files, work, version) / "Contents/MacOS/Pilot"
            subprocess.run([binary, *(["--check"] if args.check else [])], check=True)
            return

        outputs = []
        if args.target in ("r2modman", "all"):
            outputs.append(r2modman(files, work, version))
        if args.target in ("macos", "all"):
            outputs.append(macos(files, work, version))
        publish(args.output, outputs)


if __name__ == "__main__":
    main()
