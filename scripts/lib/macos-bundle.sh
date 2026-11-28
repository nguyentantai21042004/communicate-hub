#!/usr/bin/env bash
# Shared helper to build, sign, and register a macOS background .app bundle for LaunchAgents.
set -euo pipefail

LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

build_agent_bundle() {
  local bundle_path="$1"
  local bundle_id="$2"
  local app_name="$3"
  local exec_name="$4"
  local icon_svg="${5:-}"
  local agent_bin="$bundle_path/Contents/MacOS/$exec_name"

  rm -rf "$bundle_path"
  mkdir -p "$bundle_path/Contents/MacOS" "$bundle_path/Contents/Resources"

  cat > "$bundle_path/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>$bundle_id</string>
  <key>CFBundleName</key><string>$app_name</string>
  <key>CFBundleDisplayName</key><string>$app_name</string>
  <key>CFBundleExecutable</key><string>$exec_name</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSBackgroundOnly</key><true/>
</dict>
</plist>
PLIST

  if [ -n "$icon_svg" ] && [ -f "$icon_svg" ] && command -v rsvg-convert >/dev/null 2>&1 && command -v iconutil >/dev/null 2>&1; then
    local tmp_icon_dir iconset_dir base_png
    tmp_icon_dir="$(mktemp -d)"
    iconset_dir="$tmp_icon_dir/AppIcon.iconset"
    mkdir -p "$iconset_dir"
    base_png="$iconset_dir/icon_512x512@2x.png"
    rsvg-convert -w 1024 -h 1024 "$icon_svg" -o "$base_png"
    sips -z 512 512 "$base_png" --out "$iconset_dir/icon_512x512.png" >/dev/null
    sips -z 512 512 "$base_png" --out "$iconset_dir/icon_256x256@2x.png" >/dev/null
    sips -z 256 256 "$base_png" --out "$iconset_dir/icon_256x256.png" >/dev/null
    sips -z 256 256 "$base_png" --out "$iconset_dir/icon_128x128@2x.png" >/dev/null
    sips -z 128 128 "$base_png" --out "$iconset_dir/icon_128x128.png" >/dev/null
    sips -z 64 64 "$base_png" --out "$iconset_dir/icon_32x32@2x.png" >/dev/null
    sips -z 32 32 "$base_png" --out "$iconset_dir/icon_32x32.png" >/dev/null
    sips -z 32 32 "$base_png" --out "$iconset_dir/icon_16x16@2x.png" >/dev/null
    sips -z 16 16 "$base_png" --out "$iconset_dir/icon_16x16.png" >/dev/null
    iconutil -c icns "$iconset_dir" -o "$bundle_path/Contents/Resources/AppIcon.icns"
    rm -rf "$tmp_icon_dir"
  fi

  if command -v clang >/dev/null 2>&1; then
    local tmp_c_dir tmp_c_src
    tmp_c_dir="$(mktemp -d)"
    tmp_c_src="$tmp_c_dir/agent.c"
    cat > "$tmp_c_src" <<'CSRC'
#include <stdio.h>
#include <unistd.h>
int main(int argc, char *argv[]) {
  if (argc < 2) {
    fprintf(stderr, "usage: %s <executable> [args...]\n", argv[0]);
    return 2;
  }
  execv(argv[1], &argv[1]);
  perror("execv");
  return 127;
}
CSRC
    clang -O2 "$tmp_c_src" -o "$agent_bin"
    rm -rf "$tmp_c_dir"
  else
    cat > "$agent_bin" <<'SHWRAP'
#!/bin/sh
exec "$@"
SHWRAP
    chmod 755 "$agent_bin"
  fi

  local sign_id
  sign_id="$(security find-identity -v -p codesigning 2>/dev/null | awk '/Apple Development:/ {print $2; exit}')"
  [ -n "$sign_id" ] || sign_id="-"
  codesign --force --deep --sign "$sign_id" "$bundle_path" >/dev/null 2>&1 || true
  [ -x "$LSREGISTER" ] && "$LSREGISTER" -f "$bundle_path" >/dev/null 2>&1 || true
}
