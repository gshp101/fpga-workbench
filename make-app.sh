#!/usr/bin/env bash
# Build "FPGA Workbench.app": a small app that runs ./ide.sh, with the
# Fabric icon.  Double-click it, keep it in the Dock, or open it from
# Automator ("Launch Application").
#
#   ./make-app.sh                      # creates ~/Applications/FPGA Workbench.app
#   ./make-app.sh /some/other/folder   # creates it there instead
#
# The app only points at this checkout; it contains no code, so a
# `git pull` here updates what it runs.  Re-run this if you move the repo.
set -e
here="$(cd "$(dirname "$0")" && pwd)"
dest="${1:-$HOME/Applications}"
app="$dest/FPGA Workbench.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$here/ide/fpga_ide/icons/app.icns" "$app/Contents/Resources/app.icns"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>FPGA Workbench</string>
  <key>CFBundleDisplayName</key><string>FPGA Workbench</string>
  <key>CFBundleIdentifier</key><string>local.fpga-workbench</string>
  <key>CFBundleExecutable</key><string>fpga-workbench</string>
  <key>CFBundleIconFile</key><string>app.icns</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
log="$HOME/Library/Logs/fpga-workbench.log"
cat > "$app/Contents/MacOS/fpga-workbench" <<LAUNCH
#!/bin/bash
# Output goes to $log (open it in Console.app if the IDE doesn't appear).
mkdir -p "$(dirname "$log")"
exec "$here/ide.sh" >>"$log" 2>&1
LAUNCH
chmod +x "$app/Contents/MacOS/fpga-workbench"
touch "$app"    # make Finder pick up the icon
echo "Created $app"
