import XCTest
@testable import NeighborhoodQuiz

/// The daily challenge: that every phone works out the same ten, and that they can be
/// played once.
final class DailyTests: XCTestCase {
    private let day = Daily.dayOne

    private func finished(on day: Int) -> QuizRound {
        var round = QuizRound(asking: Daily.places(on: day))
        while let wanted = round.current { _ = round.guess(wanted) }
        return round
    }

    // MARK: - The ten

    /// Written out, because the whole promise is that this list is the same on every
    /// phone and in every version. If this fails, a player who has updated is being asked
    /// different places from one who has not.
    func testTheFirstChallengeIsTheseTen() {
        XCTAssertEqual(Daily.places(on: day).map(\.name), [
            "Washington Heights", "Civic Center", "Turtle Bay", "East Village", "Battery Park City",
            "East Harlem", "Midtown", "West Harlem", "Sugar Hill", "Roosevelt Island",
        ])
    }

    func testTenDifferentPlacesInManhattan() {
        for day in (day - 10)...(day + 400) {
            let places = Daily.places(on: day)
            XCTAssertEqual(places.count, QuizRound.questionCount)
            XCTAssertEqual(Set(places).count, QuizRound.questionCount)
            XCTAssertTrue(places.allSatisfy { $0.borough == .manhattan })
        }
    }

    /// Day one starts a fresh deal, so the four days from it are the whole borough.
    func testFourDaysGoThroughAllForty() {
        let four = (0..<4).flatMap { Daily.places(on: day + $0) }
        XCTAssertEqual(Set(four), Set(Place.all(in: .manhattan)))
        XCTAssertNotEqual(Daily.places(on: day), Daily.places(on: day + 4))
    }

    // MARK: - The day

    func testTheDayIsTheOneOnTheWall() throws {
        let newYork = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let london = try XCTUnwrap(TimeZone(identifier: "Europe/London"))
        // 03:00 UTC on 22 December 2026: still the 21st in New York.
        let moment = Date(timeIntervalSince1970: Double(Daily.dayOne + 1) * 86_400 + 3 * 3_600)

        XCTAssertEqual(Daily.today(moment, in: newYork), Daily.dayOne)
        XCTAssertEqual(Daily.today(moment, in: london), Daily.dayOne + 1)
        XCTAssertEqual(Daily.number(of: Daily.dayOne), 1)
    }

    // MARK: - Once a day

    func testFinishingPaysOnceAndSetsNoBest() {
        let bank = Bank.staged(Wallet(balance: 10, rounds: 2))
        let round = finished(on: day)

        XCTAssertTrue(bank.keepDaily(round, on: day))
        XCTAssertFalse(bank.keepDaily(round, on: day), "a second time is not a second payment")

        XCTAssertEqual(bank.wallet.balance, 60)
        XCTAssertEqual(bank.wallet.rounds, 3)
        XCTAssertNil(bank.wallet.best(for: .borough(.manhattan)))
        XCTAssertTrue(bank.wallet.daily.isFinished(on: day))
        XCTAssertFalse(bank.wallet.daily.isFinished(on: day + 1))
    }

    /// Left part-way with a try spent, and the app closed: it is where it was.
    func testAnUnfinishedOneIsStillThereNextLaunch() throws {
        let suite = "DailyTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let places = Daily.places(on: day)
        var round = QuizRound(asking: places)
        _ = round.guess(places[0])
        _ = round.guess(places[5])
        Bank(defaults: defaults).keepDaily(round, on: day)

        let next = Bank(defaults: defaults).wallet
        XCTAssertEqual(next.daily.round(on: day), round)
        XCTAssertEqual(next.daily.round(on: day)?.triesLeft, 2)
        XCTAssertNil(next.daily.round(on: day + 1), "yesterday's is gone")
        XCTAssertEqual(next.balance, 0, "nothing is paid until it is finished")
    }

    /// Places that are not the day's ten — a map re-fetched under a saved round.
    func testARoundThatIsNotTheDaysIsDropped() {
        let bank = Bank.staged(Wallet())
        bank.keepDaily(QuizRound(asking: Daily.places(on: day + 1)), on: day)
        XCTAssertNil(bank.wallet.daily.round(on: day))
    }

    func testDaysRunningCountUpAndAMissedOneStartsAgain() {
        let bank = Bank.staged(Wallet())
        for offset in 0..<3 { bank.keepDaily(finished(on: day + offset), on: day + offset) }

        XCTAssertEqual(bank.wallet.daily.streak(on: day + 2), 3)
        XCTAssertEqual(bank.wallet.daily.streak(on: day + 3), 3, "today is not over yet")
        XCTAssertEqual(bank.wallet.daily.streak(on: day + 4), 0, "a day was missed")

        bank.keepDaily(finished(on: day + 4), on: day + 4)
        XCTAssertEqual(bank.wallet.daily.streak(on: day + 4), 1)
    }

    // MARK: - Sharing it

    func testTheSharedLineShowsHowItWentAndNamesNoPlace() {
        let places = Daily.places(on: day)
        var round = QuizRound(asking: places)
        _ = round.guess(places[0])
        _ = round.guess(places[9])
        _ = round.guess(places[1])
        for wrong in places[5...7] { _ = round.guess(wrong) }
        while let wanted = round.current { _ = round.guess(wanted) }

        XCTAssertEqual(Daily.squares(for: round), "🟩🟨⬛🟩🟩🟩🟩🟩🟩🟩")
        let text = AppStore.dailyText(day: day, round: round, url: nil)
        XCTAssertTrue(text.contains("#1"), text)
        XCTAssertTrue(text.contains(Money.text(43)), text)
        for place in places { XCTAssertFalse(text.contains(place.name), place.name) }
    }

    func testAnUnreadableChallengeDoesNotTakeTheMoneyWithIt() throws {
        let json = #"{"balance":70,"earned":90,"rounds":3,"bought":[],"daily":{"day":"x"}}"#
        let wallet = try JSONDecoder().decode(Wallet.self, from: Data(json.utf8))
        XCTAssertEqual(wallet.balance, 70)
        XCTAssertEqual(wallet.daily, DailyLog())
    }
}
