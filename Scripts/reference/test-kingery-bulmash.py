"""Tests of the Kingery-Bulmash and oblique reflection references:
python3 Scripts/reference/test-kingery-bulmash.py"""

import json
import math
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
try:
    import numpy as np
    import kingery_bulmash as kb
    import oblique
except ImportError as error:  # NumPy is the references' one dependency
    print(f"SKIP: {error}")
    sys.exit(0)

P0 = 101325.0


class TabulatedValues(unittest.TestCase):
    def test_iatg_worked_examples_within_one_percent(self):
        # IATG 01.80 Table 5: 1, 10 and 100 t at 50 m (Z 5, 2.32 and 1.08).
        with open(os.path.join(HERE, "tables", "iatg-01.80-table5.json")) as f:
            table = json.load(f)
        for row in table["rows"]:
            a = kb.at(row["range_m"], row["mass_kg"])
            self.assertAlmostEqual(a["incident_pressure"] / 1e5 / row["incident_bar"], 1, delta=0.01)
            self.assertAlmostEqual(a["reflected_pressure"] / 1e5 / row["reflected_bar"], 1, delta=0.01)
            self.assertAlmostEqual(a["incident_impulse"] / 100 / row["incident_impulse_bar_ms"], 1, delta=0.01)
            self.assertAlmostEqual(a["reflected_impulse"] / 100 / row["reflected_impulse_bar_ms"], 1, delta=0.01)
            self.assertAlmostEqual(a["arrival_time"] * 1e3 / row["arrival_ms"], 1, delta=0.01)


class Consistency(unittest.TestCase):
    """The fits are independent of one another, so a slip in any coefficient shows against the
    Rankine-Hugoniot relations that tie them together far from the charge."""

    z = np.geomspace(4.0, 39.0, 60)

    def test_reflected_pressure_follows_rankine_hugoniot_far_out(self):
        p = kb.hemispherical(self.z)
        ps = p["incident_pressure"]
        rh = 2 * ps * (7 * P0 + 4 * ps) / (7 * P0 + ps)
        np.testing.assert_allclose(p["reflected_pressure"] / rh, 1, atol=0.02)

    def test_shock_speed_follows_rankine_hugoniot_from_2(self):
        z = np.geomspace(2.0, 39.0, 60)
        p = kb.hemispherical(z)
        u = 340.3 * np.sqrt(1 + 6 * p["incident_pressure"] / (7 * P0))
        np.testing.assert_allclose(p["shock_velocity"] / u, 1, atol=0.015)

    def test_arrival_time_is_the_integral_of_the_shock_speed(self):
        z = np.geomspace(0.3, 35.0, 400)
        p = kb.hemispherical(z)
        speed = 1 / np.gradient(p["arrival_time"], z)
        np.testing.assert_allclose(speed / p["shock_velocity"], 1, atol=0.05)

    def test_pieces_meet(self):
        for name, pieces in (("incident_impulse", kb.INCIDENT_IMPULSE), ("positive_duration", kb.POSITIVE_DURATION)):
            for (lo, hi), *_ in pieces[1:]:
                below = kb.hemispherical(lo * 0.9999)[name]
                above = kb.hemispherical(lo * 1.0001)[name]
                self.assertAlmostEqual(above / below, 1, delta=0.02, msg=f"{name} at {lo}")


class Scaling(unittest.TestCase):
    def test_free_air_is_a_surface_burst_of_w_over_1_8(self):
        free = kb.at(10.0, 18.0, "free")
        surface = kb.at(10.0, 10.0, "surface")
        for k in free:
            self.assertAlmostEqual(free[k] / surface[k], 1, places=12)

    def test_cube_root_scaling(self):
        a, b = kb.at(5.0, 1.0), kb.at(50.0, 1000.0)
        self.assertAlmostEqual(a["incident_pressure"], b["incident_pressure"])
        self.assertAlmostEqual(b["arrival_time"] / a["arrival_time"], 10.0)

    def test_nan_outside_the_fits(self):
        self.assertTrue(math.isnan(kb.hemispherical(0.05)["incident_pressure"]))
        self.assertTrue(math.isnan(kb.hemispherical(41.0)["incident_pressure"]))
        self.assertTrue(math.isnan(kb.hemispherical(0.1)["positive_duration"]))


class UFCFreeAir(unittest.TestCase):
    """Kingery and Bulmash's free-air curves as UFC 3-340-02's Figure 2-7 draws them."""

    def test_shock_speed_and_reflection_agree_with_the_pressure(self):
        # Rankine-Hugoniot ties the chart's separately drawn curves together beyond about
        # 1 m/kg^(1/3): U = a0 sqrt(1 + 6 p / 7 p0) within 1.5%, P_r / P_so the normal reflection
        # within 2%.
        for z in (1.2, 2.0, 4.0, 8.0, 20.0, 30.0):
            r = kb.ufc_free_air(z)
            ps = float(r["incident_pressure"])
            u = 340.3 * math.sqrt(1 + 6 * ps / (7 * P0))
            self.assertAlmostEqual(float(r["shock_velocity"]) / u, 1, delta=0.015, msg=z)
            cr = 2 * (7 * P0 + 4 * ps) / (7 * P0 + ps)
            self.assertAlmostEqual(float(r["reflected_pressure"]) / ps / cr, 1, delta=0.02, msg=z)

    def test_impulse_and_duration_match_the_surface_burst_through_the_factor(self):
        # W / 1.8 on the hemispherical fits gives the chart's impulses and duration within 2%.
        for z in (0.3, 0.5, 1.0, 2.0, 5.0, 10.0, 20.0):
            chart, factor = kb.ufc_free_air(z), kb.free_air(z)
            for name in ("incident_impulse", "reflected_impulse", "positive_duration"):
                self.assertAlmostEqual(float(factor[name]) / float(chart[name]), 1, delta=0.03, msg=f"{name} {z}")

    def test_factor_pressures_depart_from_the_chart(self):
        # The finding recorded in docs/reference-calculations.md: the factor's incident pressure is
        # 12% low at 0.3 m/kg^(1/3) and 7% high at 20.
        ratio = lambda z: float(kb.free_air(z)["incident_pressure"] / kb.ufc_free_air(z)["incident_pressure"])
        self.assertTrue(0.85 < ratio(0.3) < 0.9)
        self.assertTrue(1.05 < ratio(20.0) < 1.09)

    def test_nan_outside_the_chart(self):
        self.assertTrue(math.isnan(float(kb.ufc_free_air(0.04)["incident_pressure"])))
        self.assertTrue(math.isnan(float(kb.ufc_free_air(0.1)["positive_duration"])))
        self.assertTrue(math.isnan(float(kb.ufc_free_air(40.0)["incident_pressure"])))


class ObliqueReflection(unittest.TestCase):
    def test_head_on_is_rankine_hugoniot(self):
        for ratio in (0.01, 0.5, 5.0, 50.0):
            rh = 2 * (7 + 4 * ratio) / (7 + ratio)
            self.assertAlmostEqual(oblique.coefficient(ratio, 0.0), rh, places=9)
            self.assertAlmostEqual(oblique.coefficient(ratio, math.radians(1.0)), rh, delta=0.01 * rh)

    def test_grazing_is_one(self):
        for ratio in (0.1, 3.0):
            self.assertEqual(oblique.coefficient(ratio, math.pi / 2), 1.0)

    def test_weak_shock_reflects_acoustically(self):
        # An acoustic wave doubles at any angle short of grazing.
        for deg in (0, 20, 40, 60):
            self.assertAlmostEqual(oblique.regular(1e-4, math.radians(deg)), 2.0, delta=0.002)

    def test_strong_shock_detachment_angle(self):
        # For gamma 1.4 the detachment angle falls to about 39-40 degrees for strong shocks and
        # rises towards 90 as the shock weakens (Ben-Dor 2007, chapter 1).
        self.assertTrue(38.5 < math.degrees(oblique.detachment_angle(100.0)) < 41.0)
        self.assertGreater(math.degrees(oblique.detachment_angle(0.01)), 75.0)
        a = [oblique.detachment_angle(r) for r in (0.03, 0.1, 0.3, 1.0)]
        self.assertTrue(all(x > y for x, y in zip(a, a[1:])))

    def test_coefficient_continuous_through_detachment(self):
        ratio = 1.0
        a = oblique.detachment_angle(ratio)
        self.assertAlmostEqual(oblique.coefficient(ratio, a - 1e-6), oblique.coefficient(ratio, a + 1e-6), delta=0.01)

    def test_ufc_implied_coefficient_head_on_matches_the_ideal_gas_for_weak_shocks(self):
        # Figure 2-9 over Kingery-Bulmash, head-on, at 30 kPa: about 2.2, the ideal gas 2.24.
        c = oblique.ufc_coefficient(30e3, 0.0)
        self.assertAlmostEqual(c / oblique.normal_coefficient(30e3 / P0), 1, delta=0.05)

    def test_figure_2_193_head_on_and_regular_region_match_the_ideal_gas(self):
        # The chart's own head-on values against Rankine-Hugoniot, 10 kPa to 1 MPa, within 3.5% (the
        # chart runs 2.5–3% low at 20–35 kPa);
        # and to 30 degrees, inside regular reflection, within 3% of two-shock theory.
        for kpa in (10, 30, 100, 300, 1000):
            ideal = oblique.normal_coefficient(kpa * 1e3 / P0)
            self.assertAlmostEqual(oblique.figure_2_193(kpa * 1e3, 0.0) / ideal, 1, delta=0.035, msg=kpa)
            for deg in (15, 30):
                c = oblique.figure_2_193(kpa * 1e3, math.radians(deg))
                self.assertAlmostEqual(c / oblique.coefficient(kpa * 1e3 / P0, math.radians(deg)), 1,
                                       delta=0.03, msg=f"{kpa} kPa {deg} deg")

    def test_figure_2_193_ends(self):
        # The chart's ends: 12.2 head-on at 5,000 psi, 2.0 at 0.2 psi, and 1 at grazing.
        self.assertAlmostEqual(oblique.figure_2_193(5000 * oblique.PSI, 0.0), 12.24, delta=0.02)
        self.assertAlmostEqual(oblique.figure_2_193(0.2 * oblique.PSI, 0.0), 2.0, delta=0.01)
        for kpa in (2, 50, 2000):
            self.assertAlmostEqual(oblique.figure_2_193(kpa * 1e3, math.pi / 2), 1, delta=0.02)
        self.assertTrue(math.isnan(oblique.figure_2_193(1e3, 0.0)))


if __name__ == "__main__":
    unittest.main()
