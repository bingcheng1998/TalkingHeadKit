import CoreML
import Foundation

/// Quality V3 distilled HuBERT replacement used by the accepted mobile baseline.
public final class TalkingHeadAudioEncoder: @unchecked Sendable {
    public static let windowSampleCount = 6_480
    public static let outputFrameCount = 20
    public static let featureDimension = 1_024

    private let model: MLModel
    private let waveform: MLMultiArray
    private let provider: MLDictionaryFeatureProvider
    private let lock = NSLock()

    public init(modelURL: URL, computeUnits: TalkingHeadComputeUnits = .all) throws {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = computeUnits.coreMLValue
        do { model = try MLModel(contentsOf: modelURL, configuration: configuration) }
        catch { throw TalkingHeadError.inferenceFailed("Quality V3 音频模型加载失败：\(error.localizedDescription)") }
        waveform = try MLMultiArray(shape: [1, NSNumber(value: Self.windowSampleCount)], dataType: .float32)
        provider = try MLDictionaryFeatureProvider(dictionary: ["waveform": waveform])
    }

    public func encode(window: [Float]) throws -> [Float] {
        guard window.count == Self.windowSampleCount, window.allSatisfy(\.isFinite) else {
            throw TalkingHeadError.invalidConfiguration("音频窗口必须是 6480 个有限 Float")
        }
        lock.lock()
        defer { lock.unlock() }
        let input = waveform.dataPointer.bindMemory(to: Float.self, capacity: waveform.count)
        for index in window.indices { input[index] = window[index] }
        let prediction: MLFeatureProvider
        do { prediction = try model.prediction(from: provider) }
        catch { throw TalkingHeadError.inferenceFailed("Quality V3 音频编码：\(error.localizedDescription)") }
        guard let features = prediction.featureValue(for: "features")?.multiArrayValue else {
            throw TalkingHeadError.missingModelOutput("features")
        }
        let count = Self.outputFrameCount * Self.featureDimension
        guard features.count == count else {
            throw TalkingHeadError.inferenceFailed("Quality V3 features 形状不正确")
        }
        switch features.dataType {
        case .float16:
            let values = features.dataPointer.bindMemory(to: Float16.self, capacity: count)
            return (0..<count).map { Float(values[$0]) }
        case .float32:
            let values = features.dataPointer.bindMemory(to: Float.self, capacity: count)
            return (0..<count).map { values[$0] }
        default:
            throw TalkingHeadError.inferenceFailed("Quality V3 features 类型不支持")
        }
    }
}
