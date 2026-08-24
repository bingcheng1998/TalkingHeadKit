import Darwin
import Foundation

enum TalkingHeadMotionMath {
    static func postprocess(_ raw: [Float], calibration: TalkingHeadMotionStitchCalibration) throws -> [Float] {
        try validate(raw)
        let frameCount = raw.count / 265
        var result = raw
        for frame in 0..<frameCount {
            let lower = max(0, frame - 1)
            let upper = min(frameCount, frame + 2)
            for dimension in 0..<202 {
                var sum: Float = 0
                for sample in lower..<upper { sum += raw[sample * 265 + dimension] }
                result[frame * 265 + dimension] = sum / Float(upper - lower)
            }
        }
        return clip(result, calibration: calibration)
    }

    static func clip(_ values: [Float], calibration: TalkingHeadMotionStitchCalibration) -> [Float] {
        values.indices.map { index in
            let dimension = index % 265
            return min(calibration.maximum[dimension], max(calibration.minimum[dimension], values[index]))
        }
    }

    static func transformFrames(
        _ motion: [Float],
        calibration c: TalkingHeadMotionStitchCalibration
    ) throws -> [Float] {
        try validate(motion)
        let first = Array(motion[0..<265])
        let frameCount = motion.count / 265
        let sourceYawDegree = bin66(c.sourceYaw)
        let sourcePitchDegree = bin66(c.sourcePitch)
        let driven = Set([6, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20])
        var output: [Float] = []
        output.reserveCapacity(frameCount * 63)

        for frame in 0..<frameCount {
            let offset = frame * 265
            let pitchRaw = Array(motion[(offset + 1)..<(offset + 67)])
            let yawRaw = Array(motion[(offset + 67)..<(offset + 133)])
            let rollRaw = Array(motion[(offset + 133)..<(offset + 199)])
            let translationRaw = Array(motion[(offset + 199)..<(offset + 202)])
            let expressionRaw = Array(motion[(offset + 202)..<(offset + 265)])
            let pitch = relative(c.sourcePitch, pitchRaw, Array(first[1..<67]), c.factors[1])
            let yaw = relative(c.sourceYaw, yawRaw, Array(first[67..<133]), c.factors[2])
            let roll = relative(c.sourceRoll, rollRaw, Array(first[133..<199]), c.factors[3])
            let translation = relative(c.sourceTranslation, translationRaw, Array(first[199..<202]), c.factors[4])
            var expression = relative(c.sourceExpression, expressionRaw, Array(first[202..<265]), c.factors[0])
            for keypoint in 0..<21 where !driven.contains(keypoint) {
                for axis in 0..<3 { expression[keypoint * 3 + axis] = c.sourceExpression[keypoint * 3 + axis] }
            }
            let pitchDegree = bin66(pitch) + 2
            let yawDegree = bin66(yaw)
            let rollDegree = bin66(roll)
            let deltaYaw = yawDegree - sourceYawDegree
            let deltaPitch = pitchDegree - sourcePitchDegree
            if deltaYaw > 0 {
                expression[33] += deltaYaw * 0.26 * 0.0007
                expression[45] += deltaYaw * 0.26 * 0.001
            } else {
                expression[33] += deltaYaw * 0.26 * 0.001
                expression[45] += deltaYaw * 0.26 * 0.0007
            }
            expression[34] -= deltaPitch * 0.28 * 0.001
            expression[46] -= deltaPitch * 0.28 * 0.001
            output.append(contentsOf: transform(
                keypoints: c.sourceKeypoints, scale: c.sourceScale,
                pitch: pitchDegree, yaw: yawDegree, roll: rollDegree,
                translation: translation, expression: expression
            ))
        }
        return output
    }

    private static func validate(_ motion: [Float]) throws {
        guard !motion.isEmpty, motion.count % 265 == 0, motion.allSatisfy(\.isFinite) else {
            throw TalkingHeadError.invalidConfiguration("raw motion 必须是有限数值组成的 Nx265")
        }
    }

    private static func relative(_ source: [Float], _ raw: [Float], _ first: [Float], _ factor: Float) -> [Float] {
        source.indices.map { source[$0] + (raw[$0] - first[$0]) * factor }
    }

    private static func bin66(_ values: [Float]) -> Float {
        guard values.count == 66 else { return values[0] }
        let maximum = values.max() ?? 0
        let exponentials = values.map { expf($0 - maximum) }
        let total = exponentials.reduce(0, +)
        return (0..<66).reduce(Float(0)) { $0 + Float($1) * exponentials[$1] / total } * 3 - 97.5
    }

    private static func transform(
        keypoints: [Float], scale: Float, pitch: Float, yaw: Float, roll: Float,
        translation: [Float], expression: [Float]
    ) -> [Float] {
        let p = pitch * .pi / 180, y = yaw * .pi / 180, r = roll * .pi / 180
        let cp = cosf(p), sp = sinf(p), cy = cosf(y), sy = sinf(y), cr = cosf(r), sr = sinf(r)
        let rotation: [Float] = [
            cr * cy, cr * sy * sp - sr * cp, cr * sy * cp + sr * sp,
            sr * cy, sr * sy * sp + cr * cp, sr * sy * cp - cr * sp,
            -sy, cy * sp, cy * cp,
        ]
        var result = [Float](repeating: 0, count: 63)
        for index in 0..<21 {
            let base = index * 3, x = keypoints[base], y = keypoints[base + 1], z = keypoints[base + 2]
            result[base] = (rotation[0] * x + rotation[1] * y + rotation[2] * z + expression[base]) * scale + translation[0]
            result[base + 1] = (rotation[3] * x + rotation[4] * y + rotation[5] * z + expression[base + 1]) * scale + translation[1]
            result[base + 2] = (rotation[6] * x + rotation[7] * y + rotation[8] * z + expression[base + 2]) * scale
        }
        return result
    }
}
