import CoreML
import Foundation

/// Converts generated Nx265 Ditto motion into renderer-ready Nx21x3 keypoints.
/// Calls are serialized because Core ML input buffers are intentionally reused.
public final class TalkingHeadMotionStitch: @unchecked Sendable {
    private let model: MLModel
    private let calibration: TalkingHeadMotionStitchCalibration
    private let source: MLMultiArray
    private let driving: MLMultiArray
    private let lock = NSLock()

    public init(
        modelURL: URL,
        calibration: TalkingHeadMotionStitchCalibration,
        computeUnits: TalkingHeadComputeUnits = .cpuOnly
    ) throws {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = computeUnits.coreMLValue
        do { model = try MLModel(contentsOf: modelURL, configuration: configuration) }
        catch { throw TalkingHeadError.inferenceFailed("MotionStitch 模型加载失败：\(error.localizedDescription)") }
        self.calibration = calibration
        source = try MLMultiArray(shape: [1, 21, 3], dataType: .float32)
        driving = try MLMultiArray(shape: [1, 21, 3], dataType: .float32)
    }

    /// Use for independent clips. Applies Ditto's 3-frame smoothing before clipping.
    public func process(rawMotion: [Float]) throws -> [Float] {
        let postprocessed = try TalkingHeadMotionMath.postprocess(rawMotion, calibration: calibration)
        return try stitch(transformed: TalkingHeadMotionMath.transformFrames(postprocessed, calibration: calibration))
    }

    /// Use after the continuous generator has already performed seam-aware smoothing.
    public func processIncrementallySmoothed(rawMotion: [Float]) throws -> [Float] {
        guard !rawMotion.isEmpty, rawMotion.count % 265 == 0, rawMotion.allSatisfy(\.isFinite) else {
            throw TalkingHeadError.invalidConfiguration("raw motion 必须是有限数值组成的 Nx265")
        }
        let clipped = TalkingHeadMotionMath.clip(rawMotion, calibration: calibration)
        return try stitch(transformed: TalkingHeadMotionMath.transformFrames(clipped, calibration: calibration))
    }

    private func stitch(transformed: [Float]) throws -> [Float] {
        lock.lock()
        defer { lock.unlock() }
        let sourcePointer = source.dataPointer.bindMemory(to: Float.self, capacity: 63)
        for index in 0..<63 { sourcePointer[index] = calibration.transformedSource[index] }
        let drivingPointer = driving.dataPointer.bindMemory(to: Float.self, capacity: 63)
        var result: [Float] = []
        result.reserveCapacity(transformed.count)
        for offset in stride(from: 0, to: transformed.count, by: 63) {
            for index in 0..<63 { drivingPointer[index] = transformed[offset + index] }
            let provider = try MLDictionaryFeatureProvider(dictionary: ["kp_source": source, "kp_driving": driving])
            let prediction: MLFeatureProvider
            do { prediction = try model.prediction(from: provider) }
            catch { throw TalkingHeadError.inferenceFailed("MotionStitch：\(error.localizedDescription)") }
            guard let array = prediction.featureValue(for: "kp_out")?.multiArrayValue, array.count == 63 else {
                throw TalkingHeadError.missingModelOutput("kp_out")
            }
            switch array.dataType {
            case .float16:
                let values = array.dataPointer.bindMemory(to: Float16.self, capacity: 63)
                result.append(contentsOf: (0..<63).map { Float(values[$0]) })
            case .float32:
                let values = array.dataPointer.bindMemory(to: Float.self, capacity: 63)
                result.append(contentsOf: (0..<63).map { values[$0] })
            default:
                throw TalkingHeadError.inferenceFailed("MotionStitch 输出类型不支持：\(array.dataType.rawValue)")
            }
        }
        return result
    }
}
