"""Accurate deterministic CIELAB <-> XYZ (D65) <-> OKLCH <-> sRGB color conversions.

Enforces OKLCH Figure-Ground Separation Law for vivid living creatures:
  - Lightness L in [0.18, 0.92]
  - Chroma C <= 0.26
with smooth OKLCH chroma gamut compression into valid sRGB [0.0, 1.0].
"""

from __future__ import annotations

import math

# D65 standard illuminant reference white (CIE 1931 2-degree)
_D65_XN = 0.95047
_D65_YN = 1.00000
_D65_ZN = 1.08883

_LAB_DELTA = 6.0 / 29.0
_LAB_DELTA_SQ = _LAB_DELTA * _LAB_DELTA
_LAB_DELTA_CUBE = _LAB_DELTA * _LAB_DELTA * _LAB_DELTA

# vivid creature OKLCH separation bounds
CREATURE_OKLCH_L_MIN = 0.18
CREATURE_OKLCH_L_MAX = 0.92
CREATURE_OKLCH_C_MAX = 0.26


def _cbrt(x: float) -> float:
    return math.copysign(abs(x) ** (1.0 / 3.0), x)


def srgb_gamma_to_linear(c: float) -> float:
    c = max(0.0, min(1.0, c))
    if c <= 0.04045:
        return c / 12.92
    return ((c + 0.055) / 1.055) ** 2.4


def linear_to_srgb_gamma(c: float) -> float:
    c = max(0.0, min(1.0, c))
    if c <= 0.0031308:
        return 12.92 * c
    return 1.055 * (c ** (1.0 / 2.4)) - 0.055


def cielab_to_xyz(L: float, a: float, b: float) -> tuple[float, float, float]:
    """Convert CIE L*a*b* (D65) to CIE XYZ."""
    fy = (L + 16.0) / 116.0
    fx = fy + (a / 500.0)
    fz = fy - (b / 200.0)

    def _f_inv(t: float) -> float:
        if t > _LAB_DELTA:
            return t * t * t
        return 3.0 * _LAB_DELTA_SQ * (t - 4.0 / 29.0)

    x = _D65_XN * _f_inv(fx)
    y = _D65_YN * _f_inv(fy)
    z = _D65_ZN * _f_inv(fz)
    return (x, y, z)


def xyz_to_cielab(x: float, y: float, z: float) -> tuple[float, float, float]:
    """Convert CIE XYZ (D65) to CIE L*a*b*."""

    def _f(t: float) -> float:
        if t > _LAB_DELTA_CUBE:
            return _cbrt(t)
        return (t / (3.0 * _LAB_DELTA_SQ)) + (4.0 / 29.0)

    fx = _f(max(0.0, x / _D65_XN))
    fy = _f(max(0.0, y / _D65_YN))
    fz = _f(max(0.0, z / _D65_ZN))

    L = 116.0 * fy - 16.0
    a = 500.0 * (fx - fy)
    b = 200.0 * (fy - fz)
    return (
        max(0.0, min(100.0, L)),
        max(-128.0, min(127.0, a)),
        max(-128.0, min(127.0, b)),
    )


def xyz_to_linear_srgb(x: float, y: float, z: float) -> tuple[float, float, float]:
    """Convert CIE XYZ (D65) to linear sRGB (IEC 61966-2-1)."""
    r = 3.2404542 * x - 1.5371385 * y - 0.4985314 * z
    g = -0.9692660 * x + 1.8760108 * y + 0.0415560 * z
    b = 0.0556434 * x - 0.2040259 * y + 1.0572252 * z
    return (r, g, b)


def linear_srgb_to_xyz(r: float, g: float, b: float) -> tuple[float, float, float]:
    """Convert linear sRGB to CIE XYZ (D65)."""
    x = 0.4124564 * r + 0.3575761 * g + 0.1804375 * b
    y = 0.2126729 * r + 0.7151522 * g + 0.0721750 * b
    z = 0.0193339 * r + 0.1191920 * g + 0.9503041 * b
    return (x, y, z)


def srgb_u8_to_cielab(r_u8: int, g_u8: int, b_u8: int) -> tuple[float, float, float]:
    """Convert 8-bit sRGB [0..255] to CIE L*a*b* (D65)."""
    rl = srgb_gamma_to_linear(r_u8 / 255.0)
    gl = srgb_gamma_to_linear(g_u8 / 255.0)
    bl = srgb_gamma_to_linear(b_u8 / 255.0)
    x, y, z = linear_srgb_to_xyz(rl, gl, bl)
    return xyz_to_cielab(x, y, z)


def linear_srgb_to_oklab(r: float, g: float, b: float) -> tuple[float, float, float]:
    """Convert linear sRGB to Björn Ottosson OKLab."""
    l_val = 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b
    m_val = 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b
    s_val = 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b

    l_ = _cbrt(l_val)
    m_ = _cbrt(m_val)
    s_ = _cbrt(s_val)

    L = 0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_
    a = 1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_
    b_ok = 0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_
    return (L, a, b_ok)


def oklab_to_linear_srgb(L: float, a: float, b_ok: float) -> tuple[float, float, float]:
    """Convert OKLab to linear sRGB."""
    l_ = L + 0.3963377774 * a + 0.2158037573 * b_ok
    m_ = L - 0.1055613458 * a - 0.0638541728 * b_ok
    s_ = L - 0.0894841775 * a - 1.2914855480 * b_ok

    l_val = l_ * l_ * l_
    m_val = m_ * m_ * m_
    s_val = s_ * s_ * s_

    r = +4.0767416621 * l_val - 3.3077115913 * m_val + 0.2309699292 * s_val
    g = -1.2684380046 * l_val + 2.6097574011 * m_val - 0.3413193965 * s_val
    b = -0.0041960863 * l_val - 0.7034186147 * m_val + 1.7076147010 * s_val
    return (r, g, b)


def linear_srgb_to_oklch(r: float, g: float, b: float) -> tuple[float, float, float]:
    L, a, b_ok = linear_srgb_to_oklab(r, g, b)
    C = math.hypot(a, b_ok)
    h = math.atan2(b_ok, a)
    return (L, C, h)


def oklch_to_linear_srgb_gamut_mapped(
    L: float,
    C: float,
    h: float,
    *,
    l_min: float = CREATURE_OKLCH_L_MIN,
    l_max: float = CREATURE_OKLCH_L_MAX,
    c_max: float = CREATURE_OKLCH_C_MAX,
) -> tuple[float, float, float]:
    """Clamp OKLCH inside bounds and binary-search chroma into valid linear sRGB [0, 1]."""
    L_clamped = max(l_min, min(l_max, L))
    C_clamped = max(0.0, min(c_max, C))

    def _in_gamut(rgb: tuple[float, float, float]) -> bool:
        return all(-1e-6 <= ch <= 1.0 + 1e-6 for ch in rgb)

    cos_h = math.cos(h)
    sin_h = math.sin(h)

    rgb = oklab_to_linear_srgb(L_clamped, C_clamped * cos_h, C_clamped * sin_h)
    if _in_gamut(rgb):
        return (
            max(0.0, min(1.0, rgb[0])),
            max(0.0, min(1.0, rgb[1])),
            max(0.0, min(1.0, rgb[2])),
        )

    # Smooth chroma bisection preserving perceived lightness L and hue h
    lo = 0.0
    hi = C_clamped
    best = oklab_to_linear_srgb(L_clamped, 0.0, 0.0)
    for _ in range(24):
        mid = 0.5 * (lo + hi)
        cand = oklab_to_linear_srgb(L_clamped, mid * cos_h, mid * sin_h)
        if _in_gamut(cand):
            best = cand
            lo = mid
        else:
            hi = mid

    return (
        max(0.0, min(1.0, best[0])),
        max(0.0, min(1.0, best[1])),
        max(0.0, min(1.0, best[2])),
    )


def cielab_to_oklch_bounded_srgb(
    L: float,
    a: float,
    b: float,
    *,
    chroma_boost: float = 1.0,
) -> tuple[float, float, float]:
    """Convert CIELAB -> XYZ -> Linear sRGB -> OKLCH -> gamma sRGB [0..1]."""
    x, y, z = cielab_to_xyz(L, a, b)
    rl, gl, bl = xyz_to_linear_srgb(x, y, z)
    L_ok, C_ok, h_ok = linear_srgb_to_oklch(rl, gl, bl)
    rl_m, gl_m, bl_m = oklch_to_linear_srgb_gamut_mapped(
        L_ok,
        C_ok * chroma_boost,
        h_ok,
    )
    return (
        round(linear_to_srgb_gamma(rl_m), 4),
        round(linear_to_srgb_gamma(gl_m), 4),
        round(linear_to_srgb_gamma(bl_m), 4),
    )


def srgb_to_oklch(rgb: tuple[float, float, float]) -> tuple[float, float, float]:
    """Inspect OKLCH (L, C, h_rad) of a gamma-encoded sRGB [0..1] color."""
    rl = srgb_gamma_to_linear(rgb[0])
    gl = srgb_gamma_to_linear(rgb[1])
    bl = srgb_gamma_to_linear(rgb[2])
    return linear_srgb_to_oklch(rl, gl, bl)


def srgb_to_hex(rgb: tuple[float, float, float]) -> str:
    """Format gamma-encoded sRGB [0..1] tuple as uppercase #RRGGBB."""
    r = max(0, min(255, int(round(rgb[0] * 255.0))))
    g = max(0, min(255, int(round(rgb[1] * 255.0))))
    b = max(0, min(255, int(round(rgb[2] * 255.0))))
    return f"#{r:02X}{g:02X}{b:02X}"
