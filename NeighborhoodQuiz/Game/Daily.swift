import Foundation

/// The daily challenge: ten places in Manhattan, the same ten for everybody, once a day.
///
/// Manhattan because it is the one borough every player has, and a challenge half the
/// players could not open would not be the same for everybody. There is no server behind
/// it: the ten are worked out on the phone from the date, so every phone arrives at the
/// same answer on its own.
enum Daily {
    static let borough: Borough = .manhattan

    /// Today, as a count of days, by the calendar on the player's wall. The challenge
    /// turns over at their own midnight, so somebody in London gets each day's ten first.
    ///
    /// Always the Gregorian calendar whatever the phone is set to, so that a day has the
    /// same number everywhere.
    static func today(_ now: Date = Date(), in zone: TimeZone = .current) -> Int {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = zone
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0) ?? zone
        // The wall date read locally, then counted in a zone with no clock changes: a
        // day is not always twenty-four hours long, but its date is always one date.
        let date = local.dateComponents([.year, .month, .day], from: now)
        guard let midnight = utc.date(from: date) else { return 0 }
        return Int((midnight.timeIntervalSince1970 / 86_400).rounded(.down))
    }

    /// 21 December 2026, whose challenge is number 1.
    static let dayOne = 20_808

    /// What a day's challenge is called when it is shared.
    static func number(of day: Int) -> Int { day - dayOne + 1 }

    /// A day's ten, in the order they are asked.
    ///
    /// The borough is shuffled once and dealt out ten at a time, so four days running go
    /// through all forty before any comes round again. Sorted by name first, and shuffled
    /// here rather than by the standard library, because two versions of the app have to
    /// agree: the file's order may change with a re-fetch, and Swift does not promise
    /// that `shuffled` will always turn the same numbers into the same order.
    static func places(on day: Int) -> [Place] {
        let count = QuizRound.questionCount
        var deck = Place.all(in: borough).sorted { $0.name < $1.name }
        let hands = max(deck.count / count, 1)
        let hand = ((day % hands) + hands) % hands
        let deal = (day - hand) / hands

        var dice = Dice(seed: UInt64(bitPattern: Int64(deal)))
        for index in stride(from: deck.count - 1, to: 0, by: -1) {
            deck.swapAt(index, Int(dice.next() % UInt64(index + 1)))
        }
        return Array(deck.dropFirst(hand * count).prefix(count))
    }

    /// SplitMix64: the same numbers from the same seed, on every phone, for good.
    private struct Dice {
        private var state: UInt64

        init(seed: UInt64) { state = seed }

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    /// The round as a row of squares, one per question in order: which try found it, or
    /// that none did. Says how it went without saying what was asked, so it can be sent
    /// to somebody who has not played today's yet.
    static func squares(for round: QuizRound) -> String {
        round.marks.map { mark in
            switch mark {
            case 0: return "🟩"
            case 1: return "🟨"
            case 2: return "🟧"
            default: return "⬛"
            }
        }.joined()
    }
}

/// What the wallet remembers about the daily challenge: the last one started, how far it
/// got, and how many days running have been finished.
struct DailyLog: Equatable, Codable {
    /// The day the round belongs to.
    private(set) var day: Int?
    private(set) var round: QuizRound?
    private(set) var lastFinished: Int?
    private(set) var streak = 0

    /// A day's round as it stands: part-way, finished, or nothing if it is not started.
    ///
    /// Checked against the day's own ten, so a round saved before the map data changed is
    /// dropped rather than asked about places that have moved.
    func round(on today: Int) -> QuizRound? {
        guard day == today, let round, round.questions == Daily.places(on: today) else { return nil }
        return round
    }

    /// Whether a day's challenge has been played out.
    func isFinished(on today: Int) -> Bool { lastFinished == today }

    /// Days running, as of today. Yesterday's still counts, since today is not over.
    func streak(on today: Int) -> Int {
        guard let lastFinished, lastFinished == today || lastFinished == today - 1 else { return 0 }
        return streak
    }

    /// Writes down where a day's round has got to. Returns whether this is what finished
    /// it, which is true once a day however often it is called.
    mutating func keep(_ round: QuizRound, on day: Int) -> Bool {
        guard lastFinished != day else { return false }
        self.day = day
        self.round = round
        guard round.isFinished else { return false }
        streak = lastFinished == day - 1 ? streak + 1 : 1
        lastFinished = day
        return true
    }
}
