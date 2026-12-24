"""Tests of the fixed-supports estimate: python3 Scripts/reference/test-fixed-supports-yield.py"""

import math
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import fixed_supports_yield as f  # noqa: E402  (pure Python)


class Backbones(unittest.TestCase):
    def test_square_panel_yields_at_its_edges_at_four_tenths(self):
        # M / (0.0513 a²) against 48 M / a²; the simply supported plate 0.00126 / 0.00406 as stiff.
        share, softened = f.supports_yielding(4, 4)
        self.assertAlmostEqual(share, 1 / (48 * 0.0513), places=12)
        self.assertAlmostEqual(softened, 0.00126 / 0.00406, places=12)
        points = f.backbone(1.0, 1.0, share, softened)
        ratio = 1 / (points[-1][1] / f.equivalent_elastic_deflection(points))
        self.assertTrue(1.7 < ratio < 1.9)

    def test_one_way_strip_gives_ufc_ke(self):
        # 12 M / L² of 16 M / L², then a fifth of the stiffness: K_E = 0.8 of 384 E I / L⁴.
        points = f.backbone(1.0, 1.0, 0.75, 0.2)
        self.assertAlmostEqual(points[-1][1] / f.equivalent_elastic_deflection(points), 0.8, places=12)

    def test_elastic_response_is_the_same_either_way(self):
        share, softened = f.supports_yielding(4, 6)
        pulse = f.triangle(0.1 * share, 0.1 * share * 0.002, 1e-4)  # far below the supports' yield
        a = f.peak_deflection(f.backbone(1e6, 1.0, None, None), 100.0, 4.0, pulse, 1e-4)
        b = f.peak_deflection(f.backbone(1e6, 1.0, share, softened), 100.0, 4.0, pulse, 1e-4)
        self.assertAlmostEqual(a / b, 1, places=9)

    def test_impulse_elastic_closed_form(self):
        # A short pulse on an elastic system: x_m = I / (K_LM m ω).
        mass, k = 100.0, 4e6
        omega = math.sqrt(k / (f.LOAD_MASS[0] * mass))
        pulse = f.triangle(1e3, 0.1, 1e-5)
        x = f.peak_deflection(f.backbone(k, 1e9), mass, 4.0, pulse, 1e-5)
        self.assertAlmostEqual(x / (0.1 / (f.LOAD_MASS[0] * mass * omega)), 1, delta=0.01)

    def test_on_the_damage_references_the_yielding_walls_go_further(self):
        import json
        folder = f.ROOT / "Benchmarks" / "EnvelopeDamage"
        fixed = json.loads((folder / "sdof-fixed.json").read_text())["components"]
        simple = {(c["run"], c["id"]): c
                  for c in json.loads((folder / "sdof-simple.json").read_text())["components"]}
        rows = f.evaluate(fixed, simple)
        self.assertTrue(all(r["yielding"] >= r["clamped"] * (1 - 1e-9) for r in rows))

    def test_fixity_one_is_supports_that_yield_and_zero_simply_supported(self):
        share, softened = f.supports_yielding(4, 6)
        self.assertEqual(f.held(1.0, 1.0, share, softened, 1.0), f.backbone(1.0, 1.0, share, softened))
        free = f.held(1.0, 1.0, share, softened, 0.0)
        self.assertEqual(len(free), 1)
        self.assertAlmostEqual(free[0][1] / free[0][0], softened, places=12)


if __name__ == "__main__":
    unittest.main()
