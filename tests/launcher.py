"""Exercise the signed macOS launcher with an isolated home and a stub Steam app."""

import os
import plistlib
import subprocess
import sys
import tempfile
from pathlib import Path


def check_launcher(binary, version, home):
    info = plistlib.loads((binary.parents[1] / "Info.plist").read_bytes())
    assert info["CFBundleShortVersionString"] == info["CFBundleVersion"] == version
    game = home / "Balatro.app"
    stub = game / "Contents/MacOS/love"
    stub.parent.mkdir(parents=True)
    stub.write_text(
        """#!/bin/sh
set -eu
test -f "$LOVELY_MOD_DIR/Pilot/lovely.toml"
test -f "$LOVELY_MOD_DIR/Pilot/bootstrap.lua"
test -s "$LOVELY_MOD_DIR/Pilot/weights/obelisk-1.0.bin"
printf '%s' "$LOVELY_MOD_DIR" > mods.txt
if test "$STUB_EXIT" = 15; then
    kill -TERM "$$"
fi
if test -f input.log; then
    mkdir -p "$LOVELY_MOD_DIR/lovely/log"
    cp input.log "$LOVELY_MOD_DIR/lovely/log/test.log"
fi
exit "$STUB_EXIT"
"""
    )
    stub.chmod(0o700)
    report = home / "Library/Logs/Obelisk Pilot/last-failure.log"
    marker = home / "mods.txt"

    def run(status, flag="--no-dialog"):
        env = dict(
            os.environ,
            HOME=str(home),
            CFFIXED_USER_HOME=str(home),
            BALATRO_APP=str(game),
            STUB_EXIT=str(status),
        )
        result = subprocess.run([binary, flag], env=env, capture_output=True, text=True, timeout=15)
        assert result.returncode == status, result.stderr
        if flag == "--check":
            assert not marker.exists()
        else:
            assert not Path(marker.read_text()).exists(), "Temporary mods were not removed"
            marker.unlink()
        return result.stderr

    run(0, "--check")
    run(0)
    assert not report.exists()
    assert "exit code 5" in run(5)
    assert b"exit code 5" in report.read_bytes()
    assert "signal 15" in run(15)
    assert b"signal 15" in report.read_bytes()
    (home / "input.log").write_bytes(b"start" + b"x" * 100000 + b"last line")
    message = run(7)
    assert "exit code 7" in message and report.name in message
    data = report.read_bytes()
    assert len(data) <= 65536 and b"exit code 7" in data and data.endswith(b"last line")
    assert b"start" not in data and list(report.parent.iterdir()) == [report]
    run(0)
    assert report.read_bytes() == data


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="Pilot test ") as temp:
        check_launcher(Path(sys.argv[1]), sys.argv[2], Path(temp).resolve())
    print("macOS launcher passed version, path, cleanup and diagnostic checks.")
