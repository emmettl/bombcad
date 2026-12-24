import Foundation

/// A spread of outcomes, shown (emmettl/bombcad-work#120; docs/outcome-spread.md): a handful of the
/// quick estimate's own draws, each one way the blast could go, from milder to worse, so that the
/// uncertainty is seen rather than read as a chance.
///
/// The full estimate already draws its glass and walls many times (100 in the app) over what is not
/// known: the charge's yield, each building's glass and wall strength, and the surrogate's scatter
/// about the runs it was fitted to (`FacadeLoadSurrogate.Uncertainty`). The chances the views colour
/// by are those draws counted. Here the draws are kept, ranked by how much each breaks, and the ones
/// at evenly spaced ranks picked: with five of 100, the 10th, 30th, 50th, 70th and 90th, so each
/// stands for a fifth of the draws and the middle one is the most typical. Each is a whole district
/// in one draw, its glass and walls drawn together (the same yield and building strengths).
///
/// It is the estimate's spread, not the event's: it shows how much the answer moves with what is
/// not known, and the estimate's own errors against BombCAD's runs (each layer's standing) come on
/// top. Within one draw a side's load error is drawn separately for its glass and for its walls,
/// as the chances always have been, so a side's glass and walls do not move together beyond the
/// yield.
public struct OutcomeSpread: Sendable {
    /// What the outcomes are ranked by: the explorer's measures (`ExplorerSnapshot.Measure`).
    public typealias Measure = ExplorerSnapshot.Measure

    /// One way it could go: one draw of the estimate's.
    public struct Outcome: Sendable, Equatable {
        /// Which draw of the estimate's it is, 0-based.
        public var draw: Int
        /// Its place among the draws, ranked by the measure: the share of draws milder than it, 0 to
        /// 1 (0.1 for the 10th of 100).
        public var rank: Double
        /// The draw's yield over the charge as given (1 where the yield is not drawn).
        public var chargeFactor: Double
        /// Each glazed side's glass in this draw: `someBroken` the chance some pane breaks under the
        /// draw's loads (the panes' own scatter is still a chance), `blownOut` 0 or 1, the rest as
        /// the draw gave them. In the estimate's order of sides.
        public var sides: [FacadeLoadSurrogate.SideGlass]
        /// Each building's walls and roof in this draw: the worst damage levels reached.
        public var structure: [UUID: FacadeLoadSurrogate.StructureDraw]
        /// How far the windows break in this draw, as the explorer gives it for the chances.
        public var reach: ExplorerReach

        /// The glazed sides blown in (nine in ten panes broken).
        public var sidesBlownIn: Int { sides.filter { $0.blownOut >= 0.5 }.count }
        /// The buildings whose walls are damaged moderately or worse.
        public var buildingsWallsDamaged: Int {
            structure.values.filter { Int($0.walls) >= EnvelopeDamageLevel.moderate.rawValue }.count
        }
        /// The glazed sides whose glass is likely (more than even) to be thrown past 3 m (GSA 3b).
        public var sidesThrown: Int { sides.filter { $0.thrownPast3b > 0.5 }.count }

        /// Each building's colour code by its sides' glass in this draw, on the explorer's scale as
        /// the chances are (`ExplorerColours.glassCodes`).
        public var glassCodes: [UUID: Int] { ExplorerColours.glassCodes(sides) }

        /// Each building's code by its walls in this draw: damaged moderately or worse the top of
        /// the scale on every side, else the bottom, as a chance of 1 or 0.
        public var wallCodes: [UUID: Int] {
            structure.mapValues { draw in
                let chance = Int(draw.walls) >= EnvelopeDamageLevel.moderate.rawValue ? 1.0 : 0.0
                return EnvelopeChanceColour.code([
                    (0, -1, chance), (0, 1, chance), (1, -1, chance), (1, 1, chance),
                ])
            }
        }

        /// Each building's code by the chance its glass is thrown past 3 m in this draw, its sides'.
        public var thrownCodes: [UUID: Int] {
            Dictionary(grouping: sides, by: \.owner).mapValues { sides in
                EnvelopeChanceColour.code(sides.map { ($0.axis, $0.outward, $0.thrownPast3b) })
            }
        }

        /// The codes for `measure`.
        public func codes(_ measure: Measure) -> [UUID: Int] {
            switch measure {
            case .glass: glassCodes
            case .walls: wallCodes
            case .thrown: thrownCodes
            }
        }
    }

    /// The draws the estimate made, all of them, and the yields they took over the charge's.
    public var draws: Int
    public var chargeFactors: [Double]
    /// Each draw's severity by each measure, by draw.
    public var severity: [Measure: [Double]]
    /// How many outcomes to show.
    public var count: Int

    private var glass: [FacadeLoadSurrogate.SideGlass]
    private var glassDraws: [[FacadeLoadSurrogate.GlassDraw]]
    private var owners: [UUID]
    private var structureDraws: [[FacadeLoadSurrogate.StructureDraw]]

    /// From the estimate's draws: `sides` the glass's chances and `glassDraws` each side's draws
    /// (`glassProbabilities(keepDraws:)`), `structure` the walls' chances and `structureDraws` each
    /// building's (`structureProbabilities(keepDraws:)`), all taken with the same `uncertainty` about
    /// a charge of `mass` kg; `count` outcomes to show. Nil where no draws were kept, or fewer
    /// draws were made than outcomes asked.
    public init?(
        sides: [FacadeLoadSurrogate.SideGlass], glassDraws: [[FacadeLoadSurrogate.GlassDraw]]?,
        structure: [FacadeLoadSurrogate.StructureChance],
        structureDraws: [[FacadeLoadSurrogate.StructureDraw]]?,
        uncertainty: FacadeLoadSurrogate.Uncertainty, mass: Double, count: Int = 5
    ) {
        let draws = max(1, uncertainty.samples)
        let glassDraws = glassDraws ?? []
        let structureDraws = structureDraws ?? []
        guard count >= 1, draws >= count, !glassDraws.isEmpty || !structureDraws.isEmpty,
            glassDraws.isEmpty || glassDraws.count == sides.count,
            structureDraws.isEmpty || structureDraws.count == structure.count,
            glassDraws.allSatisfy({ $0.isEmpty || $0.count == draws }),
            structureDraws.allSatisfy({ $0.count == draws })
        else { return nil }
        self.draws = draws
        self.count = count
        self.glass = glassDraws.isEmpty ? [] : sides
        self.glassDraws = glassDraws
        self.owners = structureDraws.isEmpty ? [] : structure.map(\.owner)
        self.structureDraws = structureDraws
        chargeFactors = mass > 0 ? uncertainty.masses(base: mass, draws: draws).map { $0 / mass } : []
        var glassSeverity = [Double](repeating: 0, count: draws)
        var thrownSeverity = [Double](repeating: 0, count: draws)
        for side in glassDraws where !side.isEmpty {
            for (k, d) in side.enumerated() {
                glassSeverity[k] += 0.5 * Double(d.someBroken) + (d.blownOut ? 0.5 : 0)
                thrownSeverity[k] += Double(d.thrownPast3b)
            }
        }
        var wallSeverity = [Double](repeating: 0, count: draws)
        for building in structureDraws {
            for (k, d) in building.enumerated() {
                // Moderate or worse counts whole; a heavier level adds a little, so that of two
                // draws with as many walls damaged the one with heavier damage ranks worse.
                let level = Int(d.walls)
                if level >= EnvelopeDamageLevel.moderate.rawValue {
                    wallSeverity[k] += 1 + 0.01 * Double(level - EnvelopeDamageLevel.moderate.rawValue)
                }
            }
        }
        severity = [.glass: glassSeverity, .walls: wallSeverity, .thrown: thrownSeverity]
    }

    /// The draws in order from mildest to worst by `measure`; draws as bad as each other by the
    /// glass, then by their yield, then by their number, so that the order is always the same.
    public func ranked(by measure: Measure) -> [Int] {
        let primary = severity[measure] ?? []
        let glass = severity[.glass] ?? []
        let factors = chargeFactors
        return (0..<draws).sorted { a, b in
            let pa = primary.isEmpty ? 0 : primary[a]
            let pb = primary.isEmpty ? 0 : primary[b]
            if pa != pb { return pa < pb }
            let ga = glass.isEmpty ? 0 : glass[a]
            let gb = glass.isEmpty ? 0 : glass[b]
            if ga != gb { return ga < gb }
            let fa = factors.isEmpty ? 1 : factors[a]
            let fb = factors.isEmpty ? 1 : factors[b]
            if fa != fb { return fa < fb }
            return a < b
        }
    }

    /// The outcomes to show by `measure`, mildest first: the draws at ranks (i + ½)/count of the
    /// draws, i from 0.
    public func outcomes(by measure: Measure) -> [Outcome] {
        let order = ranked(by: measure)
        return (0..<count).map { i in
            let position = min(draws - 1, Int((Double(i) + 0.5) / Double(count) * Double(draws)))
            return outcome(draw: order[position], rank: Double(position) / Double(draws))
        }
    }

    /// Draw `k` as an outcome, at `rank`.
    public func outcome(draw k: Int, rank: Double) -> Outcome {
        var sides: [FacadeLoadSurrogate.SideGlass] = []
        sides.reserveCapacity(glass.count)
        for (s, chance) in glass.enumerated() {
            var side = chance
            if let d = glassDraws[s].indices.contains(k) ? glassDraws[s][k] : nil {
                side.someBroken = Double(d.someBroken)
                side.blownOut = d.blownOut ? 1 : 0
                side.fractionBroken = Double(d.fraction)
                side.thrownPast3b = Double(d.thrownPast3b)
                side.openingsBlownOut = Double(d.openingsOut)
                side.thrownHurt = Double(d.hurt)
                // The severe share is not kept draw by draw.
                side.thrownSevere = nil
            } else {
                // A side without strips: no glass, in every draw.
                side.someBroken = 0
                side.blownOut = 0
                side.fractionBroken = 0
                side.thrownPast3b = 0
                side.openingsBlownOut = 0
                side.thrownHurt = nil
                side.thrownSevere = nil
            }
            sides.append(side)
        }
        var structure: [UUID: FacadeLoadSurrogate.StructureDraw] = [:]
        for (b, owner) in owners.enumerated() { structure[owner] = structureDraws[b][k] }
        return Outcome(
            draw: k, rank: rank, chargeFactor: chargeFactors.isEmpty ? 1 : chargeFactors[k], sides: sides,
            structure: structure, reach: ExplorerReach(sides: sides))
    }
}

// MARK: The words

extension OutcomeSpread {
    /// The explorer's lines for the spread by `measure`: what is shown, how far it moves from the
    /// mildest to the worst shown, and what changes between them.
    public func sentences(by measure: Measure) -> [String] {
        let shown = outcomes(by: measure)
        guard let mild = shown.first, let worst = shown.last else { return [] }
        let number = Self.numberWords[count] ?? "\(count)"
        var lines = [
            "\(number.prefix(1).uppercased() + number.dropFirst()) of the \(draws) ways it could go that the estimate "
                + "tried, from milder to worse. Each stands for an equal share of them, and the middle one is the most typical."
        ]
        switch measure {
        case .glass:
            lines.append(Self.reachLine(mild.reach, worst.reach))
        case .walls:
            let a = mild.buildingsWallsDamaged
            let b = worst.buildingsWallsDamaged
            lines.append(
                a == b
                    ? "Walls are damaged at \(Self.buildings(a)) in each."
                    : "Walls are damaged at \(Self.buildings(a)) in the mildest and \(Self.buildings(b)) in the worst."
            )
        case .thrown:
            let a = mild.sidesThrown
            let b = worst.sidesThrown
            lines.append(
                a == b
                    ? "Broken glass is likely to fly deep into the rooms behind \(Self.sides(a)) in each."
                    : "Broken glass is likely to fly deep into the rooms behind \(Self.sides(a)) in the mildest and "
                        + "\(Self.sides(b)) in the worst.")
        }
        lines.append(Self.whyLine(factors: shown.map(\.chargeFactor)))
        return lines
    }

    /// The spread's standing, in the explorer's words.
    public static let standing =
        "This is the spread of our quick estimate, not of a real event: it shows how much the answer moves with "
        + "what nobody knows beforehand. The estimate's own errors, in each layer's \u{201C}How sure?\u{201D}, come on top."

    static let numberWords = [
        1: "one", 2: "two", 3: "three", 4: "four", 5: "five", 6: "six", 7: "seven", 8: "eight", 9: "nine",
    ]

    static func buildings(_ n: Int) -> String { n == 1 ? "1 building" : "\(n) buildings" }
    static func sides(_ n: Int) -> String { n == 1 ? "1 side" : "\(n) sides" }

    /// How far the windows break from the mildest shown to the worst.
    static func reachLine(_ mild: ExplorerReach, _ worst: ExplorerReach) -> String {
        switch (mild.windowsBreakM, worst.windowsBreakM) {
        case (nil, nil):
            return "Few windows are likely to break in any of them."
        case (nil, let b?):
            return "In the mildest few windows break; in the worst they break out to about "
                + "\(ExplorerWords.distanceText(b)) from the charge."
        case (let a?, let b?):
            if worst.beyondScene {
                return
                    "Windows break out to about \(ExplorerWords.distanceText(a)) in the mildest, and right to the "
                    + "edge of the scene in the worst."
            }
            if ExplorerWords.distanceText(a) == ExplorerWords.distanceText(b) {
                return "Windows break out to about \(ExplorerWords.distanceText(a)) in each."
            }
            return
                "Windows break out to about \(ExplorerWords.distanceText(a)) from the charge in the mildest and "
                + "\(ExplorerWords.distanceText(b)) in the worst."
        case (let a?, nil):
            // Ranked by the glass, the worst breaks at least as much; by another measure it need not.
            return
                "Windows break out to about \(ExplorerWords.distanceText(a)) in the mildest, and fewer break in the worst."
        }
    }

    /// What changes between the outcomes shown: the charge's size, where it is drawn, and the rest.
    static func whyLine(factors: [Double]) -> String {
        let low = factors.min() ?? 1
        let high = factors.max() ?? 1
        let rest = "how strong each building's glass and walls are, and the estimate's own scatter"
        guard high / low > 1.02 else {
            return "What changes between them is what nobody knows beforehand: \(rest)."
        }
        return String(
            format:
                "What changes between them is what nobody knows beforehand: the charge's true size (here %.2g to %.2g times "
                + "the size given), %@.", low, high, rest)
    }
}
