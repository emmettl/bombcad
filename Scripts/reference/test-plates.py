"""Tests of the plate reference and two-way panels in the SDOF reference:
python3 Scripts/reference/test-plates.py"""

import math
import os
import re
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
import plates  # noqa: E402
import sdof  # noqa: E402

try:
    import numpy  # noqa: F401

    HAVE_NUMPY = True
except ImportError:
    HAVE_NUMPY = False
    print("SKIP clamped plates: NumPy not installed")

needs_numpy = unittest.skipUnless(HAVE_NUMPY, "NumPy not installed")


class SimplySupported(unittest.TestCase):
    def test_square_plate(self):
        # Timoshenko & Woinowsky-Krieger (1959) §30: α 0.00406, β 0.0479 at ν 0.3.
        s = plates.simply_supported(1.0)
        self.assertAlmostEqual(s["alpha"], 0.00406, delta=0.000005)
        self.assertAlmostEqual(s["beta"], 0.0479, delta=0.00005)

    def test_long_plate_is_a_strip(self):
        # b / a → ∞: the simply supported beam, 5/384, 1/8, K_L 0.64, K_M 0.50 (Biggs Table 5.1).
        s = plates.simply_supported(200.0)
        self.assertAlmostEqual(s["alpha"] / (5 / 384), 1, delta=0.002)
        self.assertAlmostEqual(s["beta"] / 0.125, 1, delta=0.002)
        self.assertAlmostEqual(s["KL"], 0.64, delta=0.005)
        self.assertAlmostEqual(s["KM"], 0.50, delta=0.005)


@needs_numpy
class Clamped(unittest.TestCase):
    def test_square_plate(self):
        # Timoshenko & Woinowsky-Krieger §44: α 0.00126, edge moment 0.0513, middle 0.0231 (ν 0.3).
        c = plates.clamped(1.0)
        self.assertAlmostEqual(c["alpha"], 0.00126, delta=0.000006)
        self.assertAlmostEqual(c["beta"], 0.0513, delta=0.00005)
        self.assertAlmostEqual(c["beta_middle"], 0.0231, delta=0.0003)

    def test_converged_in_terms(self):
        for aspect in (1.0, 2.0):
            c12, c16 = plates.clamped(aspect, 12), plates.clamped(aspect, 16)
            for key in ("alpha", "beta", "KL", "KM"):
                self.assertAlmostEqual(c12[key] / c16[key], 1, delta=2e-4, msg=f"{aspect} {key}")

    def test_long_plate_approaches_the_fixed_strip(self):
        # The fixed beam: 1/384 and 1/12; slowly, the plate's ends still hold it at b / a = 8.
        c = plates.clamped(8.0)
        self.assertAlmostEqual(c["alpha"] / (1 / 384), 1, delta=0.01)
        self.assertAlmostEqual(c["beta"] / (1 / 12), 1, delta=0.03)


class YieldLines(unittest.TestCase):
    def test_search_matches_johansens_closed_form(self):
        for aspect in (1.0, 1.25, 1.5, 2.0, 3.0, 5.0):
            self.assertAlmostEqual(plates.yield_line(aspect)["gamma"] / plates.johansen_closed_form(aspect),
                                   1, delta=1e-9, msg=str(aspect))

    def test_square_mechanism_is_a_pyramid(self):
        p = plates.yield_line(1.0)
        self.assertAlmostEqual(p["gamma"], 24.0, places=6)
        self.assertAlmostEqual(p["KL"], 1 / 3, places=6)
        self.assertAlmostEqual(p["KM"], 1 / 6, places=6)
        self.assertAlmostEqual(p["c"], 0.5, places=6)

    def test_long_plate_is_a_one_way_mechanism(self):
        # b / a → ∞: 8 (m⁺ + m⁻) / a², K_L 1/2, K_M 1/3 (Biggs Table 5.1's plastic uniform load).
        p = plates.yield_line(1000.0)
        self.assertAlmostEqual(p["gamma"] / 8, 1, delta=0.002)
        self.assertAlmostEqual(p["KL"], 0.5, delta=0.001)
        self.assertAlmostEqual(p["KM"], 1 / 3, delta=0.001)


class AgainstUFC(unittest.TestCase):
    """UFC 3-340-02's own two-way factors: Figure 3-44 (digitised) and Table 3-13."""

    def test_plastic_factor_matches_figure_3_44(self):
        import json
        path = os.path.join(ROOT, "Fixtures", "UFC-3-340-02", "two-way-plastic-load-mass.json")
        with open(path, encoding="utf-8") as handle:
            curve = json.load(handle)["curve"]
        position = [p for p, _ in curve]
        for aspect in (1.0, 1.2, 1.5, 2.0, 3.0):
            p = plates.yield_line(aspect)
            x = p["c"] / aspect  # the ridge's end over the long span, the figure's x/L
            i = max(k for k in range(len(position) - 1) if position[k] <= x)
            f = (x - position[i]) / (position[i + 1] - position[i])
            chart = curve[i][1] + f * (curve[i + 1][1] - curve[i][1])
            self.assertAlmostEqual(p["KM"] / p["KL"], chart, delta=0.002, msg=str(aspect))

    def test_table_3_13(self):
        self.assertAlmostEqual(plates.ufc_table_3_13(1.0, "simple"), 0.63)
        self.assertAlmostEqual(plates.ufc_table_3_13(1.5, "fixed"), 0.69)
        self.assertAlmostEqual(plates.ufc_table_3_13(3.0, "simple"), 0.79)
        # Square panels: the table within 0.02 of the static shape's factor.
        self.assertAlmostEqual(plates.ufc_table_3_13(1.0, "simple"), plates.simply_supported(1.0)["KM"]
                               / plates.simply_supported(1.0)["KL"], delta=0.01)


@needs_numpy
class AgainstBombCAD(unittest.TestCase):
    """BombCAD's transcription of Timoshenko's coefficients against the series and Ritz values."""

    def tables(self):
        path = os.path.join(ROOT, "Sources", "BlastModel", "EnvelopeComponentResistance.swift")
        with open(path, encoding="utf-8") as handle:
            text = handle.read()
        out = {}
        for name in ("deflection", "moment"):
            block = re.search(r"static let %s: \[Edges: \[Double\]\] = \[(.*?)\n    \]" % name, text, re.S).group(1)
            for edges in ("simplySupported", "fixed"):
                body = re.search(r"\.%s: \[(.*?)\]" % edges, block, re.S).group(1)
                out[(name, edges)] = [float(v) for v in re.findall(r"[0-9.]+(?:e[0-9]+)?", body)]
        return out

    def test_coefficients_within_rounding(self):
        t = self.tables()
        for i, aspect in enumerate([1.0 + 0.1 * k for k in range(11)]):
            s, c = plates.simply_supported(aspect), plates.clamped(aspect)
            # Three significant figures: half a unit in the last place is up to 0.4%; two
            # (0.00406 at 1.1 and 1.4) are 0.4% and 0.5% off, slips in the source table's last digit.
            self.assertAlmostEqual(t[("deflection", "simplySupported")][i] / s["alpha"], 1, delta=0.006)
            self.assertAlmostEqual(t[("deflection", "fixed")][i] / c["alpha"], 1, delta=0.006)
            self.assertAlmostEqual(t[("moment", "simplySupported")][i] / s["beta"], 1, delta=0.002)
            self.assertAlmostEqual(t[("moment", "fixed")][i] / c["beta"], 1, delta=0.002)


class Panels(unittest.TestCase):
    def test_simply_supported_panel(self):
        a, b, D, m = 3.0, 4.5, 2e6, 4e4
        p = sdof.panel(a, b, 300.0, D, m, edges="simple")
        s = plates.simply_supported(1.5)
        self.assertAlmostEqual(p.stiffness, a * b * D / (s["alpha"] * a**4))
        self.assertAlmostEqual(p.ultimate / (a * b * plates.johansen_closed_form(1.5) * m / a**2), 1, places=9)
        self.assertAlmostEqual(p.mass, 300.0 * a * b)
        self.assertTrue(0.6 < p.load_mass("elastic") < 0.66)
        self.assertTrue(0.5 < p.load_mass("plastic") < 0.6)

    def test_step_load_ductility(self):
        # A long, suddenly applied load on an elastic–perfectly plastic panel: R_u / F 1.25 gives
        # μ = r / (2 (r − 1)) = 2.5 (Biggs's chart asymptote), on one K_LM.
        p = sdof.panel(3.0, 3.0, 300.0, 2e6, 4e4, edges="simple")
        f = p.ultimate / 1.25
        T = p.natural_period()
        pulse = [(0.0, f), (200 * T, f)]
        mu = sdof.peak_ductility(p, pulse, until=10 * T, constant_factor=p.load_mass("elastic"))
        self.assertAlmostEqual(mu / sdof.step_ductility(1.25), 1, delta=0.005)

    @needs_numpy
    def test_fixed_panel_backbone(self):
        a, b, D, m = 3.0, 6.0, 2e6, 4e4
        p = sdof.panel(a, b, 300.0, D, m, edges="fixed")
        c, s = plates.clamped(2.0), plates.simply_supported(2.0)
        self.assertEqual(p.regimes, ["elastic", "elastoplastic"])
        self.assertAlmostEqual(p.points[0][1] / (a * b * m / (c["beta"] * a**2)), 1, places=9)
        self.assertAlmostEqual(p.stiffness, a * b * D / (c["alpha"] * a**4))
        softened = (p.points[1][1] - p.points[0][1]) / (p.points[1][0] - p.points[0][0])
        self.assertAlmostEqual(softened, a * b * D / (s["alpha"] * a**4))
        self.assertAlmostEqual(p.ultimate / (a * b * plates.johansen_closed_form(2.0) * 2 * m / a**2), 1, places=9)
        held = sdof.panel(a, b, 300.0, D, m, edges="fixed", supports_yield=False)
        self.assertEqual(len(held.points), 1)
        # A square clamped panel's equivalent stiffness is about 1.8 times softer than clamped,
        # as BombCAD's notes on its fixed backbone have it.
        sq = sdof.panel(3.0, 3.0, 300.0, D, m, edges="fixed")
        ratio = sq.stiffness / (sq.ultimate / sq.equivalent_elastic_deflection)
        self.assertTrue(1.7 < ratio < 1.9, ratio)


if __name__ == "__main__":
    unittest.main()
