"""Rectangular plates under a uniform pressure, for two-way panels in the SDOF reference.

    python3 Scripts/reference/plates.py

prints, against the aspect ratio b / a (b the longer side), each edge condition's elastic
deflection and moment coefficients, its yield-line resistance and its transformation factors,
elastic and plastic.

Everything here is derived from plate theory rather than read from a table, so that BombCAD's
tabulated values (Timoshenko's coefficients and Biggs's Table 5.5 factors in
`EnvelopeComponentResistance.swift`) have something independent to be checked against:

- **Simply supported, elastic.** Navier's double sine series (S. Timoshenko and
  S. Woinowsky-Krieger, *Theory of Plates and Shells*, 2nd ed., 1959, §30), summed over odd m, n to 801; the shape integrals follow from the series in closed form.
- **Clamped, elastic.** A Ritz solution on the clamped plate's energy, D / 2 ∫ (∇²w)² − ∫ q w
  (the Gaussian-curvature term integrates to zero on clamped edges), with the even products
  (1 − ξ²)² P_2i(ξ) (1 − η²)² P_2j(η) of Legendre polynomials, integrated by Gauss–Legendre
  quadrature. Twelve terms each way hold the deflection to 10⁻⁶ and the edge moment to 10⁻⁴.
- **Plastic.** Johansen's yield-line mechanism for an isotropically reinforced rectangle (the hip
  roof: two trapezoids hinging on the long edges, two triangles on the short ones), the ridge's
  end set by least resistance (R. P. Johansen, *Yield-Line Formulae for Slabs*, 1972; UFC
  3-340-02, 2008, §3-5). The mechanism's shape gives the plastic transformation factors, as
  Biggs (1964, §5.6) takes them.

The transformation factors are Biggs's: with φ the deflected shape scaled to 1 at the middle,
K_L = ∫ φ dA / A and K_M = ∫ φ² dA / A for a uniform load and uniform mass, K_LM = K_M / K_L. The
elastic shape is the static one under the uniform load.

Needs NumPy. Poisson's ratio is 0.3, as Timoshenko's tables take it, unless given.
"""

import math
import sys

try:
    import numpy as np
except ImportError:  # pragma: no cover
    np = None


def _check(aspect):
    if aspect < 1.0:
        raise ValueError("aspect is b / a with b the longer side, at least 1")


# Simply supported: Navier.
def simply_supported(aspect, poisson=0.3, terms=801):
    """Elastic coefficients of a simply supported a × b plate (b / a = `aspect`): the deflection
    at the middle α q a⁴ / D, the largest moment β q a² (M_x at the middle, bending across the
    short span), and K_L, K_M of the static shape. Navier's series over odd m, n up to `terms`
    (the moment's series, the slowest, is then within 10⁻⁵ of its limit). Pure Python."""
    _check(aspect)
    a, b = 1.0, float(aspect)
    w0 = mean = mean_sq = mx = 0.0
    for m in range(1, terms + 1, 2):
        for n in range(1, terms + 1, 2):
            c = 16.0 / (math.pi**6 * m * n * ((m / a) ** 2 + (n / b) ** 2) ** 2)
            s = -1.0 if ((m - 1) // 2 + (n - 1) // 2) % 2 else 1.0  # sin(mπ/2) sin(nπ/2)
            w0 += c * s
            mean += c * 4.0 / (m * n * math.pi**2)  # the mean of each sine is 2 / (mπ)
            mean_sq += c * c / 4.0  # the sines are orthogonal, each square's mean 1/2
            mx += c * s * math.pi**2 * ((m / a) ** 2 + poisson * (n / b) ** 2)
    return {"alpha": w0, "beta": mx, "KL": mean / w0, "KM": mean_sq / w0**2}


# Clamped: Ritz with Legendre-weighted polynomials.
def _basis(count, points):
    """Values, first and second derivatives on [-1, 1] at `points` of (1 - x²)² P_2i(x)."""
    from numpy.polynomial import Polynomial, legendre

    bubble = Polynomial([1.0, 0.0, -2.0, 0.0, 1.0])
    rows = []
    for i in range(count):
        coeffs = [0.0] * (2 * i + 1)
        coeffs[2 * i] = 1.0
        p = bubble * legendre.Legendre(coeffs).convert(kind=Polynomial)
        rows.append((p(points), p.deriv(1)(points), p.deriv(2)(points), p))
    return rows


def clamped(aspect, terms=12, poisson=0.3):
    """Elastic coefficients of a clamped a × b plate: α (deflection at the middle, q a⁴ / D), β
    (the moment at the middle of a long edge, the largest, q a²), β_middle (M_x at the middle),
    and K_L, K_M of the static shape. Ritz, `terms` even polynomials each way."""
    _check(aspect)
    if np is None:
        raise RuntimeError("clamped plates need NumPy")
    a, b = 1.0, float(aspect)
    xg, wg = np.polynomial.legendre.leggauss(4 * terms + 8)
    bx = _basis(terms, xg)
    sx, sy = 2.0 / a, 2.0 / b  # d/dx = sx d/dξ
    # 1D integrals on the physical axes (dx = dξ / sx).
    def gram(f, g, scale):
        return np.array([[np.sum(wg * f[i] * g[j]) for j in range(terms)] for i in range(terms)]) / scale

    v = [r[0] for r in bx]
    d2 = [r[2] for r in bx]
    I00x, I22x, I02x = gram(v, v, sx), gram(d2, d2, sx) * sx**4, gram(v, d2, sx) * sx**2
    I00y, I22y, I02y = gram(v, v, sy), gram(d2, d2, sy) * sy**4, gram(v, d2, sy) * sy**2
    # ∫∫ ∇²φ_ij ∇²φ_kl = I22x⊗I00y + I00x⊗I22y + I02x⊗I02y^T + I02x^T⊗I02y
    K = (np.kron(I22x, I00y) + np.kron(I00x, I22y) + np.kron(I02x, I02y.T) + np.kron(I02x.T, I02y))
    sv = np.array([np.sum(wg * r[0]) for r in bx])
    F = np.kron(sv / sx, sv / sy)
    c = np.linalg.solve(K, F).reshape(terms, terms)  # w = Σ c_ij f_i(ξ) g_j(η), q / D = 1

    polys = [r[3] for r in bx]
    def at(f_order_x, f_order_y, xi, eta):
        fx = np.array([p.deriv(f_order_x)(xi) if f_order_x else p(xi) for p in polys]) * sx**f_order_x
        fy = np.array([p.deriv(f_order_y)(eta) if f_order_y else p(eta) for p in polys]) * sy**f_order_y
        return float(fx @ c @ fy)

    w0 = at(0, 0, 0.0, 0.0)
    edge = at(2, 0, 1.0, 0.0)  # the long edges are x = ±a/2; M_x = -D (w_xx + ν w_yy), w_yy = 0 there
    middle = -(at(2, 0, 0.0, 0.0) + poisson * at(0, 2, 0.0, 0.0))
    mean = float(sv @ c @ sv) / 4.0  # ∫∫ w dξ dη / 4
    vals = np.array(v)
    mean_sq = float(np.sum(np.outer(wg, wg) * (vals.T @ c @ vals) ** 2)) / 4.0
    return {"alpha": w0, "beta": abs(edge), "beta_middle": middle, "KL": mean / w0,
            "KM": mean_sq / w0**2}


# Plastic: Johansen's mechanism.
def _mechanism(aspect, c):
    """External volume, ∫ φ² and internal work per unit (m⁺ + m⁻) of the hip-roof mechanism of a
    1 × aspect plate whose ridge ends `c` from the short edges, deflection 1 along the ridge.

    Each region rotates rigidly about its edge: φ = s / h at distance s from the edge, h its height
    (1/2 for the trapezoids on the long edges, c for the triangles on the short ones). A
    trapezoid's slice at s is b − 2 c s / h long and a triangle's a (1 − s / c), so the integrals
    are exact polynomials."""
    a, b = 1.0, float(aspect)
    h = a / 2.0

    def trapezoid(k):  # h ∫ u^k (b − 2 c u) du over 0..1
        return h * (b / (k + 1) - 2.0 * c / (k + 2))

    def triangle(k):  # c ∫ u^k a (1 − u) du over 0..1
        return a * c / ((k + 1) * (k + 2))

    volume = 2 * trapezoid(1) + 2 * triangle(1)
    square = 2 * trapezoid(2) + 2 * triangle(2)
    work = 2 * b / h + 2 * a / c  # rotation × edge length over both pairs of edges
    return volume, square, work


def yield_line(aspect):
    """The mechanism of an isotropically reinforced a × b plate: the resistance γ with
    q_u = γ (m⁺ + m⁻) / a² (m⁻ 0 for simply supported edges), the ridge's end c / a, and the
    plastic K_L, K_M. The ridge's end is found by golden-section search, not from the closed form,
    which the tests compare with it."""
    _check(aspect)
    lo, hi = 1e-6, 0.5 * aspect  # c at most half the long side (a pyramid when square)
    g = (math.sqrt(5) - 1) / 2
    f = lambda c: _mechanism(aspect, c)[2] / _mechanism(aspect, c)[0]
    x1, x2 = hi - g * (hi - lo), lo + g * (hi - lo)
    for _ in range(200):
        if f(x1) < f(x2):
            hi = x2
        else:
            lo = x1
        x1, x2 = hi - g * (hi - lo), lo + g * (hi - lo)
    c = 0.5 * (lo + hi)
    volume, square, work = _mechanism(aspect, c)
    area = aspect
    return {"gamma": work / volume, "c": c, "KL": volume / area, "KM": square / area}


def johansen_closed_form(aspect):
    """q_u a² / (m⁺ + m⁻) = 24 / (√(3 + (a/b)²) − a/b)², the closed form BombCAD uses."""
    r = 1.0 / aspect
    return 24.0 / (math.sqrt(3 + r * r) - r) ** 2


def _derived_factors(aspect, edges):
    """Biggs's load–mass factors of a two-way panel: {"elastic": (K_L, K_M), "elastoplastic":
    (K_L, K_M), "plastic": (K_L, K_M)}. A clamped panel is elastoplastic on the simply supported
    elastic shape once its edges have yielded, as Biggs takes it."""
    ss = simply_supported(aspect)
    plastic = yield_line(aspect)
    out = {"plastic": (plastic["KL"], plastic["KM"])}
    if edges == "fixed":
        cl = clamped(aspect)
        out["elastic"] = (cl["KL"], cl["KM"])
        out["elastoplastic"] = (ss["KL"], ss["KM"])
    else:
        out["elastic"] = (ss["KL"], ss["KM"])
    return out


def ufc_table_3_13(aspect, edges):
    """UFC 3-340-02 (2008) Table 3-13's load–mass factor in the elastic and elasto-plastic ranges
    for a two-way element supported on four edges, L / H = `aspect`: all edges fixed
    0.61 + 0.16 (L/H − 1), all simply supported 0.63 + 0.16 (L/H − 1), held at L/H 2 (0.77 and
    0.79). Its plastic counterpart, Figure 3-44, is the mechanism's (`yield_line`), which it
    matches to three figures."""
    _check(aspect)
    base = 0.61 if edges == "fixed" else 0.63
    return base + 0.16 * (min(aspect, 2.0) - 1.0)


def factors(aspect, edges, source="derived"):
    """`factors` as UFC gives them (source "ufc"): Table 3-13's K_LM in the elastic and
    elasto-plastic ranges, the mechanism's in the plastic; or derived from the shapes."""
    if source == "derived":
        return _derived_factors(aspect, edges)
    if source != "ufc":
        raise ValueError(source)
    klm = ufc_table_3_13(aspect, edges)
    plastic = yield_line(aspect)
    out = {"elastic": (1.0, klm), "plastic": (plastic["KL"], plastic["KM"])}
    if edges == "fixed":
        out["elastoplastic"] = (1.0, klm)
    return out


def main(argv):
    ratios = (1.0, 1.1, 1.2, 1.3, 1.4, 1.5, 1.6, 1.7, 1.8, 1.9, 2.0)
    print("Simply supported (Navier): b/a, alpha, beta, K_L, K_M, K_LM elastic; K_L, K_M, K_LM plastic; gamma")
    for r in ratios:
        s, p = simply_supported(r), yield_line(r)
        print(f"  {r:.1f}  {s['alpha']:.5f} {s['beta']:.4f}  {s['KL']:.3f} {s['KM']:.3f} {s['KM'] / s['KL']:.3f}"
              f"   {p['KL']:.3f} {p['KM']:.3f} {p['KM'] / p['KL']:.3f}  {p['gamma']:.2f}")
    if np is None:
        print("SKIP clamped: NumPy not installed")
        return
    print("Clamped (Ritz): b/a, alpha, beta (long edge), beta (middle), K_L, K_M, K_LM elastic")
    for r in ratios:
        c = clamped(r)
        print(f"  {r:.1f}  {c['alpha']:.5f} {c['beta']:.4f} {c['beta_middle']:.4f}  {c['KL']:.3f} {c['KM']:.3f}"
              f" {c['KM'] / c['KL']:.3f}")


if __name__ == "__main__":
    main(sys.argv[1:])
