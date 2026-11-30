#!/usr/bin/env bash
# Start the IDE.  Uses ./.venv if you set one up, otherwise whatever python3
# is on PATH (inside `nix develop` that is the Nix one with PySide6).
here="$(cd "$(dirname "$0")" && pwd)"
py=python3
[ -x "$here/.venv/bin/python" ] && py="$here/.venv/bin/python"
cd "$here/ide" && exec "$py" -m fpga_ide "$@"
