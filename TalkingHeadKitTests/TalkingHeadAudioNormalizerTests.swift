import AVFoundation
import XCTest
@testable import TalkingHeadKit

final class TalkingHeadAudioNormalizerTests: XCTestCase {
    func testStereo24kHzBecomesMono16kHzAndPreservesDuration() throws {
        let inputRate = 24_000.0
        let duration = 0.5
        let inputFrames = AVAudioFrameCount(inputRate * duration)
        let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: inputRate,
            channels: 2,
            interleaved: false
        )!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: inputFrames)!
        buffer.frameLength = inputFrames
        for frame in 0..<Int(inputFrames) {
            let time = Double(frame) / inputRate
            buffer.floatChannelData![0][frame] = Float(sin(2 * .pi * 220 * time))
            buffer.floatChannelData![1][frame] = Float(sin(2 * .pi * 440 * time))
        }

        let result = try TalkingHeadAudioNormalizer().normalize(buffer: buffer)

        XCTAssertEqual(result.sampleRate, 16_000)
        XCTAssertTrue(result.samples.allSatisfy(\.isFinite))
        XCTAssertEqual(result.duration, duration, accuracy: 2.0 / 16_000)
        XCTAssertGreaterThan(result.samples.map(abs).max() ?? 0, 0.1)
    }

    func testEmptyBufferIsRejected() throws {
        let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 16_000,
            channels: 1,
            interleaved: false
        )!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1)!
        XCTAssertThrowsError(try TalkingHeadAudioNormalizer().normalize(buffer: buffer)) { error in
            XCTAssertEqual(error as? TalkingHeadError, .emptyAudio)
        }
    }

    func testPCMRejectsNonFiniteSamples() {
        XCTAssertThrowsError(try TalkingHeadPCM(samples: [0, .nan]))
    }
}
