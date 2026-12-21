import Foundation

/// The places in each borough somebody is likeliest to know, and when a round sticks to
/// them.
///
/// A borough's data holds everywhere, Bergen Beach alongside Coney Island, and a round
/// drawn evenly from it is a fair test of somebody who knows the borough and a wall to
/// somebody who has just arrived. Players bought a borough, scored five or fifteen where
/// they were used to forty, and went back to Manhattan for good. So the first rounds
/// somewhere new ask about the places with a chance of being known.
///
/// Manhattan's are the ones players find first go most often, read off the counting. The
/// other boroughs have not been played enough to say, so theirs are a judgement.
enum Landmarks {
    /// How many of a brand-new player's first round are easy ones, asked first.
    static let openers = 3

    static func names(in borough: Borough) -> [String] {
        switch borough {
        case .manhattan:
            return [
                "Times Square", "Midtown", "Upper West Side", "Upper East Side", "Harlem",
                "Financial District", "Hell's Kitchen", "SoHo",
            ]
        case .brooklyn:
            return [
                "Coney Island", "Park Slope", "Williamsburg", "Greenpoint", "DUMBO",
                "Brooklyn Heights", "Red Hook", "Bushwick", "Bay Ridge", "Fort Greene",
                "Downtown Brooklyn", "Prospect Heights", "Bedford-Stuyvesant", "Brighton Beach",
            ]
        case .queens:
            return [
                "Astoria", "Long Island City", "Flushing", "Forest Hills", "Jackson Heights",
                "Jamaica", "Sunnyside", "Woodside", "Ridgewood", "Rockaway Beach",
                "Howard Beach", "Bayside", "Far Rockaway", "Corona",
            ]
        case .bronx:
            return [
                "Riverdale", "City Island", "Mott Haven", "Fordham", "Co-op City",
                "Hunts Point", "Throgs Neck", "Belmont", "Pelham Bay", "Woodlawn",
                "Concourse", "Parkchester", "Wakefield", "Highbridge",
            ]
        case .statenIsland:
            return [
                "St. George", "Tottenville", "Great Kills", "South Beach", "New Dorp",
                "Stapleton", "Todt Hill", "Port Richmond", "Midland Beach", "Mariners Harbor",
                "Rosebank", "Charleston", "West Brighton", "Richmondtown",
            ]
        }
    }

    static func places(in borough: Borough) -> [Place] {
        let wanted = Set(names(in: borough))
        return Place.all(in: borough).filter { wanted.contains($0.name) }
    }

    /// The round the wallet has asked for.
    ///
    /// Somewhere new, all ten come from the well-known list, which is short enough that
    /// places come round again over the first few rounds — which is how they get learned.
    /// A brand-new player's round is the whole of Manhattan, but opens on easy ones: most
    /// of the players who gave up did it before answering anything.
    static func round(for wallet: Wallet) -> QuizRound {
        switch wallet.pick {
        case .anywhere:
            return QuizRound(askingAbout: wallet.playable.flatMap(Place.all(in:)))
        case .borough(let borough):
            if wallet.isNewHere(wallet.pick) {
                return QuizRound(askingAbout: places(in: borough))
            }
            let all = Place.all(in: borough)
            guard wallet.rounds == 0 else { return QuizRound(askingAbout: all) }
            let first = Array(places(in: borough).shuffled().prefix(openers))
            let rest = all.filter { !first.contains($0) }.shuffled()
            return QuizRound(asking: Array((first + rest).prefix(QuizRound.questionCount)))
        }
    }
}
