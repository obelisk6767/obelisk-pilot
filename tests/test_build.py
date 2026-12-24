"""Regression checks for untrusted input and private files in local workspaces."""

import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from zipfile import ZipFile

from tools import build


class PackageTests(unittest.TestCase):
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
