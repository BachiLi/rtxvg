#!/bin/bash

# Compile Metal shaders
xcrun -sdk macosx metal -c Sources/rtxvg/rtxvg.metal -o rtxvg.air
xcrun -sdk macosx metallib rtxvg.air -o Sources/rtxvg/default.metallib
rm rtxvg.air

# Compile Swift code
swift build -c release

echo "Run with: swift run -c release"
