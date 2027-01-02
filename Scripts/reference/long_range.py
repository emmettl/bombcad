"""Independent references for a blast carried far through layered, moving air
(docs/long-range-blast.md), to check BombCAD's `LongRangeBlast`:

- `still_air`: a surface burst's incident blast in still air, Kingery-Bulmash to
  40 m/kg^(1/3) (kingery_bulmash.py) and a weak spherical shock's decay beyond (Whitham,
  Linear and Nonlinear Waves, 1974, section 9.1): peak as 1/(R sqrt(ln R/R0)), duration as
  sqrt(ln R/R0), impulse as 1/R, R0 set so the peak's slope meets Kingery-Bulmash's at 40.
- `eigenrays`: ray acoustics in a stratified effective sound speed over rigid ground, each
  layer's ray an exact circular arc (the sound speed linear in height within it), the rays
  joining two heights at a range found by bisection in Snell's invariant. An independent
  method from the parabolic equation BombCAD solves: it agrees where rays hold (arrival times,
  where a shadow begins), not inside shadows or at caustics.
- `linear_gradient_arrivals`: the closed form of those rays in a linear profile.
- `two_path`: the exact field of a point source over rigid ground in uniform air.
- `pe_field`: a second, plain implementation of the Crank-Nicolson parabolic equation
  (Salomons, Computational Atmospheric Acoustics, 2001), for one frequency.

python3 Scripts/reference/long_range.py still 1e6 5000 20000
python3 Scripts/reference/long_range.py rays linear 0.02 10000
"""

import math
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kingery_bulmash as kb  # noqa: E402

EDGE = 40.0


def still_air(mass, distance, sound_speed=340.3):
    """Peak (Pa), impulse (Pa s), duration (s) and arrival (s) at `distance` m from a surface
    burst of `mass` kg of TNT in still air."""
    w3 = mass ** (1.0 / 3.0)
    z = distance / w3
    if z <= EDGE:
        p = kb.parameters(z)
        return {
            "peak": float(p["incident_pressure"]),
            "impulse": float(p["incident_impulse"]) * w3,
            "duration": float(p["positive_duration"]) * w3,
            "arrival": float(p["arrival_time"]) * w3,
        }
    edge = kb.parameters(EDGE)
    # The slope from a centred difference in log Z, just inside the edge.
    a, b = kb.parameters(EDGE * 0.99), kb.parameters(EDGE)
    slope = math.log(b["incident_pressure"] / a["incident_pressure"]) / math.log(1 / 0.99)
    edge_log = -1.0 / (2.0 * (slope + 1.0))
    spread = math.sqrt((edge_log + math.log(z / EDGE)) / edge_log)
    return {
        "peak": float(edge["incident_pressure"]) * EDGE / z / spread,
        "impulse": float(edge["incident_impulse"]) * w3 * EDGE / z,
        "duration": float(edge["positive_duration"]) * w3 * spread,
        "arrival": float(edge["arrival_time"]) * w3 + (distance - EDGE * w3) / sound_speed,
    }


def linear_gradient_arrivals(distance, gradient, ground=340.3, hops=5):
    """Arrival times (s) of the rays joining a source and a receiver both on the ground, `distance`
    m apart, in still air whose sound speed rises linearly with height at `gradient` (1/s): the
    k-th ray makes k hops, each a circular arc, launched at atan(g x / (2 k c0)), taking
    2 atanh(sin theta) / g a hop."""
    out = []
    for k in range(1, hops + 1):
        theta = math.atan(gradient * distance / (2 * k * ground))
        out.append(2 * k * math.atanh(math.sin(theta)) / gradient)
    return out


class Layers:
    """A stratified sound speed: `speeds` (m/s) at `heights` (m, from 0), linear between, held
    above the last."""

    def __init__(self, heights, speeds):
        self.z = np.asarray(heights, dtype=float)
        self.c = np.asarray(speeds, dtype=float)

    def turning(self, p, start):
        """The height above `start` where p c reaches 1, or None."""
        c = np.interp(start, self.z, self.c)
        if p * c >= 1:
            return start
        heights = np.concatenate(([start], self.z[self.z > start]))
        speeds = np.interp(heights, self.z, self.c)
        for i in range(len(heights) - 1):
            if p * speeds[i + 1] >= 1:
                return heights[i] + (1 / p - speeds[i]) / (speeds[i + 1] - speeds[i]) * (heights[i + 1] - heights[i])
        return None

    def to_turning(self, p, start):
        top = self.turning(p, start)
        if top is None:
            return None
        nodes = np.concatenate(([start], self.z[(self.z > start) & (self.z < top)], [top]))
        c = np.interp(nodes, self.z, self.c)
        c[-1] = 1 / p
        u = np.minimum(p * c, 1.0)
        s = np.sqrt(1 - u * u)
        x = t = 0.0
        for i in range(len(nodes) - 1):
            dz = nodes[i + 1] - nodes[i]
            if dz <= 0:
                continue
            g = (c[i + 1] - c[i]) / dz
            if abs(g) < 1e-12:
                x += dz * u[i] / max(s[i], 1e-300)
                t += dz / (c[i] * max(s[i], 1e-300))
            else:
                x += (s[i] - s[i + 1]) / (p * g)
                t += (math.atanh(min(s[i], 1 - 1e-16)) - math.atanh(s[i + 1])) / g
        return top, x, t


def eigenrays(layers, distance, hops=4, samples=4000):
    """Arrival times (s) at `distance` m of the refracted rays joining a source and a receiver on
    the ground that turn in the air (k hops, k = 1..hops), by bisection on the invariant p."""
    c0 = layers.c[0]
    arrivals = []
    ps = np.linspace(1 / c0 * 1e-3, 1 / c0 * (1 - 1e-9), samples)
    for k in range(1, hops + 1):
        xs = []
        for p in ps:
            leg = layers.to_turning(p, 0.0)
            xs.append(np.nan if leg is None else 2 * k * leg[1])
        xs = np.array(xs)
        for i in range(len(ps) - 1):
            if np.isnan(xs[i]) or np.isnan(xs[i + 1]):
                continue
            if (xs[i] - distance) * (xs[i + 1] - distance) <= 0:
                lo, hi = ps[i], ps[i + 1]
                for _ in range(60):
                    mid = 0.5 * (lo + hi)
                    xm = 2 * k * layers.to_turning(mid, 0.0)[1]
                    if (xs[i] - distance) * (xm - distance) <= 0:
                        hi = mid
                    else:
                        lo = mid
                leg = layers.to_turning(0.5 * (lo + hi), 0.0)
                arrivals.append((k, 2 * k * leg[2]))
    return sorted(arrivals, key=lambda a: a[1])


def two_path(frequency, distance, source_height, receiver_height, c=340.3):
    """The field e^{ikR1}/R1 + e^{ikR2}/R2 of a point source over rigid ground (e^{-iwt})."""
    k = 2 * math.pi * frequency / c
    r1 = math.hypot(distance, receiver_height - source_height)
    r2 = math.hypot(distance, receiver_height + source_height)
    return np.exp(1j * k * r1) / r1 + np.exp(1j * k * r2) / r2


def pe_field(speed, frequency, source_height, receiver_height, ranges, height=2000.0, points=10.0,
             step=0.5, absorbing=50.0, wide=True, uniform=False):
    """The pressure at `receiver_height` at each of `ranges` (ascending) from the Crank-Nicolson
    parabolic equation over rigid ground, `speed(z)` the effective sound speed; normalised as
    psi e^{ikr}/sqrt(r)."""
    c0 = speed(0.0)
    k = 2 * math.pi * frequency / c0
    lam = c0 / frequency
    dz, dr = lam / points, lam * step
    top = max(height, 2 * max(source_height, receiver_height) + 4 * lam)
    n = int(math.ceil((top + absorbing * lam) / dz))
    z = np.arange(n) * dz
    nn = np.ones(n) if uniform else c0 / np.array([speed(v) for v in z])
    m = (nn * nn - 1).astype(complex)
    layer = z > top
    m[layer] += 1j * ((z[layer] - top) / (absorbing * lam)) ** 2

    def bump(offset):
        x2 = (k * offset) ** 2
        return (1.3717 - 0.3701 * x2) * np.exp(-x2 / 3) if wide else np.exp(-x2 / 2)

    psi = np.sqrt(1j * k) * (bump(z - source_height) + bump(z + source_height))
    quarter = 0.25 if wide else 0.0
    half = 0.25 if wide else 0.5
    a = quarter - 1j * k * dr * half
    b = quarter + 1j * k * dr * half
    cur = 1 / (k * dz) ** 2
    lower = np.full(n, a * cur, dtype=complex)
    upper = np.full(n, a * cur, dtype=complex)
    upper[0] = 2 * a * cur
    diag = 1 + a * (-2 * cur + m)
    # Thomas factors.
    piv = np.empty(n, dtype=complex)
    fac = np.zeros(n, dtype=complex)
    piv[0] = diag[0]
    for j in range(1, n):
        fac[j] = lower[j] / piv[j - 1]
        piv[j] = diag[j] - fac[j] * upper[j - 1]
    idx = receiver_height / dz
    lo = min(int(idx), n - 2)
    w = idx - lo
    out = np.zeros(len(ranges), dtype=complex)
    r, nxt = 0.0, 0
    prev = (1 - w) * psi[lo] + w * psi[lo + 1]
    while nxt < len(ranges):
        below = np.concatenate(([psi[1]], psi[:-1]))
        above = np.concatenate((psi[1:], [0]))
        rhs = psi + b * cur * (below + above - 2 * psi) + b * m * psi
        for j in range(1, n):
            rhs[j] -= fac[j] * rhs[j - 1]
        psi = np.empty(n, dtype=complex)
        psi[-1] = rhs[-1] / piv[-1]
        for j in range(n - 2, -1, -1):
            psi[j] = (rhs[j] - upper[j] * psi[j + 1]) / piv[j]
        cur_val = (1 - w) * psi[lo] + w * psi[lo + 1]
        reached = r + dr
        while nxt < len(ranges) and ranges[nxt] <= reached:
            t = (ranges[nxt] - r) / dr
            field = (1 - t) * prev + t * cur_val
            out[nxt] = field * np.exp(1j * k * ranges[nxt]) / math.sqrt(ranges[nxt])
            nxt += 1
        prev, r = cur_val, reached
    return out


def main(argv):
    if len(argv) >= 4 and argv[1] == "still":
        mass = float(argv[2])
        for distance in argv[3:]:
            s = still_air(mass, float(distance))
            print(f"{float(distance):10.0f} m  {s['peak']:9.1f} Pa  {s['impulse']:9.2f} Pa s  "
                  f"{s['duration']:6.3f} s  {s['arrival']:7.2f} s")
        return 0
    if len(argv) == 5 and argv[1] == "rays" and argv[2] == "linear":
        g, x = float(argv[3]), float(argv[4])
        print(" ".join(f"{t:.4f}" for t in linear_gradient_arrivals(x, g)))
        return 0
    print(__doc__)
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
