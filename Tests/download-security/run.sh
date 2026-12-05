#!/usr/bin/env bash
# Compiles the editor sources and runs the download security tests.
# Fails while untrusted-frame downloads can choose a destination or delete a file.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
BUILD="$(mktemp -d "${TMPDIR:-/tmp}/macdraw-download-security.XXXXXX")"
trap 'rm -rf "$BUILD"' EXIT

if ! command -v swiftc >/dev/null 2>&1; then
  if [[ -x /tmp/swift-dl/swift-6.0.3-RELEASE-ubuntu24.04/usr/bin/swiftc ]]; then
    export PATH="/tmp/swift-dl/swift-6.0.3-RELEASE-ubuntu24.04/usr/bin:$PATH"
  else
    echo "swiftc is required to run these tests" >&2
    exit 127
  fi
fi

python3 - "$ROOT" "$BUILD" << 'PY'
import pathlib, re, sys
root, build = map(pathlib.Path, sys.argv[1:])
sources = [
    "App/Sources/BundleSchemeHandler.swift",
    "App/Sources/EditorViewController.swift",
    "App/Sources/ExcalidrawDocument.swift",
    "App/Sources/ExportPanel.swift",
    "App/Sources/LibraryStore.swift",
]
for rel in sources:
    text = (root / rel).read_text()
    text = text.replace("import AppKit\n", "import FoundationNetworking\n")
    text = text.replace("import WebKit\n", "")
    text = text.replace("import UniformTypeIdentifiers\n", "")
    lines = text.splitlines()
    if not any(line.strip() == "import FoundationNetworking" for line in lines):
        text = "import FoundationNetworking\n" + text
    if not any(line.strip() == "import Foundation" for line in lines):
        text = "import Foundation\n" + text
    text = text.replace("@objc ", "")
    text = text.replace("@available(*, unavailable)\n", "")
    text = re.sub(r"#selector\((.+)\)", r'Selector("\1")', text)
    text = re.sub(
        r"NotificationCenter\.default\.addObserver\([\s\S]*?object: nil\)",
        "MacDrawNotifications.observe(self)",
        text,
        count=1,
    )
    (build / pathlib.Path(rel).name).write_text(text)
PY

swiftc -swift-version 5 -suppress-warnings -O -o "$BUILD/download-security" \
  "$ROOT/Tests/download-security/Shim.swift" \
  "$ROOT/Tests/download-security/main.swift" \
  "$BUILD/BundleSchemeHandler.swift" \
  "$BUILD/EditorViewController.swift" \
  "$BUILD/ExcalidrawDocument.swift" \
  "$BUILD/ExportPanel.swift" \
  "$BUILD/LibraryStore.swift"

"$BUILD/download-security"
