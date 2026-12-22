import XCTest
@testable import NeighborhoodQuiz

/// What practice says about where a place is. It is worked out rather than written, so
/// what is checked is some of it against the city and all of it against itself.
final class WhereaboutsTests: XCTestCase {
    private func place(_ name: String, in borough: Borough) throws -> Place {
        try XCTUnwrap(Place.all(in: borough).first { $0.name == name }, name)
    }

    private func side(_ name: String, of other: String, in borough: Borough) throws -> Whereabouts.Side? {
        Whereabouts.neighbors(of: try place(name, in: borough)).first { $0.name == other }?.side
    }

    func testItKnowsItsWayAround() throws {
        XCTAssertEqual(try side("Flatiron", of: "NoMad", in: .manhattan), .south)
        XCTAssertEqual(try side("Turtle Bay", of: "Murray Hill", in: .manhattan), .north)
        XCTAssertEqual(try side("Harlem", of: "East Harlem", in: .manhattan), .west)
        XCTAssertEqual(try side("Brooklyn Heights", of: "Downtown Brooklyn", in: .brooklyn), .west)
        XCTAssertEqual(try side("Sunnyside", of: "Woodside", in: .queens), .west)
    }

    func testItNamesTheStreetsThatRunThrough() throws {
        XCTAssertTrue(Whereabouts.streets(in: try place("Flatiron", in: .manhattan)).contains("Broadway"))
        XCTAssertTrue(Whereabouts.streets(in: try place("Sunnyside", in: .queens)).contains("Queens Boulevard"))
    }

    func testEveryPlaceHasSomethingToSay() {
        for borough in Borough.drawn {
            for place in Place.all(in: borough) {
                let text = Whereabouts.text(for: place)
                XCTAssertTrue(text.contains("Look for "), "\(place.name): \(text)")
                XCTAssertFalse(
                    Whereabouts.neighbors(of: place).contains { $0.name == place.name },
                    "\(place.name) is next to itself"
                )
            }
        }
    }

    /// If SoHo is south of a place, that place is north of SoHo. The two are measured
    /// from different outlines, so they may differ by one point of the compass.
    func testNeighborsAgreeWithEachOther() {
        let sides = Whereabouts.Side.allCases
        for borough in Borough.drawn {
            var said: [String: Whereabouts.Side] = [:]
            for place in Place.all(in: borough) {
                for (name, side) in Whereabouts.neighbors(of: place) { said["\(place.name)|\(name)"] = side }
            }
            for (pair, side) in said {
                let names = pair.split(separator: "|")
                guard let back = said["\(names[1])|\(names[0])"],
                      let here = sides.firstIndex(of: side), let there = sides.firstIndex(of: back)
                else { continue }
                let apart = (here - there + 8) % 8
                XCTAssertTrue((3...5).contains(apart), "\(pair): \(side) one way and \(back) the other")
            }
        }
    }
}
