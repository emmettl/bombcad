"""Tabulate UFC 3-340-02's height-of-burst charts for BlastModel (Sources/BlastModel/HeightOfBurstCurves.swift).

    python3 Scripts/height-of-burst/tabulate.py <DPlot Plots directory> Sources/BlastModel/HeightOfBurstCurves.swift

Reads the DPlot data published with Change 2 of UFC 3-340-02 (`ufc_3_340_02_dplot_v2.zip` on
WBDG, folder Plots), each curve 200 points:

- 02_009.grf, Figure 2-9: peak reflected pressure Pra (psi) against the angle of incidence, one
  curve for each scaled charge height Hc/W^(1/3) of 0.3, 0.6, 0.8, 1.9, 3.0, 5.3, 7.2, 8.9, 11.9
  and 14.3 ft/lb^(1/3) (the heights are printed on the figure, not in the data);
- 02_010.grf, Figure 2-10: scaled reflected impulse ira/W^(1/3) (psi ms/lb^(1/3)), the same, the
  second height 0.5, not 0.6, as the figure prints it;
- 02_013.grf, Figure 2-13: the scaled height of the triple point against the scaled horizontal
  distance, one curve for each scaled charge height of 1 to 7 ft/lb^(1/3) (labelled in the data);
- 02_007.grf and 02_015.grf, Figures 2-7 and 2-15: the incident peak pressure and scaled incident
  impulse of a free-air and of a hemispherical surface burst, against Z (ft/lb^(1/3)).

The data give the figures' curves themselves, so nothing is read off a drawing. Figures 2-9 and 2-10
are kept at the data's 200 angles, evenly spaced to each curve's end (their turn near 40° needs
them all), Figure 2-13 at 60 distances evenly
spaced over each curve, and Figures 2-7 and 2-15 are kept as the data give them (their impulse curves turn over near
Z 2-2.5 ft/lb^(1/3), which no coarser resampling keeps). Each resampled curve reproduces every one of its 200 points within
0.5% on the interpolation the Swift side uses (asserted below).
"""

import math
import sys
from pathlib import Path

PRESSURE_HEIGHTS = [0.3, 0.6, 0.8, 1.9, 3.0, 5.3, 7.2, 8.9, 11.9, 14.3]
IMPULSE_HEIGHTS = [0.3, 0.5, 0.8, 1.9, 3.0, 5.3, 7.2, 8.9, 11.9, 14.3]
ANGLES = 200
TRIPLE = 60
DISTANCES = 60
TOLERANCE = 0.005


def read(path):
    """DPlot v1.6, 'data' (x,y pairs) or 'dx' (y values, then the first and last x) form:
    [(label, [(x, y)])]."""
    lines = [line.rstrip("\r\n") for line in open(path, errors="replace")]
    kind, count, i, curves = lines[1].strip(), int(lines[2]), 3, []
    for _ in range(count):
        n = int(lines[i])
        i += 1
        if kind == "data":
            points = [tuple(map(float, lines[i + j].split(","))) for j in range(n)]
            i += n + 1
            label = lines[i]
            i += 2
        else:
            values = []
            while len(values) < n:
                values += [float(v) for v in lines[i].split(",")]
                i += 1
            x0, x1 = map(float, lines[i].split(","))
            i += 3
            label = lines[i]
            i += 1
            points = [(x0 + (x1 - x0) * k / (n - 1), values[k]) for k in range(n)]
        curves.append((label.strip(), points))
    return curves


def interpolate(points, x, logx, logy):
    for (x0, y0), (x1, y1) in zip(points, points[1:]):
        if x0 <= x <= x1:
            f = math.log(x / x0) / math.log(x1 / x0) if logx else (x - x0) / (x1 - x0)
            return math.exp(math.log(y0) + f * math.log(y1 / y0)) if logy else y0 + f * (y1 - y0)
    raise ValueError(x)


def even(points, count, logx, logy):
    """`count` points evenly spaced (in the log with `logx`) over the curve, checked back."""
    a, b = points[0][0], points[-1][0]
    if logx:
        xs = [math.exp(math.log(a) + (math.log(b) - math.log(a)) * k / (count - 1)) for k in range(count)]
    else:
        xs = [a + (b - a) * k / (count - 1) for k in range(count)]
    xs[0], xs[-1] = a, b
    table = [(x, interpolate(points, x, logx, logy)) for x in xs]
    worst = max(abs(interpolate(table, x, logx, logy) / y - 1) for x, y in points if y > 0)
    assert worst < TOLERANCE, worst
    return table, worst


def clipped(points, low, high):
    inside = [p for p in points if low <= p[0] <= high]
    return inside


def number(x):
    return "%.6g" % x


def main():
    plots, out = Path(sys.argv[1]), Path(sys.argv[2])
    worst = 0.0
    angle_rows = {}
    for name, figure, heights in (
        ("reflectedPressure", "02_009.grf", PRESSURE_HEIGHTS),
        ("reflectedImpulse", "02_010.grf", IMPULSE_HEIGHTS),
    ):
        rows = []
        for height, (_, points) in zip(heights, read(plots / figure)):
            table, w = even(points, ANGLES, logx=False, logy=True)
            worst = max(worst, w)
            rows.append(
                f"        Angles(height: {number(height)}, end: {number(table[-1][0])}, values: ["
                + ", ".join(number(y) for _, y in table)
                + "]),"
            )
        angle_rows[name] = rows
    triple = []
    for label, points in read(plots / "02_013.grf"):
        table, w = even(points, TRIPLE, logx=False, logy=False)
        worst = max(worst, w)
        triple.append(
            f"        Path(height: {number(float(label))}, from: {number(table[0][0])}, to: {number(table[-1][0])}, "
            "values: [" + ", ".join(number(y) for _, y in table) + "]),"
        )
    bursts = {}
    for name, figure in (("freeAir", "02_007.grf"), ("surface", "02_015.grf")):
        curves = dict(read(plots / figure))
        pressure = next(v for k, v in curves.items() if k.startswith("P{\\dso}"))
        impulse = next(v for k, v in curves.items() if k.startswith("i{\\ds}"))
        # As the data give them: the impulse curves turn over near Z 2-2.5 ft/lb^(1/3), which no
        # resampling coarser than the data keeps within the tolerance.
        bursts[name] = [
            "[" + ", ".join(f"SIMD2({number(x)}, {number(y)})" for x, y in points) + "]"
            for points in (pressure, impulse)
        ]
    text = (
        "// Generated by Scripts/height-of-burst/tabulate.py from UFC 3-340-02's figure data; do not edit.\n"
        f"// Every resampled curve reproduces the data's 200 points within {100 * worst:.2f}%.\n\n"
        "extension HeightOfBurst {\n"
        "    /// Figure 2-9: peak reflected pressure Pra, psi, at 200 angles of incidence evenly spaced from\n"
        "    /// 0° to each curve's end (as the data give them), by scaled charge height Hc/W^(1/3), ft/lb^(1/3).\n"
        "    static let reflectedPressure: [Angles] = [\n" + "\n".join(angle_rows["reflectedPressure"]) + "\n    ]\n\n"
        "    /// Figure 2-10: scaled reflected impulse ira/W^(1/3), psi ms/lb^(1/3), the same.\n"
        "    static let reflectedImpulse: [Angles] = [\n" + "\n".join(angle_rows["reflectedImpulse"]) + "\n    ]\n\n"
        "    /// Figure 2-13: scaled height of the triple point HT/W^(1/3), ft/lb^(1/3), at 60 scaled horizontal\n"
        "    /// distances evenly spaced from `from` to `to`, by scaled charge height.\n"
        "    static let triplePoint: [Path] = [\n" + "\n".join(triple) + "\n    ]\n\n"
        "    /// Figures 2-7 (free air) and 2-15 (hemispherical surface burst): incident peak pressure, psi,\n"
        "    /// and scaled incident impulse, psi ms/lb^(1/3), against Z, ft/lb^(1/3), each (Z, value) as the\n"
        "    /// data give it.\n"
        f"    static let freeAirPressure: [SIMD2<Double>] = {bursts['freeAir'][0]}\n"
        f"    static let freeAirImpulse: [SIMD2<Double>] = {bursts['freeAir'][1]}\n"
        f"    static let surfacePressure: [SIMD2<Double>] = {bursts['surface'][0]}\n"
        f"    static let surfaceImpulse: [SIMD2<Double>] = {bursts['surface'][1]}\n"
        "}\n"
    )
    out.write_text(text)
    print(f"worst resampling error {100 * worst:.3f}%")


if __name__ == "__main__":
    main()
