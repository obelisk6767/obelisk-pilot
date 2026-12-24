"""Regression checks for untrusted input and private files in local workspaces."""

import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from zipfile import ZipFile

from tools import build


class PackageTests(unittest.TestCase):
    @patch("builtins.print")
    def test_store_archives(self, _print):
        files = build.mod_files()
        manifest = files["Pilot/lovely.toml"]
        with tempfile.TemporaryDirectory() as temp:
            output = Path(temp)
            with patch.object(sys, "argv", ["build.py", "stores", "--output", temp]):
                with patch.object(
                    build, "download", side_effect=AssertionError("Expected offline build")
                ):
                    build.main()
            nexus = output / build.NEXUS_ZIP
            thunderstore = output / build.THUNDERSTORE_ZIP
            self.assertEqual(
                (output / "SHA256SUMS").read_text().splitlines(),
                [f"{build.digest(p.read_bytes())}  {p.name}" for p in (nexus, thunderstore)],
            )
            with ZipFile(nexus) as package:
                self.assertTrue(package.getinfo("Pilot/lovely/").is_dir())
                runtime = {p.filename: package.read(p) for p in package.infolist() if not p.is_dir()}
                self.assertNotIn("Pilot/lovely.toml", runtime)
                runtime["Pilot/lovely.toml"] = runtime.pop("Pilot/lovely/obelisk-pilot.toml")
                self.assertEqual(runtime, files)
            with ZipFile(thunderstore) as package:
                runtime = {name: package.read(name) for name in package.namelist()}
                info = json.loads(runtime.pop("manifest.json"))
                self.assertEqual(info["name"], "Obelisk_Pilot")
                self.assertEqual(info["version_number"], build.release_version(manifest))
                self.assertEqual(info["dependencies"], [f"Thunderstore-lovely-{build.LOVELY_VERSION}"])
                self.assertIn("website_url", info)
                self.assertTrue(0 < len(info["description"]) <= 250)
                self.assertTrue(runtime.pop("README.md").decode("utf-8").startswith("# Obelisk Pilot"))
                icon = runtime.pop("icon.png")
                self.assertEqual(icon[:8], b"\x89PNG\r\n\x1a\n")
                self.assertEqual(icon[16:24], b"\x00\x00\x01\x00" * 2)
                self.assertEqual({f"Pilot/{k}": v for k, v in runtime.items()}, files)

    def test_release_version(self):
        manifest = b'[manifest]\nversion = "2.10.3"\n[[patches]]\nversion = "9.9.9"\n'
        for ref in ("", "refs/heads/main", "refs/pull/5/merge", "refs/tags/v2.10.3"):
            self.assertEqual(build.release_version(manifest, ref), "2.10.3")
        for ref in ("refs/tags/v2.10.2", "refs/tags/v2.10.3-rc1", "refs/tags/vlatest"):
            with self.assertRaisesRegex(SystemExit, "Expected v2.10.3"):
                build.release_version(manifest, ref)
        for bad in (b"", b'[manifest]\nversion = "2.10"', b'[other]\nversion = "1.2.3"'):
            with self.assertRaisesRegex(SystemExit, "MAJOR.MINOR.PATCH"):
                build.release_version(bad)

    @patch("builtins.print")
    def test_sequential_builds(self, _print):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            output = root / "packages"
            manifest = output / "SHA256SUMS"
            mod, exe = root / build.MOD_ZIP, root / build.WINDOWS_EXE
            mod.write_bytes(b"first")
            exe.write_bytes(b"installer")
            build.publish(output, [mod])
            (output / "private.log").write_bytes(b"local only")
            build.publish(output, [exe])
            mod.write_bytes(b"second")
            build.publish(output, [mod])
            self.assertEqual(
                manifest.read_text().splitlines(),
                [f"{build.digest(p.read_bytes())}  {p.name}" for p in (mod, exe)],
            )
            previous = manifest.read_bytes()
            (output / exe.name).write_bytes(b"modified")
            mod.write_bytes(b"third")
            with self.assertRaisesRegex(SystemExit, "Unverified package"):
                build.publish(output, [mod])
            self.assertEqual(manifest.read_bytes(), previous)
            self.assertEqual((output / mod.name).read_bytes(), b"second")
            (output / exe.name).unlink()
            build.publish(output, [mod])
            self.assertEqual(manifest.read_text(), f"{build.digest(b'third')}  {mod.name}\n")

    def test_release_model(self):
        files = build.mod_files()
        models = [name for name in files if name.endswith(".bin")]
        self.assertEqual(models, ["Pilot/weights/obelisk-1.0.bin"])
        self.assertTrue(files[models[0]].startswith(b"PILOT1 320000 "))

    def test_bad_cache_fails_offline(self):
        with tempfile.TemporaryDirectory() as temp, patch.object(build, "CACHE", Path(temp)):
            name = next(iter(build.ARCHIVES))
            (build.CACHE / name).write_bytes(b"not a loader")
            with patch.object(build.subprocess, "run") as run:
                with self.assertRaisesRegex(SystemExit, "SHA-256 mismatch"):
                    build.download(name)
                run.assert_not_called()

    def test_ship_only_runtime_and_pinned_weights(self):
        with tempfile.TemporaryDirectory() as temp, patch.object(build, "ROOT", Path(temp)):
            root = Path(temp)
            pilot = root / "Pilot"
            (pilot / "weights").mkdir(parents=True)
            (pilot / "recovery").mkdir()
            (pilot / "recovery/save.txt").write_bytes(b"private")
            (pilot / "weights/extra.bin").write_bytes(b"private")
            (pilot / "pilot-settings.txt").write_bytes(b"private")
            expected = set()
            for name in build.RUNTIME_FILES:
                path = pilot / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(b"required")
                expected.add(f"Pilot/{name}")
            for folder in ("", "game", "models", "ui"):
                (pilot / folder / "local-debug.lua").write_bytes(b"private")
            model = pilot / "weights/test.bin"
            with patch.object(build, "WEIGHTS", {"test": build.digest(b"model")}):
                with self.assertRaisesRegex(SystemExit, "Missing required file"):
                    build.mod_files()
                model.write_bytes(b"corrupt")
                with self.assertRaisesRegex(SystemExit, "SHA-256 mismatch"):
                    build.mod_files()
                model.write_bytes(b"model")
                files = build.mod_files()
            expected.add("Pilot/weights/test.bin")
            self.assertEqual(set(files), expected)
            first, second = root / "one.zip", root / "two.zip"
            build.archive(first, files)
            build.archive(second, dict(reversed(list(files.items()))))
            self.assertEqual(first.read_bytes(), second.read_bytes())
            with ZipFile(first) as archive:
                self.assertEqual(set(archive.namelist()), expected)
                self.assertEqual(archive.read("Pilot/weights/test.bin"), b"model")

    def test_missing_runtime_fails_before_packaging(self):
        with tempfile.TemporaryDirectory() as temp, patch.object(build, "ROOT", Path(temp)):
            pilot = Path(temp) / "Pilot"
            pilot.mkdir()
            (pilot / "bootstrap.lua").write_bytes(b"entry")
            (pilot / "local-debug.lua").write_bytes(b"private")
            with self.assertRaisesRegex(SystemExit, r"Missing required file: .*controller\.lua"):
                build.mod_files()
