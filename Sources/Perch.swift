import Foundation

/// His session bubbles gather around him, small, in an arc: over his head, from one side to the other, or, hidden behind
/// an edge of the screen, around what shows of him there. (A column stood beside him, twice as high, over your work.) It
/// holds where they go, in his window: the arc goes with him when he moves aside, peeks out and goes back in.
struct Perch: Equatable {
    /// The edge he is behind, or stands on: (±1, 0) right or left, (0, -1) bottom, (0, 1) top (head down). The middle of
    /// the arc is opposite.
    var dir: CGPoint
    /// What the arc goes around: his head (bottom, top), or his body, arms included (sides).
    var body: CGRect
    /// How rounded it is.
    var round: CGFloat
    /// Where the bubbles may be: all of them whole on the screen while he waits behind the edge, as far in as he goes.
    var area: CGRect
    /// The side his bubbles are on (-1 left, +1 right), and whether their column runs down: the arc starts where the
    /// column does, so that its first bubbles, those that wait for you, stay the first ones.
    var side: CGFloat
    var downward: Bool
    /// On the screen, whole: how high he goes as he stands there. They stay above, so that nothing he does all day
    /// (he breathes, types, looks around) is under their glass, which would be rendered again each time.
    var clear: CGFloat?

    static let bead: CGFloat = 26, step: CGFloat = 30
    private static let space: CGFloat = 5

    /// Not the same arc, moved: they go there from this one, instead of being there at once.
    func turned(from p: Perch) -> Bool { dir != p.dir || side != p.side || (clear == nil) != (p.clear == nil) }

    /// The middle of each of `n` bubbles. As close to him as they fit, opposite the edge; those there is no room for
    /// on one side (his corner, the edge itself) go to the other.
    func places(_ n: Int) -> [CGPoint] {
        guard n > 0 else { return [] }
        let free = area.insetBy(dx: Self.bead / 2, dy: Self.bead / 2)
        if let clear, clear + Self.bead / 2 < free.maxY {
            var above = free
            above.origin.y = max(free.minY, clear + Self.bead / 2)
            above.size.height = free.maxY - above.minY
            let p = places(n, in: above)
            // (Too many for what is left over his head, tiny in a top corner: lower, rather than one over another.)
            if p.count == n, !zip(p, p.dropFirst()).contains(where: { hypot($0.x - $1.x, $0.y - $1.y) < Self.bead }) { return p }
        }
        return places(n, in: free)
    }

    private func places(_ n: Int, in free: CGRect) -> [CGPoint] {
        let long = CGFloat(n - 1) * Self.step
        var away = Self.bead / 2 + Self.space, best: (line: [CGPoint], from: Int, to: Int)?
        while away < 160 {
            let line = outline(away), top = line.count / 2
            if free.contains(line[top]) {
                var a = top, z = top
                while a > 0, free.contains(line[a - 1]) { a -= 1 }
                while z < line.count - 1, free.contains(line[z + 1]) { z += 1 }
                if best.map({ z - a > $0.to - $0.from }) ?? true { best = (line, a, z) }
                if CGFloat(z - a) >= long { break }
            }
            away += 2
        }
        guard let b = best else { return [] }
        // One point of the line per point of its length: an index is a distance.
        let step = min(Self.step, n > 1 ? CGFloat(b.to - b.from) / CGFloat(n - 1) : 0)
        let half = step * CGFloat(n - 1) / 2
        let middle = min(max(CGFloat(b.line.count / 2), CGFloat(b.from) + half), CGFloat(b.to) - half)
        return (0..<n).map { i in
            let p = b.line[min(b.to, max(b.from, Int((middle - half + step * CGFloat(i)).rounded())))]
            return CGPoint(x: p.x.rounded(), y: p.y.rounded())
        }
    }

    /// All around him, `away` points from him, a point of it every point: from behind the edge and back there, the
    /// way the bubbles follow each other. Its middle is opposite the edge.
    private func outline(_ away: CGFloat) -> [CGPoint] {
        let r = body.insetBy(dx: -away, dy: -away), k = min(round + away, r.width / 2, r.height / 2)
        // Worked out as if he came up from the bottom edge with his bubbles on his left, then turned.
        let up = dir.y != 0, w = up ? r.width : r.height, h = up ? r.height : r.width
        var half: [CGPoint] = []                // from the middle of the top to the middle of the bottom, by the left
        func line(_ a: CGPoint, _ b: CGPoint) {
            let d = hypot(b.x - a.x, b.y - a.y)
            for i in 0..<max(0, Int(d.rounded())) { half.append(CGPoint(x: a.x + (b.x - a.x) * CGFloat(i) / d, y: a.y + (b.y - a.y) * CGFloat(i) / d)) }
        }
        func turn(_ c: CGPoint, _ from: CGFloat) {
            let n = max(1, Int((k * .pi / 2).rounded()))
            for i in 0..<n {
                let t = from + .pi / 2 * CGFloat(i) / CGFloat(n)
                half.append(CGPoint(x: c.x + k * cos(t), y: c.y + k * sin(t)))
            }
        }
        line(CGPoint(x: 0, y: h / 2), CGPoint(x: k - w / 2, y: h / 2))
        turn(CGPoint(x: k - w / 2, y: h / 2 - k), .pi / 2)
        line(CGPoint(x: -w / 2, y: h / 2 - k), CGPoint(x: -w / 2, y: k - h / 2))
        turn(CGPoint(x: k - w / 2, y: k - h / 2), .pi)
        line(CGPoint(x: k - w / 2, y: -h / 2), CGPoint(x: 0, y: -h / 2))
        let all = half.reversed() + half.dropFirst().map { CGPoint(x: -$0.x, y: $0.y) }
        // `x` runs along the edge, from the side they start on; `y` goes away from the edge.
        return all.map { p in
            up ? CGPoint(x: r.midX - side * p.x, y: r.midY - dir.y * p.y)
                : CGPoint(x: r.midX - dir.x * p.y, y: r.midY + (downward ? -p.x : p.x))
        }
    }

    /// Where the words of one of them open: past the arc, beside it, never over another bubble nor over the cards that
    /// stand next to him (`cards`, null if there is none).
    func label(_ size: CGSize, for bead: CGRect, past arc: CGRect, cards: CGRect = .null) -> CGRect {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGRect {
            CGRect(x: max(area.minX, min(x, area.maxX - size.width)).rounded(), y: max(area.minY, min(y, area.maxY - size.height)).rounded(),
                   width: size.width, height: size.height)
        }
        let y = bead.midY - size.height / 2
        guard dir.y != 0 else { return at(dir.x > 0 ? arc.minX - 6 - size.width : arc.maxX + 6, y) }
        let x = bead.midX - size.width / 2, away = side < 0 ? arc.minX - 6 - size.width : arc.maxX + 6
        let past = at(x, dir.y < 0 ? arc.maxY + 6 : arc.minY - 6 - size.height)
        // In a top corner, the menu bar is right past it: beside the arc. A card in the way: over it, or else under it.
        var spots = [past, at(away, cards.isNull ? y : max(y, cards.maxY + 4))]
        if !cards.isNull { spots.append(at(away, cards.minY - 6 - size.height)) }
        return spots.first { !$0.intersects(arc) && !$0.intersects(cards) } ?? past
    }
}
