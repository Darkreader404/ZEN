#!/bin/bash
# Package the SwiftPM MVP as a locally signed macOS application.
set -euo pipefail

runner_script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
runner_project_dir="$(cd "$runner_script_dir/.." && pwd)"
runner_app_parent="$runner_project_dir/.build/app"
runner_app_bundle="$runner_app_parent/ZEN.app"
runner_runtime_source="$runner_project_dir/starter/zen_runtime.py"
runner_icon_source="$runner_project_dir/Assets/AppIcon.icns"
runner_logo_source="$runner_project_dir/Assets/ZENLogo.png"

if [[ "$(uname -s)" != "Darwin" ]]; then
  printf '%s\n' 'ZEN.app packaging requires macOS.' >&2
  exit 1
fi

if ! command -v swift >/dev/null 2>&1; then
  printf '%s\n' 'Swift is unavailable. Select an existing macOS Command Line Tools or Xcode toolchain.' >&2
  exit 1
fi

if [[ ! -x /usr/bin/codesign ]]; then
  printf '%s\n' 'The macOS codesign tool is unavailable.' >&2
  exit 1
fi

if [[ ! -f "$runner_runtime_source" ]]; then
  printf 'Missing lifecycle manager: %s\n' "$runner_runtime_source" >&2
  exit 1
fi

for runner_asset in "$runner_icon_source" "$runner_logo_source"; do
  if [[ ! -r "$runner_asset" ]]; then
    printf 'Missing app artwork: %s\n' "$runner_asset" >&2
    exit 1
  fi
done

swift build --package-path "$runner_project_dir" -c release --product ZEN --jobs "${ZEN_BUILD_JOBS:-2}"
runner_bin_dir="$(swift build --package-path "$runner_project_dir" -c release --show-bin-path)"
runner_binary="$runner_bin_dir/ZEN"

if [[ ! -x "$runner_binary" ]]; then
  printf 'SwiftPM did not produce the executable: %s\n' "$runner_binary" >&2
  exit 1
fi

mkdir -p "$runner_app_parent"
runner_stage="$(mktemp -d "$runner_app_parent/.ZEN-package.XXXXXX")"
cleanup_runner_stage() {
  if [[ -n "${runner_stage:-}" && -d "$runner_stage" ]]; then
    rm -rf "$runner_stage"
  fi
}
trap cleanup_runner_stage EXIT

runner_staged_bundle="$runner_stage/ZEN.app"
mkdir -p "$runner_staged_bundle/Contents/MacOS" "$runner_staged_bundle/Contents/Resources/starter"
cp "$runner_binary" "$runner_staged_bundle/Contents/MacOS/ZEN"
cp "$runner_runtime_source" "$runner_staged_bundle/Contents/Resources/starter/zen_runtime.py"
cp "$runner_icon_source" "$runner_staged_bundle/Contents/Resources/AppIcon.icns"
cp "$runner_logo_source" "$runner_staged_bundle/Contents/Resources/ZENLogo.png"

cat > "$runner_staged_bundle/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleDisplayName</key>
  <string>ZEN</string>
  <key>CFBundleExecutable</key>
  <string>ZEN</string>
  <key>CFBundleIdentifier</key>
  <string>com.zen.runner</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>ZEN</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>0.1.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSApplicationCategoryType</key>
  <string>public.app-category.utilities</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
</dict>
</plist>
PLIST

/usr/bin/plutil -lint "$runner_staged_bundle/Contents/Info.plist"
/usr/bin/codesign --force --sign - --identifier com.zen.runner "$runner_staged_bundle"
/usr/bin/codesign --verify --strict --verbose=2 "$runner_staged_bundle"

# Only replace the generated output after assembling and verifying the new bundle.
if [[ -e "$runner_app_bundle" || -L "$runner_app_bundle" ]]; then
  rm -rf "$runner_app_bundle"
fi
mv "$runner_staged_bundle" "$runner_app_bundle"

printf 'Built app: %s\n' "$runner_app_bundle"
printf '%s\n' 'Signature: local ad-hoc only; no Developer ID signing or notarization.'
printf '%s\n' 'No Wine engine, Python interpreter or Windows application is included.'
