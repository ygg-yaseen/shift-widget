#!/bin/zsh
# Builds ShiftWidget.app.
#   ./build.sh            build and install to ~/Applications
#   ./build.sh <dir>      build into <dir>/ShiftWidget.app only (used by the Homebrew formula)
set -e
cd "$(dirname "$0")"
OUT="${1:-.}"
APP="$OUT/ShiftWidget.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
swiftc -O -parse-as-library -o "$APP/Contents/MacOS/ShiftWidget" ShiftWidget.swift
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
if [[ -z "$1" ]]; then
  mkdir -p ~/Applications
  rm -rf ~/Applications/ShiftWidget.app
  cp -R "$APP" ~/Applications/
  echo "Installed to ~/Applications/ShiftWidget.app"
else
  echo "Built $APP"
fi
