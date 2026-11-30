#!/bin/bash
# Runs the unbounded-drawing-read tests against the current tree.
# Oversize cases are expected to fail until thumbnail, preview, scene render,
# and document open refuse drawings larger than DrawingBudget.maximumBytes
# without reading or retaining the rest.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
HERE="$(cd "$(dirname "$0")" && pwd)"
BUILD="${TMPDIR:-/tmp}/macdraw-unbounded-read-build"
SWIFTC="${SWIFTC:-swiftc}"
if ! command -v "$SWIFTC" >/dev/null 2>&1; then
  if [[ -x "$HOME/swift/usr/bin/swiftc" ]]; then
    SWIFTC="$HOME/swift/usr/bin/swiftc"
  else
    echo "swiftc not found" >&2
    exit 127
  fi
fi

mkdir -p "$BUILD"
cc -shared -fPIC -o "$BUILD/libsize_lie.so" "$HERE/SizeLie.c" -ldl

emit() {
  local name="$1"
  shift
  "$SWIFTC" -swift-version 5 -parse-as-library -module-name "$name" \
    -emit-module -emit-module-path "$BUILD/$name.swiftmodule" \
    -emit-library -o "$BUILD/lib$name.so" \
    -I "$BUILD" -L "$BUILD" "$@"
}

emit ImageIO "$HERE/Stubs/ImageIO.swift"
emit UniformTypeIdentifiers "$HERE/Stubs/UniformTypeIdentifiers.swift"
emit AppKit -lImageIO "$HERE/Stubs/AppKit.swift"
emit WebKit -lAppKit -lImageIO "$HERE/Stubs/WebKit.swift"
emit QuickLookThumbnailing -lAppKit -lImageIO "$HERE/Stubs/QuickLookThumbnailing.swift"
emit QuickLookUI -lAppKit -lImageIO -lUniformTypeIdentifiers "$HERE/Stubs/QuickLookUI.swift"

"$SWIFTC" -swift-version 5 -parse-as-library \
  -I "$BUILD" -L "$BUILD" \
  -lImageIO -lUniformTypeIdentifiers -lAppKit -lWebKit -lQuickLookThumbnailing -lQuickLookUI \
  -Xlinker -rpath -Xlinker "$BUILD" \
  -o "$BUILD/unbounded-drawing-read-tests" \
  "$ROOT/QuickLook/Shared/SceneRenderer.swift" \
  "$ROOT/QuickLook/Thumbnail/ThumbnailProvider.swift" \
  "$ROOT/QuickLook/Preview/PreviewProvider.swift" \
  "$ROOT/App/Sources/BundleSchemeHandler.swift" \
  "$ROOT/App/Sources/ExcalidrawDocument.swift" \
  "$HERE/UnboundedDrawingReadTests.swift"

LIE_FILE="$BUILD/size-lie.path"
: > "$LIE_FILE"
export MACDRAW_SIZE_LIE_FILE="$LIE_FILE"
export LD_PRELOAD="$BUILD/libsize_lie.so${LD_PRELOAD:+:$LD_PRELOAD}"
export LD_LIBRARY_PATH="$BUILD${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
exec "$BUILD/unbounded-drawing-read-tests"
