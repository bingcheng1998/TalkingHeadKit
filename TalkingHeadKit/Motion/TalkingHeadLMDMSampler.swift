import CoreML
import Darwin
import Foundation

/// 50-step DDIM motion sampler. CPU-only is the accepted iPhone numerical baseline.
public final class TalkingHeadLMDMSampler: @unchecked Sendable {
    public static let frameCount = 80
    public static let motionDimension = 265
    public static let conditionDimension = 1_103
    public static let stepCount = 50

    private let model: MLModel
    private let x: MLMultiArray
    private let condFrame: MLMultiArray
    private let condition: MLMultiArray
    private let time: MLMultiArray
    private let alphaNextSqrt: [Float]
    private let sigma: [Float]
    private let coefficient: [Float]
    private let lock = NSLock()
    private var sessionNoise: [Float]?

    public init(modelURL: URL, computeUnits: TalkingHeadComputeUnits = .cpuOnly) throws {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = computeUnits.coreMLValue
        do { model = try MLModel(contentsOf: modelURL, configuration: configuration) }
        catch { throw TalkingHeadError.inferenceFailed("LMDM 模型加载失败：\(error.localizedDescription)") }
        x = try MLMultiArray(shape: [1, 80, 265], dataType: .float32)
        condFrame = try MLMultiArray(shape: [1, 265], dataType: .float32)
        condition = try MLMultiArray(shape: [1, 80, 1103], dataType: .float32)
        time = try MLMultiArray(shape: [1], dataType: .int32)
        (alphaNextSqrt, sigma, coefficient) = Self.ddimSchedule()
    }

    /// Production sampling uses a fresh x_T for each clip and one DDIM noise tensor per session.
    public func predict(conditionValues: [Float], keypointCondition: [Float]) throws -> [Float] {
        lock.lock()
        defer { lock.unlock() }
        var generator = SystemRandomNumberGenerator()
        if sessionNoise == nil {
            sessionNoise = Self.gaussian(count: 49 * Self.valueCount, using: &generator)
        }
        return try run(
            conditionValues: conditionValues,
            keypointCondition: keypointCondition,
            initialX: Self.gaussian(count: Self.valueCount, using: &generator),
            noise: sessionNoise!,
            alpha: alphaNextSqrt,
            sigma: sigma,
            coefficient: coefficient,
            captureTrace: false
        )
    }

    /// Deterministic entry point for numerical regression and reproducible exports.
    public func predictDeterministic(
        conditionValues: [Float],
        keypointCondition: [Float],
        initialX: [Float],
        stepNoise: [Float]
    ) throws -> [Float] {
        lock.lock()
        defer { lock.unlock() }
        return try run(
            conditionValues: conditionValues,
            keypointCondition: keypointCondition,
            initialX: initialX,
            noise: stepNoise,
            alpha: alphaNextSqrt,
            sigma: sigma,
            coefficient: coefficient,
            captureTrace: false
        )
    }

    func predictTrace(
        conditionValues: [Float], keypointCondition: [Float], initialX: [Float],
        stepNoise: [Float], schedule: [Float]
    ) throws -> [Float] {
        guard schedule.count == 49 * 3 else {
            throw TalkingHeadError.invalidConfiguration("LMDM schedule 必须是 49x3")
        }
        lock.lock()
        defer { lock.unlock() }
        return try run(
            conditionValues: conditionValues,
            keypointCondition: keypointCondition,
            initialX: initialX,
            noise: stepNoise,
            alpha: (0..<49).map { schedule[$0 * 3] },
            sigma: (0..<49).map { schedule[$0 * 3 + 1] },
            coefficient: (0..<49).map { schedule[$0 * 3 + 2] },
            captureTrace: true
        )
    }

    private static var valueCount: Int { frameCount * motionDimension }

    private func run(
        conditionValues: [Float], keypointCondition: [Float], initialX: [Float], noise: [Float],
        alpha: [Float], sigma: [Float], coefficient: [Float], captureTrace: Bool
    ) throws -> [Float] {
        guard conditionValues.count == Self.frameCount * Self.conditionDimension,
              keypointCondition.count == Self.motionDimension,
              initialX.count == Self.valueCount,
              noise.count == 49 * Self.valueCount,
              conditionValues.allSatisfy(\.isFinite), keypointCondition.allSatisfy(\.isFinite),
              initialX.allSatisfy(\.isFinite), noise.allSatisfy(\.isFinite)
        else { throw TalkingHeadError.invalidConfiguration("LMDM 输入 tensor 形状或数值无效") }
        let conditionPointer = condition.dataPointer.bindMemory(to: Float.self, capacity: condition.count)
        let kpPointer = condFrame.dataPointer.bindMemory(to: Float.self, capacity: condFrame.count)
        let xValues = x.dataPointer.bindMemory(to: Float.self, capacity: x.count)
        for index in conditionValues.indices { conditionPointer[index] = conditionValues[index] }
        for index in keypointCondition.indices { kpPointer[index] = keypointCondition[index] }
        for index in initialX.indices { xValues[index] = initialX[index] }
        var trace: [Float] = []
        if captureTrace { trace.reserveCapacity(Self.stepCount * Self.valueCount) }

        for step in 0..<Self.stepCount {
            time[0] = NSNumber(value: Int32(999 - step * 20))
            let (predictedNoise, predictedStart) = try predictStep()
            guard predictedNoise.count == Self.valueCount, predictedStart.count == Self.valueCount else {
                throw TalkingHeadError.inferenceFailed("LMDM 输出形状不正确")
            }
            let noiseValue = try floatReader(predictedNoise)
            let startValue = try floatReader(predictedStart)
            if step == Self.stepCount - 1 {
                for index in 0..<Self.valueCount { xValues[index] = startValue(index) }
            } else {
                let noiseOffset = step * Self.valueCount
                for index in 0..<Self.valueCount {
                    xValues[index] = startValue(index) * alpha[step]
                        + noiseValue(index) * coefficient[step]
                        + noise[noiseOffset + index] * sigma[step]
                }
            }
            if captureTrace { trace.append(contentsOf: (0..<Self.valueCount).map { xValues[$0] }) }
        }
        return captureTrace ? trace : (0..<Self.valueCount).map { xValues[$0] }
    }

    private func predictStep() throws -> (MLMultiArray, MLMultiArray) {
        let provider = try MLDictionaryFeatureProvider(dictionary: [
            "x": x, "cond_frame": condFrame, "cond": condition, "time_cond": time,
        ])
        let prediction: MLFeatureProvider
        do { prediction = try model.prediction(from: provider) }
        catch { throw TalkingHeadError.inferenceFailed("LMDM step：\(error.localizedDescription)") }
        guard let noise = prediction.featureValue(for: "pred_noise")?.multiArrayValue else {
            throw TalkingHeadError.missingModelOutput("pred_noise")
        }
        guard let start = prediction.featureValue(for: "x_start")?.multiArrayValue else {
            throw TalkingHeadError.missingModelOutput("x_start")
        }
        return (noise, start)
    }

    private func floatReader(_ array: MLMultiArray) throws -> (Int) -> Float {
        switch array.dataType {
        case .float16:
            let values = array.dataPointer.bindMemory(to: Float16.self, capacity: array.count)
            return { Float(values[$0]) }
        case .float32:
            let values = array.dataPointer.bindMemory(to: Float.self, capacity: array.count)
            return { values[$0] }
        default:
            throw TalkingHeadError.inferenceFailed("LMDM 输出类型不支持")
        }
    }

    static func ddimSchedule() -> ([Float], [Float], [Float]) {
        let steps = 1_000, cosineS = 0.008
        var raw = [Double](repeating: 0, count: steps + 1)
        for index in 0...steps {
            let value = (Double(index) / Double(steps) + cosineS) / (1 + cosineS) * .pi / 2
            raw[index] = pow(cos(value), 2)
        }
        let normalization = raw[0]
        raw = raw.map { $0 / normalization }
        var cumulative = [Double](repeating: 0, count: steps)
        var product = 1.0
        for index in 0..<steps {
            product *= 1 - min(0.999, max(0, 1 - raw[index + 1] / raw[index]))
            cumulative[index] = product
        }
        var alpha: [Float] = [], sigma: [Float] = [], coefficient: [Float] = []
        for step in 0..<49 {
            let current = 999 - step * 20, next = current - 20
            let a = cumulative[current], nextA = cumulative[next]
            let s = sqrt((1 - a / nextA) * (1 - nextA) / (1 - a))
            alpha.append(Float(sqrt(nextA)))
            sigma.append(Float(s))
            coefficient.append(Float(sqrt(max(0, 1 - nextA - s * s))))
        }
        return (alpha, sigma, coefficient)
    }

    private static func gaussian<T: RandomNumberGenerator>(count: Int, using generator: inout T) -> [Float] {
        var output = [Float](repeating: 0, count: count)
        var index = 0
        while index < count {
            let u1 = max(Double.random(in: 0..<1, using: &generator), Double.leastNonzeroMagnitude)
            let u2 = Double.random(in: 0..<1, using: &generator)
            let radius = sqrt(-2 * log(u1)), angle = 2 * Double.pi * u2
            output[index] = Float(radius * cos(angle))
            if index + 1 < count { output[index + 1] = Float(radius * sin(angle)) }
            index += 2
        }
        return output
    }
}
