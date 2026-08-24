import Foundation

/// Identity-specific values produced by Ditto's source-image preparation step.
public struct TalkingHeadMotionStitchCalibration: Sendable {
    public let sourceKeypoints: [Float]
    public let sourceScale: Float
    public let sourcePitch: [Float]
    public let sourceYaw: [Float]
    public let sourceRoll: [Float]
    public let sourceTranslation: [Float]
    public let sourceExpression: [Float]
    public let transformedSource: [Float]
    public let factors: [Float]
    public let minimum: [Float]
    public let maximum: [Float]

    public init(
        sourceKeypoints: [Float],
        sourceScale: Float,
        sourcePitch: [Float],
        sourceYaw: [Float],
        sourceRoll: [Float],
        sourceTranslation: [Float],
        sourceExpression: [Float],
        transformedSource: [Float],
        factors: [Float],
        minimum: [Float],
        maximum: [Float]
    ) throws {
        let expected: [(String, [Float], Int)] = [
            ("sourceKeypoints", sourceKeypoints, 63),
            ("sourcePitch", sourcePitch, 66),
            ("sourceYaw", sourceYaw, 66),
            ("sourceRoll", sourceRoll, 66),
            ("sourceTranslation", sourceTranslation, 3),
            ("sourceExpression", sourceExpression, 63),
            ("transformedSource", transformedSource, 63),
            ("factors", factors, 5),
            ("minimum", minimum, 265),
            ("maximum", maximum, 265),
        ]
        for (name, values, count) in expected {
            guard values.count == count else {
                throw TalkingHeadError.invalidConfiguration("\(name) 应为 \(count) 个 Float")
            }
            guard values.allSatisfy(\.isFinite) else {
                throw TalkingHeadError.invalidConfiguration("\(name) 包含非有限数值")
            }
        }
        guard sourceScale.isFinite else {
            throw TalkingHeadError.invalidConfiguration("sourceScale 必须是有限数值")
        }
        guard zip(minimum, maximum).allSatisfy({ pair in pair.0 <= pair.1 }) else {
            throw TalkingHeadError.invalidConfiguration("Motion 的最小值不能大于最大值")
        }
        self.sourceKeypoints = sourceKeypoints
        self.sourceScale = sourceScale
        self.sourcePitch = sourcePitch
        self.sourceYaw = sourceYaw
        self.sourceRoll = sourceRoll
        self.sourceTranslation = sourceTranslation
        self.sourceExpression = sourceExpression
        self.transformedSource = transformedSource
        self.factors = factors
        self.minimum = minimum
        self.maximum = maximum
    }
}

public extension TalkingHeadMotionStitchCalibration {
    /// Loads the existing Ditto `.bin` calibration layout without relying on Bundle.main.
    static func load(from directory: URL) throws -> Self {
        func floats(_ name: String, count: Int) throws -> [Float] {
            let url = directory.appendingPathComponent("\(name).bin")
            let data: Data
            do { data = try Data(contentsOf: url) }
            catch { throw TalkingHeadError.invalidModelAsset("无法读取 \(url.path)：\(error.localizedDescription)") }
            guard data.count == count * MemoryLayout<Float>.size else {
                throw TalkingHeadError.invalidModelAsset("\(name).bin 大小不正确")
            }
            return data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        }

        return try Self(
            sourceKeypoints: floats("motion_x_s_info_kp_f32", count: 63),
            sourceScale: floats("motion_x_s_info_scale_f32", count: 1)[0],
            sourcePitch: floats("motion_x_s_info_pitch_f32", count: 66),
            sourceYaw: floats("motion_x_s_info_yaw_f32", count: 66),
            sourceRoll: floats("motion_x_s_info_roll_f32", count: 66),
            sourceTranslation: floats("motion_x_s_info_t_f32", count: 3),
            sourceExpression: floats("motion_x_s_info_exp_f32", count: 63),
            transformedSource: floats("motion_x_s_f32", count: 63),
            factors: floats("motion_use_d_factors_5_f32", count: 5),
            minimum: floats("motion_v_min_265_f32", count: 265),
            maximum: floats("motion_v_max_265_f32", count: 265)
        )
    }
}
