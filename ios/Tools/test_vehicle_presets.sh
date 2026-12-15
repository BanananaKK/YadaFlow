#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
build_dir="$(mktemp -d)"
trap 'rm -rf "$build_dir"' EXIT
swiftc -swift-version 5 \
  Sources/TDSCarKitCore/Binary.swift Sources/TDSCarKitCore/Localization.swift \
  App/TailingDisplayProfile.swift App/TailingProtocol.swift App/TailingSocket.swift \
  App/NinebotUDPSocket.swift App/DeclaredJPEGProtocol.swift \
  App/VehiclePreset.swift App/VehiclePresetDownload.swift Tools/VehiclePresetSmoke.swift \
  -o "$build_dir/vehicle-preset-smoke"
"$build_dir/vehicle-preset-smoke"
