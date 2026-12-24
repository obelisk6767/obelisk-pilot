"""Run each regression test in a fresh LuaJIT state."""

import ctypes
import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def run_shared(library, tests):
    """The macOS Steam build of Balatro already includes a LuaJIT framework."""
    lib = ctypes.CDLL(str(library))
    ptr = ctypes.c_void_p
    lib.luaL_newstate.restype = ptr
    lib.luaL_openlibs.argtypes = [ptr]
    lib.luaL_loadfile.argtypes = [ptr, ctypes.c_char_p]
    lib.lua_pcall.argtypes = [ptr, ctypes.c_int, ctypes.c_int, ctypes.c_int]
    lib.lua_tolstring.argtypes = [ptr, ctypes.c_int, ptr]
    lib.lua_tolstring.restype = ctypes.c_char_p
    lib.lua_close.argtypes = [ptr]
    for path in tests:
        state = lib.luaL_newstate()
        if not state:
            raise MemoryError("LuaJIT initialization failed")
        try:
            lib.luaL_openlibs(state)
            if lib.luaL_loadfile(state, os.fsencode(path)) or lib.lua_pcall(state, 0, 0, 0):
                raise SystemExit(lib.lua_tolstring(state, -1, None).decode())
        finally:
            lib.lua_close(state)


def main():
    os.chdir(ROOT)
    subprocess.run([sys.executable, "-m", "unittest", "discover", "-s", "tests"], check=True)
    tests = sorted(Path("tests").glob("*.lua"))
    if not tests:
        raise SystemExit("No tests found")
    jit = shutil.which("luajit")
    if jit and not os.environ.get("LUA_LIB"):
        for test in tests:
            subprocess.run([jit, test], check=True)
    else:
        game = Path.home() / "Library/Application Support/Steam/steamapps/common/Balatro/Balatro.app"
        app = Path(os.environ.get("BALATRO_APP", game))
        library = Path(
            os.environ.get("LUA_LIB", app / "Contents/Frameworks/Lua.framework/Versions/A/Lua")
        )
        if not library.is_file():
            raise SystemExit("Install LuaJIT or point LUA_LIB at its shared library.")
        run_shared(library, tests)
    print(f"Passed {len(tests)} Lua suites.")


if __name__ == "__main__":
    main()
