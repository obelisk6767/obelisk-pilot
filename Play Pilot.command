#!/bin/bash
# Build and run the working tree with the same launcher as the macOS installer.
set -euo pipefail
cd "$(dirname "$0")"
exec python3 tools/build.py run "$@"
