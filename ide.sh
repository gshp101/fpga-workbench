#!/usr/bin/env bash
# Start the IDE.  Works from Terminal, from Automator ("Run Shell Script")
# and from the FPGA Workbench.app that make-app.sh builds.
#
# Python, first match wins:
#   1. ./.venv, if you set one up (README step 4, without Nix)
#   2. python3 on PATH, if it has PySide6 (e.g. inside `nix develop`)
#   3. otherwise the repository's Nix shell is entered for you
#
# Automator and apps start with a bare PATH (/usr/bin:/bin:/usr/sbin:/sbin)
# and no shell profile, so add the places Nix and Homebrew live first.
here="$(cd "$(dirname "$0")" && pwd)"
for d in "$HOME/.nix-profile/bin" /nix/var/nix/profiles/default/bin \
         /run/current-system/sw/bin /opt/homebrew/bin /usr/local/bin; do
  case ":$PATH:" in *":$d:"*) ;; *) [ -d "$d" ] && PATH="$PATH:$d" ;; esac
done
export PATH
# Nix's daemon setup normally comes from /etc/zshrc; load it if it's there.
nixprof=/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
[ -z "$NIX_SSL_CERT_FILE" ] && [ -r "$nixprof" ] && . "$nixprof"

cd "$here/ide" || exit 1
if [ -x "$here/.venv/bin/python" ]; then
  exec "$here/.venv/bin/python" -m fpga_ide "$@"
elif python3 -c 'import PySide6' 2>/dev/null; then
  exec python3 -m fpga_ide "$@"
elif command -v nix >/dev/null; then
  exec nix develop "$here" --command python3 -m fpga_ide "$@"
else
  echo "ide.sh: no Python with PySide6 and no nix found (see README step 4)" >&2
  exit 1
fi
