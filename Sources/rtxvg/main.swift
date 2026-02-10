import Metal
import MetalKit
import AppKit
import Foundation

func now() -> Double { Date().timeIntervalSince1970 }
func elapsed(_ start: Double) -> String { String(format: "%.3f ms", (now() - start) * 1000) }

struct Path {
    var vertices:     [SIMD2<Float>] = []
    var indices:      [UInt32]       = []
    var numCtrlPts:   [UInt32]       = []
    var color:        SIMD4<Float>   = SIMD4<Float>(0.0, 0.0, 0.0, 0.0)
}

// Build a BVH per Path
func buildBVH(
        device: MTLDevice,
        encoder: MTLAccelerationStructureCommandEncoder,
        path: Path) -> MTLAccelerationStructure {
    let bboxes: [MTLAxisAlignedBoundingBox] = (0..<path.indices.count).map { i in
        var min_x = Float.infinity
        var min_y = Float.infinity
        var max_x = -Float.infinity
        var max_y = -Float.infinity
        var vid = Int(path.indices[i]);
        for _ in 0..<path.numCtrlPts[i] + 2 {
            min_x = min(min_x, path.vertices[vid].x)
            min_y = min(min_y, path.vertices[vid].y)
            max_x = max(max_x, path.vertices[vid].x)
            max_y = max(max_y, path.vertices[vid].y)
            vid = (vid + 1) % path.vertices.count
        }
        return MTLAxisAlignedBoundingBox(
            min: MTLPackedFloat3Make(min_x, min_y, -0.1),
            max: MTLPackedFloat3Make(max_x, max_y,  0.1)
        )
    }
    // Should have as many AABBs as number of curves
    assert(bboxes.count == path.indices.count)
    let bboxBuffer = device.makeBuffer(
        bytes: bboxes,
        length: MemoryLayout<MTLAxisAlignedBoundingBox>.stride * bboxes.count,
        options: .storageModeShared
    )!

    let geom = MTLAccelerationStructureBoundingBoxGeometryDescriptor()
    geom.boundingBoxCount = bboxes.count
    geom.boundingBoxBuffer = bboxBuffer
    geom.boundingBoxStride = MemoryLayout<MTLAxisAlignedBoundingBox>.stride
    geom.intersectionFunctionTableOffset = 0

    let desc = MTLPrimitiveAccelerationStructureDescriptor()
    desc.geometryDescriptors = [geom]

    let sizes = device.accelerationStructureSizes(descriptor: desc)
    let bvh = device.makeAccelerationStructure(size: sizes.accelerationStructureSize)!
    let scratch = device.makeBuffer(length: sizes.buildScratchBufferSize, options: .storageModePrivate)!

    encoder.build(accelerationStructure: bvh, descriptor: desc,
                  scratchBuffer: scratch, scratchBufferOffset: 0)
    return bvh
}

// Build a BVH over all paths
func buildObjectLevelBVH(
    device: MTLDevice,
    commandQueue: MTLCommandQueue,
    objectBBoxes: [MTLAxisAlignedBoundingBox]
) -> MTLAccelerationStructure {
    let bboxBuffer = device.makeBuffer(
        bytes: objectBBoxes,
        length: MemoryLayout<MTLAxisAlignedBoundingBox>.stride * objectBBoxes.count,
        options: .storageModeShared
    )!

    let geom = MTLAccelerationStructureBoundingBoxGeometryDescriptor()
    geom.boundingBoxCount  = objectBBoxes.count
    geom.boundingBoxBuffer = bboxBuffer
    geom.boundingBoxStride = MemoryLayout<MTLAxisAlignedBoundingBox>.stride
    geom.opaque            = true

    let desc = MTLPrimitiveAccelerationStructureDescriptor()
    desc.geometryDescriptors = [geom]

    let sizes   = device.accelerationStructureSizes(descriptor: desc)
    let bvh     = device.makeAccelerationStructure(size: sizes.accelerationStructureSize)!
    let scratch = device.makeBuffer(length: sizes.buildScratchBufferSize, options: .storageModePrivate)!

    let cb = commandQueue.makeCommandBuffer()!
    let enc = cb.makeAccelerationStructureCommandEncoder()!
    enc.build(accelerationStructure: bvh, descriptor: desc,
              scratchBuffer: scratch, scratchBufferOffset: 0)
    enc.endEncoding()
    cb.commit()
    cb.waitUntilCompleted()
    return bvh
}

// Scene setup

// Random triangles generator

// let width  = 800
// let height = 600
// let triRadius: Float = 20.0
// var rng = SystemRandomNumberGenerator()
// func randf() -> Float { Float.random(in: 0..<1, using: &rng) }
// let objects: [Path] = (0..<20000).map { _ in
//    let cx = randf() * width_f
//    let cy = randf() * height_f
//    let angle = randf() * .pi * 2
//    let vertices: [SIMD2<Float>] = (0..<3).map { i in
//        let a = angle + Float(i) * (.pi * 2 / 3)
//        return SIMD2<Float>(cx + cos(a) * triRadius,
//                            cy + sin(a) * triRadius)
//    }
//    let numCtrlPts: [Int] = [0, 0, 0]
//    let color = SIMD4<Float>(randf(), randf(), randf(), 1.0)
//    return Path(vertices: vertices, color: color)
//}

// // Star
// // https://www.w3schools.com/graphics/svg_polygon.asp
// let width  = 210
// let height = 500
// var paths: [Path] = []
// var path: Path = Path()
// path.vertices = [SIMD2<Float>(100.0, 10.0),
//                  SIMD2<Float>(40.0, 198.0),
//                  SIMD2<Float>(190.0, 78.0),
//                  SIMD2<Float>(10.0, 78.0),
//                  SIMD2<Float>(160.0, 198.0)]
// path.indices = [0, 1, 2, 3, 4]
// path.numCtrlPts = [0, 0, 0, 0, 0]
// path.color = SIMD4<Float>(0.3, 0.7, 0.3, 1.0)
// paths.append(path)

// Bezier triangle
let width  = 256
let height = 256
var paths: [Path] = []
var path: Path = Path()
path.vertices = [SIMD2<Float>(120.0, 30.0),   // base
                 SIMD2<Float>(70.0, 60.0),    // control pt     
                 SIMD2<Float>(60.0, 218.0),   // base
                 SIMD2<Float>(135.0, 150.0),  // control pt
                 SIMD2<Float>(210.0, 160.0),  // base
                 SIMD2<Float>(230.0, 90.0)]   // control pt
path.indices = [0, 2, 4]
path.numCtrlPts = [1, 1, 1]
path.color = SIMD4<Float>(0.3, 0.3, 0.7, 1.0)
paths.append(path)

let t_total = now()

// Metal initialization

let t_setup = now()
guard let device       = MTLCreateSystemDefaultDevice() else { fatalError("No Metal device") }
guard let commandQueue = device.makeCommandQueue()      else { fatalError("No command queue") }
guard let library      = try? device.makeDefaultLibrary(bundle: .module) else { fatalError("No default library") }

guard let kernelFunction = library.makeFunction(name: "raytrace") else {
    fatalError("Could not find raytrace kernel")
}
guard let intersectionFunction = library.makeFunction(name: "lineIntersection") else {
    fatalError("Could not find lineIntersection")
}

let pipelineDescriptor = MTLComputePipelineDescriptor()
pipelineDescriptor.computeFunction  = kernelFunction
pipelineDescriptor.maxCallStackDepth = 1

let linkedFunctions = MTLLinkedFunctions()
linkedFunctions.functions = [intersectionFunction]
pipelineDescriptor.linkedFunctions = linkedFunctions

let pipelineState = try! device.makeComputePipelineState(
    descriptor: pipelineDescriptor, options: [], reflection: nil)
print("Metal setup + pipeline:  \(elapsed(t_setup))")

// Output texture
let texDesc = MTLTextureDescriptor.texture2DDescriptor(
    pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
texDesc.usage = [.shaderWrite, .shaderRead]
guard let texture = device.makeTexture(descriptor: texDesc) else { fatalError("No texture") }

// Build acceleration structures
let t_bvh = now()
var bvhList:           [MTLAccelerationStructure] = []
var vertexBuffers:     [MTLBuffer] = []
var indexBuffers:      [MTLBuffer] = []
var numCtrlPtsBuffers: [MTLBuffer] = []
var countBuffers:      [MTLBuffer] = []

let bvhCB  = commandQueue.makeCommandBuffer()!
let bvhEnc = bvhCB.makeAccelerationStructureCommandEncoder()!
for path in paths {
    bvhList.append(buildBVH(device: device, encoder: bvhEnc, path: path))

    vertexBuffers.append(device.makeBuffer(
        bytes: path.vertices,
        length: MemoryLayout<SIMD2<Float>>.stride * path.vertices.count,
        options: .storageModeShared)!)

    var count = UInt32(path.vertices.count)
    countBuffers.append(device.makeBuffer(
        bytes: &count,
        length: MemoryLayout<UInt32>.stride,
        options: .storageModeShared)!)

    indexBuffers.append(device.makeBuffer(
        bytes: path.indices,
        length: MemoryLayout<UInt32>.stride * path.indices.count,
        options: .storageModeShared)!)

    numCtrlPtsBuffers.append(device.makeBuffer(
        bytes: path.numCtrlPts,
        length: MemoryLayout<UInt32>.stride * path.numCtrlPts.count,
        options: .storageModeShared)!)
}
bvhEnc.endEncoding()
bvhCB.commit()
bvhCB.waitUntilCompleted()

print("BVH builds (\(paths.count) paths): \(elapsed(t_bvh))")

// Object-level BVH — one AABB per object
let t_olBVH = now()
let objectBBoxes: [MTLAxisAlignedBoundingBox] = paths.map { path in
    let minX = path.vertices.map(\.x).min()!, maxX = path.vertices.map(\.x).max()!
    let minY = path.vertices.map(\.y).min()!, maxY = path.vertices.map(\.y).max()!
    return MTLAxisAlignedBoundingBox(
        min: MTLPackedFloat3Make(minX, minY, -0.1),
        max: MTLPackedFloat3Make(maxX, maxY,  0.1)
    )
}
let objectLevelBVH = buildObjectLevelBVH(
    device: device, commandQueue: commandQueue, objectBBoxes: objectBBoxes)
print("Object-level BVH build:   \(elapsed(t_olBVH))")

// Per-object intersection function tables
let t_tables = now()
let intersectionFunctionHandle = pipelineState.functionHandle(function: intersectionFunction)!

var functionTables: [MTLIntersectionFunctionTable] = []
for i in 0..<paths.count {
    let tableDesc = MTLIntersectionFunctionTableDescriptor()
    tableDesc.functionCount = 1
    let table = pipelineState.makeIntersectionFunctionTable(descriptor: tableDesc)!
    table.setFunction(intersectionFunctionHandle, index: 0)
    table.setBuffer(vertexBuffers[i], offset: 0, index: 0)
    table.setBuffer(countBuffers[i], offset: 0, index: 1)
    table.setBuffer(indexBuffers[i], offset: 0, index: 2)
    table.setBuffer(numCtrlPtsBuffers[i], offset: 0, index: 3)
    functionTables.append(table)
}

print("Function tables:         \(elapsed(t_tables))")

// Build argument buffer for ObjectEntry array
let t_argbuf = now()

// Struct on the metal side:
// struct PathEntry {
//     primitive_acceleration_structure bvh;
//     intersection_function_table<>    functionTable;
// };
let argEncoder = kernelFunction.makeArgumentEncoder(bufferIndex: 1)
let argBufLength = argEncoder.encodedLength * paths.count
let argBuffer = device.makeBuffer(length: argBufLength, options: .storageModeShared)!

for i in 0..<paths.count {
    argEncoder.setArgumentBuffer(argBuffer, startOffset: argEncoder.encodedLength * i, arrayElement: 0)
    argEncoder.setAccelerationStructure(bvhList[i], index: 0)
    argEncoder.setIntersectionFunctionTable(functionTables[i], index: 1)
}

var colorValues = paths.map { $0.color }
let colorsBuffer = device.makeBuffer(
    bytes: &colorValues,
    length: MemoryLayout<SIMD4<Float>>.stride * paths.count,
    options: .storageModeShared)!

print("Argument buffer:         \(elapsed(t_argbuf))")
print("Arg buffer size:         \(argBufLength) bytes  (max: \(device.maxBufferLength) bytes)")

// objectCount as a constant buffer
var pathCountValue = UInt32(paths.count)
let pathCountBuffer = device.makeBuffer(
    bytes: &pathCountValue,
    length: MemoryLayout<UInt32>.stride,
    options: .storageModeShared)!

// Render
let t_render = now()
guard let commandBuffer  = commandQueue.makeCommandBuffer(),
      let computeEncoder = commandBuffer.makeComputeCommandEncoder() else {
    fatalError("Could not create command buffer")
}

// Setup input to the compute shader
computeEncoder.setComputePipelineState(pipelineState)
computeEncoder.setTexture(texture, index: 0)
computeEncoder.setAccelerationStructure(objectLevelBVH, bufferIndex: 0)
computeEncoder.setBuffer(argBuffer, offset: 0, index: 1)
computeEncoder.setBuffer(pathCountBuffer, offset: 0, index: 2)
computeEncoder.setBuffer(colorsBuffer, offset: 0, index: 3)
// The argument buffer contains some resources we must explicitly mark
for i in 0..<paths.count {
    computeEncoder.useResource(bvhList[i], usage: .read)
    computeEncoder.useResource(functionTables[i], usage: .read)
}

let threadGroupSize = MTLSize(width: 8, height: 8, depth: 1)
let threadGroups    = MTLSize(
    width:  (width  + 7) / 8,
    height: (height + 7) / 8,
    depth: 1)

computeEncoder.dispatchThreadgroups(threadGroups, threadsPerThreadgroup: threadGroupSize)
computeEncoder.endEncoding()
commandBuffer.commit()
commandBuffer.waitUntilCompleted()
let gpuMs = (commandBuffer.gpuEndTime - commandBuffer.gpuStartTime) * 1000
print("GPU render (wall):       \(elapsed(t_render))")
print("GPU render (gpu time):   \(String(format: "%.3f ms", gpuMs))")
if let err = commandBuffer.error { print("Command buffer error:    \(err)") }

// Save PNG
let t_png = now()

let bytesPerRow    = 4 * width
var imageBytes     = [UInt8](repeating: 0, count: bytesPerRow * height)
texture.getBytes(&imageBytes, bytesPerRow: bytesPerRow,
                 from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)

let colorSpace = CGColorSpaceCreateDeviceRGB()
let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
guard let ctx     = CGContext(data: &imageBytes, width: width, height: height,
                               bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                               space: colorSpace, bitmapInfo: bitmapInfo.rawValue),
      let cgImage = ctx.makeImage() else { fatalError("Could not create image") }

let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: width, height: height))
guard let tiff   = nsImage.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff),
      let png    = bitmap.representation(using: .png, properties: [:]) else {
    fatalError("Could not create PNG")
}
try! png.write(to: URL(fileURLWithPath: "output.png"))
print("Save PNG:                \(elapsed(t_png))")
print("Total:                   \(elapsed(t_total))")
