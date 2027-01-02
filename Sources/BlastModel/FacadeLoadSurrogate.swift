import Foundation
import simd

/// A district's envelope loads in seconds, without running the air (roadmap, Horizons 2): each
/// component's peak load and impulse from its geometry alone (how far it is from the charge, how
/// squarely it faces it, and how many buildings stand in the way), Kingery–Bulmash's reflected
/// and incident values corrected by a few terms fitted to BombCAD's own district runs
/// (docs/surrogate-first-look.md). The loads go into the same SDOF damage as a run's histories
/// (`EnvelopeDamageAssessment`), as a triangular pulse of that peak and impulse.
///
/// It is an estimate, never a run: the blast's channelling down streets, its reflections off the
/// buildings behind and its diffraction round corners are in it only as far as the fitted terms
/// carry them on average.
public enum FacadeLoadSurrogate {
    /// What a component's load is predicted from.
    public struct Features: Sendable, Equatable {
        /// From the charge to the middle of the component's outer face, m.
        public var distanceM: Double
        /// The outer face's normal against the direction to the charge: 1 facing it squarely, 0
        /// side-on, −1 facing away.
        public var cosIncidence: Double
        /// Other buildings the line from the charge passes through on its way, over the ground
        /// (`Raster.sight`).
        public var buildingsCrossed: Int
        /// How far that line runs inside other buildings, m.
        public var blockedM: Double
        /// How high the ground between rises above the straight line from the ground under the
        /// charge to the ground under the component, m: a hill in the way.
        public var ridgeM: Double
        /// The ground under the component above the ground under the charge, m.
        public var groundRiseM: Double
        /// The middle of the component above the ground beneath it, m.
        public var heightM: Double
        /// How far behind the last building in the way the component stands, m (0 with none).
        public var shadowM: Double
        /// The open air in front of it: how far straight out from its face before another
        /// building or the ground, m, up to `Raster.frontReachM`.
        public var frontM: Double
        /// The knife edge in the way (emmettl/bombcad-work#4): of the cells along the line that
        /// hold other buildings or blocks, the one whose top stands highest above the line for its
        /// distances (the most over √(1/a + 1/b), a and b its distances from the charge and from
        /// the component): how far that top stands above the line, m, negative where the line
        /// clears it; −∞ with nothing under the line at all.
        public var edgeM: Double = -.infinity
        /// That edge's distances along the line from the charge and to the component, m.
        public var edgeFromChargeM: Double = 0
        public var edgeToTargetM: Double = 0
        /// That edge's top above the ground under it, m.
        public var edgeTopM: Double = 0
        /// How far that edge's obstruction reaches to the nearer side of the line, square to it in
        /// plan, at the line's height (`Raster.edgeSideReachM` at most), m; 0 where the line clears it.
        public var edgeSideM: Double = 0
        /// That edge's obstruction's width across the line, square to it in plan at the line's
        /// height (its reach to both sides, each `Raster.edgeSideReachM` at most), m; 0 where the
        /// line clears it. Measured, not a term (emmettl/bombcad-work#56: a narrow obstacle, such
        /// as Beirut's grain silos, shields far less than a city block close in).
        public var edgeWidthM: Double = 0
        /// The top of the last building in the way (the one `shadowM` is measured from) above the
        /// ground under it, m; 0 with none.
        public var lastTopM: Double = 0
        /// A street the line runs down: the line's last stretch before the component with walls
        /// on both sides of it within `Raster.canyonReachM` (`Raster.canyon`), its length, m, and
        /// the lower side's mean height over it, m; 0 with none.
        public var canyonM: Double = 0
        public var canyonHeightM: Double = 0
        /// Whether that knife edge is a barrier wall's, one of the scene's fixed blocks
        /// (`Raster`'s owners below −1), for `Coefficients.BarrierShielding` (emmettl/bombcad-work#117).
        public var edgeIsBarrier = false
        /// How open the charge's surroundings are: the median, over `Raster.openRays` plan
        /// directions, of how far the air runs from the charge before another building or the
        /// ground (`Raster.openReach`), m, up to `Raster.openReachM`. The same for every component
        /// of one charge, so the estimates measure it once per charge and set it here; NaN where it
        /// was not measured. Only `Coefficients.CloseIn.shielding` reads it
        /// (emmettl/bombcad-work#56: behind buildings close in, a charge in a street loads the
        /// façades far less than the branch's open-façade ratio, a charge in the open about as much).
        public var chargeOpenM: Double = .nan
        /// The learned field model's peak over the surrogate's for this component at the estimate's
        /// yield (emmettl/bombcad-work#67, `LearnedField.PeakMap.adjusted`): `predict` multiplies
        /// its peak by it. 1, which changes nothing to the bit, unless the option is on and this is
        /// a ground-floor façade strip the model reads; at a yield drawn away from the estimate's
        /// the same ratio is kept.
        public var learnedPeakFactor: Double = 1
        /// Where that peak is the model's and its own scatter is asked for
        /// (`LearnedField.Estimator.scatter`, emmettl/bombcad-work#69): the log-SD of its peak by
        /// scaled distance, which the glass's and the walls' chances draw for this strip's peak
        /// in place of the surrogate's. nil, which changes nothing, otherwise.
        public var learnedPeakScatter: [LearnedField.Scatter.Band]? = nil
        /// The charge's centre above the ground under it, m: with the charge raised high enough for
        /// its mass, `base` takes the blast as an air burst's (`HeightOfBurst`). 0, a surface burst,
        /// which changes nothing, where it was not measured.
        public var chargeHeightM: Double = 0
        /// The outer face's normal against the direction to the charge in plan, as `cosIncidence`
        /// but level: how squarely the face meets a Mach front running along the ground. nil where
        /// it was not measured (`cosIncidence` stands for it).
        public var planCosIncidence: Double? = nil
    }

    /// The buildings' blocks on a plan grid, for following a straight line from the charge
    /// through them.
    public struct Raster: Sendable {
        public let origin: SIMD2<Float>
        public let cell: Float
        public let columns: Int
        public let rows: Int
        /// Each cell's blocks: a range of `entries`, cells x fastest.
        package let starts: [Int32]
        /// A block over a cell: its bottom and top and its owner (index in the objects).
        package let entries: [(low: Float, high: Float, owner: Int32)]
        /// Each cell's highest block top, m (−∞ with none), whatever its owner: the walls a
        /// street runs between.
        package let tops: [Float]
        package let terrain: Terrain?
        /// Where the façades' facing is taken from (`Incidence`): the cells' faces, or each
        /// building's map outline where it has one.
        public let incidence: Incidence
        /// With `incidence` `.outline`, each owner's outline edges (none for an owner without an
        /// outline, and for every owner otherwise).
        let edges: [[OutlineEdge]]

        /// The blocks of `objects`' envelopes on cells `cell` m across, each over the cells whose
        /// centres it covers, as the air's grid would hold it; and the scene's fixed `blocks`
        /// (barrier walls and the like), block n owned by −2 − n (−1 is no building), each over
        /// every cell it overlaps where it is thinner than a cell, so that a thin wall is not lost
        /// between cell centres.
        ///
        /// With `incidence` `.outline`, a façade strip of a building with an outline
        /// (`BuildingEnvelope.outline`) faces as the outline's edge it lies on (`outlineNormal`).
        public init(
            objects: [SceneObject], blocks: [Box] = [], terrain: Terrain?, cell: Float,
            incidence: Incidence = .cells
        ) {
            self.incidence = incidence
            edges =
                incidence == .outline
                ? objects.map { OutlineEdge.edges($0.envelope?.outline ?? []) }
                : [[OutlineEdge]](repeating: [], count: objects.count)
            var low = SIMD2<Float>(repeating: .greatestFiniteMagnitude)
            var high = SIMD2<Float>(repeating: -.greatestFiniteMagnitude)
            for block in objects.flatMap({ $0.envelope?.blocks ?? [] }) + blocks {
                low = simd_min(low, SIMD2(block.min.x, block.min.y))
                high = simd_max(high, SIMD2(block.max.x, block.max.y))
            }
            if low.x > high.x {
                low = .zero
                high = SIMD2(repeating: cell)
            }
            // On the air's cells: whole cells from the scene's origin.
            origin = (low / cell).rounded(.down) * cell - cell
            self.cell = cell
            columns = Int(((high.x - origin.x) / cell).rounded(.up)) + 2
            rows = Int(((high.y - origin.y) / cell).rounded(.up)) + 2
            self.terrain = terrain
            var lists = [[(low: Float, high: Float, owner: Int32)]](repeating: [], count: columns * rows)
            for (owner, object) in objects.enumerated() {
                for block in object.envelope?.blocks ?? [] {
                    let i0 = max(0, Int(((block.min.x - origin.x) / cell - 0.5).rounded(.up)))
                    let i1 = min(columns - 1, Int(((block.max.x - origin.x) / cell - 0.5).rounded(.up)) - 1)
                    let j0 = max(0, Int(((block.min.y - origin.y) / cell - 0.5).rounded(.up)))
                    let j1 = min(rows - 1, Int(((block.max.y - origin.y) / cell - 0.5).rounded(.up)) - 1)
                    guard i0 <= i1, j0 <= j1 else { continue }
                    for j in j0...j1 {
                        for i in i0...i1 {
                            lists[i + columns * j].append((block.min.z, block.max.z, Int32(owner)))
                        }
                    }
                }
            }
            for (n, block) in blocks.enumerated() {
                // By centres along a side at least a cell long; by overlap across a thinner one.
                func span(_ lo: Float, _ hi: Float, _ o: Float, _ count: Int) -> ClosedRange<Int>? {
                    let first: Int
                    let last: Int
                    if hi - lo >= cell {
                        first = Int(((lo - o) / cell - 0.5).rounded(.up))
                        last = Int(((hi - o) / cell - 0.5).rounded(.up)) - 1
                    } else {
                        first = Int(((lo - o) / cell).rounded(.down))
                        last = Int(((hi - o) / cell).rounded(.up)) - 1
                    }
                    let a = max(0, first)
                    let b = min(count - 1, last)
                    return a <= b ? a...b : nil
                }
                guard let iRange = span(block.min.x, block.max.x, origin.x, columns),
                    let jRange = span(block.min.y, block.max.y, origin.y, rows)
                else { continue }
                for j in jRange {
                    for i in iRange {
                        lists[i + columns * j].append((block.min.z, block.max.z, Int32(-2 - n)))
                    }
                }
            }
            var starts = [Int32](repeating: 0, count: columns * rows + 1)
            var entries: [(low: Float, high: Float, owner: Int32)] = []
            entries.reserveCapacity(lists.reduce(0) { $0 + $1.count })
            for n in lists.indices {
                starts[n] = Int32(entries.count)
                entries += lists[n]
            }
            starts[lists.count] = Int32(entries.count)
            self.starts = starts
            self.entries = entries
            tops = lists.map { list in list.reduce(-Float.greatestFiniteMagnitude) { max($0, $1.high) } }
        }

        func cellIndex(_ p: SIMD2<Float>) -> SIMD2<Int>? {
            // Each lane converted on its own: SIMD2<Int>(_:) of a float vector takes the generic,
            // slow conversion, a fifth of a drag frame once.
            let f = ((p - origin) / cell).rounded(.down)
            let c = SIMD2(Int(f.x), Int(f.y))
            guard c.x >= 0, c.y >= 0, c.x < columns, c.y < rows else { return nil }
            return c
        }

        /// Whether `p` lies inside a block of an owner other than `excluding`, or below the ground.
        public func isSolid(_ p: SIMD3<Float>, excluding: Int? = nil) -> Bool {
            if let terrain, p.z < terrain.height(at: p) { return true }
            guard let c = cellIndex(SIMD2(p.x, p.y)) else { return false }
            let n = c.x + columns * c.y
            for e in Int(starts[n])..<Int(starts[n + 1]) {
                let entry = entries[e]
                if Int(entry.owner) != excluding, p.z >= entry.low, p.z < entry.high { return true }
            }
            return false
        }

        /// Along the line from `a` to `b` over the ground, at a height above it going evenly from
        /// `a`'s to `b`'s (a surface burst's wave follows the ground): the other owners' buildings
        /// it passes through (not `excluding`'s), how far inside them, m, how far `b` stands
        /// behind the last of them, m, and how high the ground between rises above the straight
        /// line from the ground under `a` to that under `b`, m; and the knife edge in the way
        /// (`Features.edgeM`).
        public func sight(from a: SIMD3<Float>, to b: SIMD3<Float>, excluding: Int) -> Sight {
            let groundA = terrain?.height(at: a) ?? 0
            let groundB = terrain?.height(at: b) ?? 0
            let aboveA = a.z - groundA
            let aboveB = b.z - groundB
            let length = Double(simd_distance(a, b))
            let plan = SIMD2(b.x - a.x, b.y - a.y)
            // Steps a third of a cell long: enough to see a wall a cell thick.
            let steps = max(1, Int((simd_length(plan) / (cell / 3)).rounded(.up)))
            let step = length / Double(steps)
            var sight = Sight()
            var last: Int32 = -1
            var lastBlocked = -1
            var ridge: Float = 0
            var edgeScore = -Double.infinity
            var edgeAt: SIMD3<Float>?
            for s in 0..<steps {
                let t = (Float(s) + 0.5) / Float(steps)
                var p = a + t * (b - a)
                let ground = terrain?.height(at: p) ?? 0
                ridge = max(ridge, ground - (groundA + t * (groundB - groundA)))
                p.z = ground + aboveA + t * (aboveB - aboveA)
                guard let c = cellIndex(SIMD2(p.x, p.y)) else { continue }
                let n = c.x + columns * c.y
                var inside: Int32 = -1
                var top = -Float.greatestFiniteMagnitude
                var topOwner: Int32 = -1
                for e in Int(starts[n])..<Int(starts[n + 1]) {
                    let entry = entries[e]
                    guard Int(entry.owner) != excluding else { continue }
                    if entry.high > top { topOwner = entry.owner }
                    top = max(top, entry.high)
                    if inside == -1, p.z >= entry.low, p.z < entry.high { inside = entry.owner }
                }
                if top > -Float.greatestFiniteMagnitude {
                    // How far this column's top stands above the line, for its distances.
                    let from = max(Double(t) * length, 1)
                    let to = max(Double(1 - t) * length, 1)
                    let over = Double(top - p.z)
                    let score = over * (1 / from + 1 / to).squareRoot()
                    if score > edgeScore {
                        edgeScore = score
                        sight.edgeM = over
                        sight.edgeFromChargeM = from
                        sight.edgeToTargetM = to
                        sight.edgeTopM = Double(top - ground)
                        sight.edgeOwner = topOwner
                        edgeAt = p
                    }
                }
                if inside != -1 {
                    sight.blockedM += step
                    lastBlocked = s
                    sight.lastTopM = Double(top - ground)
                    if inside != last { sight.crossed += 1 }
                }
                last = inside
            }
            sight.shadowM = lastBlocked < 0 ? 0 : Double(steps - 1 - lastBlocked) * step
            sight.ridgeM = Double(ridge)
            // How far the edge's obstruction reaches to the nearer side of the line, square to it in
            // plan, at the line's height there: round its end the blast need not go over the top.
            if let at = edgeAt, sight.edgeM > 0, simd_length(plan) > 0 {
                let side = SIMD2(-plan.y, plan.x) / simd_length(plan)
                func reach(_ direction: SIMD2<Float>) -> Float {
                    var d: Float = 0
                    while d < Self.edgeSideReachM {
                        let q = SIMD2(at.x, at.y) + (d + 0.5 * cell) * direction
                        guard let c = cellIndex(q) else { return d }
                        let n = c.x + columns * c.y
                        var higher = false
                        for e in Int(starts[n])..<Int(starts[n + 1]) where Int(entries[e].owner) != excluding
                        {
                            if entries[e].high > at.z { higher = true }
                        }
                        if !higher { return d }
                        d += cell
                    }
                    return Self.edgeSideReachM
                }
                let (left, right) = (reach(side), reach(-side))
                sight.edgeSideM = Double(min(left, right))
                sight.edgeWidthM = Double(left + right)
            }
            return sight
        }

        /// The outward normal, in plan, of the edge of `owner`'s outline that a wall's face over
        /// `region`, thin along `axis` (0 or 1) and facing out to `outward`, lies on: of the edges
        /// whose normal is less than a right angle from the face's, the nearest to the face's middle
        /// in plan within `outlineReach` cells; failing that, the nearest to any part of the face
        /// within as far (a step of a staircase is often the open end of a longer face that the next
        /// row covers). nil with `incidence` `.cells`, for a roof, for an owner without an outline,
        /// or with no such edge near (the face's own normal then stands).
        public func outlineNormal(region: Box, axis: Int, outward: Int, owner: Int) -> SIMD3<Float>? {
            guard incidence == .outline, axis < 2, edges.indices.contains(owner), !edges[owner].isEmpty
            else { return nil }
            let (centre, _) = FacadeLoadSurrogate.outerFace(region: region, axis: axis, outward: outward)
            let middle = SIMD2(centre.x, centre.y)
            // The face in plan: a segment along the other axis.
            let along = 1 - axis
            var start = middle
            var end = middle
            start[along] = region.min[along]
            end[along] = region.max[along]
            let reach = Self.outlineReach * cell
            var byMiddle: (distance: Float, normal: SIMD2<Float>)?
            var byFace: (distance: Float, normal: SIMD2<Float>)?
            for edge in edges[owner] {
                // Less than a right angle from the face's normal: a step of the staircase faces
                // part of the way out of the edge it stands for, never into the building.
                guard edge.normal[axis] * Float(outward) > 1e-4 else { continue }
                let d = edge.distance(to: middle)
                if d < reach, d < byMiddle?.distance ?? .infinity { byMiddle = (d, edge.normal) }
                guard byMiddle == nil else { continue }
                let e = edge.distance(toSegment: start, end)
                if e < reach, e < byFace?.distance ?? .infinity { byFace = (e, edge.normal) }
            }
            return (byMiddle ?? byFace).map { SIMD3($0.normal.x, $0.normal.y, 0) }
        }

        /// How far from a face, in cells, `outlineNormal` looks for its edge: a step of the staircase
        /// lies within a cell of the outline it stands for.
        public static let outlineReach: Float = 2

        /// The furthest `sight` follows the edge's obstruction to the side, m.
        public static let edgeSideReachM: Float = 200

        /// How open `charge`'s surroundings are (`Features.chargeOpenM`): along each of
        /// `openRays` plan directions, evenly spread, how far a line from the charge runs over the
        /// ground (at the charge's height above it, at least `openLineM`) before it enters a
        /// building, a block or the ground, in steps of half a cell, up to `openReachM`; the
        /// median of those reaches, m. A line leaving the raster is open to the end.
        public func openReach(around charge: SIMD3<Float>) -> Double {
            let ground = terrain?.height(at: charge) ?? 0
            let above = max(charge.z - ground, Self.openLineM)
            let step = cell / 2
            var reaches: [Float] = []
            reaches.reserveCapacity(Self.openRays)
            for k in 0..<Self.openRays {
                let angle = 2 * Float.pi * Float(k) / Float(Self.openRays)
                let direction = SIMD2(cos(angle), sin(angle))
                var d = step
                while d < Self.openReachM {
                    let q = SIMD2(charge.x, charge.y) + d * direction
                    guard cellIndex(q) != nil else {
                        d = Self.openReachM
                        break
                    }
                    let z = (terrain?.height(at: SIMD3(q.x, q.y, 0)) ?? 0) + above
                    if isSolid(SIMD3(q.x, q.y, z)) { break }
                    d += step
                }
                reaches.append(min(d, Self.openReachM))
            }
            reaches.sort()
            let n = reaches.count
            return Double(n % 2 == 1 ? reaches[n / 2] : 0.5 * (reaches[n / 2 - 1] + reaches[n / 2]))
        }

        /// `openReach`'s directions, its furthest reach, m, and the least height of its lines over
        /// the ground, m.
        public static let openRays = 72
        public static let openReachM: Float = 400
        public static let openLineM: Float = 1

        /// What `sight` finds along a line.
        public struct Sight: Sendable, Equatable {
            public var crossed = 0
            public var blockedM = 0.0
            public var shadowM = 0.0
            public var ridgeM = 0.0
            /// `Features.edgeM` and its distances and height.
            public var edgeM = -Double.infinity
            public var edgeFromChargeM = 0.0
            public var edgeToTargetM = 0.0
            public var edgeTopM = 0.0
            /// `Features.edgeSideM` and `Features.edgeWidthM`.
            public var edgeSideM = 0.0
            public var edgeWidthM = 0.0
            /// The last building in the way's top above its ground, m.
            public var lastTopM = 0.0
            /// The owner of the knife edge's top (a scene's fixed block below −1); −1 with none.
            public var edgeOwner: Int32 = -1
        }

        /// A street the line from `a` to `b` runs down: walking back from `b` toward `a` over the
        /// ground (at a height going evenly from `b`'s above it to `a`'s, as `sight`), while the
        /// line is in the open, the stretch over which some block at least `canyonWallM` tall stands
        /// within `canyonReachM` to each side of it, square to it in plan. Its length, m, and the
        /// lower side's height above its ground, averaged over it, m.
        public func canyon(from a: SIMD3<Float>, to b: SIMD3<Float>) -> (lengthM: Double, heightM: Double) {
            let plan = SIMD2(b.x - a.x, b.y - a.y)
            let planLength = simd_length(plan)
            guard planLength > 0 else { return (0, 0) }
            let along = plan / planLength
            let side = SIMD2(-along.y, along.x)
            let groundA = terrain?.height(at: a) ?? 0
            let groundB = terrain?.height(at: b) ?? 0
            let aboveA = a.z - groundA
            let aboveB = b.z - groundB
            let step = max(cell, 1)
            let reach = Self.canyonReachM
            // The nearest wall to one side of `p`, its height above its ground, or nil.
            func wall(_ p: SIMD2<Float>, _ direction: SIMD2<Float>) -> Float? {
                var d = 0.5 * cell
                while d <= reach {
                    let q = p + d * direction
                    if let c = cellIndex(q) {
                        let height = tops[c.x + columns * c.y] - (terrain?.height(at: q) ?? 0)
                        if height >= Self.canyonWallM { return height }
                    }
                    d += cell
                }
                return nil
            }
            var length: Float = 0
            var heights = 0.0
            var count = 0
            while length < min(planLength, Self.canyonLongestM) {
                let t = 1 - length / planLength
                let at = SIMD2(a.x, a.y) + t * plan
                let ground = terrain?.height(at: at) ?? 0
                if isSolid(SIMD3(at.x, at.y, ground + aboveA + t * (aboveB - aboveA))) { break }
                guard let left = wall(at, side), let right = wall(at, -side) else { break }
                heights += Double(min(left, right))
                count += 1
                length += step
            }
            return count == 0 ? (0, 0) : (Double(length), heights / Double(count))
        }

        /// How far to each side `canyon` looks for a street's walls, m: streets up to about twice
        /// as wide (the fine canyon runs' were 10 and 20 m).
        public static let canyonReachM: Float = 25
        /// The least height a street's wall is counted at, m: not a kerb or a garden wall.
        public static let canyonWallM: Float = 2
        /// The longest stretch `canyon` follows, m.
        public static let canyonLongestM: Float = 600

        /// How far the open air reaches in front of a face: from `p` along `direction` (a unit
        /// vector) to the first building or ground, m, up to `frontReachM`.
        public func reach(from p: SIMD3<Float>, along direction: SIMD3<Float>) -> Double {
            let step = cell / 2
            var travelled: Float = 0
            while travelled < Self.frontReachM {
                travelled += step
                if isSolid(p + travelled * direction) { return Double(travelled) }
            }
            return Double(Self.frontReachM)
        }

        /// The furthest `reach` looks, m.
        public static let frontReachM: Float = 200
    }

    /// Where a façade's facing, its cosine of incidence, is taken from (emmettl/bombcad-work#109;
    /// docs/surrogate-first-look.md).
    public enum Incidence: String, Codable, Sendable, CaseIterable {
        /// Each strip's own face on the cells, as before: a front at a slant to the cells is a
        /// staircase of faces along the two axes, read as facing up to 45° off the front.
        case cells
        /// Each wall strip's from its building's map outline: the outward normal of the outline's
        /// edge it lies on (`Raster.outlineNormal`), so that the same front faces the same way
        /// whatever the cells' orientation. A building without an outline, and a roof, keep the
        /// cells'.
        case outline
    }

    /// An edge of a building's outline, in plan: its ends and its outward unit normal.
    struct OutlineEdge: Sendable {
        var a: SIMD2<Float>
        var b: SIMD2<Float>
        var normal: SIMD2<Float>

        /// From `point` to the nearest point of the edge, m.
        func distance(to point: SIMD2<Float>) -> Float {
            let ab = b - a
            let t = min(max(simd_dot(point - a, ab) / simd_length_squared(ab), 0), 1)
            return simd_distance(point, a + t * ab)
        }

        /// From the segment `p`–`q` to the nearest point of the edge, m: nothing where they cross.
        func distance(toSegment p: SIMD2<Float>, _ q: SIMD2<Float>) -> Float {
            func side(_ u: SIMD2<Float>, _ v: SIMD2<Float>, _ w: SIMD2<Float>) -> Float {
                (v.x - u.x) * (w.y - u.y) - (v.y - u.y) * (w.x - u.x)
            }
            if side(a, b, p) * side(a, b, q) < 0, side(p, q, a) * side(p, q, b) < 0 { return 0 }
            var nearest = min(distance(to: p), distance(to: q))
            if simd_distance_squared(p, q) > 0 {
                let face = OutlineEdge(a: p, b: q, normal: .zero)
                nearest = min(nearest, face.distance(to: a), face.distance(to: b))
            }
            return nearest
        }

        /// `rings`' edges (the first ring the outer, the rest courtyards), each facing out of the
        /// building: away from the inside, even-odd over every ring. Edges under a centimetre are
        /// left out.
        static func edges(_ rings: [[SIMD2<Float>]]) -> [OutlineEdge] {
            func inside(_ p: SIMD2<Float>) -> Bool {
                rings.reduce(false) { result, ring in
                    var crossings = false
                    var j = ring.count - 1
                    for i in ring.indices {
                        let (u, v) = (ring[i], ring[j])
                        if (u.y > p.y) != (v.y > p.y), p.x < (v.x - u.x) * (p.y - u.y) / (v.y - u.y) + u.x {
                            crossings.toggle()
                        }
                        j = i
                    }
                    return result != crossings
                }
            }
            var list: [OutlineEdge] = []
            for ring in rings where ring.count >= 3 {
                for i in ring.indices {
                    let a = ring[i]
                    let b = ring[(i + 1) % ring.count]
                    let length = simd_distance(a, b)
                    guard length > 0.01 else { continue }
                    var normal = SIMD2(b.y - a.y, a.x - b.x) / length
                    if inside(0.5 * (a + b) + 0.01 * normal) { normal = -normal }
                    list.append(OutlineEdge(a: a, b: b, normal: normal))
                }
            }
            return list
        }
    }

    /// The middle of `component`'s outer face, and that face's outward normal.
    public static func outerFace(_ component: EnvelopeComponent) -> (
        centre: SIMD3<Float>, normal: SIMD3<Float>
    ) {
        outerFace(region: component.region, axis: component.axis, outward: component.outward)
    }

    /// The middle of the outer face of a component over `region`, thin along `axis` and facing
    /// out along it to the `outward` side, and that face's outward normal.
    public static func outerFace(region: Box, axis: Int, outward: Int) -> (
        centre: SIMD3<Float>, normal: SIMD3<Float>
    ) {
        var centre = 0.5 * (region.min + region.max)
        centre[axis] = outward > 0 ? region.max[axis] : region.min[axis]
        var normal = SIMD3<Float>.zero
        normal[axis] = Float(outward)
        return (centre, normal)
    }

    /// `component`'s features, `owner` its owner's index in the raster's objects, the charge at
    /// `charge`.
    public static func features(
        _ component: EnvelopeComponent, owner: Int, charge: SIMD3<Float>, raster: Raster
    ) -> Features {
        features(
            region: component.region, axis: component.axis, outward: component.outward, owner: owner,
            charge: charge,
            raster: raster)
    }

    /// The features of a component over `region`, thin along `axis`, facing out to `outward`: its
    /// facing from the raster's `incidence` (`Raster.outlineNormal`), or from `facing`, a plan
    /// normal given for it (a whole side's, `ChargeInference.SurrogateDamage.Side`), where given.
    public static func features(
        region: Box, axis: Int, outward: Int, owner: Int, charge: SIMD3<Float>, raster: Raster,
        facing: SIMD3<Float>? = nil
    ) -> Features {
        let (centre, normal) = outerFace(region: region, axis: axis, outward: outward)
        // Half a cell out from the face, in the air beside it.
        let target = centre + 0.5 * raster.cell * normal
        let toCharge = charge - centre
        let distance = simd_length(toCharge)
        let facing =
            facing
            ?? (raster.incidence == .outline
                ? raster.outlineNormal(region: region, axis: axis, outward: outward, owner: owner) : nil)
            ?? normal
        let cosine = distance > 0 ? Double(simd_dot(facing, toCharge) / distance) : 1
        let sight = raster.sight(from: charge, to: target, excluding: owner)
        let ground = raster.terrain?.height(at: centre) ?? 0
        let chargeGround = raster.terrain?.height(at: charge) ?? 0
        let canyon = raster.canyon(from: charge, to: target)
        let plan = SIMD3(toCharge.x, toCharge.y, 0)
        let planLength = simd_length(plan)
        let planFacing = SIMD3(facing.x, facing.y, 0)
        return Features(
            distanceM: Double(distance), cosIncidence: cosine, buildingsCrossed: sight.crossed,
            blockedM: sight.blockedM, ridgeM: sight.ridgeM, groundRiseM: Double(ground - chargeGround),
            heightM: Double(centre.z - ground),
            shadowM: sight.shadowM, frontM: raster.reach(from: target, along: normal), edgeM: sight.edgeM,
            edgeFromChargeM: sight.edgeFromChargeM, edgeToTargetM: sight.edgeToTargetM,
            edgeTopM: sight.edgeTopM, edgeSideM: sight.edgeSideM, edgeWidthM: sight.edgeWidthM,
            lastTopM: sight.lastTopM,
            canyonM: canyon.lengthM,
            canyonHeightM: canyon.heightM, edgeIsBarrier: sight.edgeOwner < -1,
            chargeHeightM: Double(charge.z - chargeGround),
            planCosIncidence: planLength > 0 ? Double(simd_dot(planFacing, plan) / planLength) : 0)
    }

    /// Whether some of `component`'s cells have air beside their outer face (the recorder leaves
    /// out a component with none: a side against a neighbour, or buried).
    public static func facesAir(_ component: EnvelopeComponent, raster: Raster) -> Bool {
        let dx = raster.cell
        // A strip its cells snapped to nothing.
        guard component.spans.x > 1e-3, component.spans.y > 1e-3 else { return false }
        let (centre, normal) = outerFace(component)
        let axes = (0..<3).filter { $0 != component.axis }
        let region = component.region
        func centres(_ axis: Int) -> [Float] {
            var list: [Float] = []
            var x = (region.min[axis] / dx).rounded(.down) * dx + 0.5 * dx
            while x < region.max[axis] {
                if x >= region.min[axis] { list.append(x) }
                x += dx
            }
            // Thinner than a cell: its middle.
            return list.isEmpty ? [0.5 * (region.min[axis] + region.max[axis])] : list
        }
        for a in centres(axes[0]) {
            for b in centres(axes[1]) {
                var p = centre + 0.5 * dx * normal
                p[axes[0]] = a
                p[axes[1]] = b
                if !raster.isSolid(p) { return true }
            }
        }
        return false
    }

    /// The few terms fitted to BombCAD's runs (`Scripts/fit-surrogate.py`): the logarithm of a
    /// component's peak load (or impulse) over its base, Kingery–Bulmash's incident value raised
    /// toward the reflected one by the square of its facing, is a sum of these times its
    /// features (`terms`).
    public struct Coefficients: Codable, Sendable, Equatable {
        public var peak: [Double]
        public var impulse: [Double]
        /// The share of the pulse spent rising to its peak, itself (not its logarithm) a sum of
        /// these times the terms: on a run's cells a shock rises over several of them, and behind
        /// buildings the load builds up as the air round them fills.
        public var rise: [Double]
        /// Where the fit holds: scaled distances, m/kg^(1/3).
        public var scaledRange: ClosedRange<Double>
        /// The scatter of the fitted runs' loads about it, as the standard deviation of the
        /// logarithm (peak, impulse).
        public var scatter: SIMD2<Double>
        /// What it was fitted to.
        public var fittedTo: String
        /// The close-in branch, below `scaledRange` (none: the terms held at its start there).
        public var closeIn: CloseIn?
        /// The rise share's terms the walls' chances take (`structureProbabilities`), where they
        /// differ from the glass's `rise` (nil: `rise`): the walls' load factor was set on the rise
        /// they had (emmettl/bombcad-work#98).
        public var structureRise: [Double]?
        /// The front the glass chances' pulses arrive with (`GlassFront`; emmettl/bombcad-work#103),
        /// nil for none: the triangle rising from nothing, as before. Only the glass chances' panes
        /// take it, not the walls' (`forStructures`) or the first look's loads.
        public var glassFront: GlassFront?
        /// The far terms (`Far`; emmettl/bombcad-work#104), nil for none: the fitted terms alone,
        /// as before.
        public var far: Far?
        /// Where the façades' facing is taken from (`Incidence`; emmettl/bombcad-work#109), nil for
        /// the cells' faces, as these terms were fitted before: a raster for these terms is made with
        /// it (`incidence`).
        public var facing: Incidence?
        /// A barrier wall's own shielding (`BarrierShielding`; emmettl/bombcad-work#117), nil for none:
        /// a barrier counts as one more building crossed, as the terms were fitted.
        public var barrier: BarrierShielding?

        /// Behind a barrier wall (a component whose knife edge is a barrier's, `Features.edgeIsBarrier`),
        /// the log peak and log impulse gain `peak` and `impulse` times T = J(v) e^(−q/`departure`)
        /// (2/Z)^`gamma`, Z held within 2–8: J ITU-R P.526's knife-edge loss (as the natural log of
        /// amplitude) at v = over √(2 (1/a + 1/b) / λ), λ = 2 W^(1/3), over the edge's height above
        /// the line and a and b its distances from the charge and the component; q how far behind the
        /// obstruction the component stands over its height. Fitted on the fine protective layouts'
        /// barrier strips (L4, L5 and L8's walls, 1 t on 1 m cells), each layout left out in turn, over
        /// what the terms already take for a barrier crossed (`docs/protective-design.md`, "A barrier
        /// you can push around").
        public struct BarrierShielding: Codable, Sendable, Equatable {
            public var peak: Double
            public var impulse: Double
            public var departure: Double
            public var gamma: Double
            public var fittedTo: String

            public init(peak: Double, impulse: Double, departure: Double, gamma: Double, fittedTo: String) {
                self.peak = peak
                self.impulse = impulse
                self.departure = departure
                self.gamma = gamma
                self.fittedTo = fittedTo
            }

            /// ITU-R P.526's knife-edge loss at `v`, as the natural log of amplitude; nothing below −0.78.
            public static func loss(_ v: Double) -> Double {
                guard v > -0.78 else { return 0 }
                return (6.9 + 20 * log10(((v - 0.1) * (v - 0.1) + 1).squareRoot() + v - 0.1)) / 20 * log(10)
            }

            /// T for `f` and a charge of `mass` kg: nothing unless its edge is a barrier's.
            public func term(_ f: Features, mass: Double) -> Double {
                guard f.edgeIsBarrier, f.edgeM.isFinite else { return 0 }
                let root = cbrt(mass)
                let a = max(f.edgeFromChargeM, 1)
                let b = max(f.edgeToTargetM, 1)
                let v = f.edgeM * (2 / (2 * root) * (1 / a + 1 / b)).squareRoot()
                let q =
                    f.lastTopM > 0 ? f.shadowM / max(f.lastTopM, 0.5) : f.edgeToTargetM / max(f.edgeTopM, 0.5)
                let z = min(max(f.distanceM / root, 2), 8)
                return Self.loss(v) * exp(-q / departure) * pow(2 / z, gamma)
            }

            /// As fitted (emmettl/bombcad-work#117): adopted by the user on 3 November 2026
            /// (`TermSet.deepCityOutlineBarriers`, the default).
            public static let fitted = BarrierShielding(
                peak: -0.995, impulse: -0.942, departure: 3, gamma: 1,
                fittedTo:
                    "the fine protective layouts' barrier strips (L4, L5 and L8's walls), 1 t on 1 m cells, each "
                    + "layout left out in turn, over a barrier counted as a building crossed")
        }

        /// The facing these terms were fitted on, for the raster their features are taken on.
        public var incidence: Incidence { facing ?? .cells }

        /// Terms for façades deep in a city, beyond the depth the fourteen were fitted on
        /// (emmettl/bombcad-work#104; docs/surrogate-first-look.md): added to the fitted terms' log
        /// peak, and with them given way to the close-in branch. Past a few dozen buildings in the
        /// way, more of them shield less than log(1 + crossed) carries on saying: the runs' loads
        /// there come over the roofs as much as through the streets. And a face turned away from
        /// the charge takes more of the load the further out it is, in metres: there the wave is
        /// longer against the streets that fill behind it. Both are nothing near the charge.
        public struct Far: Codable, Sendable, Equatable {
            /// The buildings crossed from which the depth term starts.
            public var depthFrom: Double
            /// The distance from which the facing-away term starts, m.
            public var distanceFromM: Double
            /// On max(0, log(1 + crossed) − log(1 + `depthFrom`)), in log peak.
            public var peakDepth: Double
            /// On max(0, log(distance / `distanceFromM`)) times facing away, in log peak.
            public var peakAway: Double
            /// What it was fitted to.
            public var fittedTo: String

            public init(
                depthFrom: Double, distanceFromM: Double, peakDepth: Double, peakAway: Double,
                fittedTo: String
            ) {
                self.depthFrom = depthFrom
                self.distanceFromM = distanceFromM
                self.peakDepth = peakDepth
                self.peakAway = peakAway
                self.fittedTo = fittedTo
            }

            /// The two terms for `f`: the depth beyond `depthFrom` and the facing away beyond
            /// `distanceFromM`.
            public func terms(_ f: Features) -> (depth: Double, away: Double) {
                let depth = max(log(1 + Double(f.buildingsCrossed)) - log(1 + depthFrom), 0)
                let out = f.distanceM > distanceFromM ? log(f.distanceM / distanceFromM) : 0
                return (depth, out * max(-f.cosIncidence, 0))
            }

            /// What they add to `f`'s log peak.
            public func peak(_ f: Features) -> Double {
                let t = terms(f)
                return peakDepth * t.depth + peakAway * t.away
            }
        }

        /// `prediction` as these terms give it to a pane at `distanceM` from a charge of `mass` kg:
        /// with their glass front, if any (`glassFront`); unchanged without one.
        public func forGlass(_ prediction: Prediction, distanceM: Double, mass: Double) -> Prediction {
            glassFront?.applied(to: prediction, distanceM: distanceM, mass: mass) ?? prediction
        }

        /// These terms as the walls' chances take them: with `structureRise` as their rise, if any,
        /// and without the glass's front.
        public var forStructures: Coefficients {
            guard structureRise != nil || glassFront != nil else { return self }
            var walls = self
            walls.rise = structureRise ?? rise
            walls.structureRise = nil
            walls.glassFront = nil
            return walls
        }

        /// The front a façade's pulse arrives with, for its glass (emmettl/bombcad-work#103;
        /// docs/glass-probability.md): a share of its peak reached at once, the rest over its rise,
        /// the impulse kept. A run's façade load arrives as a shock, a share of its peak, and builds
        /// to the peak as the air round the building fills; a pane, whose period is far shorter than
        /// the load, is struck by that front as by a step, and its stress overshoots the triangle's,
        /// more the farther out, where the shock is a larger share of a peak built up more slowly.
        /// The share is fitted on the surrogate's fit runs, as the share that gives the panes the
        /// stress their own histories give them, by scaled distance. Their charges' loads last long
        /// against a pane's period; a small charge's, short against it, strike a pane as an
        /// impulse, where a front does not overshoot as it does there. So it is given whole only
        /// from the fit's smallest charge (`minimumMassKg`), tapering to none at a tenth of it,
        /// evenly in the log of the charge: not fitted, but without a step as a charge is inferred.
        public struct GlassFront: Codable, Sendable, Equatable {
            /// (scaled distance, m/kg^(1/3); the front's share of the peak), by distance: the share
            /// between them goes evenly in the log of the distance, and is held beyond the ends.
            public var points: [SIMD2<Double>]
            /// The smallest charge it is given whole for, kg: the fit's smallest.
            public var minimumMassKg: Double
            /// What it was fitted to.
            public var fittedTo: String

            public init(points: [SIMD2<Double>], minimumMassKg: Double, fittedTo: String) {
                self.points = points
                self.minimumMassKg = minimumMassKg
                self.fittedTo = fittedTo
            }

            /// `prediction` for a pane at `distanceM` from a charge of `mass` kg: with this front.
            public func applied(to prediction: Prediction, distanceM: Double, mass: Double) -> Prediction {
                var p = prediction
                p.frontShare = share(atZ: distanceM / cbrt(mass), mass: mass)
                return p
            }

            /// The front's share of the peak at scaled distance `z` from a charge of `mass` kg: whole
            /// from `minimumMassKg`, none below a tenth of it.
            public func share(atZ z: Double, mass: Double) -> Double {
                guard mass < minimumMassKg else { return share(atZ: z) }
                let taper = log(mass / (0.1 * minimumMassKg)) / log(10.0)
                return taper > 0 ? taper * share(atZ: z) : 0
            }

            /// The front's share of the peak at scaled distance `z`.
            public func share(atZ z: Double) -> Double {
                guard let first = points.first, let last = points.last else { return 0 }
                if z <= first.x { return first.y }
                if z >= last.x { return last.y }
                var i = 1
                while i < points.count - 1, points[i].x < z { i += 1 }
                let a = points[i - 1]
                let b = points[i]
                let f = log(z / a.x) / log(b.x / a.x)
                return a.y + f * (b.y - a.y)
            }
        }

        public init(
            peak: [Double], impulse: [Double], rise: [Double], scaledRange: ClosedRange<Double>,
            scatter: SIMD2<Double>, fittedTo: String, closeIn: CloseIn? = nil
        ) {
            self.peak = peak
            self.impulse = impulse
            self.rise = rise
            self.scaledRange = scaledRange
            self.scatter = scatter
            self.fittedTo = fittedTo
            self.closeIn = closeIn
        }

        /// Close in (emmettl/bombcad-work#4, docs/surrogate-first-look.md): Kingery–Bulmash's base
        /// times the fine runs' ratio to it on open façades. The logarithm of a load over its base
        /// is a quadratic in log Z (held within `heldWithin`), fitted on cells `referenceCell`
        /// W^(1/3) across and carried to others by the fitted terms' own cell term; below
        /// `scaledRange` it replaces the fitted terms (the canyon terms still added), and between
        /// `scaledRange`'s start and `blendTo` it gives way to them evenly in log Z.
        public struct CloseIn: Codable, Sendable, Equatable {
            public var peak: [Double]
            public var impulse: [Double]
            public var referenceCell: Double
            public var heldWithin: ClosedRange<Double>
            public var blendTo: Double
            public var fittedTo: String
            /// Whether the branch is taken only by components in sight of the charge (no building
            /// in the way), the rest keeping the fitted terms: a candidate, not adopted
            /// (emmettl/bombcad-work#56). The branch was fitted on open façades; taken by shielded
            /// ones close in, it reads them 1.4–1.9 times the runs' on the mapped start.
            public var inSightOnly: Bool?
            /// Shielding behind buildings in the branch, by how open the charge's surroundings are
            /// (emmettl/bombcad-work#56); none, as fitted: a proposal, not adopted.
            public var shielding: Shielding?

            /// For a component behind buildings (one crossed at least), with its charge's
            /// surroundings open to `Features.chargeOpenM`, the branch's log peak and log impulse
            /// gain `peak` and `impulse` times e^(−open / (`openScale` W^(1/3))): the whole of
            /// them close to a charge in a narrow street, next to nothing for one in the open.
            /// Nothing where the openness was not measured.
            public struct Shielding: Codable, Sendable, Equatable {
                public var peak: Double
                public var impulse: Double
                public var openScale: Double
                public var fittedTo: String

                public init(peak: Double, impulse: Double, openScale: Double, fittedTo: String) {
                    self.peak = peak
                    self.impulse = impulse
                    self.openScale = openScale
                    self.fittedTo = fittedTo
                }

                /// The share of the gains `f` takes for a charge of `mass` kg.
                public func share(_ f: Features, mass: Double) -> Double {
                    guard f.buildingsCrossed > 0, f.chargeOpenM.isFinite, openScale > 0 else { return 0 }
                    return exp(-f.chargeOpenM / (openScale * cbrt(mass)))
                }
            }

            public init(
                peak: [Double], impulse: [Double], referenceCell: Double, heldWithin: ClosedRange<Double>,
                blendTo: Double, fittedTo: String, inSightOnly: Bool? = nil, shielding: Shielding? = nil
            ) {
                self.inSightOnly = inSightOnly
                self.shielding = shielding
                self.peak = peak
                self.impulse = impulse
                self.referenceCell = referenceCell
                self.heldWithin = heldWithin
                self.blendTo = blendTo
                self.fittedTo = fittedTo
            }
        }
    }

    /// The terms' names, in `terms`' order.
    public static let termNames = [
        "1", "facing", "facing away", "log(1 + buildings crossed)", "inside buildings / W^(1/3)",
        "log Z", "height / W^(1/3)", "ridge / W^(1/3)", "ground rise / W^(1/3)", "(log Z)²",
        "log(cell / W^(1/3))", "(log(1 + buildings crossed))²", "canyon, peak", "canyon, impulse",
    ]

    /// The first of the terms measured on the fine runs rather than fitted to the districts (the
    /// canyon's): the close-in branch keeps them.
    public static let geometryTerms = 12

    /// `features`' terms for a charge of `mass` kg on the air's cells `cellSize` m across (a run's
    /// loads depend on its cells: the surrogate gives the run's, not the converged ones). With
    /// `scaledRange`, the scaled distance's terms are held at its ends beyond it: a fitted
    /// quadratic in log Z carried past the runs it was fitted to would drive the correction to
    /// nothing close in (Kingery–Bulmash's base still follows the distance).
    public static func terms(
        _ f: Features, mass: Double, cellSize: Double, scaledRange: ClosedRange<Double>? = nil
    ) -> [Double] {
        let root = cbrt(mass)
        var scaled = max(f.distanceM / root, 0.2)
        if let scaledRange { scaled = min(max(scaled, scaledRange.lowerBound), scaledRange.upperBound) }
        let z = log(scaled)
        let canyon = canyonTerms(f, mass: mass)
        return [
            1, max(f.cosIncidence, 0), max(-f.cosIncidence, 0), log(1 + Double(f.buildingsCrossed)),
            f.blockedM / root, z, f.heightM / root, f.ridgeM / root, f.groundRiseM / root, z * z,
            log(cellSize / root), log(1 + Double(f.buildingsCrossed)) * log(1 + Double(f.buildingsCrossed)),
            canyon.peak, canyon.impulse,
        ]
    }

    /// A street the line runs down (emmettl/bombcad-work#4, docs/hybrid-far-field.md's channelling):
    /// with ℓ the stretch between its walls and h their lower side's height, each over W^(1/3), and u
    /// the logarithm of the scaled distance over the street mouth's, the fine canyon runs' gain over
    /// open ground is about 0.68 u e^(−ℓ/8h) in log peak (the street holds the shock in, then lets it
    /// out over the roofs), and 1.33 u e^(−ℓ/3h) (1 − e^(−(h − 0.6))) in log impulse for walls
    /// above 0.6 W^(1/3), nothing below. Both distances are taken at Z 2 or more, the nearest mouth
    /// the runs had (nearer, the street would begin in the fireball).
    static func canyonTerms(_ f: Features, mass: Double) -> (peak: Double, impulse: Double) {
        let root = cbrt(mass)
        guard f.canyonM > 0, f.canyonHeightM > 0 else { return (0, 0) }
        let scaled = max(f.distanceM / root, 0.2)
        let l = f.canyonM / root
        let h = f.canyonHeightM / root
        let u = log(max(scaled, 2) / max(scaled - l, 2))
        let peak = u * exp(-l / (8 * h))
        let impulse = h > 0.6 ? u * exp(-l / (3 * h)) * (1 - exp(-(h - 0.6))) : 0
        return (peak, impulse)
    }

    /// A component's predicted load.
    public struct Prediction: Sendable, Equatable {
        public var peakPa: Double
        public var impulsePaS: Double
        /// The share of the pulse spent rising to its peak.
        public var riseShare: Double
        /// When the blast reaches it, s.
        public var arrivalS: Double
        /// It lies outside the scaled distances the terms were fitted over
        /// (`Coefficients.scaledRange`), where they are held at the range's end, or its charge
        /// stands higher than the height-of-burst charts draw (`HeightOfBurst.Factors.outsideCharts`):
        /// extrapolated.
        public var outsideFit = false
        /// Its charge's cells over W^(1/3) lie outside those the terms were fitted over
        /// (`fittedCellRange`), so its load is extrapolated in the cells: past the coarse end, the
        /// cell term is taken halfway between carried on and held (`termCellScaled`); past the fine
        /// end, carried on.
        public var outsideCells = false
        /// The share of its peak it reaches at once (`Coefficients.GlassFront`), for the glass
        /// chances' panes; 0, the triangle rising from nothing, unless they are given a front.
        public var frontShare = 0.0

        public init(
            peakPa: Double, impulsePaS: Double, riseShare: Double, arrivalS: Double, outsideFit: Bool = false,
            outsideCells: Bool = false
        ) {
            self.peakPa = peakPa
            self.impulsePaS = impulsePaS
            self.riseShare = riseShare
            self.arrivalS = arrivalS
            self.outsideFit = outsideFit
            self.outsideCells = outsideCells
        }
    }

    /// Kingery–Bulmash's base for `features`: (peak Pa, impulse Pa s, arrival s), the incident
    /// values raised toward the reflected ones by the square of the facing, for a hemispherical
    /// surface burst of `mass` kg; scaled distances outside the curves' 0.2–40 taken at their ends.
    ///
    /// A charge raised high enough for its mass (`Features.chargeHeightM`, `HeightOfBurst`) is an
    /// air burst: its incident peak and impulse are the surface burst's times `HeightOfBurst`'s
    /// factors, each taken at the scaled distance whose surface burst has that incident value, so
    /// that the reflected values go with the pressure; and under the Mach front the facing is
    /// level, the front running along the ground.
    public static func base(_ f: Features, mass: Double) -> (peak: Double, impulse: Double, arrival: Double) {
        let root = cbrt(mass)
        let z = min(max(f.distanceM / root, 0.2), 40)
        guard let point = KingeryBulmash.point(at: z) else { return (0, 0, 0) }
        let air = heightOfBurst(f, mass: mass)
        var cosine = f.cosIncidence
        if air.mach > 0 { cosine = air.mach * (f.planCosIncidence ?? cosine) + (1 - air.mach) * cosine }
        let facing = max(cosine, 0) * max(cosine, 0)
        var peak = point.incidentPressure + facing * (point.reflectedPressure - point.incidentPressure)
        var impulse =
            (point.scaledIncidentImpulse + facing
                * (point.scaledReflectedImpulse - point.scaledIncidentImpulse))
            * root
        if air != .surface {
            if let p = equivalent(z: z, factor: air.peak, incident: \.incidentPressure) {
                peak = p.incidentPressure + facing * (p.reflectedPressure - p.incidentPressure)
            } else {
                peak *= air.peak
            }
            if let p = equivalent(z: z, factor: air.impulse, incident: \.scaledIncidentImpulse) {
                impulse =
                    (p.scaledIncidentImpulse + facing * (p.scaledReflectedImpulse - p.scaledIncidentImpulse))
                    * root
            } else {
                impulse *= air.impulse
            }
        }
        // Beyond the curves, the incident peak and impulse fall as 1/r, and the shock goes on at
        // the speed of sound (as `ChargeInference`); within 0.2 the arrival goes to nothing with r.
        let scaled = f.distanceM / root
        let far = scaled > 40 ? 40 / scaled : 1
        let arrival =
            scaled > 40
            ? point.scaledArrival * root + (f.distanceM - 40 * root) / 340.3
            : point.scaledArrival * root * f.distanceM / (z * root)
        return (peak * far, impulse * far, arrival)
    }

    /// `HeightOfBurst`'s factors for `features`' component and a charge of `mass` kg:
    /// `.surface` for a charge at or near the ground.
    public static func heightOfBurst(_ f: Features, mass: Double) -> HeightOfBurst.Factors {
        guard f.chargeHeightM > 0 else { return .surface }
        // The component's face above the ground under the charge, against the charge's height.
        let drop = f.chargeHeightM - f.groundRiseM - f.heightM
        let ground = max(f.distanceM * f.distanceM - drop * drop, 0).squareRoot()
        return HeightOfBurst.factors(
            chargeHeightM: f.chargeHeightM, groundRangeM: ground, targetHeightM: f.heightM,
            distanceM: f.distanceM, mass: mass)
    }

    /// Kingery–Bulmash's point, within the curves' 0.2–40, whose `incident` value is `factor` times
    /// the one at `z`; nil where it lies beyond them.
    static func equivalent(z: Double, factor: Double, incident: KeyPath<KingeryBulmash.Point, Double>)
        -> KingeryBulmash.Point?
    {
        guard let here = KingeryBulmash.point(at: z), factor.isFinite, factor > 0 else { return nil }
        let wanted = factor * here[keyPath: incident]
        guard let near = KingeryBulmash.point(at: 0.2), let far = KingeryBulmash.point(at: 40),
            wanted <= near[keyPath: incident], wanted >= far[keyPath: incident]
        else { return nil }
        // The incident values fall with distance: halve the interval in the log of Z.
        var lo = log(0.2)
        var hi = log(40.0)
        for _ in 0..<40 {
            let mid = 0.5 * (lo + hi)
            guard let p = KingeryBulmash.point(at: exp(mid)) else { return nil }
            if p[keyPath: incident] > wanted { lo = mid } else { hi = mid }
        }
        return KingeryBulmash.point(at: exp(0.5 * (lo + hi)))
    }

    /// `features`' load for a charge of `mass` kg, as a run on cells `cellSize` m across would
    /// give it, under `coefficients`.
    public static func predict(
        _ f: Features, mass: Double, cellSize: Double, coefficients: Coefficients = .adopted
    ) -> Prediction {
        // No charge, no load (and no arrival).
        guard mass > 0, mass.isFinite else {
            return Prediction(peakPa: 0, impulsePaS: 0, riseShare: 0, arrivalS: 0)
        }
        let (peak, impulse, arrival) = base(f, mass: mass)
        // The cell term's cells: past the fitted range's coarse end, halfway (`termCellScaled`).
        let runCell = cellSize
        let cellSize = cbrt(mass) * termCellScaled(cellSize / cbrt(mass))
        let x = terms(f, mass: mass, cellSize: cellSize, scaledRange: coefficients.scaledRange)
        var p = zip(coefficients.peak, x).reduce(0) { $0 + $1.0 * $1.1 }
        // Far terms, where the set has them (emmettl/bombcad-work#104); none, nothing changes.
        if let far = coefficients.far { p += far.peak(f) }
        var i = zip(coefficients.impulse, x).reduce(0) { $0 + $1.0 * $1.1 }
        let r = zip(coefficients.rise, x).reduce(0) { $0 + $1.0 * $1.1 }
        let root = cbrt(mass)
        let scaled = f.distanceM / root
        var covered = coefficients.scaledRange
        if let close = coefficients.closeIn, scaled < close.blendTo, coefficients.peak.count > 10,
            coefficients.impulse.count > 10, close.inSightOnly != true || f.buildingsCrossed == 0
        {
            let start = coefficients.scaledRange.lowerBound
            let z = log(min(max(scaled, close.heldWithin.lowerBound), close.heldWithin.upperBound))
            let cell = log(cellSize / root) - log(close.referenceCell)
            // The canyon terms carried over; the fitted ones given way to the branch.
            func geometry(_ c: [Double]) -> Double {
                zip(c, x).enumerated().reduce(0) {
                    $0 + ($1.offset >= geometryTerms ? $1.element.0 * $1.element.1 : 0)
                }
            }
            func branch(_ q: [Double], _ c: [Double]) -> Double {
                q.enumerated().reduce(0) { $0 + $1.element * pow(z, Double($1.offset)) } + c[10] * cell
                    + geometry(c)
            }
            let w = scaled <= start ? 0 : min(log(scaled / start) / log(close.blendTo / start), 1)
            var shieldPeak = 0.0
            var shieldImpulse = 0.0
            if let shielding = close.shielding {
                let share = shielding.share(f, mass: mass)
                shieldPeak = shielding.peak * share
                shieldImpulse = shielding.impulse * share
            }
            p = (1 - w) * (branch(close.peak, coefficients.peak) + shieldPeak) + w * p
            i = (1 - w) * (branch(close.impulse, coefficients.impulse) + shieldImpulse) + w * i
            covered = min(close.heldWithin.lowerBound, covered.lowerBound)...covered.upperBound
        }
        if let barrier = coefficients.barrier {
            let t = barrier.term(f, mass: mass)
            p += barrier.peak * t
            i += barrier.impulse * t
        }
        return Prediction(
            peakPa: peak * exp(p) * f.learnedPeakFactor, impulsePaS: impulse * exp(i),
            riseShare: min(max(r, 0), 0.9),
            arrivalS: arrival,
            outsideFit: !covered.contains(scaled) || heightOfBurst(f, mass: mass).outsideCharts,
            outsideCells: !fittedCellRange.contains(runCell / root))
    }

    /// The cells over W^(1/3), m/kg^(1/3), the terms have been fitted over, all fits taken together:
    /// the made-up districts at 20–500 t on 4 m cells (0.15 to 0.05) and, in the refit of 23 October
    /// 2026, on air refined to 2 m (0.074 to 0.025), with five of Beirut's near boxes on 2 m air at
    /// 150–1,300 t (0.038 to 0.018; docs/surrogate-first-look.md, "How it was fitted" and "The refit
    /// on post-fix and 2 m runs"). Outside it the cell term is carried on, not held as the distance
    /// terms are (`Prediction.outsideCells`): the explorer's small charges lie there (50 kg on 2 m
    /// cells is 0.54, on Beirut's 6 m 1.6). The widest reading, so that only loads no fit has
    /// covered are marked.
    public static let fittedCellRange: ClosedRange<Double> = 0.018...0.15

    /// The cells over W^(1/3), m/kg^(1/3), at which the cell term is taken for a run on `scaled`:
    /// within `fittedCellRange` or past its fine end, `scaled` itself (carried on); past its coarse
    /// end, the geometric mean of `scaled` and that end, so that the term's factor on the loads is
    /// halfway, in proportion, between carrying it on and holding it there. Against the explorer's
    /// square and street on 0.5 m cells, 150 m out, the surrogate on 2 m cells reads 0.81–1.08 of
    /// the runs' peaks at 50 and 500 kg this way, against 0.62–0.92 carried on and 1.04–1.41 held
    /// (the user's choice of 26 December 2026; docs/surrogate-first-look.md, "Small charges on
    /// coarse cells"). The live drag's shader does the same (`LiveDrag.metal`, `predictLoad`).
    public static func termCellScaled(_ scaled: Double) -> Double {
        let top = fittedCellRange.upperBound
        return scaled > top ? (scaled * top).squareRoot() : scaled
    }

    /// The steps a pulse's peak and impulse are rounded to, as a share of each: far finer than
    /// the fit's scatter, and coarse enough that a district's components share their pulses (and
    /// so their SDOF responses, `SDOFResponseMemo`).
    public static let quantum = 0.03

    static func quantized(_ x: Double) -> Double {
        x > 0 ? exp((log(x) / log(1 + quantum)).rounded() * log(1 + quantum)) : 0
    }

    /// `component`'s load as a triangular pulse of `prediction`'s peak and impulse (each rounded
    /// to `quantum`, the rise to a twentieth): rising straight to its peak over its rise share of
    /// twice the impulse over the peak, then falling straight to nothing, in bins `binS` s long
    /// from its arrival (the SDOF follows a load for three of its periods after it ends).
    public static func load(_ component: EnvelopeComponent, _ prediction: Prediction, binS: Double)
        -> EnvelopeComponentLoad
    {
        // A front (`Prediction.frontShare`), where a glass judge gave it one, to a hundredth.
        let pressures = pulse(
            peak: quantized(prediction.peakPa), impulse: quantized(prediction.impulsePaS),
            riseShare: (prediction.riseShare * 20).rounded() / 20,
            front: (min(max(prediction.frontShare, 0), 1) * 100).rounded() / 100, binS: binS)
        return EnvelopeComponentLoad(
            id: component.id, owner: component.owner,
            kind: EnvelopeComponentLoad.Kind(rawValue: component.kind.rawValue)!,
            region: component.region,
            axis: component.axis, binS: binS, outerPa: pressures,
            innerPa: [Double](repeating: 0, count: pressures.count),
            supportEdges: component.supportEdges, startS: prediction.arrivalS, outward: component.outward)
    }

    /// The same pulse arriving with a front (`Coefficients.GlassFront`): `front` times `peak` at
    /// once, the rest over `riseShare` of its length, then falling straight to nothing, carrying
    /// `impulse` Pa s; without a front (or a rise), the triangle below, bin for bin.
    static func pulse(peak: Double, impulse: Double, riseShare: Double, front: Double, binS: Double)
        -> [Double]
    {
        guard front > 0, riseShare > 0 else {
            return pulse(peak: peak, impulse: impulse, riseShare: riseShare, binS: binS)
        }
        // A front of `front` times the peak at once, rising straight to the peak over its rise
        // share, then falling straight to nothing: its length is what carries the impulse.
        let duration = peak > 0 ? 2 * impulse / (peak * (1 + riseShare * front)) : 0
        let rise = riseShare * duration
        let count = max(1, Int((duration / binS).rounded(.up)))
        func impulseTo(_ t: Double) -> Double {
            guard duration > 0 else { return 0 }
            let t = min(max(t, 0), duration)
            if t <= rise { return peak * (front * t + (1 - front) * 0.5 * t * t / rise) }
            let fall = duration - rise
            let left = duration - t
            return 0.5 * peak * rise * (1 + front) + 0.5 * peak * (fall - left * left / fall)
        }
        return (0..<count).map { n -> Double in
            let a = Double(n) * binS
            return (impulseTo(a + binS) - impulseTo(a)) / binS
        }
    }

    /// A triangular pulse's bins' mean pressures, Pa: `peak` Pa reached over `riseShare` of its
    /// length, then falling straight to nothing, carrying `impulse` Pa s.
    static func pulse(peak: Double, impulse: Double, riseShare: Double, binS: Double) -> [Double] {
        let duration = peak > 0 ? 2 * impulse / peak : 0
        let rise = riseShare * duration
        let count = max(1, Int((duration / binS).rounded(.up)))
        // The impulse to time t, its rise then its fall.
        func impulseTo(_ t: Double) -> Double {
            guard duration > 0 else { return 0 }
            let t = min(max(t, 0), duration)
            if t <= rise { return rise > 0 ? 0.5 * peak * t * t / rise : 0 }
            let fall = duration - rise
            let left = duration - t
            return 0.5 * peak * rise + 0.5 * peak * (fall - left * left / fall)
        }
        // Each bin's mean over its width.
        return (0..<count).map { n -> Double in
            let a = Double(n) * binS
            return (impulseTo(a + binS) - impulseTo(a)) / binS
        }
    }

    /// A first look at `scene`'s envelopes: every component with a face on the air, its features
    /// and its predicted load, laid out on cells `cellSize` m across as a run's would be.
    public struct Estimate: Sendable {
        public var components: [EnvelopeComponent]
        /// Each component's owner, by index in `scene.envelopeObjects`.
        public var owners: [Int]
        /// Each owner's key for its draws (`SceneObject.drawKey`), by index in
        /// `scene.envelopeObjects`; empty for an estimate made without them.
        public var ownerKeys: [UInt64] = []
        public var features: [Features]
        public var predictions: [Prediction]
        /// The predicted loads as a run's recorder would give them, for `EnvelopeDamageAssessment`.
        public var loads: [EnvelopeComponentLoad]
        public var seconds: Double
        /// A preview's passes' times (`Prepared.preview`); nil for any other estimate.
        public var previewStages: Prepared.PreviewStages?

        /// The components outside the distances the terms were fitted over, their loads extrapolated.
        public var outsideFit: Int { predictions.filter(\.outsideFit).count }
        /// The components whose charge's cells lie outside those the terms were fitted over
        /// (`fittedCellRange`), their loads extrapolated in the cells.
        public var outsideCells: Int { predictions.filter(\.outsideCells).count }
    }

    public static func estimate(
        scene: Scenario, cellSize: Float, binS: Double = 0.7e-3, coefficients: Coefficients = .adopted,
        roofCoefficients: Coefficients? = .roofs
    ) -> Estimate {
        let start = ContinuousClock.now
        let objects = scene.envelopeObjects
        let raster = Raster(
            objects: objects, blocks: scene.boxes, terrain: scene.terrain, cell: cellSize,
            incidence: coefficients.incidence)
        let charge = scene.charge.position
        let mass = Double(scene.charge.mass)
        let open = raster.openReach(around: charge)
        var perObject = [[(EnvelopeComponent, Features, Prediction, EnvelopeComponentLoad)]](
            repeating: [], count: objects.count)
        perObject.withUnsafeMutableBufferPointer { out in
            concurrently(iterations: objects.count) { n in
                guard let envelope = objects[n].envelope else { return }
                out[n] = envelope.components(owner: objects[n].id, cellSize: cellSize)
                    .filter { facesAir($0, raster: raster) }
                    .map { component in
                        var f = features(component, owner: n, charge: charge, raster: raster)
                        f.chargeOpenM = open
                        // Roofs on their own terms, the rest on the façades'.
                        let p = predict(
                            f, mass: mass, cellSize: Double(cellSize),
                            coefficients: component.kind == .roof
                                ? roofCoefficients ?? coefficients : coefficients)
                        return (component, f, p, load(component, p, binS: binS))
                    }
            }
        }
        var result = Estimate(
            components: [], owners: [], features: [], predictions: [], loads: [], seconds: 0)
        result.ownerKeys = objects.map(\.drawKey)
        for (n, list) in perObject.enumerated() {
            for (component, f, p, l) in list {
                result.components.append(component)
                result.owners.append(n)
                result.features.append(f)
                result.predictions.append(p)
                result.loads.append(l)
            }
        }
        let took = start.duration(to: .now)
        result.seconds = Double(took.components.seconds) + Double(took.components.attoseconds) * 1e-18
        return result
    }
}

extension FacadeLoadSurrogate {
    /// What a first look is, in a line.
    public static let method =
        "Each envelope component's load from its distance, facing and the buildings in the way: "
        + "Kingery–Bulmash's incident and reflected values corrected by terms fitted to BombCAD's district "
        + "runs, as a triangular pulse into the same SDOF damage as a run's histories. An estimate, not a run."

    /// Its standing: how it compared with a full run it was not fitted to, worded from the
    /// standing table's figures (validation.md, "Estimates beside a run").
    public static let standing: [String] = {
        let glass = ValidationTables.figure("surrogateGlassSides")
        let concrete = ValidationTables.figure("surrogateConcrete")
        let stone = ValidationTables.figure("surrogateStone")
        let roof = ValidationTables.figure("surrogateRoof")
        let near = ValidationTables.figure("surrogateNearPeak")
        let far = ValidationTables.figure("surrogateFarLoads")
        let shielded = ValidationTables.figure("surrogateCloseInShielded")
        return [
            "An estimate, not a run. Against Beirut's full runs at 0.2, 0.5 and 1.1 kt, their top clear (8 m air refined "
                + "to 4 m; its terms, refitted on runs with their top clear and given far terms from runs to 3 km across "
                + "made-up districts, each wall facing as its building's map outline, took five of Beirut's near boxes "
                + "about the same charge, on 2 m air, not these runs):",
            "Glass: each building side's state (none broken, some, blown out) agreed with the run's for \(glass.percent) "
                + "of sides deep in the district, hardly ever two states apart; the share of sides broken by distance "
                + "came within 0.1 of the run's to 1.75 km at 0.2 kt and 2.5 km at 0.5 kt, and at 0.2 kt fell short "
                + "beyond: low, the unsafe side. Each wall faces as its building's map outline, so the same city gives "
                + "the same estimate whatever its angle to the cells: with Beirut turned 45°, within 1.5% from line to "
                + "line, as the run's own peaks moved within 2.5%. A district laid out before 28 October 2026 has no "
                + "outlines, and its walls face as the cells' staircase of faces, which reads a front at a slant to "
                + "the cells as more oblique than it is (up to 12% low on a diagonal): make it again with New District.",
            "Walls and roofs: not to be relied on. Of the components either called damaged, \(concrete.percent) of the "
                + "concrete, \(stone.percent) of the stone and \(roof.percent) of the roofs took the run's level. Run the "
                + "scene for the structure.",
            "Loads: peaks \(near.ratio) of the run's on the median to Z 20 m/kg^(1/3), each scattered by about ×1.3; "
                + "further out \(far.ratio) times on the median.",
            "Close in, Z 1.5–4.6 m/kg^(1/3), Kingery–Bulmash's base times the open façades' ratio on fine runs; "
                + "a street the line runs down raises the loads by the fine canyon runs' terms; behind buildings the "
                + "loads are lowered the more, the narrower the charge's surroundings (fitted on charges among "
                + "Beirut's buildings). Behind buildings close in it reads \(String(format: "%.1f–%.1f", shielded.low, shielded.high)) "
                + "times the 4 m runs' peaks, upper storeys the higher.",
            "Outside Z 1.5–38.7 m/kg^(1/3) its terms are held at the range's end and its loads extrapolated: "
                + "marked as such.",
            "A charge whose centre stands more than 0.4 m/kg^(1/3) above the ground is taken as an air burst, by "
                + "UFC 3-340-02's height-of-burst charts: a Mach front along the ground below its triple point, "
                + "the direct wave above it. Its terms were fitted on charges near the ground and have not been "
                + "judged against a run of a raised charge. Above 2.8 m/kg^(1/3) the triple point is carried "
                + "past the charts: marked as outside the fit.",
        ]
    }()

    /// `estimate`'s damage, each building judged on its components' pulses as a run's are on
    /// their histories (`EnvelopeDamageAssessment`), the SDOF responses remembered between them;
    /// and how long it took, s.
    public static func damage(_ estimate: Estimate, constructions: (UUID) -> EnvelopeConstruction) -> (
        buildings: [EnvelopeBuildingDamage], seconds: Double, memo: SDOFResponseMemo
    ) {
        let start = ContinuousClock.now
        let (buildings, memo) = SDOFResponseMemo.remembering {
            EnvelopeDamageAssessment.assess(loads: estimate.loads, constructions: constructions)
        }
        let took = start.duration(to: .now)
        return (
            buildings, Double(took.components.seconds) + Double(took.components.attoseconds) * 1e-18, memo
        )
    }
}

extension FacadeLoadSurrogate.Coefficients {
    /// Refitted on 23 October 2026 (emmettl/bombcad-work#56; docs/surrogate-first-look.md, "The refit
    /// on post-fix and 2 m runs"), on runs after the mapped start on terrain (aff21dff) with air
    /// refined to 2 m below the tops: the peak's terms on the made-up fit set (the dense district at
    /// 20, 100 and 500 t, the sparse fixture at 20 t) and five of Beirut's ten near boxes (150, 300,
    /// 500, 850 and 1,300 t), the impulse's on the fit set alone (`Scripts/fit-surrogate.py`'s least
    /// squares, each run alike). The rise share, the canyon terms (the fine canyon runs', 1 t on 0.5 m
    /// cells), the close-in branch (the fine protective layouts' open façades, `Scripts/fit-close-in.py`;
    /// emmettl/bombcad-work#4), the range and the scatter are as fitted on 4 m cells before. Behind
    /// buildings close in the branch takes the shielding fitted on Beirut's charges among buildings
    /// at five places of ten, the five near boxes and the fit set (`CloseIn.Shielding`). Beirut's
    /// other five places, the near boxes' other yields and two more made-up districts were held out
    /// to judge it on. In use until 25 October 2026, when `clearTop`, refitted on runs whose top
    /// clears the far façades, was adopted (`adopted`); kept as `TermSet.fitted` for earlier records.
    public static let fitted = FacadeLoadSurrogate.Coefficients(
        peak: [
            -2.0548, -0.4514, -0.1530, -0.0814, 0.0065, 0.7851, -0.3127, -0.1531, -0.0230, -0.1477, -0.3890,
            0.0000, 0.6830, 0.0000,
        ],
        impulse: [
            0.2228, -0.4561, -0.1683, 0.1300, -0.0255, 0.2000, -0.1123, -0.2194, -0.0093, -0.0569, 0.2423,
            0.0000, 0.0000, 1.3340,
        ],
        rise: [
            -0.0740, -0.0270, -0.0300, 0.0140, 0.0380, 0.3890, 0.0750, -0.4440, 0.6280, -0.0980, -0.1050,
            0.0000, 0.0000, 0.0000,
        ],
        scaledRange: 4.6...38.7, scatter: SIMD2(0.240, 0.168),
        fittedTo:
            "made-up districts (dense at 20, 100 and 500 t, sparse at 20 t) and Beirut's near boxes at 150, 300, "
            + "500, 850 and 1300 t, after the terrain start fix, on air refined to 2 m; the impulse the made-up "
            + "districts' alone",
        closeIn: CloseIn(
            peak: [-1.574, 1.768, -0.545], impulse: [-0.218, 0.397, -0.226], referenceCell: 0.05,
            heldWithin: 1.5...8, blendTo: 8,
            fittedTo: "open façades of the protective layouts L1-L6, 1 t on 0.5 m cells",
            shielding: CloseIn.Shielding(
                peak: -0.4860, impulse: -0.2653, openScale: 2.0,
                fittedTo:
                    "Beirut's charges at five places of ten (4 m, read as 2 m by ×1.13), its near boxes at "
                    + "150, 300, 500, 850 and 1300 t and the made-up districts on 2 m air")))

}
