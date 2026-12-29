#if DEBUG
import AVFoundation
import XCTest
@testable import iMetrics

final class VoiceTests: XCTestCase {
    func testSpeakerPatternHasThreeBoundedPulses() throws {
        let buffer = try XCTUnwrap(VoiceCapture.speakerPattern())
        let channel = try XCTUnwrap(buffer.floatChannelData?[0])
        XCTAssertEqual(buffer.format.sampleRate, 48000)
        XCTAssertEqual(buffer.frameLength, 72000)
        for start in [0, 24000, 48000] {
            let pulse = UnsafeBufferPointer(start: channel + start, count: 12000)
            let gap = UnsafeBufferPointer(start: channel + start + 12000, count: 12000)
            XCTAssertTrue(pulse.contains { abs($0) > 0.15 })
            XCTAssertTrue(pulse.allSatisfy { abs($0) <= 0.2 })
            XCTAssertTrue(gap.allSatisfy { $0 == 0 })
        }
    }

    func testBuiltInRouteOnly() {
        XCTAssertTrue(VoiceCapture.validRoute(inputs: [.builtInMic], outputs: [.builtInSpeaker]))
        XCTAssertFalse(VoiceCapture.validRoute(inputs: [.headsetMic], outputs: [.builtInSpeaker]))
        XCTAssertFalse(VoiceCapture.validRoute(inputs: [.builtInMic], outputs: [.headphones]))
        XCTAssertFalse(VoiceCapture.validRoute(inputs: [.builtInMic], outputs: [.builtInSpeaker, .airPlay]))
        XCTAssertFalse(VoiceCapture.validRoute(inputs: [], outputs: []))
    }

    private func review(_ signal: (Int) -> Float) throws -> Bool {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 8000, channels: 1))
        let input = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 32000))
        input.frameLength = 32000
        let data = try XCTUnwrap(input.floatChannelData?[0])
        for i in 0..<32000 { data[i] = signal(i) }
        let samples = try XCTUnwrap(VoiceSamples(rate: 8000))
        samples.append(input)
        return samples.review() != nil
    }

    func testRejectsNonSpeechArtifacts() throws {
        XCTAssertFalse(try review { $0 < 8000 ? 0 : 0.2 }, "DC offset")
        XCTAssertFalse(try review { $0 == 8900 || $0 == 15000 ? 0.7 : 0 }, "Two clicks")
        XCTAssertFalse(try review { $0 < 8000 ? 0 : ($0 % 2 == 0 ? 1 : -1) }, "Clipping")
    }

    func testPlaybackRequiresSustainedSignalAboveRoomNoise() throws {
        func tone(_ i: Int, _ amplitude: Float) -> Float {
            amplitude * sin(Float(i) * 2 * .pi * 250 / 8000)
        }
        XCTAssertFalse(try review { tone($0, $0 < 8000 ? 0.02 : 0.03) })
        XCTAssertTrue(try review { tone($0, $0 < 8000 ? 0.02 : 0.08) })
        XCTAssertFalse(try review { $0 == 31999 ? .nan : tone($0, $0 < 8000 ? 0 : 0.08) })
        XCTAssertFalse(try review { tone($0, $0 >= 8000 && $0 / 320 % 3 == 0 ? 0.08 : 0) })
    }

    func testFourSecondBuffer() throws {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 8000, channels: 1))
        let chunk = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8000))
        chunk.frameLength = 8000
        let channel = try XCTUnwrap(chunk.floatChannelData?[0])
        func feed(_ samples: VoiceSamples, _ value: Float) {
            for i in 0..<8000 { channel[i] = i % 32 < 16 ? value : -value }
            samples.append(chunk)
        }
        let sound = try XCTUnwrap(VoiceSamples(rate: 8000))
        feed(sound, 0)
        feed(sound, 0.2)
        feed(sound, 0.3)
        XCTAssertNil(sound.review())
        feed(sound, 0)
        feed(sound, .nan)
        XCTAssertEqual(sound.review()?.frameLength, 32000)
        for level: Float in [0, 0.3, .nan] {
            let samples = try XCTUnwrap(VoiceSamples(rate: 8000))
            for _ in 0..<4 { feed(samples, level) }
            XCTAssertNil(samples.review())
        }
        XCTAssertNil(VoiceSamples(rate: 0))
    }
}
#endif
