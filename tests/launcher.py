"""Test the macOS launcher in isolation and load Lovely in a native LuaJIT host."""

import os
import platform
import plistlib
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path


def build_game(home, lua=None):
    # A system shell may drop DYLD_INSERT_LIBRARIES before the script runs.
    game = home / "Balatro.app"
    stub = game / "Contents/MacOS/love"
    stub.parent.mkdir(parents=True)
    args = ["clang", "-arch", platform.machine(), "-Wall", "-Wextra", "-Werror"]
    if lua:
        # Match the framework name and load command in the Steam executable.
        name = "Lua.framework/Versions/A/Lua"
        framework = game / "Contents/Frameworks" / name
        framework.parent.mkdir(parents=True)
        shutil.copyfile(lua, framework)
        subprocess.run(["install_name_tool", "-id", f"@rpath/{name}", framework], check=True)
        subprocess.run(["codesign", "-f", "-s", "-", "--timestamp=none", framework], check=True)
        args += ["-Wl,-rpath,@executable_path/../Frameworks", framework]
    subprocess.run([*args, Path(__file__).with_name("launcher_stub.c"), "-o", stub], check=True)
    return game


def launch(binary, game, status=0, flag="--no-dialog"):
    env = dict(
        os.environ,
        HOME=str(game.parent),
        CFFIXED_USER_HOME=str(game.parent),
        BALATRO_APP=str(game),
        STUB_EXIT=str(status),
    )
    result = subprocess.run([binary, flag], env=env, capture_output=True, encoding="utf-8", timeout=15)
    assert result.returncode == status, result.stdout + result.stderr
    marker = game.parent / "mods.txt"
    if flag == "--check":
        assert not marker.exists()
    else:
        assert not Path(marker.read_text()).exists(), "Temporary mods were not removed"
        marker.unlink()
    return result


def check_launcher(binary, version, home):
    info = plistlib.loads((binary.parents[1] / "Info.plist").read_bytes())
    assert info["CFBundleShortVersionString"] == info["CFBundleVersion"] == version
    game = build_game(home)
    launch(binary, game, flag="--check")

    # Exercise exit codes and synthetic logs without loading Lovely into a host
    # that lacks Lua. Only the private copy gets the inert test library.
    app = Path(shutil.copytree(binary.parents[2], home / "Launcher Test.app"))
    loader = app / "Contents/Frameworks/liblovely.dylib"
    subprocess.run(
        ["clang", "-arch", platform.machine(), "-dynamiclib", "-x", "c", "/dev/null", "-o", loader],
        check=True,
    )
    for target in (loader, app):
        subprocess.run(["codesign", "-f", "-s", "-", "--timestamp=none", target], check=True)
    binary = app / "Contents/MacOS/Pilot"
    report = home / "Library/Logs/Obelisk Pilot/last-failure.log"
    launch(binary, game)
    assert not report.exists()
    assert "exit code 5" in launch(binary, game, 5).stderr
    assert b"exit code 5" in report.read_bytes()
    assert "signal 15" in launch(binary, game, 15).stderr
    assert b"signal 15" in report.read_bytes()
    (home / "input.log").write_bytes(b"start" + b"x" * 100000 + b"last line")
    message = launch(binary, game, 7).stderr
    assert "exit code 7" in message and report.name in message
    data = report.read_bytes()
    assert len(data) <= 65536 and b"exit code 7" in data and data.endswith(b"last line")
    assert b"start" not in data and list(report.parent.iterdir()) == [report]
    launch(binary, game)
    assert report.read_bytes() == data


if __name__ == "__main__":
    launcher = Path(sys.argv[1]).resolve()
    with tempfile.TemporaryDirectory(prefix="Pilot test ") as temp:
        check_launcher(launcher, sys.argv[2], Path(temp).resolve())
    print("macOS launcher passed version, path, cleanup and diagnostic checks.")
    if lua := os.environ.get("PILOT_TEST_LUA"):
        with tempfile.TemporaryDirectory(prefix="Lovely test ") as temp:
            game = build_game(Path(temp).resolve(), lua)
            result = launch(launcher, game)
            assert "Initialization complete" in result.stdout, result.stdout + result.stderr
        print("The packaged launcher initialized Lovely with LuaJIT.")
