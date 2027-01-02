"""Tests of the long-range blast references: python3 Scripts/reference/test-long-range.py"""

import math
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
try:
    import numpy as np
    import long_range as lr
except ImportError as error:  # NumPy is the references' one dependency
    print(f"SKIP: {error}")
    sys.exit(0)


class StillAir(unittest.TestCase):
    def test_no_step_at_the_edge_of_kingery_bulmash(self):
        edge = lr.EDGE * 100.0  # 1 kt
        inside, outside = lr.still_air(1e6, edge * 0.999), lr.still_air(1e6, edge * 1.001)
        for key in ("peak", "impulse", "duration"):
            self.assertAlmostEqual(outside[key] / inside[key], 1, delta=0.01)

    def test_weak_shock_decay(self):
        near, far = lr.still_air(1e6, 5000), lr.still_air(1e6, 20000)
        slope = math.log(far["peak"] / near["peak"]) / math.log(4)
        self.assertTrue(-1.4 < slope < -1.0)
        self.assertAlmostEqual(far["impulse"] * 4 / near["impulse"], 1, delta=1e-9)
        self.assertGreater(far["duration"], near["duration"])


class Rays(unittest.TestCase):
    def test_layered_rays_match_the_closed_form(self):
        g = 0.02
        heights = np.arange(0, 20001, 50.0)
        layers = lr.Layers(heights, 340.3 + g * heights)
        found = [t for _, t in lr.eigenrays(layers, 10000, hops=3, samples=800)]
        exact = lr.linear_gradient_arrivals(10000, g, hops=3)
        for a, b in zip(found, exact):
            self.assertAlmostEqual(a, b, delta=1e-4)

    def test_upward_refraction_returns_nothing(self):
        heights = np.arange(0, 20001, 50.0)
        layers = lr.Layers(heights, 340.3 - 0.004 * heights)
        self.assertEqual(lr.eigenrays(layers, 10000, hops=2, samples=200), [])


class ParabolicEquation(unittest.TestCase):
    def test_uniform_air_matches_the_two_waves(self):
        ranges = np.array([500.0, 1000, 2000, 4000])
        pe = lr.pe_field(lambda z: 340.3, 10.0, 30.0, 30.0, ranges, height=300)
        exact = np.array([lr.two_path(10.0, r, 30.0, 30.0) for r in ranges])
        self.assertTrue(np.all(np.abs(20 * np.log10(np.abs(pe / exact))) < 0.5))

    def test_inversion_fixture_for_the_swift_test(self):
        # LongRangeBlastTests.matchesThePythonReferenceInAnInversion holds these numbers.
        def speed(z):
            return 340.3 + 10 * min(z, 300) / 300 - 0.004 * max(z - 300, 0)

        ranges = np.array([5000.0, 10000, 20000])
        layered = lr.pe_field(speed, 2.0, 2, 2, ranges, height=4000)
        uniform = lr.pe_field(speed, 2.0, 2, 2, ranges, height=4000, uniform=True)
        ratio = layered / uniform
        for value, (magnitude, phase) in zip(ratio, [(2.7386, -1.9612), (3.9433, 1.5140), (5.5427, 2.2448)]):
            self.assertAlmostEqual(abs(value), magnitude, delta=1e-3)
            self.assertAlmostEqual(math.atan2(value.imag, value.real), phase, delta=1e-3)


if __name__ == "__main__":
    unittest.main()
