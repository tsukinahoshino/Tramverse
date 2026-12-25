#!/usr/bin/env python3
"""Zeichnet das App-Symbol: Platzhalter, frei erfunden, zeigt kein echtes Fahrzeug und kein Logo. Braucht cairocffi."""
import math
import pathlib

import cairocffi as cairo

OUT = pathlib.Path(__file__).resolve().parents[1] / "game" / "app" / "symbol"
ROSE, INK, WHITE = (0.898, 0.561, 0.682), (0.16, 0.13, 0.19), (0.97, 0.96, 0.98)


def rounded(c, x, y, w, h, r):
    c.new_path()
    for cx, cy, a in ((x + w - r, y + r, -90), (x + w - r, y + h - r, 0), (x + r, y + h - r, 90), (x + r, y + r, 180)):
        c.arc(cx, cy, r, math.radians(a), math.radians(a + 90))
    c.close_path()


def background(c, s):
    paint = cairo.LinearGradient(0, 0, 0, s)
    paint.add_color_stop_rgb(0, 0.30, 0.25, 0.36)
    paint.add_color_stop_rgb(1, 0.15, 0.12, 0.18)
    c.set_source(paint)
    c.paint()


def tram(c, s):
    """Bahn von vorn über zwei Schienen, passt in die mittleren zwei Drittel."""
    u = s / 100.0
    c.set_line_cap(cairo.LINE_CAP_ROUND)
    c.set_source_rgb(*ROSE)
    c.set_line_width(2.6 * u)
    for d in (-1, 1):
        c.move_to((50 + 9 * d) * u, 70 * u)
        c.line_to((50 + 17 * d) * u, 84 * u)
        c.stroke()
    c.set_source_rgb(*WHITE)
    rounded(c, 33 * u, 25 * u, 34 * u, 46 * u, 8 * u)
    c.fill()
    c.set_source_rgb(*INK)
    rounded(c, 37 * u, 33 * u, 26 * u, 18 * u, 3.5 * u)
    c.fill()
    c.set_source_rgb(*ROSE)
    c.rectangle(33 * u, 58 * u, 34 * u, 5 * u)
    c.fill()
    for d in (-1, 1):
        c.set_source_rgb(1.0, 0.86, 0.55)
        c.arc((50 + 11 * d) * u, 66.5 * u, 1.9 * u, 0, 2 * math.pi)
        c.fill()
    c.set_source_rgb(*WHITE)
    c.set_line_width(1.8 * u)
    c.move_to(50 * u, 25 * u)
    c.line_to(45 * u, 20 * u)
    c.line_to(52 * u, 15.5 * u)
    c.stroke()
    c.move_to(42 * u, 15.5 * u)
    c.line_to(60 * u, 15.5 * u)
    c.stroke()


def draw(name, size, back=True, front=True):
    image = cairo.ImageSurface(cairo.FORMAT_ARGB32, size, size)
    c = cairo.Context(image)
    if back and front:
        rounded(c, 0, 0, size, size, size * 0.2)
        c.clip()
    if back:
        background(c, size)
    if front:
        tram(c, size)
    image.write_to_png(str(OUT / name))


OUT.mkdir(parents=True, exist_ok=True)
draw("symbol.png", 192)
draw("vordergrund.png", 432, back=False)
draw("hintergrund.png", 432, front=False)
