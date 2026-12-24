"""Fixed concrete members whose supports yield first, against the clamped line, on the damage references.

    python3 Scripts/reference/fixed_supports_yield.py [--json OUT]

rebuilds each reinforced concrete wall and roof of the 16 October 2026 damage references from
Benchmarks/EnvelopeDamage/sdof-fixed.json (its ultimate resistance, elastic period, ductility and
rotation give its stiffness and mass), drives it with a triangular pulse of the recorded envelope
peak and impulse, and prints the rotation each backbone gives as a share of the detailed
building's (docs/building-envelopes.md, "Fixed supports that yield"):

- the clamped line: elastic–perfectly plastic on the clamped plate's stiffness, as BombCAD's
  `EnvelopePanel.reinforcedConcrete` builds a fixed panel by default;
- supports that yield: the clamped plate until the largest moment (the middle of a long edge)
  reaches the capacity, then the simply supported plate up to the same yield-line resistance, as
  UFC 3-340-02 and Biggs (1964, chapter 5) build a fixed member (`BOMBCAD_FIXED_SUPPORTS_YIELD`).

The plate coefficients are Timoshenko and Woinowsky-Krieger's (1959) as BombCAD tabulates them;
the yield line is Johansen's. The integrator follows `SDOFSystem.integrate`: velocity Verlet at
most a two-hundredth of the period, elastic unloading, rebound to the inward resistance, UFC's
load–mass factor through yield, three periods after the load. The histories are not in the
repository, so the triangle stands in for them: it gives the recorded fixed rotations at a median
0.93 for walls and 0.69 for roofs. The walls are taken as 4 × 6 m and the roofs as 6 × 6 m, the
street study's buildings.
"""

import json
import math
import statistics
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
RATIOS = [1.0, 1.1, 1.2, 1.3, 1.4, 1.5, 1.6, 1.7, 1.8, 1.9, 2.0, 1e9]
DEFLECTION = {
    "simple": [0.00406, 0.00485, 0.00564, 0.00638, 0.00705, 0.00772, 0.00830, 0.00883, 0.00931, 0.00974,
               0.01013, 0.01302],
    "fixed": [0.00126, 0.00150, 0.00172, 0.00191, 0.00207, 0.00220, 0.00230, 0.00238, 0.00245, 0.00249,
              0.00254, 0.00260],
}
MOMENT_FIXED = [0.0513, 0.0581, 0.0639, 0.0687, 0.0726, 0.0757, 0.0780, 0.0799, 0.0812, 0.0822, 0.0829,
                0.0833]
LOAD_MASS = (0.64, 0.67)  # Biggs Table 5.5, fixed two-way panels: elastic, plastic


def coefficient(table, aspect):
    r = max(aspect, 1)
    for i in range(1, len(RATIOS)):
        if r <= RATIOS[i]:
            if RATIOS[i] > 100:
                return table[i]
            t = (r - RATIOS[i - 1]) / (RATIOS[i] - RATIOS[i - 1])
            return table[i - 1] + t * (table[i] - table[i - 1])
    return table[-1]


def supports_yielding(a, b):
    """The support yield over the yield-line resistance, and the simply supported over the clamped
    stiffness, for a fixed a × b panel with equal moment capacities either sign."""
    shape = (3 + (a / b) ** 2) ** 0.5 - a / b
    return shape ** 2 / (48 * coefficient(MOMENT_FIXED, b / a)), (
        coefficient(DEFLECTION["fixed"], b / a) / coefficient(DEFLECTION["simple"], b / a))


def backbone(stiffness, ultimate, yield_share=None, softened_share=None):
    if yield_share is None or yield_share >= 1:
        return [(ultimate / stiffness, ultimate)]
    first = yield_share * ultimate / stiffness
    return [(first, yield_share * ultimate),
            (first + (1 - yield_share) * ultimate / (softened_share * stiffness), ultimate)]


def envelope(points, x):
    if x <= points[0][0]:
        return points[0][1] / points[0][0] * x
    for (x0, y0), (x1, y1) in zip(points, points[1:]):
        if x <= x1:
            return y0 + (y1 - y0) * (x - x0) / (x1 - x0)
    return points[-1][1]


def equivalent_elastic_deflection(points):
    ultimate = points[-1][1]
    area, previous = 0.0, (0.0, 0.0)
    for point in points:
        area += 0.5 * (previous[1] + point[1]) * (point[0] - previous[0])
        previous = point
    return 2 * (previous[0] * ultimate - area) / ultimate


def peak_deflection(points, mass, span, pulse, step):
    """The largest deflection either way under `pulse` (mean pressures per bin of `step`)."""
    elastic, plastic = LOAD_MASS
    ultimate = points[-1][1]
    period = 2 * math.pi * (elastic * mass * equivalent_elastic_deflection(points) / ultimate) ** 0.5
    k = points[0][1] / points[0][0]
    yield_deflection = points[0][0]
    substeps = max(1, math.ceil(step / (period / 200)))
    h = step / substeps
    total_steps = len(pulse) * substeps + math.ceil(3 * period / h)
    state = {"x": 0.0, "permanent": 0.0, "peak": 0.0, "rebound": 0.0, "yielded": False}

    def resistance(x):
        r = k * (x - state["permanent"])
        upper = envelope(points, max(x, state["peak"], yield_deflection))
        lower = -min(envelope(points, max(-x, -state["rebound"], yield_deflection)), upper)
        if r > upper:
            r = upper
            state["permanent"] = x - r / k
            state["yielded"] = state["yielded"] or x > yield_deflection
        elif r < lower:
            r = lower
            state["permanent"] = x - r / k
        return r

    def load_mass(x):
        if not state["yielded"]:
            return elastic
        if math.atan(max(abs(x), state["peak"]) / (span / 2)) <= math.radians(2):
            return 0.5 * (elastic + plastic)
        return plastic

    x = v = 0.0
    acceleration = -resistance(x) / (load_mass(x) * mass)
    for n in range(total_steps):
        p = pulse[n // substeps] if n // substeps < len(pulse) else 0.0
        v += 0.5 * h * acceleration
        x += h * v
        state["peak"] = max(state["peak"], x)
        state["rebound"] = min(state["rebound"], x)
        acceleration = (p - resistance(x)) / (load_mass(x) * mass)
        v += 0.5 * h * acceleration
    return max(state["peak"], -state["rebound"])


def triangle(peak, impulse, step):
    duration = 2 * impulse / peak
    count = math.ceil(duration / step)
    out = []
    for i in range(count):
        start, end = i * step, min((i + 1) * step, duration)
        out.append(peak * (1 - (start + end) / 2 / duration) * (end - start) / step)
    return out


LEVELS = ["none", "moderate", "heavy", "hazardous", "failed"]


def level(ductility, rotation):
    """`EnvelopeDamageLevel.concrete`: ASCE/SEI 59-11's single-reinforced limits."""
    if ductility <= 1:
        return "none"
    for limit, name in ((2, "moderate"), (5, "heavy"), (10, "hazardous")):
        if rotation <= limit:
            return name
    return "failed"


def held(k, ultimate, share, softened, fixity):
    """`EnvelopePanel.fixedBackbone` with a fixity: compliances weighed by f and 1 − f, the edges
    yielding at 1/f of the clamped pressure, then the simply supported stiffness."""
    stiffness = 1 / (fixity / k + (1 - fixity) / (softened * k))
    yield_share = share / fixity if fixity > 0 else None
    return backbone(stiffness, ultimate, yield_share, softened * k / stiffness)


def fixity_sweep(components, fixities=(1.0, 0.5, 0.4, 0.35, 0.3, 0.2, 0.0), step=1e-4):
    """Walls past 0.1° of detailed rotation: the median share of it by charge, for each fixity."""
    table = {}
    for fixity in fixities:
        groups = {}
        for c in components:
            if (c["material"] != "reinforcedConcrete" or c["kind"] != "wall" or c["sdofDuctility"] <= 0
                    or c["sdofRotationDeg"] <= 0 or c["detailedRotationDeg"] <= 0.1):
                continue
            a, b = c["shortSpanM"], 6.0
            ultimate = c["ultimateKPa"] * 1e3
            period = c["periodMs"] / 1e3
            equivalent = math.tan(math.radians(c["sdofRotationDeg"])) * a / 2 / c["sdofDuctility"]
            k = ultimate / equivalent
            mass = k * period ** 2 / (4 * math.pi ** 2) / LOAD_MASS[0]
            share, softened = supports_yielding(a, b)
            pulse = triangle(c["envelopePeakNetKPa"] * 1e3, c["envelopeImpulsePaS"], step)
            x = peak_deflection(held(k, ultimate, share, softened, fixity), mass, a, pulse, step)
            charge = int(c["run"].rsplit("-", 1)[1])
            groups.setdefault(charge, []).append(math.degrees(math.atan(x / (a / 2))) / c["detailedRotationDeg"])
            groups.setdefault(0, []).append(groups[charge][-1])
        table[fixity] = {charge: statistics.median(v) for charge, v in groups.items()}
    return table


def evaluate(components, simple, step=1e-4):
    rows = []
    for c in components:
        if c["material"] != "reinforcedConcrete" or c["sdofDuctility"] <= 0 or c["sdofRotationDeg"] <= 0:
            continue
        a, b = c["shortSpanM"], 6.0
        ultimate = c["ultimateKPa"] * 1e3
        period = c["periodMs"] / 1e3
        # The recorded clamped system: X_E from its rotation and ductility, then its stiffness and mass.
        equivalent = math.tan(math.radians(c["sdofRotationDeg"])) * a / 2 / c["sdofDuctility"]
        k = ultimate / equivalent
        mass = k * period ** 2 / (4 * math.pi ** 2) / LOAD_MASS[0]
        share, softened = supports_yielding(a, b)
        pulse = triangle(c["envelopePeakNetKPa"] * 1e3, c["envelopeImpulsePaS"], step)

        def judged(points):
            x = peak_deflection(points, mass, a, pulse, step)
            rotation = math.degrees(math.atan(x / (a / 2)))
            return rotation, level(x / equivalent_elastic_deflection(points), rotation)

        clamped, clamped_level = judged(backbone(k, ultimate))
        yielding, yielding_level = judged(backbone(k, ultimate, share, softened))
        rows.append({
            "run": c["run"], "id": c["id"], "kind": c["kind"], "detailed": c["detailedRotationDeg"],
            "recorded": c["sdofRotationDeg"], "clamped": clamped, "yielding": yielding,
            "clampedLevel": clamped_level, "yieldingLevel": yielding_level,
            "simple": simple[(c["run"], c["id"])]["sdofRotationDeg"],
        })
    return rows


def main(argv):
    folder = ROOT / "Benchmarks" / "EnvelopeDamage"
    fixed = json.loads((folder / "sdof-fixed.json").read_text())["components"]
    simple = {(c["run"], c["id"]): c for c in json.loads((folder / "sdof-simple.json").read_text())["components"]}
    rows = evaluate(fixed, simple)
    if "--json" in argv:
        Path(argv[argv.index("--json") + 1]).write_text(json.dumps(rows, indent=1))
    for kind in ("wall", "roof"):
        mine = [r for r in rows if r["kind"] == kind]
        past = [r for r in mine if r["detailed"] > 0.1]
        print(f"{kind}s: {len(mine)}; the triangle against the recorded clamped rotation, median "
              f"{statistics.median(r['clamped'] / r['recorded'] for r in mine):.2f}")
        print(f"  {len(past)} past 0.1 degrees of detailed rotation, as shares of it (median, quartiles):")
        for key, label in (("recorded", "fixed, recorded"), ("clamped", "clamped line, triangle"),
                           ("yielding", "supports that yield, triangle"), ("simple", "simply supported, recorded")):
            shares = [r[key] / r["detailed"] for r in past]
            q = statistics.quantiles(shares, n=4)
            print(f"    {label:32s} {statistics.median(shares):.2f}  {q[0]:.2f}-{q[2]:.2f}")
        moved = [r["yielding"] / r["clamped"] for r in past]
        print(f"  supports that yield over the clamped line: median {statistics.median(moved):.2f}, "
              f"largest {max(moved):.2f}")
        up = sum(LEVELS.index(r["yieldingLevel"]) > LEVELS.index(r["clampedLevel"]) for r in mine)
        down = [r for r in mine if LEVELS.index(r["yieldingLevel"]) < LEVELS.index(r["clampedLevel"])]
        print(f"  levels (ductility against X_E, then rotation): {up} rise, {len(down)} fall"
              + "".join(f"\n    {r['run']} {r['id']}: {r['clampedLevel']} -> {r['yieldingLevel']} "
                        f"({r['clamped']:.2f} -> {r['yielding']:.2f} deg)" for r in down))


    print("walls past 0.1 degrees, edges held part of the way (BOMBCAD_EDGE_FIXITY): median share of the")
    print("detailed rotation by charge, triangle")
    for fixity, row in fixity_sweep(fixed).items():
        print(f"  fixity {fixity:.2f}: all {row.pop(0):.2f}; "
              + ", ".join(f"{charge} kg {share:.2f}" for charge, share in sorted(row.items())))


if __name__ == "__main__":
    main(sys.argv[1:])
