#!/bin/zsh
# Offline maintenance, NOT packaging or app launch. Requires a Metal-capable Mac.
set -euo pipefail
root="${0:A:h:h}"; stage="$root/.build/icon-artwork"
mkdir -p "$stage"/{modules,cache,tmp,art} "$root/artwork"
export CLANG_MODULE_CACHE_PATH="$stage/cache" TMPDIR="$stage/tmp"
xcrun swiftc -swift-version 6 -package-name PuffPuff -parse-as-library -module-name PuffPuffInteraction -emit-module -emit-module-path "$stage/modules/PuffPuffInteraction.swiftmodule" -emit-library -static -module-cache-path "$stage/cache" "$root"/Sources/PuffPuffInteraction/*.swift -o "$stage/modules/libPuffPuffInteraction.a"
xcrun swiftc -swift-version 6 -parse-as-library -module-name PuffIconTool -package-name PuffPuff -module-cache-path "$stage/cache" -I "$stage/modules" -L "$stage/modules" -lPuffPuffInteraction "$root"/Sources/PuffPuffApp/*.swift "$root/scripts/IconArtwork.swift" -o "$stage/IconArtwork"
"$stage/IconArtwork" "$root/model/PufferRuntime.usdz" "$stage/art"
iconutil -c icns -o "$root/artwork/PuffPuff.icns" "$stage/art/PuffPuff.iconset"
install -m644 "$stage/art/PuffPuffSettings.png" "$root/artwork/PuffPuffSettings.png"
install -m644 "$stage/art/PuffPuffPortrait.png" "$root/artwork/PuffPuffPortrait.png"
