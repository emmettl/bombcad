"""UFC 3-340-02 Figure 3-44 (the load–mass factor in the plastic range for two-way elements),
read from its drawing commands.

    python3 ufc_3_44.py PDF OUT.json

PDF is the manual with Change 2 as WBDG serves it (ufc_3_340_02.pdf); the figure is its page 669
(printed page 593). Both axes are linear: K_LM from 0.5 to 0.68 across, and up the right-hand
axis the yield line's position x/L (or y/H) from 0 to 0.5 for an element supported on four edges.
Each axis is fitted to its printed tick labels' centres (pdftotext's positions), the frame
being the black rectangle. The one red
curve is sampled every 0.01 of x/L.
"""
import json
import os
import re
import subprocess
import sys
import tempfile

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import svgcurves  # noqa: E402

PAGE = 669
WORD = r'<word xMin="([\d.]+)" yMin="([\d.]+)" xMax="([\d.]+)" yMax="([\d.]+)">([\d.]+)</word>'


def main(pdf, path):
    work = tempfile.mkdtemp()
    svg, words = os.path.join(work, "page.svg"), os.path.join(work, "page.html")
    subprocess.run(["pdftocairo", "-f", str(PAGE), "-l", str(PAGE), "-svg", pdf, svg], check=True)
    subprocess.run(["pdftotext", "-f", str(PAGE), "-l", str(PAGE), "-bbox", pdf, words], check=True)
    strokes = svgcurves.strokes(svg)
    black = np.concatenate([s["points"] for s in strokes if s["stroke"].replace(" ", "") == "rgb(0%,0%,0%)"])
    x0, x1, top, bottom = black[:, 0].min(), black[:, 0].max(), black[:, 1].min(), black[:, 1].max()
    with open(words, encoding="utf-8") as handle:
        found = [(float(a), float(b), float(c), float(d), float(t)) for a, b, c, d, t in re.findall(WORD, handle.read())]
    across = [(t, (a + c) / 2) for a, b, c, d, t in found if bottom < b < bottom + 20]
    right = [(t, (b + d) / 2) for a, b, c, d, t in found if x1 + 1 < a < x1 + 10 and top - 10 < b < bottom + 5]
    fx = np.polyfit([p for _, p in across], [v for v, _ in across], 1)
    fy = np.polyfit([p for _, p in right], [v for v, _ in right], 1)
    misfit = max(np.max(np.abs(np.polyval(fx, [p for _, p in across]) - [v for v, _ in across])) / 0.18,
                 np.max(np.abs(np.polyval(fy, [p for _, p in right]) - [v for v, _ in right])) / 0.5)
    red = np.concatenate([s["points"] for s in strokes if s["stroke"].replace(" ", "") == "rgb(100%,0%,0%)"])
    klm, position = np.polyval(fx, red[:, 0]), np.polyval(fy, red[:, 1])
    order = np.argsort(position)
    grid = np.round(np.arange(0.0, 0.5001, 0.01), 2)
    sampled = np.interp(grid, position[order], klm[order])
    data = {
        "source": "UFC 3-340-02 (2008, Change 2), Figure 3-44", "pdf_page": PAGE, "printed_page": 593,
        "x": "x/L (or y/H): the yield lines' meeting point from the short edge over the long span, "
             "for a two-way element supported on four edges (the right-hand axis)",
        "y": "K_LM, the load-mass factor in the plastic range",
        "tick_misfit_of_axis": round(float(misfit), 5),
        "curve": [[float(g), round(float(v), 4)] for g, v in zip(grid, sampled)],
    }
    text = json.dumps(data, indent=1)
    text = re.sub(r"\[\s*(-?[\d.e+-]+),\s*(-?[\d.e+-]+)\s*\]", r"[\1, \2]", text)
    with open(path, "w") as handle:
        handle.write(text + "\n")
    print(f"tick-label misfit {misfit:.5f} of each axis")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
