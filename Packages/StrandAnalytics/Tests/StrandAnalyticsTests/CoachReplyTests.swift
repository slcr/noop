import XCTest
@testable import StrandAnalytics

final class CoachReplyTests: XCTestCase {
    func testOneBubbleAParagraph() {
        XCTAssertEqual(CoachReply.bubbles("Morning!\n\nYour charge is **72**.\nGo for it.\n\n\n---\n\nSleep by 23:00."),
                       ["Morning!", "Your charge is **72**.\nGo for it.", "Sleep by 23:00."])
        XCTAssertEqual(CoachReply.bubbles(""), [])
    }

    func testListsStayWhole() {
        let list = "Your plan:\n\n1. Warm up\n\n2. Squats\n\n   Keep it light.\n\n3. Stretch"
        XCTAssertEqual(CoachReply.bubbles(list + "\n\nHave fun."), [list, "Have fun."])
        XCTAssertEqual(CoachReply.bubbles("Good day.\n\n- One\n- Two"), ["Good day.", "- One\n- Two"])
    }

    func testAListOfParagraphsBecomesOneBubbleAnItem() {
        let long = String(repeating: "word ", count: 20) + "end"
        XCTAssertEqual(CoachReply.bubbles("Today:\n\n- **Lift:** \(long)\n- Rest\n  - early"),
                       ["Today:", "**Lift:** \(long)", "Rest\n  - early"])
        XCTAssertEqual(CoachReply.bubbles("### Plan\n- \(long)\n\n- Rest\n\nBye"), ["### Plan\n\n\(long)", "Rest", "Bye"])
        XCTAssertEqual(CoachReply.bubbles("1. \(long)\n2. Rest"), ["1. \(long)", "2. Rest"])
    }

    func testHeadingsAndTablesStayWithTheirContent() {
        let table = "### Week\n\n| Day | Plan |\n|---|---|\n| Mon | Rest |"
        XCTAssertEqual(CoachReply.bubbles(table + "\n\nDone."), [table, "Done."])
        XCTAssertEqual(CoachReply.bubbles("**Today**\n\nRest."), ["**Today**\n\nRest."])
    }

    func testCodeFencesAreNotSplit() {
        XCTAssertEqual(CoachReply.bubbles("A\n\n```\none\n\ntwo\n```"), ["A", "```\none\n\ntwo\n```"])
    }

    func testMemoriesAreTakenOut() {
        let r = CoachReply.memories(in: "Got it.\n\n<<remember: Trains before 7 am>>\n<<Remember: Left knee is sore >>")
        XCTAssertEqual(r.text, "Got it.")
        XCTAssertEqual(r.facts, ["Trains before 7 am", "Left knee is sore"])
    }

    func testAMarkerStillArrivingIsHidden() {
        for tail in ["<<", "<<rem", "<<remember:", "<<remember: Trains bef"] {
            let r = CoachReply.memories(in: "Got it.\n\n" + tail)
            XCTAssertEqual(r.text, "Got it.", tail)
            XCTAssertEqual(r.facts, [], tail)
        }
        XCTAssertEqual(CoachReply.memories(in: "a << b").text, "a << b")
    }
}
