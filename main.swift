import Metal
import MetalKit
import AppKit

// Line segment matching the Metal shader structure
struct LineSegment {
    var p0: SIMD2<Float>
    var p1: SIMD2<Float>
}

// Create a simple triangle with 3 line segments
let triangle: [LineSegment] = [
    LineSegment(p0: SIMD2<Float>(0.0, 0.5), p1: SIMD2<Float>(-0.5, -0.5)),
    LineSegment(p0: SIMD2<Float>(-0.5, -0.5), p1: SIMD2<Float>(0.5, -0.5)),
    LineSegment(p0: SIMD2<Float>(0.5, -0.5), p1: SIMD2<Float>(0.0, 0.5))
]

let width = 512
let height = 512

// Initialize Metal
guard let device = MTLCreateSystemDefaultDevice() else {
    fatalError("Metal is not supported on this device")
}

guard let commandQueue = device.makeCommandQueue() else {
    fatalError("Could not create command queue")
}

// Load shader library
guard let library = device.makeDefaultLibrary() else {
    fatalError("Could not load default library")
}

guard let kernelFunction = library.makeFunction(name: "computeWindingNumber") else {
    fatalError("Could not find kernel function")
}

// Create compute pipeline
let pipelineState = try! device.makeComputePipelineState(function: kernelFunction)

// Create output texture
let textureDescriptor = MTLTextureDescriptor.texture2DDescriptor(
    pixelFormat: .rgba8Unorm,
    width: width,
    height: height,
    mipmapped: false
)
textureDescriptor.usage = [.shaderWrite, .shaderRead]
guard let texture = device.makeTexture(descriptor: textureDescriptor) else {
    fatalError("Could not create texture")
}

// Create buffer for line segments
let segmentBuffer = device.makeBuffer(
    bytes: triangle,
    length: MemoryLayout<LineSegment>.stride * triangle.count,
    options: .storageModeShared
)!

var segmentCount = UInt32(triangle.count)
let countBuffer = device.makeBuffer(
    bytes: &segmentCount,
    length: MemoryLayout<UInt32>.size,
    options: .storageModeShared
)!

// Execute compute shader
guard let commandBuffer = commandQueue.makeCommandBuffer(),
      let computeEncoder = commandBuffer.makeComputeCommandEncoder() else {
    fatalError("Could not create command buffer or encoder")
}

computeEncoder.setComputePipelineState(pipelineState)
computeEncoder.setTexture(texture, index: 0)
computeEncoder.setBuffer(segmentBuffer, offset: 0, index: 0)
computeEncoder.setBuffer(countBuffer, offset: 0, index: 1)

let threadGroupSize = MTLSize(width: 16, height: 16, depth: 1)
let threadGroups = MTLSize(
    width: (width + threadGroupSize.width - 1) / threadGroupSize.width,
    height: (height + threadGroupSize.height - 1) / threadGroupSize.height,
    depth: 1
)

computeEncoder.dispatchThreadgroups(threadGroups, threadsPerThreadgroup: threadGroupSize)
computeEncoder.endEncoding()

commandBuffer.commit()
commandBuffer.waitUntilCompleted()

// Save texture to PNG
let bytesPerPixel = 4
let bytesPerRow = bytesPerPixel * width
let imageByteCount = bytesPerRow * height
var imageBytes = [UInt8](repeating: 0, count: imageByteCount)

texture.getBytes(
    &imageBytes,
    bytesPerRow: bytesPerRow,
    from: MTLRegionMake2D(0, 0, width, height),
    mipmapLevel: 0
)

// Create CGImage and save
let colorSpace = CGColorSpaceCreateDeviceRGB()
let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
guard let context = CGContext(
    data: &imageBytes,
    width: width,
    height: height,
    bitsPerComponent: 8,
    bytesPerRow: bytesPerRow,
    space: colorSpace,
    bitmapInfo: bitmapInfo.rawValue
) else {
    fatalError("Could not create CGContext")
}

guard let cgImage = context.makeImage() else {
    fatalError("Could not create CGImage")
}

let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: width, height: height))
guard let tiffData = nsImage.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiffData),
      let pngData = bitmap.representation(using: .png, properties: [:]) else {
    fatalError("Could not create PNG data")
}

let outputURL = URL(fileURLWithPath: "output.png")
try! pngData.write(to: outputURL)

print("Rendered triangle to output.png")
