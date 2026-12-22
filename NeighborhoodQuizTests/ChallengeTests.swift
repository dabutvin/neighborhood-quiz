import XCTest
@testable import NeighborhoodQuiz

/// The link a round is sent in: that it comes back as the same round, and that anything
/// else is turned away.
final class ChallengeTests: XCTestCase {
    private func challenge(_ boroughs: [Borough] = [.queens], score: Int = 38) -> Challenge {
        let pool = boroughs.flatMap { Place.all(in: $0).suffix(QuizRound.questionCount / boroughs.count) }
        return Challenge(places: Array(pool), score: score)
    }

    func testALinkComesBackAsTheSameRound() throws {
        for sent in [challenge(), challenge([.manhattan, .statenIsland], score: 0), challenge(score: 50)] {
            XCTAssertEqual(Challenge(code: sent.code), sent)
            XCTAssertEqual(Challenge(url: try XCTUnwrap(sent.url)), sent, "from the page")
            let app = try XCTUnwrap(URL(string: "\(Challenge.scheme)://play?c=\(sent.code)"))
            XCTAssertEqual(Challenge(url: app), sent, "handed on by the page")
        }
    }

    /// The page reads the score and the boroughs out of the code, so its shape is a
    /// promise to a file that no compiler checks.
    func testTheCodeIsTheShapeThePageReads() {
        let code = challenge(score: 7).code
        XCTAssertEqual(code.count, 37)
        XCTAssertTrue(code.hasPrefix("107" + "2"), "version, score, then Queens")
        XCTAssertNotNil(code.range(of: "^1[0-9]{32}[0-9a-f]{4}$", options: .regularExpression), code)
    }

    func testAnythingElseIsTurnedAway() throws {
        let good = challenge().code
        var swapped = Array(good)
        swapped[2] = swapped[2] == "9" ? "8" : "9"
        let bad = [
            "", "1", good + "0", String(good.dropLast()), "2" + good.dropFirst(),
            String(swapped),
            "199" + good.dropFirst(3),
            "138" + String(repeating: "999", count: 10) + "0000",
            "138" + String(repeating: "000", count: 10) + "0000",
            "1٣٨" + good.dropFirst(3),
        ]
        for code in bad { XCTAssertNil(Challenge(code: code), code) }
        XCTAssertNil(Challenge(url: try XCTUnwrap(URL(string: "nycquiz://play"))))
        XCTAssertNil(Challenge(url: try XCTUnwrap(URL(string: Challenge.page))))
    }

    func testItIsPlayedOnTheMapItAsksAbout() {
        XCTAssertEqual(challenge().sheet, .borough(.queens))
        XCTAssertEqual(challenge().whereabouts, "Queens")
        XCTAssertEqual(challenge([.queens, .bronx]).sheet, .city([.queens, .bronx]))
        XCTAssertEqual(challenge([.queens, .bronx]).whereabouts, "across the city")
    }

    func testSendingARoundSendsItsQuestionsAndItsScore() {
        var round = QuizRound(asking: challenge().places)
        while let wanted = round.current { _ = round.guess(wanted) }
        XCTAssertEqual(Challenge(round), challenge(score: 50))
    }
}

/// What practice is offered on.
final class PracticePlacesTests: XCTestCase {
    func testTheOnesNeverFoundComeFirstAndTheOnesFoundFirstTryAreLeftOut() {
        let places = Array(Place.all(in: .manhattan).prefix(8))
        var round = QuizRound(asking: Array(places.prefix(4)))
        _ = round.guess(places[0])
        _ = round.guess(places[7]); _ = round.guess(places[1])
        for wrong in places[5...7] { _ = round.guess(wrong) }
        _ = round.guess(places[3])

        XCTAssertEqual(round.shaky, [places[2], places[1]])
    }
}
