import XCTest
import GlanceEngine
@testable import GlanceModel

final class ResponseParserTests: XCTestCase {
    func testPassesThroughCleanAnswer() {
        let answer = ResponseParser.parse("That is a $20 bill.", intent: .identifyObject(hint: ""))
        XCTAssertEqual(answer.spokenText, "That is a $20 bill.")
        XCTAssertEqual(answer.displayText, answer.spokenText)
    }

    func testStripsPreamble() {
        let answer = ResponseParser.parse("Based on the image, that is a $20 bill.", intent: .identifyObject(hint: ""))
        XCTAssertEqual(answer.spokenText, "that is a $20 bill.")
    }

    func testCapsToTwoSentences() {
        let raw = "The date is March 2027. It was printed clearly. Here is some extra detail. And more."
        let answer = ResponseParser.parse(raw, intent: .checkStatus(hint: "expiration date"))
        XCTAssertEqual(answer.spokenText, "The date is March 2027. It was printed clearly.")
    }

    func testReadTextPreservesAFullPageInsteadOfCappingSentences() {
        let raw = """
        First sentence. Second sentence. Third sentence. Fourth sentence. \
        Fifth sentence with the final line of the page.
        """
        let answer = ResponseParser.parse(raw, intent: .readText)
        XCTAssertEqual(answer.spokenText, raw)
        XCTAssertTrue(answer.spokenText.contains("Fifth sentence"))
    }

    func testDetectsUncertaintyAndReturnsHonestFailure() {
        let answer = ResponseParser.parse(
            "I'm not sure, I don't see any clear text in this image.",
            intent: .readText
        )
        XCTAssertEqual(answer.spokenText, "I couldn't read that clearly, try moving closer.")
    }

    func testEmptyResponseTreatedAsFailure() {
        let answer = ResponseParser.parse("   ", intent: .readText)
        XCTAssertEqual(answer.spokenText, "I couldn't read that clearly, try moving closer.")
    }

    func testOneShotTasksAreAlwaysFinal() {
        XCTAssertTrue(ResponseParser.parse("That is a $20 bill.", intent: .identifyObject(hint: "")).isFinal)
        XCTAssertTrue(ResponseParser.parse("A chair is in front of you.", intent: .describeScene).isFinal)
        XCTAssertTrue(ResponseParser.parse("The dosage is 500mg.", intent: .checkStatus(hint: "dosage")).isFinal)
    }

    func testGuideToIsNotFinalWhileStillGuiding() {
        let answer = ResponseParser.parse(
            "Turn slightly left and keep walking.",
            intent: .guideTo(hint: "the black jacket")
        )
        XCTAssertFalse(answer.isFinal)
    }

    func testGuideToIsFinalOnArrivalPhrase() {
        let answer = ResponseParser.parse(
            "You have arrived at the black jacket.",
            intent: .guideTo(hint: "the black jacket")
        )
        XCTAssertTrue(answer.isFinal)
    }

    func testGuideToUncertainFrameDoesNotFalselyEndTheLoop() {
        // A garbled/uncertain frame during guidance should keep the loop going, not
        // accidentally look like arrival just because it fell back to a fixed message.
        let answer = ResponseParser.parse(
            "I'm not sure what I'm looking at.",
            intent: .guideTo(hint: "the black jacket")
        )
        XCTAssertFalse(answer.isFinal)
    }
}
