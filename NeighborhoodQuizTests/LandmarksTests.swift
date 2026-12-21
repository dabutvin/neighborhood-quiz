import XCTest
@testable import NeighborhoodQuiz

/// Which places a round is drawn from, and what somewhere new pays.
final class LandmarksTests: XCTestCase {
    /// A name misspelled here would quietly drop out of the list, so every one is held
    /// to the data — and each borough needs more than a round's worth to draw from.
    func testEveryLandmarkIsARealPlace() {
        for borough in Borough.drawn {
            let names = Landmarks.names(in: borough)
            XCTAssertEqual(Set(names).count, names.count, "\(borough.name) lists one twice")
            XCTAssertEqual(
                Set(Landmarks.places(in: borough).map(\.name)), Set(names),
                "\(borough.name) lists a place its map does not have"
            )
            if !borough.isFree {
                XCTAssertGreaterThan(names.count, QuizRound.questionCount, borough.name)
            }
        }
    }

    func testABrandNewPlayersRoundOpensOnEasyOnes() {
        let easy = Set(Landmarks.places(in: .manhattan))
        for _ in 0..<50 {
            let round = Landmarks.round(for: Wallet())
            XCTAssertEqual(round.questions.count, QuizRound.questionCount)
            XCTAssertEqual(Set(round.questions).count, QuizRound.questionCount, "none asked twice")
            XCTAssertTrue(round.questions.prefix(Landmarks.openers).allSatisfy(easy.contains))
        }
    }

    func testAfterThatManhattanIsAllOfManhattan() {
        let wallet = Wallet(balance: 30, rounds: 1)
        var asked: Set<Place> = []
        for _ in 0..<200 { asked.formUnion(Landmarks.round(for: wallet).questions) }
        XCTAssertEqual(asked, Set(Place.all(in: .manhattan)))
    }

    func testANewBoroughAsksOnlyLandmarksUntilItIsNotNew() {
        let bank = Bank.staged(Wallet(balance: 200, rounds: 5))
        XCTAssertTrue(bank.buy(.queens))
        XCTAssertTrue(bank.play(.queens))
        let known = Set(Landmarks.places(in: .queens))

        for _ in 0..<Wallet.welcomeRounds {
            XCTAssertTrue(Landmarks.round(for: bank.wallet).questions.allSatisfy(known.contains))
            bank.earn(10, on: .borough(.queens))
        }

        var asked: Set<Place> = []
        for _ in 0..<200 { asked.formUnion(Landmarks.round(for: bank.wallet).questions) }
        XCTAssertGreaterThan(asked.count, known.count)
    }

    // MARK: - Paid double

    func testANewBoroughPaysDoubleForThreeRoundsAndTheBestIsTheScore() {
        let queens = Wallet.Pick.borough(.queens)
        let bank = Bank.staged(Wallet(balance: 200, rounds: 5, bought: [.queens]))
        XCTAssertEqual(bank.wallet.welcomeLeft(queens), 3)

        for _ in 0..<4 { bank.earn(20, on: queens) }

        XCTAssertEqual(bank.wallet.balance, 200 + 40 * 3 + 20)
        XCTAssertEqual(bank.wallet.earned, bank.wallet.balance)
        XCTAssertEqual(bank.wallet.best(for: queens), 20, "the score, not the pay")
        XCTAssertEqual(bank.wallet.welcomeLeft(queens), 0)
        XCTAssertEqual(bank.wallet.rounds, 9)
    }

    func testNowhereElseHasAWelcome() {
        let wallet = Wallet(balance: 0, bought: [.queens])
        XCTAssertFalse(wallet.isNewHere(.borough(.manhattan)))
        XCTAssertFalse(wallet.isNewHere(.anywhere))
        XCTAssertFalse(wallet.isNewHere(.borough(.bronx)), "not bought")
    }

    /// A wallet from before visits were counted: somebody good at Queens knows it, and
    /// somebody who tried Brooklyn and left is new to it still. The money is untouched.
    func testAnOlderWalletIsWelcomedWhereItNeverSettled() throws {
        let json = """
        {"balance":70,"earned":870,"rounds":30,"bought":["queens","brooklyn"],
         "bests":{"manhattan":48,"queens":45,"brooklyn":5}}
        """
        let wallet = try JSONDecoder().decode(Wallet.self, from: Data(json.utf8))

        XCTAssertEqual(wallet.balance, 70)
        XCTAssertFalse(wallet.isNewHere(.borough(.queens)))
        XCTAssertEqual(wallet.welcomeLeft(.borough(.brooklyn)), 3)
    }
}
