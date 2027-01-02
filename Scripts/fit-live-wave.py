#!/usr/bin/env python3
"""Fits the live blast wave's correction to Kingery–Bulmash (`LiveWave.Coefficients`;
docs/live-wave.md) on cells sampled from BombCAD's 4 m district runs by
`blastmodel live-wave-judge --coefficients none --samples file.tsv`.

    python3 -I Scripts/fit-live-wave.py --peaks peaks.tsv [more.tsv …] [--arrivals arrivals.tsv] [--out fit.json]
    python3 -I Scripts/fit-live-wave.py --peaks peaks.tsv [more.tsv …] --charge base.json [--out fit.json]

The peak's log over Kingery–Bulmash's at the path's length is fitted as
c0 + c1 x + c2 x² + c3 s + c4 s x, with x = ln Z of the path and s = ln(L/R), the path's excess
over the straight line; the arrival's as a0 + a1 x + a2 s. Each run weighs alike; cells under
200 Pa in the run, and those within 50 m of the charge, are left out. Ranges are the 2nd to 98th percentiles of x and s.

With `--charge base.json` the base terms are kept as that file gives them and the charge's term
(`LiveWave.Coefficients.charge`, 2 January 2027) is fitted on what they leave: the peak's log takes
k0 + k1 k over the whole field, where k = ln(4 m / W^(1/3)) is the 4 m runs' cell over the charge's
length, held at the range of k fitted over. Give the made-up districts' samples only, to hold Beirut out.
"""

import argparse
import csv
import json
import math
import sys

import numpy as np


def read(path):
    with open(path) as f:
        rows = list(csv.DictReader(f, delimiter="\t"))
    return rows


def features(rows, target, with_charge=False):
    x, s, y, w, runs, k = [], [], [], [], [], []
    for r in rows:
        mass = float(r["massKg"])
        path = float(r["pathM"])
        straight = float(r["straightM"])
        # Close in the cells' arrivals are milliseconds, read off the mapped start's own front.
        if not (math.isfinite(path) and path > 0 and straight >= 50):
            continue
        if target == "peak":
            run, base = float(r["runPeakPa"]), float(r["livePeakPa"])
            if run < 200 or base <= 0:
                continue
        else:
            run, base = float(r["runArrivalS"]), float(r["liveArrivalS"])
            if not (math.isfinite(run) and run > 0 and math.isfinite(base) and base > 0):
                continue
        x.append(math.log(max(path, 2.0) / mass ** (1 / 3)))
        s.append(math.log(max(path, 1e-3) / max(straight, 1e-3)))
        y.append(math.log(run / base))
        k.append(math.log(CHARGE_CELL_M / mass ** (1 / 3)))
        runs.append(r["run"])
    counts = {}
    for run in runs:
        counts[run] = counts.get(run, 0) + 1
    w = [1.0 / counts[run] for run in runs]
    if with_charge:
        return np.array(x), np.array(s), np.array(y), np.array(w), np.array(k)
    return np.array(x), np.array(s), np.array(y), np.array(w)


# The cells of the runs the charge's term is fitted on, m (`LiveWave.Coefficients.chargeCell`).
CHARGE_CELL_M = 4.0


def base_peak(coefficients, x, s):
    """The base terms' correction to the peak's log, each held at its range's ends."""
    lo, hi = coefficients["logZRange"]
    slo, shi = coefficients["excessRange"]
    xc, sc = np.clip(x, lo, hi), np.clip(s, slo, shi)
    c = coefficients["peak"]
    return c[0] + c[1] * xc + c[2] * xc**2 + c[3] * sc + c[4] * sc * xc


def fit_charge(rows, coefficients):
    """The charge's term on what the base terms leave: k0 + k1 k, and the range of k."""
    x, s, y, w, k = features(rows, "peak", with_charge=True)
    residual = y - base_peak(coefficients, x, s)
    design = np.column_stack([np.ones_like(k), k])
    terms, sd = fit(design, residual, w)
    before = math.sqrt(float(np.sum(w * residual**2) / np.sum(w)))
    print(f"charge: {len(y)} cells, ln-scatter before {before:.4f}, after {sd:.4f}")
    print("  terms", ", ".join(f"{c:.4f}" for c in terms))
    return [float(c) for c in terms], [float(k.min()), float(k.max())]


def fit(design, y, w):
    sw = np.sqrt(w)
    coef, *_ = np.linalg.lstsq(design * sw[:, None], y * sw, rcond=None)
    residual = y - design @ coef
    sd = math.sqrt(float(np.sum(w * residual**2) / np.sum(w)))
    return coef, sd


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--peaks", required=True, nargs="+")
    parser.add_argument("--arrivals")
    parser.add_argument("--charge", help="base terms (a fit's JSON): fit the charge's term on them")
    parser.add_argument("--out")
    args = parser.parse_args()
    rows = [r for path in args.peaks for r in read(path)]

    if args.charge:
        with open(args.charge) as f:
            result = json.load(f)
        result["charge"], result["chargeRange"] = fit_charge(rows, result)
        text = json.dumps(result, indent=2)
        print(text)
        if args.out:
            with open(args.out, "w") as f:
                f.write(text + "\n")
        return 0

    x, s, y, w = features(rows, "peak")
    lo, hi = np.percentile(x, [2, 98])
    slo, shi = 0.0, float(np.percentile(s, 98))
    xc, sc = np.clip(x, lo, hi), np.clip(s, slo, shi)
    design = np.column_stack([np.ones_like(xc), xc, xc**2, sc, sc * xc])
    peak, peak_sd = fit(design, y, w)
    print(f"peak: {len(y)} cells, ln-scatter before {math.sqrt(float(np.sum(w * y**2) / np.sum(w))):.3f}, after {peak_sd:.3f}")
    print("  terms", ", ".join(f"{c:.4f}" for c in peak))

    arrival = np.zeros(3)
    if args.arrivals:
        ax, as_, ay, aw = features(read(args.arrivals), "arrival")
        axc, asc = np.clip(ax, lo, hi), np.clip(as_, slo, shi)
        design = np.column_stack([np.ones_like(axc), axc, asc])
        arrival, arrival_sd = fit(design, ay, aw)
        print(f"arrival: {len(ay)} cells, ln-scatter before {math.sqrt(float(np.sum(aw * ay**2) / np.sum(aw))):.4f}, after {arrival_sd:.4f}")
        print("  terms", ", ".join(f"{c:.5f}" for c in arrival))

    result = {
        "peak": [float(c) for c in peak],
        "arrival": [float(c) for c in arrival],
        "logZRange": [float(lo), float(hi)],
        "excessRange": [slo, shi],
    }
    text = json.dumps(result, indent=2)
    print(text)
    if args.out:
        with open(args.out, "w") as f:
            f.write(text + "\n")


if __name__ == "__main__":
    sys.exit(main())
