"""Build Obelisk Pilot installers and mod archives from one verified runtime."""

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

ROOT = Path(__file__).resolve().parents[1]
INSTALLERS = ROOT / "installers"
CACHE = ROOT / ".build/cache"
APP = "Obelisk Pilot"
MOD_ZIP = "Obelisk-Pilot-Mod.zip"
NEXUS_ZIP = "Obelisk-Pilot-Nexus.zip"
THUNDERSTORE_ZIP = "Obelisk-Pilot-Thunderstore.zip"
WINDOWS_EXE = "Obelisk-Pilot-Windows-x64.exe"
MACOS_DMG = "Obelisk-Pilot-macOS.dmg"
LOVELY_VERSION = "0.10.0"
LOVELY = f"https://github.com/ethangreen-dev/lovely-injector/releases/download/v{LOVELY_VERSION}"
ARCHIVES = {
    "lovely-aarch64-apple-darwin.tar.gz": "77aeab72adb4e89a5ff6f4df17c4035236d047f46f7513092b042b1558302436",
    "lovely-x86_64-apple-darwin.tar.gz": "0c9e08cac8837b500290a4106221da364ce3610bc0d4a927ba02d6c48e84cf5a",
    "lovely-x86_64-pc-windows-msvc.zip": "7f481f984ab8ee633c90ce18220c88a2da8f93ca86b6c3e3ff70a725c05807ab",
}
WEIGHTS = {
    "obelisk-1.0": "534ca7d32d9002cea51dc75c6c016234d0ef3b5abf05a2d0d910ac87e921366e",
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


def release_version(manifest, ref=""):
    """Use the version shipped in every copy of the mod, including source checkouts."""
    # Read one field in the project's canonical format without a TOML dependency on Python 3.9.
    header = manifest.decode("utf-8").partition("[manifest]")[2].partition("[")[0]
    versions = re.findall(r'(?m)^\s*version\s*=\s*"([0-9]+\.[0-9]+\.[0-9]+)"\s*(?:#.*)?$', header)
    if len(versions) != 1:
        raise SystemExit('Expected version = "MAJOR.MINOR.PATCH" in Pilot/lovely.toml [manifest].')
    version = versions[0]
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
        files[f"Pilot/{name}"] = verified(path, expected) if expected is not None else path.read_bytes()
    return files


def archive(path, files):
    """Use stable order, permissions and timestamps on every build host."""
    with ZipFile(path, "w") as out:
        for name, data in sorted(files.items()):
            entry = ZipInfo(name)
            entry.create_system = 3
            entry.external_attr = (0o40755 << 16 | 0x10) if entry.is_dir() else 0o100644 << 16
            out.writestr(entry, data, compress_type=ZIP_DEFLATED, compresslevel=6)
    with ZipFile(path) as result:
        if sorted(result.namelist()) != sorted(files) or any(
            result.read(name) != data for name, data in files.items()
        ):
            raise SystemExit(f"Archive validation failed: {path}")


def nexus_files(files):
    """Expose a folder recognized by Vortex and keep a single Lovely manifest."""
    package = files.copy()
    package["Pilot/lovely/"] = b""
    package["Pilot/lovely/obelisk-pilot.toml"] = package.pop("Pilot/lovely.toml")
    return package


def thunderstore_files(files, version):
    """r2modman creates the team-package directory itself."""
    resources = INSTALLERS / "thunderstore"
    icon = (resources / "icon.png").read_bytes()
    if not icon.startswith(b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR" + struct.pack(">II", 256, 256)):
        raise SystemExit("Thunderstore requires a 256 x 256 PNG icon.")
    manifest = {
        "name": APP.replace(" ", "_"),
        "version_number": version,
        "website_url": "",
        "description": (
            "An offline AI assistant for Balatro. Preview a move, play it with one key, "
            "or let Obelisk 1.0 play the run on your CPU."
        ),
        "dependencies": [f"Thunderstore-lovely-{LOVELY_VERSION}"],
    }
    return {
        **{name.removeprefix("Pilot/"): data for name, data in files.items()},
        "icon.png": icon,
        "manifest.json": (json.dumps(manifest, indent=2) + "\n").encode("utf-8"),
        "README.md": (resources / "README.md").read_bytes(),
    }


def windows(files, work, version):
    go = shutil.which("go")
    if not go:
        raise SystemExit("Install Go 1.23 or newer to build the Windows installer.")
    goroot = Path(subprocess.check_output([go, "env", "GOROOT"], text=True).strip())
    with ZipFile(download("lovely-x86_64-pc-windows-msvc.zip")) as loader:
        dll = loader.read("winmm.dll")

    source = work / "windows"
    shutil.copytree(INSTALLERS / "windows", source)
    payload = source / "payload.zip"
    archive(
        payload,
        {
            **files,
            "winmm.dll": dll,
            "Pilot/LICENSE-Lovely.md": (INSTALLERS / "LICENSE-Lovely.md").read_bytes(),
            "Pilot/LICENSE-Go.txt": (goroot / "LICENSE").read_bytes(),
        },
    )
    env = dict(
        os.environ, GOTOOLCHAIN="local", GOPROXY="off", CGO_ENABLED="0", PILOT_TEST_PACKAGE=str(payload)
    )

    def run(*args):
        subprocess.run([go, *args], cwd=source, env=env, check=True)

    # Exercise upgrades and rollback using the exact payload before embedding it.
    run("test", "-count=1", "./...")
    env.update(GOOS="windows", GOARCH="amd64", GOAMD64="v1")
    run("vet", "./...")
    blob = payload.read_bytes()
    exe = work / WINDOWS_EXE
    title = f"{APP} {version}"
    flags = f"-s -w -H=windowsgui -X main.digest={digest(blob)} -X 'main.setupTitle={title}'"
    run("build", "-buildvcs=false", "-trimpath", "-ldflags", flags, "-o", exe, ".")
    binary = exe.read_bytes()
    pe = struct.unpack_from("<I", binary, 60)[0]
    if (
        binary[:2] != b"MZ"
        or binary[pe : pe + 6] != b"PE\0\0\x64\x86"
        or struct.unpack_from("<H", binary, pe + 24 + 68)[0] != 2
        or blob not in binary
        or digest(blob).encode("ascii") not in binary
        or title.encode("ascii") not in binary
    ):
        raise SystemExit("Windows executable or embedded payload verification failed.")
    return exe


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
        target = resources / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
    shutil.copyfile(INSTALLERS / "LICENSE-Lovely.md", resources / "LICENSE-Lovely.md")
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
            INSTALLERS / "macos/main.m",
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
    for name in (MOD_ZIP, NEXUS_ZIP, THUNDERSTORE_ZIP, WINDOWS_EXE, MACOS_DMG, "obelisk-pilot.bundle"):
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
        choices=["all", "windows", "macos", "mod", "stores", "nexus", "thunderstore", "run"],
        nargs="?",
        default={"darwin": "macos", "win32": "windows"}.get(sys.platform, "mod"),
        help="Defaults to the native installer on macOS or Windows and the portable ZIP elsewhere.",
    )
    parser.add_argument("--output", type=Path, default=ROOT / "dist")
    parser.add_argument(
        "--check", action="store_true", help="Validate the run target without launching Balatro"
    )
    args = parser.parse_args()
    if args.check and args.target != "run":
        parser.error("--check applies to the run target")
    if args.target in ("macos", "all", "run") and sys.platform != "darwin":
        parser.error("macOS packaging needs a Mac. Use 'windows', 'mod' or 'stores' on other hosts.")

    files = mod_files()
    version = release_version(files["Pilot/lovely.toml"], os.environ.get("GITHUB_REF", ""))
    print(f"Building {APP} {version}")
    with tempfile.TemporaryDirectory(prefix="obelisk-") as scratch:
        work = Path(scratch).resolve()
        if args.target == "run":
            binary = mac_app(files, work, version) / "Contents/MacOS/Pilot"
            subprocess.run([binary, *(["--check"] if args.check else [])], check=True)
            return

        outputs = []

        def package(name, contents):
            path = work / name
            archive(path, contents)
            outputs.append(path)

        if args.target in ("mod", "all"):
            package(MOD_ZIP, files)
        if args.target in ("nexus", "stores", "all"):
            package(NEXUS_ZIP, nexus_files(files))
        if args.target in ("thunderstore", "stores", "all"):
            package(THUNDERSTORE_ZIP, thunderstore_files(files, version))
        if args.target in ("all", "windows"):
            outputs.append(windows(files, work, version))
        if args.target in ("all", "macos"):
            outputs.append(macos(files, work, version))

        publish(args.output, outputs)


if __name__ == "__main__":
    main()
