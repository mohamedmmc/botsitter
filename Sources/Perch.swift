import Foundation

/// Hidden behind an edge of the screen, only the top of his head or a hand shows: his session bubbles gather around
/// it, small, in an arc from one side of the edge to the other, instead of a column standing over your work. It holds
/// where they go, in his window: the arc goes with him when he peeks out and back in.
struct Perch: Equatable {
    /// The edge he is behind: (±1, 0) right or left, (0, -1) bottom, (0, 1) top (head down).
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

    static let bead: CGFloat = 26, step: CGFloat = 30
    private static let space: CGFloat = 5

    /// The middle of each of `n` bubbles. As close to him as they fit, opposite the edge; those there is no room for
    /// on one side (his corner, the edge itself) go to the other.
    func places(_ n: Int) -> [CGPoint] {
        guard n > 0 else { return [] }
        let free = area.insetBy(dx: Self.bead / 2, dy: Self.bead / 2), long = CGFloat(n - 1) * Self.step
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

    /// Where the words of one of them open: past the arc, beside it, never over another bubble.
    func label(_ size: CGSize, for bead: CGRect, past arc: CGRect) -> CGRect {
        var f = CGRect(origin: .zero, size: size)
        if dir.y != 0 {
            f.origin = CGPoint(x: bead.midX - size.width / 2, y: dir.y < 0 ? arc.maxY + 6 : arc.minY - 6 - size.height)
        } else {
            f.origin = CGPoint(x: dir.x > 0 ? arc.minX - 6 - size.width : arc.maxX + 6, y: bead.midY - size.height / 2)
        }
        f.origin.x = max(area.minX, min(f.minX, area.maxX - size.width)).rounded()
        f.origin.y = max(area.minY, min(f.minY, area.maxY - size.height)).rounded()
        return f
    }
}
