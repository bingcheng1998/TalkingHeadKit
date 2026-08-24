import CoreGraphics
import CoreML
import Foundation
import Metal

private final class TalkingHeadMetalBundleToken: NSObject {}

final class TalkingHeadMetalCompositor: @unchecked Sendable {
    private static let channels = 9
    private let size: Int
    private let commandQueue: MTLCommandQueue
    private let pipeline: MTLComputePipelineState
    private let baseTexture: MTLTexture
    private let outputTexture: MTLTexture
    private let fieldsBuffer: MTLBuffer

    init(baseImage: [Float], size: Int = TalkingHeadIdentityPackage.imageSize) throws {
        self.size = size
        guard baseImage.count == 3 * size * size else {
            throw TalkingHeadError.invalidConfiguration("renderer base image 形状不正确")
        }
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw TalkingHeadError.inferenceFailed("Metal 设备不可用")
        }
        let library: MTLLibrary
        do { library = try device.makeDefaultLibrary(bundle: Bundle(for: TalkingHeadMetalBundleToken.self)) }
        catch { throw TalkingHeadError.inferenceFailed("无法加载 TalkingHeadKit Metal library：\(error.localizedDescription)") }
        guard let function = library.makeFunction(name: "composeTalkingHeadV28") else {
            throw TalkingHeadError.inferenceFailed("缺少 composeTalkingHeadV28 Metal kernel")
        }
        commandQueue = queue
        do { pipeline = try device.makeComputePipelineState(function: function) }
        catch { throw TalkingHeadError.inferenceFailed("Metal pipeline 创建失败：\(error.localizedDescription)") }

        let baseDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float, width: size, height: size, mipmapped: false
        )
        baseDescriptor.usage = [.shaderRead]
        baseDescriptor.storageMode = .shared
        let outputDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: size, height: size, mipmapped: false
        )
        outputDescriptor.usage = [.shaderWrite]
        outputDescriptor.storageMode = .shared
        guard let base = device.makeTexture(descriptor: baseDescriptor),
              let output = device.makeTexture(descriptor: outputDescriptor),
              let buffer = device.makeBuffer(
                length: Self.channels * size * size * MemoryLayout<Float16>.size,
                options: .storageModeShared
              )
        else { throw TalkingHeadError.inferenceFailed("Metal renderer 资源创建失败") }
        baseTexture = base
        outputTexture = output
        fieldsBuffer = buffer
        uploadBaseImage(baseImage)
    }

    func compose(fields: MLMultiArray) throws -> CGImage {
        try copyFields(fields)
        guard let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeComputeCommandEncoder()
        else { throw TalkingHeadError.inferenceFailed("Metal command buffer 创建失败") }
        encoder.setComputePipelineState(pipeline)
        encoder.setBuffer(fieldsBuffer, offset: 0, index: 0)
        encoder.setTexture(baseTexture, index: 0)
        encoder.setTexture(outputTexture, index: 1)
        let width = min(pipeline.threadExecutionWidth, 16)
        let height = max(1, min(pipeline.maxTotalThreadsPerThreadgroup / width, 16))
        encoder.dispatchThreads(
            MTLSize(width: size, height: size, depth: 1),
            threadsPerThreadgroup: MTLSize(width: width, height: height, depth: 1)
        )
        encoder.endEncoding()
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()
        guard commandBuffer.status == .completed else {
            throw TalkingHeadError.inferenceFailed(
                "Metal renderer：\(commandBuffer.error?.localizedDescription ?? "unknown")"
            )
        }
        return try makeImage()
    }

    private func uploadBaseImage(_ values: [Float]) {
        var pixels = [Float16](repeating: 1, count: size * size * 4)
        let plane = size * size
        for y in 0..<size {
            for x in 0..<size {
                let imageOffset = y * size + x
                let pixelOffset = imageOffset * 4
                for channel in 0..<3 {
                    pixels[pixelOffset + channel] = Float16(max(0, min(1, values[channel * plane + imageOffset])))
                }
            }
        }
        pixels.withUnsafeBytes { bytes in
            baseTexture.replace(
                region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0,
                withBytes: bytes.baseAddress!, bytesPerRow: size * 4 * MemoryLayout<Float16>.size
            )
        }
    }

    private func copyFields(_ array: MLMultiArray) throws {
        let shape = array.shape.map(\.intValue)
        let strides = array.strides.map(\.intValue)
        guard shape == [1, Self.channels, size, size] else {
            throw TalkingHeadError.inferenceFailed("renderer fields 形状不正确：\(shape)")
        }
        let count = Self.channels * size * size
        let destination = fieldsBuffer.contents().bindMemory(to: Float16.self, capacity: count)
        if array.dataType == .float16, strides == [count, size * size, size, 1] {
            memcpy(destination, array.dataPointer, count * MemoryLayout<Float16>.size)
            return
        }
        let capacity = strides[0]
        for channel in 0..<Self.channels {
            for y in 0..<size {
                for x in 0..<size {
                    let sourceOffset = channel * strides[1] + y * strides[2] + x * strides[3]
                    let value: Float
                    switch array.dataType {
                    case .float16:
                        value = Float(array.dataPointer.bindMemory(to: Float16.self, capacity: capacity)[sourceOffset])
                    case .float32:
                        value = array.dataPointer.bindMemory(to: Float.self, capacity: capacity)[sourceOffset]
                    default:
                        throw TalkingHeadError.inferenceFailed("renderer fields 类型不支持")
                    }
                    destination[channel * size * size + y * size + x] = Float16(value)
                }
            }
        }
    }

    private func makeImage() throws -> CGImage {
        var rgba = [UInt8](repeating: 255, count: size * size * 4)
        outputTexture.getBytes(
            &rgba, bytesPerRow: size * 4,
            from: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0
        )
        guard let provider = CGDataProvider(data: Data(rgba) as CFData),
              let image = CGImage(
                width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
              )
        else { throw TalkingHeadError.inferenceFailed("无法创建 renderer CGImage") }
        return image
    }
}
