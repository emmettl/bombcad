"""UFC 3-340-02 Figure 2-193 (the reflected pressure coefficient against the angle of incidence),
read from its drawing commands.

    python3 ufc_2_193.py SVG OUT.json

SVG is the figure's page converted by `pdftocairo -svg` (PDF page 344 of the manual with Change 2
as WBDG serves it, ufc_3_340_02.pdf; printed page 268). The chart is drawn on its side: the angle
of incidence runs up the page and C_r across it, right to left. The frame and the gridlines give
the axes (0–90° and 0–14), checked against every gridline.

Each of the 20 curves is a colour and a dash pattern (the legend's). Four colours are used twice,
once by a high-pressure curve and once by a low one (5000 and 2 psi, 3000 and 1, 2000 and 0.5,
1000 and 0.2), and the low ones cross the high ones' common tail between 60 and 90°. Their
dashes are therefore followed from 0° as two tracks at once: each step extends the track that is
furthest behind with the unclaimed dash whose start lies nearest the track's end, penalised for
turning away from the track's direction. Where the two tracks meet (60–66°) they can trade
tails; the high-pressure curves all share one tail to grazing, the one the 400 psi curve draws,
so the track nearer it past the meeting is taken as the high curve's. The result was checked by
eye against the page.

Each curve is sampled every degree from 0 to 90, linearly between its drawn points, the angle
taken as never decreasing along the curve (where the 5000 psi curve steps up at 47° the sample
takes the step's foot).
"""
import json
import math
import os
import re
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import svgcurves  # noqa: E402

# The legend: colour (percent RGB, rounded) to the curves' peak incident overpressures (psi),
# high-pressure curve first where a colour is used twice.
LEGEND = {
    (100, 0, 0): ["5000", "2"], (100, 0, 33): ["3000", "1"], (100, 0, 67): ["2000", "0.5"],
    (100, 0, 100): ["1000", "0.2"], (67, 0, 100): ["500"], (33, 0, 100): ["400"],
    (0, 0, 100): ["300"], (0, 33, 100): ["200"], (0, 67, 100): ["150"], (0, 100, 100): ["100"],
    (0, 100, 33): ["70"], (0, 100, 0): ["50"], (67, 100, 0): ["30"], (100, 100, 0): ["20"],
    (100, 67, 0): ["10"], (100, 33, 0): ["5"],
}
GRID = (75, 75, 75)


def colour(stroke):
    return tuple(round(float(v)) for v in re.findall(r"([\d.]+)%", stroke))


def calibrate(strokes):
    """The frame (the black rectangle) and the gridlines: angle along -y, C_r along -x."""
    grey = [s["points"] for s in strokes if colour(s["stroke"]) == GRID]
    verticals = sorted(p[0, 0] for p in grey if abs(p[0, 0] - p[-1, 0]) < 0.01)  # C_r gridlines
    horizontals = sorted(p[0, 1] for p in grey if abs(p[0, 1] - p[-1, 1]) < 0.01)  # angle gridlines
    x_all = np.concatenate([p[:, 0] for p in grey])
    y_all = np.concatenate([p[:, 1] for p in grey])
    left, right, top, bottom = x_all.min(), x_all.max(), y_all.min(), y_all.max()
    c_of = lambda x: (right - x) / (right - left) * 14.0
    a_of = lambda y: (bottom - y) / (bottom - top) * 90.0
    misfit = max([abs(c_of(x) - round(c_of(x))) / 14.0 for x in verticals]
                 + [abs(a_of(y) - round(a_of(y) / 10) * 10) / 90.0 for y in horizontals])
    return a_of, c_of, (left, right, top, bottom), misfit


def in_legend(points, box):
    """The legend's sample lines sit inside its box at the chart's upper left (14 > C_r > 9,
    angle 52–80°)."""
    return points[:, 0].min() > box[0] + 20 and points[:, 0].max() < box[0] + 152 and \
        points[:, 1].min() > box[2] + 95 and points[:, 1].max() < box[2] + 253


def tracks(segments, count):
    if count == 1:
        return [sorted(segments, key=lambda s: s[0][0])]
    starts = sorted([s for s in segments if s[0][0] < 3], key=lambda s: -s[0][1])
    out = [[starts[0]], [starts[-1]]]
    left = [s for s in segments if s is not starts[0] and s is not starts[-1]]

    def direction(track):
        pts = [p for s in track[-2:] for p in s]
        (a0, c0), (a1, c1) = pts[max(0, len(pts) - 4)], pts[-1]
        n = math.hypot(a1 - a0, c1 - c0) or 1.0
        return (a1 - a0) / n, (c1 - c0) / n

    def score(track, s):
        end = track[-1][-1]
        da, dc = s[0][0] - end[0], s[0][1] - end[1]
        d = math.hypot(da, dc)
        if d > 24 or da < -1.0:
            return None
        u = direction(track)
        cos = (da * u[0] + dc * u[1]) / d if d > 0.5 else 1.0
        return d + 12.0 * (1.0 - cos)

    done = [False, False]
    while left and not all(done):
        i = min((k for k in range(2) if not done[k]), key=lambda k: out[k][-1][-1][0])
        cands = [(score(out[i], s), j) for j, s in enumerate(left)]
        cands = [c for c in cands if c[0] is not None]
        if not cands:
            done[i] = True
            continue
        out[i].append(left.pop(min(cands)[1]))
    if left:
        raise RuntimeError(f"{len(left)} dashes unclaimed")
    return out


def main(svg, path):
    strokes = svgcurves.strokes(svg)
    a_of, c_of, box, misfit = calibrate(strokes)
    curves = {}
    for key, names in LEGEND.items():
        segments = []
        for s in strokes:
            if colour(s["stroke"]) != key or in_legend(s["points"], box):
                continue
            # page points with the angle and C_r axes the right way round: (along angle, along C)
            pts = [(box[3] - y, box[1] - x) for x, y in s["points"]]
            segments.append(pts if pts[0][0] <= pts[-1][0] else pts[::-1])
        for name, track in zip(names, tracks(segments, len(names))):
            pts = [(a_of(box[3] - a), c_of(box[1] - c)) for seg in track for a, c in seg]
            angle = np.maximum.accumulate([p[0] for p in pts])
            value = np.array([p[1] for p in pts])
            angle, first = np.unique(angle, return_index=True)
            value = value[first]
            grid = np.arange(0, 91)
            sampled = np.interp(grid, angle, value)
            curves[name] = sampled
    # Where a high and a low curve of one colour cross (60–66°) the tracks can trade tails. The
    # high-pressure curves all run down one common tail to grazing, which the 400 psi curve (solid,
    # unshared) draws; whichever track keeps nearer it past the crossing is the high curve's.
    for names in LEGEND.values():
        if len(names) == 2:
            high, low = curves[names[0]], curves[names[1]]
            cross = 58 + int(np.argmin(np.abs(high - low)[58:67]))
            tail = slice(cross + 4, 91)
            if np.mean(np.abs(high[tail] - curves["400"][tail])) > np.mean(np.abs(low[tail] - curves["400"][tail])):
                high[cross:], low[cross:] = low[cross:].copy(), high[cross:].copy()
    curves = {k: [[int(g), round(float(v), 3)] for g, v in enumerate(c)] for k, c in curves.items()}
    order = sorted(curves, key=float, reverse=True)
    data = {
        "source": "UFC 3-340-02 (2008, Change 2), Figure 2-193",
        "pdf_page": 344,
        "printed_page": 268,
        "x": "angle of incidence alpha (degrees, 0 head-on)",
        "y": "reflected pressure coefficient C_r,alpha = P_r,alpha / P_so",
        "curve_label": "peak incident overpressure P_so (psi)",
        "gridline_misfit": round(misfit, 4),
        "curves": {name: curves[name] for name in order},
    }
    text = json.dumps(data, indent=1)
    text = re.sub(r"\[\s*(-?[\d.e+-]+),\s*(-?[\d.e+-]+)\s*\]", r"[\1, \2]", text)
    with open(path, "w") as handle:
        handle.write(text + "\n")
    print(f"{len(curves)} curves, gridline misfit {misfit:.4f}")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
