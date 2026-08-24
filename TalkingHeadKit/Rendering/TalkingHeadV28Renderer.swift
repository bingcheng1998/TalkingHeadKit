import CoreGraphics
import CoreML
import Foundation

public struct TalkingHeadRenderedFrame: @unchecked Sendable {
    public let image: CGImage
    public let preparationMilliseconds: Double
    public let inferenceMilliseconds: Double
    public let compositionMilliseconds: Double

    public var totalMilliseconds: Double {
        preparationMilliseconds + inferenceMilliseconds + compositionMilliseconds
    }
}

/// Accepted single-identity V2.8 renderer baseline.
public final class TalkingHeadV28Renderer: @unchecked Sendable {
    private static let heatmapCount = 21 * 64 * 64
    private let model: MLModel
    private let identity: TalkingHeadIdentityPackage
    private let identityFeature: MLMultiArray
    private let sourceHeatmap: [Float]
    private let compositor: TalkingHeadMetalCompositor
    private let lock = NSLock()

    public init(
        modelURL: URL,
        identity: TalkingHeadIdentityPackage,
        computeUnits: TalkingHeadComputeUnits = .all
    ) throws {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = computeUnits.coreMLValue
        do { model = try MLModel(contentsOf: modelURL, configuration: configuration) }
        catch { throw TalkingHeadError.inferenceFailed("V2.8 renderer 模型加载失败：\(error.localizedDescription)") }
        self.identity = identity
        identityFeature = try MLMultiArray(shape: [1, 64, 64, 64], dataType: .float32)
        let pointer = identityFeature.dataPointer.bindMemory(
            to: Float.self, capacity: TalkingHeadIdentityPackage.identityFeatureCount
        )
        for index in 0..<TalkingHeadIdentityPackage.identityFeatureCount {
            pointer[index] = identity.identityFeature[index]
        }
        sourceHeatmap = try TalkingHeadRendererMath.gaussianHeatmap(keypoints: identity.sourceKeypoints)
        compositor = try TalkingHeadMetalCompositor(baseImage: identity.baseImage)
    }

    public func render(keypoints: [Float]) throws -> TalkingHeadRenderedFrame {
        lock.lock()
        defer { lock.unlock() }
        let preparationStart = DispatchTime.now().uptimeNanoseconds
        let motion = try makeMotionHeatmap(keypoints: keypoints)
        let raw = try makeRawMotion(keypoints: keypoints)
        let provider = try MLDictionaryFeatureProvider(dictionary: [
            "identity_feature": MLFeatureValue(multiArray: identityFeature),
            "motion_heatmap": MLFeatureValue(multiArray: motion),
            "raw_motion": MLFeatureValue(multiArray: raw),
        ])
        let inferenceStart = DispatchTime.now().uptimeNanoseconds
        let prediction: MLFeatureProvider
        do { prediction = try model.prediction(from: provider) }
        catch { throw TalkingHeadError.inferenceFailed("V2.8 renderer：\(error.localizedDescription)") }
        guard let fields = prediction.featureValue(for: "fields")?.multiArrayValue else {
            throw TalkingHeadError.missingModelOutput("fields")
        }
        let compositionStart = DispatchTime.now().uptimeNanoseconds
        let image = try compositor.compose(fields: fields)
        let end = DispatchTime.now().uptimeNanoseconds
        return TalkingHeadRenderedFrame(
            image: image,
            preparationMilliseconds: milliseconds(preparationStart, inferenceStart),
            inferenceMilliseconds: milliseconds(inferenceStart, compositionStart),
            compositionMilliseconds: milliseconds(compositionStart, end)
        )
    }

    private func makeMotionHeatmap(keypoints: [Float]) throws -> MLMultiArray {
        let driving = try TalkingHeadRendererMath.gaussianHeatmap(keypoints: keypoints)
        let array = try MLMultiArray(shape: [1, 21, 64, 64], dataType: .float32)
        let output = array.dataPointer.bindMemory(to: Float.self, capacity: Self.heatmapCount)
        for index in 0..<Self.heatmapCount { output[index] = driving[index] - sourceHeatmap[index] }
        return array
    }

    private func makeRawMotion(keypoints: [Float]) throws -> MLMultiArray {
        let values = try TalkingHeadRendererMath.rawMotion(
            source: identity.sourceKeypoints, driving: keypoints
        )
        let array = try MLMultiArray(shape: [1, 63], dataType: .float32)
        let output = array.dataPointer.bindMemory(to: Float.self, capacity: 63)
        for index in 0..<63 { output[index] = values[index] }
        return array
    }

    private func milliseconds(_ start: UInt64, _ end: UInt64) -> Double {
        Double(end - start) / 1_000_000
    }
}
