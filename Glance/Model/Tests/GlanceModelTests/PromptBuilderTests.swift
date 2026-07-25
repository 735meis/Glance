import XCTest
import GlanceEngine
@testable import GlanceModel

final class PromptBuilderTests: XCTestCase {
    func testReadText() {
        XCTAssertTrue(PromptBuilder.prompt(for: .readText).lowercased().contains("read the visible text"))
    }

    func testIdentifyObjectEmptyHintMeansCurrency() {
        let prompt = PromptBuilder.prompt(for: .identifyObject(hint: ""))
        XCTAssertTrue(prompt.contains("denomination"))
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
