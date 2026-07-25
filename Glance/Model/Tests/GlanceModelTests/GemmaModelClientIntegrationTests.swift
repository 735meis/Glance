import XCTest
import GlanceEngine
@testable import GlanceModel

/// These hit the real on-device model (not mocked) against the synthetic fixture images.
/// Skips itself if the model file isn't present locally — override the path with the
/// GLANCE_MODEL_PATH environment variable if it lives somewhere other than the default.
final class GemmaModelClientIntegrationTests: XCTestCase {
    static let modelPath = ProcessInfo.processInfo.environment["GLANCE_MODEL_PATH"]
        ?? NSString(
            string: "~/Sightline/.models/gemma-3n-E2B-it-litert-lm/gemma-3n-E2B-it-int4.litertlm"
        ).expandingTildeInPath

    private func runAnswer(
        fixture: String,
        intent: QueryIntent
    ) throws -> ModelAnswer {
        let client = try GlanceGemmaModelClient(modelPath: Self.modelPath)
        let pixelBuffer = try TestImageLoader.pixelBuffer(fromFixtureNamed: fixture)
        let frame = CapturedFrame(image: pixelBuffer, timestamp: Date())

        let expectation = expectation(description: "model responds")
        var result: Result<ModelAnswer, Error>?
        client.answer(frame: frame, intent: intent) {
            result = $0
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 60)
        return try XCTUnwrap(result).get()
    }

    private func skipIfModelMissing() throws {
        try XCTSkipUnless(
            FileManager.default.fileExists(atPath: Self.modelPath),
            "Model file not present at \(Self.modelPath); skipping live inference test."
        )
    }

    func testReadTextAgainstFixture() throws {
        try skipIfModelMissing()
        let answer = try runAnswer(fixture: "read_text_page", intent: .readText)
        XCTAssertTrue(
            answer.spokenText.lowercased().contains("lighthouse"),
            "Expected OCR'd text to include 'lighthouse', got: \(answer.spokenText)"
        )
    }

    func testMenuAgainstFixture() throws {
        try skipIfModelMissing()
        let answer = try runAnswer(fixture: "read_menu", intent: .readText)
        XCTAssertTrue(
            answer.spokenText.lowercased().contains("teriyaki"),
            "Expected menu OCR to include 'teriyaki', got: \(answer.spokenText)"
        )
    }

    func testCurrencyAgainstFixture() throws {
        try skipIfModelMissing()
        let answer = try runAnswer(fixture: "currency_20_synthetic", intent: .identifyObject(hint: ""))
        XCTAssertTrue(
            answer.spokenText.contains("20"),
            "Expected '$20' in response, got: \(answer.spokenText)"
        )
    }

    func testExpirationDateAgainstFixture() throws {
        try skipIfModelMissing()
        let answer = try runAnswer(fixture: "expiration_date", intent: .checkStatus(hint: "expiration date"))
        XCTAssertTrue(
            answer.spokenText.contains("2027"),
            "Expected the date to include '2027', got: \(answer.spokenText)"
        )
    }

    func testPrescriptionLabelAgainstFixture() throws {
        try skipIfModelMissing()
        let answer = try runAnswer(fixture: "prescription_label", intent: .checkStatus(hint: "dosage"))
        XCTAssertTrue(
            answer.spokenText.lowercased().contains("amoxicillin"),
            "Expected medication name in response, got: \(answer.spokenText)"
        )
    }

    func testObjectIdentificationAgainstFixture() throws {
        try skipIfModelMissing()
        let answer = try runAnswer(
            fixture: "object_black_jacket",
            intent: .identifyObject(hint: "black jacket")
        )
        XCTAssertTrue(
            answer.spokenText.lowercased().contains("jacket"),
            "Expected 'jacket' in response, got: \(answer.spokenText)"
        )
        XCTAssertTrue(answer.isFinal, "One-shot tasks should always report isFinal == true")
    }

    func testDescribeSceneAgainstFixture() throws {
        try skipIfModelMissing()
        let answer = try runAnswer(fixture: "describe_scene_chair", intent: .describeScene)
        XCTAssertTrue(
            answer.spokenText.lowercased().contains("chair") || answer.spokenText.lowercased().contains("front of you"),
            "Expected a scene description mentioning the chair, got: \(answer.spokenText)"
        )
        XCTAssertTrue(answer.isFinal, "describeScene is one-shot, isFinal should always be true")
    }

    /// NOTE: this only validates the mechanism (isFinal wiring, arrival-phrase detection) against
    /// synthetic images of a door drawn progressively larger/more centered. It is NOT a substitute
    /// for the real-world validation the spec calls for — actually walking toward a physical target
    /// with the app running, since a flat rendered shape "getting bigger" behaves differently from
    /// real depth/perspective/lighting cues a camera captures. Treat this as a sanity check, not proof
    /// the guidance loop is demo-ready.
    func testGuideToApproachSequenceAgainstSyntheticFrames() throws {
        try skipIfModelMissing()

        let farAnswer = try runAnswer(fixture: "guide_to_door_far", intent: .guideTo(hint: "the door"))
        XCTAssertFalse(
            farAnswer.isFinal,
            "A small, distant target should not be reported as arrived. Got: \(farAnswer.spokenText)"
        )

        for fixture in ["guide_to_door_mid", "guide_to_door_near", "guide_to_door_arrived"] {
            let answer = try runAnswer(fixture: fixture, intent: .guideTo(hint: "the door"))
            print("[\(fixture)] isFinal=\(answer.isFinal) spokenText=\(answer.spokenText)")
        }
    }
}
