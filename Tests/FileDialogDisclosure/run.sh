#!/bin/sh
# Runs the file-dialog disclosure tests. They fail until the editor shows the
# open dialog only for the main MacDraw frame and limits that dialog to images.
set -eu
cd "$(dirname "$0")"
ROOT="$(cd ../.. && pwd)"
SWIFT="${SWIFTC:-/tmp/swift-toolchain/usr/bin/swiftc}"
if [ ! -x "$SWIFT" ]; then
  SWIFT="$(command -v swiftc)"
fi
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT

"$SWIFT" -swift-version 5 -module-name UniformTypeIdentifiers \
  -emit-module -emit-module-path "$OUT/UniformTypeIdentifiers.swiftmodule" \
  -emit-library -o "$OUT/libUniformTypeIdentifiers.so" \
  Stubs/UniformTypeIdentifiers.swift

"$SWIFT" -swift-version 5 -module-name AppKit \
  -I "$OUT" -L "$OUT" -lUniformTypeIdentifiers \
  -emit-module -emit-module-path "$OUT/AppKit.swiftmodule" \
  -emit-library -o "$OUT/libAppKit.so" \
  Stubs/AppKit.swift

"$SWIFT" -swift-version 5 -module-name WebKit \
  -I "$OUT" -L "$OUT" -lAppKit -lUniformTypeIdentifiers \
  -emit-module -emit-module-path "$OUT/WebKit.swiftmodule" \
  -emit-library -o "$OUT/libWebKit.so" \
  Stubs/WebKit.swift

# Linux Swift has no Objective-C runtime. Strip the attributes the editor uses
# for the responder chain; the open-panel method itself is compiled unchanged.
python3 - "$ROOT" "$OUT" <<'PY'
import pathlib, re, sys
root, out = map(pathlib.Path, sys.argv[1:])
src = out / "src"
src.mkdir()
for name in ("EditorViewController.swift", "BundleSchemeHandler.swift"):
    text = (root / "App/Sources" / name).read_text()
    text = "import FoundationNetworking\n" + text
    text = text.replace("@objc ", "")
    text = re.sub(
        r"#selector\(([A-Za-z0-9_]+)\(_:\)\)",
        r'Selector("\1")',
        text,
    )
    text = text.replace(
        "(suggested as NSString).pathExtension",
        "URL(fileURLWithPath: suggested).pathExtension",
    )
    (src / name).write_text(text)
PY

"$SWIFT" -swift-version 5 -module-name FileDialogDisclosure \
  -I "$OUT" -L "$OUT" -lAppKit -lWebKit -lUniformTypeIdentifiers \
  -o "$OUT/file-dialog-disclosure" \
  "$OUT/src/EditorViewController.swift" \
  "$OUT/src/BundleSchemeHandler.swift" \
  TestFakes.swift \
  FileDialogDisclosureTests.swift

LD_LIBRARY_PATH="$OUT${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" "$OUT/file-dialog-disclosure"
