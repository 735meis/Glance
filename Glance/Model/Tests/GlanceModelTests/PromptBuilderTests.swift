import XCTest
import GlanceEngine
@testable import GlanceModel

final class PromptBuilderTests: XCTestCase {
    func testReadText() {
        let prompt = PromptBuilder.prompt(for: .readText).lowercased()
        XCTAssertTrue(prompt.contains("read all clearly visible text"))
        XCTAssertTrue(prompt.contains("do not summarize"))
        XCTAssertTrue(prompt.contains("full book page"))
    }

    func testIdentifyObjectEmptyHintMeansCurrency() {
        let prompt = PromptBuilder.prompt(for: .identifyObject(hint: ""))
        XCTAssertTrue(prompt.contains("denomination"))
        XCTAssertTrue(prompt.contains("multiple visible cues"))
        XCTAssertTrue(prompt.contains("instead of guessing"))
    }

    func testIdentifyObjectWithHint() {
        let prompt = PromptBuilder.prompt(for: .identifyObject(hint: "black jacket"))
        XCTAssertTrue(prompt.contains("black jacket"))
    }

    func testCheckStatusDosage() {
        let prompt = PromptBuilder.prompt(for: .checkStatus(hint: "dosage"))
        XCTAssertTrue(prompt.lowercased().contains("medication"))
        XCTAssertFalse(prompt.lowercased().contains("expiration"))
    }

    func testCheckStatusExpiration() {
        let prompt = PromptBuilder.prompt(for: .checkStatus(hint: "expiration date"))
        XCTAssertTrue(prompt.lowercased().contains("expiration"))
    }

    func testFollowUp() {
        let prompt = PromptBuilder.prompt(for: .followUp(question: "What color is this?"))
        XCTAssertTrue(prompt.contains("What color is this?"))
        XCTAssertTrue(prompt.lowercased().contains("one short sentence"))
    }

    func testDescribeScene() {
        let prompt = PromptBuilder.prompt(for: .describeScene)
        XCTAssertTrue(prompt.lowercased().contains("most prominent object"))
        XCTAssertTrue(prompt.contains("in front of you"))
    }

    func testGuideToIncludesHintAndArrivalPhrase() {
        let prompt = PromptBuilder.prompt(for: .guideTo(hint: "the black jacket"))
        XCTAssertTrue(prompt.contains("the black jacket"))
        XCTAssertTrue(prompt.contains("You have arrived at the black jacket."))
    }

    func testNavigateToNeverReachesModelInPractice() {
        // Contract-only case (Engine intercepts .navigateTo before GemmaModelClient); this just
        // confirms the switch stays exhaustive without crashing.
        XCTAssertFalse(PromptBuilder.prompt(for: .navigateTo(destination: "the pharmacy")).isEmpty)
    }
}
