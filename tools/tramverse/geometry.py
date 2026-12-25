"""Trassierung auswerten: Lage, Richtung, Krümmung und Höhe an jeder Stelle eines Segments.

Rechenrichtung: x = Ost, y = Nord, Winkel phi gegen den Uhrzeigersinn ab Ost.
Azimut (im Vertrag) = 90° - phi. Linksbögen haben positive Krümmung.
"""
import math

_GAUSS5 = (
    (-0.9061798459386640, 0.2369268850561891),
    (-0.5384693101056831, 0.4786286704993665),
    (0.0, 0.5688888888888889),
    (0.5384693101056831, 0.4786286704993665),
    (0.9061798459386640, 0.2369268850561891),
)
_STEP_M = 2.0  # längster Teilschritt bei Klothoiden


def azimuth_to_phi(azimuth_deg: float) -> float:
    return math.radians(90.0 - azimuth_deg)


def phi_to_azimuth(phi: float) -> float:
    return (90.0 - math.degrees(phi)) % 360.0


def angle_between(a_deg: float, b_deg: float) -> float:
    """Kleinster Winkel zwischen zwei Azimuten, 0 bis 180 Grad."""
    return abs((a_deg - b_deg + 180.0) % 360.0 - 180.0)


def curvature(element: dict) -> tuple[float, float]:
    """Krümmung am Anfang und Ende eines Elements in 1/m, links positiv."""
    if element["kind"] == "line":
        return 0.0, 0.0
    sign = 1.0 if element["turn"] == "left" else -1.0
    if element["kind"] == "arc":
        k = sign / element["radius_m"]
        return k, k
    r0, r1 = element["radius_start_m"], element["radius_end_m"]
    return (sign / r0 if r0 else 0.0), (sign / r1 if r1 else 0.0)


def alignment_length(alignment: list[dict]) -> float:
    return math.fsum(e["length_m"] for e in alignment)


def _inside(x, y, phi, k0, k1, length, s):
    slope = (k1 - k0) / length
    end = phi + k0 * s + 0.5 * slope * s * s
    if slope == 0.0:
        if k0 == 0.0:
            return x + s * math.cos(phi), y + s * math.sin(phi), phi
        return x + (math.sin(end) - math.sin(phi)) / k0, y - (math.cos(end) - math.cos(phi)) / k0, end
    parts = max(1, math.ceil(s / _STEP_M))
    h = s / parts
    dx = dy = 0.0
    for i in range(parts):
        mid = (i + 0.5) * h
        for node, weight in _GAUSS5:
            u = mid + 0.5 * h * node
            a = phi + k0 * u + 0.5 * slope * u * u
            dx += weight * math.cos(a)
            dy += weight * math.sin(a)
    return x + 0.5 * h * dx, y + 0.5 * h * dy, end


def sample(start_xy, azimuth_deg, alignment, at_m):
    """(x, y, Azimut, Krümmung) an der Stelle at_m."""
    x, y = start_xy
    phi = azimuth_to_phi(azimuth_deg)
    rest = at_m
    for i, element in enumerate(alignment):
        k0, k1 = curvature(element)
        length = element["length_m"]
        s = min(rest, length)
        nx, ny, nphi = _inside(x, y, phi, k0, k1, length, s)
        if rest <= length or i == len(alignment) - 1:
            return nx, ny, phi_to_azimuth(nphi), k0 + (k1 - k0) * s / length
        x, y, phi = nx, ny, nphi
        rest -= length
    raise ValueError("leere Trassierung")


def height_change(gradient: list[dict], at_m: float | None = None) -> float:
    """Höhenunterschied ab Segmentanfang in Metern. Neigung verläuft je Abschnitt linear."""
    total = 0.0
    for part in gradient:
        a, b = part["from_m"], part["to_m"]
        end = b if at_m is None else min(b, at_m)
        if end <= a:
            break
        g0 = part["start_permille"] / 1000.0
        g1 = part["end_permille"] / 1000.0
        d = end - a
        total += g0 * d + 0.5 * (g1 - g0) / (b - a) * d * d
    return total
