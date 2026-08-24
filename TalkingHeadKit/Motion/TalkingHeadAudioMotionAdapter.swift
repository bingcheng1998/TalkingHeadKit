import CoreML
import Foundation

public final class TalkingHeadAudioMotionAdapter: @unchecked Sendable {
    public static let frameCount = 5
    public static let featureDimension = 1_024

    private let model: MLModel
    private let input: MLMultiArray
    private let provider: MLDictionaryFeatureProvider
    private let lock = NSLock()

    public init(modelURL: URL, computeUnits: TalkingHeadComputeUnits = .all) throws {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = computeUnits.coreMLValue
        do { model = try MLModel(contentsOf: modelURL, configuration: configuration) }
        catch { throw TalkingHeadError.inferenceFailed("Audio Motion Adapter 加载失败：\(error.localizedDescription)") }
        input = try MLMultiArray(shape: [1, 5, 1024], dataType: .float32)
        provider = try MLDictionaryFeatureProvider(dictionary: ["features": input])
    }

    public func adapt(_ features: [Float], scale: Float = 0.40) throws -> [Float] {
        let count = Self.frameCount * Self.featureDimension
        guard features.count == count, features.allSatisfy(\.isFinite), scale.isFinite else {
            throw TalkingHeadError.invalidConfiguration("Adapter 输入必须是 5x1024 有限数值")
        }
        lock.lock()
        defer { lock.unlock() }
        let inputValues = input.dataPointer.bindMemory(to: Float.self, capacity: count)
        for index in features.indices { inputValues[index] = features[index] }
        let prediction: MLFeatureProvider
        do { prediction = try model.prediction(from: provider) }
        catch { throw TalkingHeadError.inferenceFailed("Audio Motion Adapter：\(error.localizedDescription)") }
        guard let corrected = prediction.featureValue(for: "adapted_features")?.multiArrayValue,
              corrected.count == count
        else { throw TalkingHeadError.missingModelOutput("adapted_features") }
        let correctedValue: (Int) -> Float
        switch corrected.dataType {
        case .float16:
            let values = corrected.dataPointer.bindMemory(to: Float16.self, capacity: count)
            correctedValue = { Float(values[$0]) }
        case .float32:
            let values = corrected.dataPointer.bindMemory(to: Float.self, capacity: count)
            correctedValue = { values[$0] }
        default:
            throw TalkingHeadError.inferenceFailed("Adapter 输出类型不支持")
        }
        return features.indices.map { features[$0] + scale * (correctedValue($0) - features[$0]) }
    }
}
