#!/bin/bash
# The app's scanner code and ScannerModelsTests as a package for the Mac.
#     tools/scanner-check/mac-tests.sh build <folder>    makes the package there and compiles it
#     SCANNER_FILES=… SCANNER_EXPECTED=… SCANNER_EXAMPLES=… tools/scanner-check/mac-tests.sh test <folder>
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); app=$(cd "$here/../../PocketArchive/Scanner" && pwd); package=$2
if [ "$1" = build ]; then
  mkdir -p "$package/Sources/PocketArchive" "$package/Tests/PocketArchiveTests"
  for f in ScanGeometry CardDetector NumberReader ScanIndex ScanFusion CardFinish NumberLayers CardScanner ScanTracker ScannerReader CoreMLScanModels RGBImage+CoreVideo; do
    cp "$app/$f.swift" "$package/Sources/PocketArchive/"
  done
  cp "$here/ScannerModelsTests.swift" "$package/Tests/PocketArchiveTests/"
  cat > "$package/Package.swift" <<'E'
// swift-tools-version:5.9
import PackageDescription
let package = Package(name: "PocketArchive", platforms: [.macOS(.v14)], targets: [
    .target(name: "PocketArchive"), .testTarget(name: "PocketArchiveTests", dependencies: ["PocketArchive"]),
])
E
  swift build --package-path "$package" -c release --build-tests -Xswiftc -enable-testing
else
  touch "$package/started"
  swift test --package-path "$package" -c release --skip-build -Xswiftc -enable-testing && exit
  # After a crash the Mac writes down where, a little later.
  for _ in $(seq 24); do   # up to two minutes
    report=$(find ~/Library/Logs/DiagnosticReports -name '*xctest*.ips' ! -name '.*' -newer "$package/started" 2>/dev/null | head -1)
    [ -n "$report" ] && break
    sleep 5
  done
  [ -z "$report" ] || python3 "$here/crash.py" "$report"
  exit 1
fi
