#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
output="${2:-${TMPDIR:-/tmp}/PuffPuffBuild}"
mkdir -p "$output"
output="$(cd "$output" && pwd)"

case "${1:-public}" in
  public)
    mode=public
    package="$root"
    executable=PuffPuff
    bundle_id=local.puffpuff.app
    ;;
  raw)
    mode=raw
    package="$root/Probe"
    executable=PuffPuffRawProbe
    bundle_id=local.puffpuff.probe
    ;;
  *)
    echo "Usage: $0 {public|raw} [output-directory]" >&2
    exit 2
    ;;
esac

model="$root/model/PufferRuntime.usdz"
if [[ ! -f "$model" ]]; then
  echo "Missing runtime model: $model" >&2
  exit 1
fi

export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-$output/module-cache}"
mkdir -p "$CLANG_MODULE_CACHE_PATH"
configuration="${PUFFPUFF_BUILD_CONFIGURATION:-debug}"
if [[ "$configuration" != debug && "$configuration" != release ]]; then
  echo "Invalid PUFFPUFF_BUILD_CONFIGURATION: $configuration" >&2; exit 2
fi
build=(/usr/bin/xcrun swift build --package-path "$package" --scratch-path "$output/$mode-build" -c "$configuration")
if [[ "${PUFFPUFF_SWIFTPM_DISABLE_SANDBOX:-0}" == 1 ]]; then
  build+=(--disable-sandbox)
fi
"${build[@]}" --product "$executable"
bin="$("${build[@]}" --show-bin-path)"

temporary="$(mktemp -d "$output/.bundle.XXXXXX")"
trap 'rm -rf "$temporary"' EXIT
app="$temporary/$executable.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 0755 "$bin/$executable" "$app/Contents/MacOS/$executable"
install -m 0644 "$model" "$app/Contents/Resources/PufferRuntime.usdz"

install -m 0644 "$root/artwork/PuffPuff.icns" "$app/Contents/Resources/PuffPuff.icns"
install -m 0644 "$root/artwork/PuffPuffSettings.png" "$app/Contents/Resources/PuffPuffSettings.png"
install -m 0644 "$root/artwork/PuffPuffPortrait.png" "$app/Contents/Resources/PuffPuffPortrait.png"
install -m 0644 "$root/artwork/"PuffPuffGuide*.png "$root/artwork/"PuffPuffGuide-*.mov "$app/Contents/Resources/"

if [[ "$mode" == raw ]]; then
  # Settings reads the same offline notices in standard and trial Raw bundles.
  notices="$app/Contents/Resources/ThirdPartyNotices.txt"
  {
    printf '%s\n' OpenMultitouchSupport
    cat "$output/raw-build/checkouts/OpenMultitouchSupport/LICENSE"
    printf '%s\n' swift-async-algorithms
    cat "$output/raw-build/checkouts/swift-async-algorithms/LICENSE.txt"
    printf '%s\n' swift-collections
    cat "$output/raw-build/checkouts/swift-collections/LICENSE.txt"
  } > "$notices"
  framework=OpenMultitouchSupportXCF.framework
  mkdir -p "$app/Contents/Frameworks"
  ditto "$bin/$framework" "$app/Contents/Frameworks/$framework"

  binary="$app/Contents/MacOS/$executable"
  embedded_path=@executable_path/../Frameworks
  if otool -l "$binary" | awk '$1 == "path" { print $2 }' | grep -Fx "$bin/PackageFrameworks" >/dev/null; then
    install_name_tool -rpath "$bin/PackageFrameworks" "$embedded_path" "$binary"
  elif ! otool -l "$binary" | awk '$1 == "path" { print $2 }' | grep -Fx "$embedded_path" >/dev/null; then
    install_name_tool -add_rpath "$embedded_path" "$binary"
  fi
fi

cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>CFBundleIconFile</key><string>PuffPuff.icns</string>
    <key>CFBundleName</key><string>$executable</string>
    <key>CFBundleExecutable</key><string>$executable</string>
    <key>CFBundleIdentifier</key><string>$bundle_id</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>LSUIElement</key><true/>
</dict></plist>
PLIST

codesign --force --deep --sign - "$app"
destination="$output/$executable.app"
if [[ -e "$destination" ]]; then
  mv "$destination" "$temporary/previous.app"
fi
mv "$app" "$destination"
echo "$destination"
