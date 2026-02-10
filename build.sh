#!/bin/bash

# Compile Metal shaders
xcrun -sdk macosx metal -c rtxvg.metal -o rtxvg.air
xcrun -sdk macosx metallib rtxvg.air -o default.metallib

# Compile Swift code
swiftc rtxvg.swift -o rtxvg -framework Metal -framework MetalKit -framework AppKit

echo "Run with: ./rtxvg"
