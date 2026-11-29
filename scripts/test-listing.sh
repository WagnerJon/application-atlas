#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/module-cache
source scripts/toolchain.sh
swiftc -parse-as-library "${SWIFT_FLAGS[@]}" Sources/Models.swift Sources/Categories.swift Sources/Backup.swift Sources/MapLocations.swift Sources/ListingCapture.swift Tests/ListingCaptureTests.swift -o build/listing-capture-tests -framework SwiftUI -framework AppKit -framework MapKit -framework CoreLocation -framework WebKit -framework PDFKit
./build/listing-capture-tests
