// macOS. Synthetic BGRA inputs, an original Metal kernel and CPU verification.
import Foundation
import CoreVideo
import Metal

let width = 321, height = 181
let device = MTLCreateSystemDefaultDevice()!
let queue = device.makeCommandQueue()!
var textureCache: CVMetalTextureCache?
precondition(CVMetalTextureCacheCreate(nil, nil, device, nil, &textureCache) == kCVReturnSuccess)
let options: [CFString: Any] = [
    kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
    kCVPixelBufferWidthKey: width, kCVPixelBufferHeightKey: height,
    kCVPixelBufferMetalCompatibilityKey: true,
    kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any]
]
var pool: CVPixelBufferPool?
precondition(CVPixelBufferPoolCreate(nil, nil, options as CFDictionary, &pool) == kCVReturnSuccess)

func obtain() -> (CVReturn, CVPixelBuffer?) {
    var pixel: CVPixelBuffer?
    let limits = [kCVPixelBufferPoolAllocationThresholdKey: 3] as CFDictionary
    let code = CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool!, limits, &pixel)
    return (code, pixel)
}

let source = """
#include <metal_stdlib>
using namespace metal;
kernel void inspectFrame(texture2d<float, access::read> input [[texture(0)]],
                         device uchar *output [[buffer(0)]],
                         uint2 p [[thread_position_in_grid]]) {
    if (p.x >= input.get_width() || p.y >= input.get_height()) return;
    uchar4 rgba = uchar4(round(input.read(p) * 255.0f));
    output[p.y * input.get_width() + p.x] = rgba.r ^ rgba.b;
}
"""
let library = try device.makeLibrary(source: source, options: nil)
let pipeline = try device.makeComputePipelineState(function: library.makeFunction(name: "inspectFrame")!)

struct Pending {
    let frame: UInt8
    let pixel: CVPixelBuffer
    let view: CVMetalTexture
    let result: MTLBuffer
    let command: MTLCommandBuffer

    func verify() {
        command.waitUntilCompleted()
        precondition(command.status == .completed)
        let values = result.contents().assumingMemoryBound(to: UInt8.self)
        for y in 0..<height {
            for x in 0..<width {
                let expected = UInt8(truncatingIfNeeded: x + 3 * y) ^ frame
                precondition(values[y * width + x] == expected)
            }
        }
    }
}

func submit(_ id: UInt8) -> Pending {
    let (status, buffer) = obtain()
    precondition(status == kCVReturnSuccess)
    let pixel = buffer!
    precondition(CVPixelBufferLockBaseAddress(pixel, []) == kCVReturnSuccess)
    let base = CVPixelBufferGetBaseAddress(pixel)!.assumingMemoryBound(to: UInt8.self)
    let stride = CVPixelBufferGetBytesPerRow(pixel)
    for y in 0..<height {
        for x in 0..<width {
            let offset = y * stride + 4 * x
            base[offset] = UInt8(truncatingIfNeeded: x + 3 * y)
            base[offset + 1] = 0
            base[offset + 2] = id
            base[offset + 3] = 255
        }
    }
    precondition(CVPixelBufferUnlockBaseAddress(pixel, []) == kCVReturnSuccess)
    var view: CVMetalTexture?
    let code = CVMetalTextureCacheCreateTextureFromImage(nil, textureCache!, pixel, nil,
                                                         .bgra8Unorm, width, height, 0, &view)
    precondition(code == kCVReturnSuccess)
    let output = device.makeBuffer(length: width * height, options: .storageModeShared)!
    let command = queue.makeCommandBuffer()!
    let encoder = command.makeComputeCommandEncoder()!
    encoder.setComputePipelineState(pipeline)
    encoder.setTexture(CVMetalTextureGetTexture(view!), index: 0)
    encoder.setBuffer(output, offset: 0, index: 0)
    encoder.dispatchThreadgroups(MTLSize(width: (width+15)/16, height: (height+15)/16, depth: 1),
                                 threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
    encoder.endEncoding()
    command.commit()
    return Pending(frame: id, pixel: pixel, view: view!, result: output, command: command)
}

func batch() {
    let active = [submit(11), submit(42), submit(93)]
    print(device.name, "row bytes", CVPixelBufferGetBytesPerRow(active[0].pixel))
    precondition(obtain().0 == kCVReturnWouldExceedAllocationThreshold)
    for item in active { item.verify() }
    CVMetalTextureCacheFlush(textureCache!, 0)
    withExtendedLifetime(active) {
        precondition(obtain().0 == kCVReturnWouldExceedAllocationThreshold)
    }
}
autoreleasepool { batch() }
CVMetalTextureCacheFlush(textureCache!, 0)
autoreleasepool { submit(201).verify() }
print("PASS: held 3, blocked fourth even after completion and cache flush, then verified", 4*width*height, "pixels")
