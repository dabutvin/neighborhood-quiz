import Foundation

/// A round sent to a friend: the same ten places in the same order, and the score to beat.
///
/// All of it is in the link. There is no server to keep it on and no account to send it
/// from; the link is the round, written small, and whoever opens it has everything.
///
/// It can be played by somebody who has not bought the borough it is in. Being shown
/// around Queens by a friend is the best advertisement Queens has. It pays nothing and
/// sets no best, because the sender could otherwise open their own link and be paid for
/// ten answers they already know.
struct Challenge: Equatable, Sendable {
    let places: [Place]
    let score: Int

    init(places: [Place], score: Int) {
        self.places = places
        self.score = score
    }

    init(_ round: QuizRound) {
        self.init(places: round.questions, score: round.score)
    }

    /// The map it is played on: the one borough, or every borough it asks about.
    var sheet: MapSheet {
        let boroughs = Set(places.map(\.borough))
        if boroughs.count == 1, let only = boroughs.first { return .borough(only) }
        return .city(boroughs)
    }

    /// Where it is, for the line that goes with the link.
    var whereabouts: String {
        if case .borough(let borough) = sheet { return borough.name }
        return "across the city"
    }

    // MARK: - The link

    /// The page a link opens. It cannot be the App Store, which has nowhere to put the
    /// ten places, and it cannot be the app's own address, which does nothing on a phone
    /// without the app. `docs/play/index.html` is the page, and hands the code on.
    static let page = "https://dabutvin.github.io/neighborhood-quiz/play/"
    static let scheme = "nycquiz"

    /// After the `#`, which a browser keeps to itself: the code never reaches the site.
    var url: URL? { URL(string: Challenge.page + "#" + code) }

    /// `1`, the score in two digits, three digits a place — borough, then number — and
    /// four of check. The page reads the first part too, so the shape is shared with it.
    var code: String {
        let asked = places.map { place in
            let borough = Borough.allCases.firstIndex(of: place.borough) ?? 0
            return "\(borough)" + Challenge.padded(place.id)
        }.joined()
        return "1" + Challenge.padded(score) + asked + check
    }

    /// A link is typed on by the whole internet, so nothing in one is taken on trust:
    /// every number has to name a place this version has, and the check has to agree.
    init?(code: String) {
        let digits = Array(code)
        let count = QuizRound.questionCount
        guard digits.count == 3 + count * 3 + 4, digits[0] == "1",
              let score = Challenge.number(digits[1...2]),
              score <= count * (QuizRound.points.first ?? 0)
        else { return nil }

        var places: [Place] = []
        for index in 0..<count {
            let start = 3 + index * 3
            guard let slot = Challenge.number(digits[start...start]),
                  let id = Challenge.number(digits[(start + 1)...(start + 2)]),
                  Borough.allCases.indices.contains(slot)
            else { return nil }
            let borough = Borough.allCases[slot]
            guard borough.isDrawn, BoroughMap.of(borough).neighborhoods.indices.contains(id)
            else { return nil }
            places.append(Place(borough, id))
        }
        guard Set(places).count == count else { return nil }

        self.init(places: places, score: score)
        guard check == String(digits.suffix(4)) else { return nil }
    }

    /// Either address: the page's, or the app's own that the page hands on to.
    init?(url: URL) {
        let code: String?
        if url.scheme == Challenge.scheme {
            code = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "c" }?.value
        } else {
            code = url.fragment
        }
        guard let code else { return nil }
        self.init(code: code)
    }

    /// Made from the names rather than the numbers. A number is a place's position in the
    /// map file, and if a re-fetch ever moved them, an old link would quietly ask for ten
    /// different places; this way it is refused instead.
    private var check: String {
        var hash: UInt32 = 2_166_136_261
        for byte in ("\(score)|" + places.map(\.name).joined(separator: "|")).utf8 {
            hash = (hash ^ UInt32(byte)) &* 16_777_619
        }
        let hex = String((hash >> 16) ^ (hash & 0xFFFF), radix: 16)
        return String(repeating: "0", count: 4 - hex.count) + hex
    }

    private static func padded(_ number: Int) -> String {
        number < 10 ? "0\(number)" : "\(number)"
    }

    private static func number(_ digits: ArraySlice<Character>) -> Int? {
        guard digits.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return Int(String(digits))
    }
}
