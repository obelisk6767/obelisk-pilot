"""Regression checks for untrusted input and private files in local workspaces."""

import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from zipfile import ZipFile

from tools import build


class PackageTests(unittest.TestCase):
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
            (pilot / "lovely.toml").write_bytes(b"manifest")
            (pilot / "bootstrap.lua").write_bytes(b"entry")
            model = pilot / "weights/test.bin"
            with patch.object(build, "WEIGHTS", {"test": build.digest(b"model")}):
                with self.assertRaisesRegex(SystemExit, "Missing required file"):
                    build.mod_files()
                model.write_bytes(b"corrupt")
                with self.assertRaisesRegex(SystemExit, "SHA-256 mismatch"):
                    build.mod_files()
                model.write_bytes(b"model")
                files = build.mod_files()
            expected = {"Pilot/bootstrap.lua", "Pilot/lovely.toml", "Pilot/weights/test.bin"}
            self.assertEqual(set(files), expected)
            first, second = root / "one.zip", root / "two.zip"
            build.archive(first, files)
            build.archive(second, dict(reversed(list(files.items()))))
            self.assertEqual(first.read_bytes(), second.read_bytes())
            with ZipFile(first) as archive:
                self.assertEqual(set(archive.namelist()), expected)
                self.assertEqual(archive.read("Pilot/weights/test.bin"), b"model")
