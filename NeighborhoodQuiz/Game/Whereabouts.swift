import Foundation

/// Where a place is, in words: what it is next to, and the streets that run through it.
///
/// For practising the ones a round got wrong. Worked out from the map rather than written
/// by hand, for all two hundred and fifty places, so it can only say what the map shows —
/// and the streets are the part worth learning, since they are the only names on the map
/// while a question is being asked.
enum Whereabouts {
    /// The whole line, or nothing for a place the map can say nothing about.
    static func text(for place: Place) -> String {
        let beside = neighbors(of: place).map { "\($0.side.rawValue) of \($0.name)" }
        let through = streets(in: place)
        var lines: [String] = []
        if !beside.isEmpty {
            let joined = list(beside)
            lines.append(joined.prefix(1).uppercased() + joined.dropFirst() + ".")
        }
        if !through.isEmpty {
            lines.append("Look for \(list(through)).")
        }
        return lines.joined(separator: " ")
    }

    /// Which side of a neighbour the place is on. As the map is drawn, so that north in
    /// Manhattan is uptown, which is what anybody there means by it.
    enum Side: String, CaseIterable {
        case north, northeast, east, southeast, south, southwest, west, northwest

        /// The one a direction is nearest to.
        init(x: Double, y: Double) {
            let eighths = Int((atan2(x, y) / (.pi / 4)).rounded())
            self = Side.allCases[(eighths + 8) % 8]
        }
    }

    // MARK: - Next to

    /// Up to three places it shares the most edge with, the longest first.
    ///
    /// Walks the place's own outline and asks at each step which other place is just over
    /// the line. The outlines were thinned one at a time and no longer meet exactly, so
    /// "just over the line" is within a short block.
    static func neighbors(of place: Place) -> [(name: String, side: Side)] {
        let plane = Plane(place.borough)
        let areas = BoroughMap.of(place.borough).neighborhoods
        let mine = areas[place.id].rings.map(plane.points)
        // Only the ones near enough to touch: measuring against the whole borough is
        // what would make this slow.
        let near = Box(areas[place.id].rings.joined()).grown(by: 0.002)
        let others = areas.indices
            .filter { $0 != place.id && Box(areas[$0].rings.joined()).meets(near) }
            .map { (name: areas[$0].name, rings: areas[$0].rings.map(plane.points)) }

        let steps = mine.flatMap { walk($0, every: 40) }

        var touching: [Int: [Step]] = [:]
        for step in steps {
            var nearest: (index: Int, distance: Double)?
            for (index, other) in others.enumerated() {
                let away = other.rings.map { distance(from: step.point, to: $0) }.min() ?? .infinity
                if away < 90, away < nearest?.distance ?? .infinity { nearest = (index, away) }
            }
            if let nearest { touching[nearest.index, default: []].append(step) }
        }

        return touching
            // A corner is not a border.
            .filter { $0.value.count >= 4 }
            .sorted { ($0.value.count, others[$1.key].name) > ($1.value.count, others[$0.key].name) }
            .prefix(3)
            .map { index, edge in
                // Which way the shared edge faces, all told, and so which way the
                // neighbour is; this place is on the other side of it. The edge rather
                // than the two middles, because places are long and crooked: Harlem's
                // middle is north of East Harlem's, and Harlem is west of East Harlem.
                let x = edge.map(\.out.x).reduce(0, +), y = edge.map(\.out.y).reduce(0, +)
                return (others[index].name, Side(x: -x, y: -y))
            }
    }

    // MARK: - Running through it

    /// Up to three streets with the most of themselves inside, the bigger ones first,
    /// since those are the ones named on the map from furthest out.
    static func streets(in place: Place) -> [String] {
        let plane = Plane(place.borough)
        let map = BoroughMap.of(place.borough)
        let rings = map.neighborhoods[place.id].rings.map(plane.points)

        var inside: [String: Double] = [:]
        let near = Box(map.neighborhoods[place.id].rings.joined())
        for road in map.roads where !road.name.isEmpty && Box(road.coordinates).meets(near) {
            let weight: Double
            switch road.kind {
            case .avenue: weight = 3
            case .major: weight = 1.5
            case .side: weight = 0.5
            }
            let line = plane.points(road.coordinates)
            for (a, b) in zip(line, line.dropFirst()) {
                let length = hypot(b.x - a.x, b.y - a.y)
                let pieces = max(Int(length / 60), 1)
                for piece in 0..<pieces {
                    let t = (Double(piece) + 0.5) / Double(pieces)
                    let point = Point(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
                    if contains(point, rings) {
                        inside[road.name, default: 0] += weight * length / Double(pieces)
                    }
                }
            }
        }
        return inside.filter { $0.value > 150 }
            .sorted { ($0.value, $1.key) > ($1.value, $0.key) }
            .prefix(3).map(\.key)
    }

    // MARK: - Measuring

    struct Point { var x, y: Double }

    /// The smallest box around some coordinates, in degrees. For ruling things out before
    /// anything is measured.
    private struct Box {
        var west = Double.infinity, east = -Double.infinity
        var south = Double.infinity, north = -Double.infinity

        init(_ coordinates: some Sequence<Coordinate>) {
            for coordinate in coordinates {
                west = min(west, coordinate.longitude)
                east = max(east, coordinate.longitude)
                south = min(south, coordinate.latitude)
                north = max(north, coordinate.latitude)
            }
        }

        func grown(by margin: Double) -> Box {
            var box = self
            box.west -= margin
            box.east += margin
            box.south -= margin
            box.north += margin
            return box
        }

        func meets(_ other: Box) -> Bool {
            west <= other.east && other.west <= east && south <= other.north && other.south <= north
        }
    }

    /// Metres, near enough across one borough, turned the way its map is drawn.
    private struct Plane {
        let turn: Double

        init(_ borough: Borough) { turn = borough.gridBearingDegrees * .pi / 180 }

        func points(_ coordinates: [Coordinate]) -> [Point] {
            coordinates.map {
                let x = ($0.longitude + 74) * 111_320 * cos(40.7 * .pi / 180)
                let y = ($0.latitude - 40.7) * 110_900
                return Point(x: x * cos(turn) - y * sin(turn), y: x * sin(turn) + y * cos(turn))
            }
        }
    }

    /// A point on an outline, and the way out of the place from there.
    private struct Step { var point, out: Point }

    /// Steps along a closed ring, evenly spread, so a long straight side counts for as
    /// much as a crooked one the same length.
    private static func walk(_ ring: [Point], every stride: Double) -> [Step] {
        guard let first = ring.first else { return [] }
        let sides = Array(zip(ring, ring.dropFirst() + [first]))
        // Positive for a ring that runs anticlockwise, whose outside is on the right.
        let hand: Double = sides.reduce(0) { $0 + $1.0.x * $1.1.y - $1.1.x * $1.0.y } > 0 ? 1 : -1
        return sides.flatMap { a, b in
            let length = hypot(b.x - a.x, b.y - a.y)
            let pieces = Int((length / stride).rounded())
            let out = Point(x: hand * (b.y - a.y) / length, y: hand * (a.x - b.x) / length)
            return (0..<pieces).map { piece in
                let t = (Double(piece) + 0.5) / Double(pieces)
                return Step(point: Point(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t), out: out)
            }
        }
    }

    private static func distance(from point: Point, to ring: [Point]) -> Double {
        guard let first = ring.first else { return .infinity }
        var best = Double.infinity
        for (a, b) in zip(ring, ring.dropFirst() + [first]) {
            let dx = b.x - a.x, dy = b.y - a.y
            let along = dx * dx + dy * dy
            let t = along == 0 ? 0 : min(max(((point.x - a.x) * dx + (point.y - a.y) * dy) / along, 0), 1)
            best = min(best, hypot(point.x - a.x - dx * t, point.y - a.y - dy * t))
        }
        return best
    }

    private static func contains(_ point: Point, _ rings: [[Point]]) -> Bool {
        var inside = false
        for ring in rings {
            guard var previous = ring.last else { continue }
            for next in ring {
                if (next.y > point.y) != (previous.y > point.y),
                   point.x < (previous.x - next.x) * (point.y - next.y) / (previous.y - next.y) + next.x {
                    inside.toggle()
                }
                previous = next
            }
        }
        return inside
    }

    private static func list(_ items: [String]) -> String {
        guard items.count > 1, let last = items.last else { return items.first ?? "" }
        return items.dropLast().joined(separator: ", ") + " and " + last
    }
}
