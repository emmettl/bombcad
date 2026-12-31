"""UFC 3-340-02's log–log vector charts, read from their drawing commands.

    python3 ufc_loglog.py PDF OUT_DIR

PDF is the manual with Change 2 as WBDG serves it (ufc_3_340_02.pdf). Each figure's page is
converted by `pdftocairo -svg` and `pdftotext -bbox`; each axis is fitted by least squares to its
printed tick labels' centres (log10 value against position), and the fit's largest misfit is
recorded in decades. Each curve is one colour (the legend's), its dashes gathered, the legend's
own sample lines left out, and sampled every 0.05 in log10 x where it is drawn, linearly in
log–log between its points.

- Figure 3-54 (PDF page 698, printed 622): the maximum deflection X_m / X_E of an elasto-plastic
  one-degree-of-freedom system under a triangular load (Biggs's chart), against T / T_N, for
  r_u / P of 0.1 to 2.0. Written to `elastoplastic-triangular.json`.
- Figure 2-7 (PDF page 159, printed 83): the positive phase of a spherical TNT burst in free air at
  sea level (Kingery and Bulmash's free-air curves) against Z = R / W^(1/3) in ft/lb^(1/3).
  Written to `free-air-burst.json`.
"""
import json
import math
import os
import re
import subprocess
import sys
import tempfile

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import svgcurves  # noqa: E402

FIGURES = {
    "elastoplastic-triangular.json": {
        "source": "UFC 3-340-02 (2008, Change 2), Figure 3-54", "page": 698, "printed_page": 622,
        "x": "T / T_N, the load's duration over the natural period",
        "y": "X_m / X_E, the largest deflection over the elastic limit",
        "curve_label": "r_u / P, the resistance over the load's peak",
        "curves": {"0.1": (100, 0, 0), "0.2": (100, 0, 33), "0.3": (100, 0, 67), "0.4": (100, 0, 100),
                   "0.5": (67, 0, 100), "0.6": (33, 0, 100), "0.7": (0, 0, 100), "0.8": (0, 33, 100),
                   "0.9": (0, 67, 100), "1.0": (0, 100, 100), "1.2": (0, 100, 33), "1.5": (0, 100, 0),
                   "2.0": (67, 100, 0)},
        "legend": None,
    },
    "free-air-burst.json": {
        "source": "UFC 3-340-02 (2008, Change 2), Figure 2-7", "page": 159, "printed_page": 83,
        "x": "scaled distance Z = R / W^(1/3) (ft/lb^(1/3)), W the TNT charge weight",
        "y": "each curve in its own units, named in its key",
        "curve_label": "the parameter and its units, as the legend gives them",
        "curves": {"P_r psi": (100, 0, 0), "P_so psi": (100, 0, 33), "i_r/W^(1/3) psi-ms/lb^(1/3)": (100, 0, 67),
                   "i_s/W^(1/3) psi-ms/lb^(1/3)": (100, 0, 100), "t_a/W^(1/3) ms/lb^(1/3)": (67, 0, 100),
                   "t_o/W^(1/3) ms/lb^(1/3)": (33, 0, 100), "U ft/ms": (0, 0, 100),
                   "L_w/W^(1/3) ft/lb^(1/3)": (0, 33, 100)},
        "legend": (349.08, 474.06, 143.40, 244.56),  # x0, x1, top, bottom of the legend's box
    },
}


def colour(stroke):
    return tuple(round(float(v)) for v in re.findall(r"([\d.]+)%", stroke))


def ticks(words_html, frame):
    """The printed tick labels: (value, centre) left of the frame (y) and just below it (x)."""
    left, bottom = [], []
    for x0, y0, x1, y1, text in re.findall(
            r'<word xMin="([\d.]+)" yMin="([\d.]+)" xMax="([\d.]+)" yMax="([\d.]+)">([\d.]+)</word>', words_html):
        x0, y0, x1, y1 = map(float, (x0, y0, x1, y1))
        if x1 < frame[0] - 1 and frame[2] - 10 < y0 < frame[3] + 5:
            left.append((float(text), (y0 + y1) / 2))
        elif frame[3] < y0 < frame[3] + 20:
            bottom.append((float(text), (x0 + x1) / 2))
    return left, bottom


def fit(pairs):
    """Position -> log10 value by least squares, and the largest misfit in decades."""
    values = np.log10([v for v, _ in pairs])
    positions = np.array([p for _, p in pairs])
    a, b = np.polyfit(positions, values, 1)
    return (lambda p: a * p + b), float(np.max(np.abs(np.polyval([a, b], positions) - values)))


def frame(strokes):
    """The chart's frame: the extent of its grey gridlines (x0, x1, top, bottom)."""
    grey = np.concatenate([s["points"] for s in strokes if colour(s["stroke"]) == (75, 75, 75)])
    return grey[:, 0].min(), grey[:, 0].max(), grey[:, 1].min(), grey[:, 1].max()


def digitise(pdf, spec):
    work = tempfile.mkdtemp()
    svg, words = os.path.join(work, "page.svg"), os.path.join(work, "page.html")
    page = str(spec["page"])
    subprocess.run(["pdftocairo", "-f", page, "-l", page, "-svg", pdf, svg], check=True)
    subprocess.run(["pdftotext", "-f", page, "-l", page, "-bbox", pdf, words], check=True)
    strokes = svgcurves.strokes(svg)
    box = frame(strokes)
    with open(words, encoding="utf-8") as handle:
        left, bottom = ticks(handle.read(), box)
    log_x, mx = fit(bottom)
    log_y, my = fit(left)
    legend = spec["legend"]
    curves = {}
    for label, key in spec["curves"].items():
        parts = []
        for s in strokes:
            p = s["points"]
            if colour(s["stroke"]) != key:
                continue
            if legend and p[:, 0].min() >= legend[0] and p[:, 0].max() <= legend[1] and \
                    p[:, 1].min() >= legend[2] and p[:, 1].max() <= legend[3]:
                continue
            parts.append(p)
        pts = np.concatenate(parts)
        lx, ly = log_x(pts[:, 0]), log_y(pts[:, 1])
        order = np.argsort(lx, kind="stable")
        lx, ly = lx[order], ly[order]
        grid = np.arange(math.ceil(lx.min() / 0.05 - 1e-6) * 0.05, lx.max() + 1e-9, 0.05)
        curves[label] = [[round(float(10 ** g), 4), float(f"{10 ** np.interp(g, lx, ly):.5g}")] for g in grid]
    out = {k: spec[k] for k in ("source", "x", "y", "curve_label")}
    out.update({"pdf_page": spec["page"], "printed_page": spec["printed_page"],
                "tick_misfit_decades": round(max(mx, my), 5), "curves": curves})
    return out


def main(pdf, folder):
    for name, spec in FIGURES.items():
        data = digitise(pdf, spec)
        text = json.dumps(data, indent=1)
        text = re.sub(r"\[\s*(-?[\d.e+-]+),\s*(-?[\d.e+-]+)\s*\]", r"[\1, \2]", text)
        with open(os.path.join(folder, name), "w") as handle:
            handle.write(text + "\n")
        print(f"{name}: {len(data['curves'])} curves, tick-label misfit {data['tick_misfit_decades']} decades")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
