#!/usr/bin/env python3
"""Zeichnet die Beschriftungen und Muster für den Fahrerstand der Erfurter Combino nach pult_erfurt.webp.

Lage und Farben sind auf zwei Fotos ausgemessen, die nicht im Repository liegen: Wagen 724 (Christian Meinelt, strassenbahn-erfurt.de) und
Wagen 703 (Martin, strassenbahn-cottbus.startbilder.de, 29.06.2003). Gezeichnet ist alles neu, kein Bildteil stammt aus den Fotos.
Die Aufschriften über den beiden roten Tastern sind dort nicht lesbar und angenommen, ebenso die ganze Schalterplatte links.

Aufruf: python3 tools/godot/pult_erfurt.py   (Pillow, numpy, Schrift Liberation Sans Narrow)
"""
import math
import pathlib
import random

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ORDNER = pathlib.Path(__file__).resolve().parent
SCHRIFT = "/usr/share/fonts/truetype/liberation/LiberationSansNarrow-Bold.ttf"
BREIT, HOCH, FEIN = 2048, 1024, 3
WEISS, SCHWARZ = (226, 228, 230), (18, 19, 21)
PLATTE = (66, 66, 66)
# Felder im Bild: x, y, Breite, Höhe. Dieselben Zahlen stehen in combino_erfurt_cab.gd.
TASTEN, LINKS, AUFKLEBER, TACHO, STOFF, STEIN, TRITT, LINSEN, ROT = ((0, 0, 1188, 527), (1196, 0, 852, 184), (1196, 372, 852, 68), (0, 536, 488, 488), (496, 536, 488, 488),
                                                                     (992, 536, 320, 420), (1320, 536, 240, 240), (1568, 536, 480, 192), (1196, 448, 320, 64))

bild = Image.new("RGB", (BREIT, HOCH), SCHWARZ)


class Feld:
    """Zeichenfläche in mm. x0, y0: linke obere Ecke in Plattenkoordinaten (x nach rechts, y nach oben)."""

    def __init__(self, platz, x0, y0, je_mm, grund):
        self.platz, self.x0, self.y0, self.s = platz, x0, y0, je_mm * FEIN
        self.bild = Image.new("RGB", (platz[2] * FEIN, platz[3] * FEIN), grund)
        self.d = ImageDraw.Draw(self.bild)

    def p(self, x, y):
        return (x - self.x0) * self.s, (self.y0 - y) * self.s

    def schrift(self, x, y, text, hoehe=3.0, farbe=WEISS, anker="mm"):
        """hoehe: Versalhöhe in mm."""
        art = ImageFont.truetype(SCHRIFT, max(6, round(hoehe * self.s / 0.72)))
        self.d.text(self.p(x, y), text, font=art, fill=farbe, anchor=anker)

    def linie(self, punkte, breit=0.9, farbe=WEISS):
        self.d.line([self.p(*q) for q in punkte], fill=farbe, width=max(1, round(breit * self.s)), joint="curve")

    def rahmen(self, ecken, rund=6.0, breit=0.9, farbe=WEISS):
        """Vieleck mit runden Ecken."""
        n, weg = len(ecken), []
        for i, (x, y) in enumerate(ecken):
            arm = []
            for fx, fy in (ecken[i - 1], ecken[(i + 1) % n]):
                l = math.hypot(fx - x, fy - y)
                arm.append((x + (fx - x) * rund / l, y + (fy - y) * rund / l))
            for k in range(9):
                t = k / 8
                weg.append(tuple((1 - t) ** 2 * a + 2 * t * (1 - t) * m + t * t * b for a, m, b in zip(arm[0], (x, y), arm[1])))
        self.linie([*weg, weg[0], weg[1]], breit, farbe)

    def scheibe(self, x, y, r, farbe, rand=None, breit=0.5):
        a, b = self.p(x - r, y + r)
        c, d = self.p(x + r, y - r)
        self.d.ellipse((a, b, c, d), fill=farbe, outline=rand, width=max(1, round(breit * self.s)))

    def ablegen(self, koernung=0):
        fertig = self.bild.resize(self.platz[2:], Image.LANCZOS)
        if koernung:
            zufall = np.random.default_rng(724)
            feld = np.asarray(fertig, dtype=np.float32) + zufall.normal(0, koernung, (self.platz[3], self.platz[2], 1))
            fertig = Image.fromarray(np.clip(feld, 0, 255).astype(np.uint8))
        bild.paste(fertig, self.platz[:2])


def tastenfeld():
    f = Feld(TASTEN, -45, 45, 2.7, PLATTE)
    reihe2, reihe3 = 1, 2
    # Umrandungen
    f.rahmen([(-16.5, 33), (141, 33), (160.5, -75.5), (-16.5, -75.5)])
    f.linie([(-16.5, 24), (142.3, 24)])
    f.schrift(63, 28.3, "TÜREN", 3.2)
    f.rahmen([(198, 34.5), (277.5, 34.5), (277.5, -17.5), (198, -17.5)])
    f.linie([(198, 25.3), (277.5, 25.3)])
    f.schrift(237, 29.6, "SCHEIBE", 3.2)
    f.rahmen([(219, -24.5), (348, -24.5), (348, -79.5), (219, -79.5)])
    f.linie([(219, -33), (348, -33)])
    f.schrift(282, -29, "SPIEGEL", 3.2)
    f.rahmen([(-16, -82.5), (112, -82.5), (112, -134.5), (-16, -134.5)])
    f.linie([(-16, -92), (112, -92)])
    f.schrift(47, -87.4, "SPRECHFUNKTIONEN", 3.0)
    f.rahmen([(208.5, -83), (332.5, -83), (332.5, -134.5), (208.5, -134.5)])
    f.linie([(208.5, -92), (332.5, -92)])
    f.schrift(270, -87.6, "BLINKER", 3.0)
    for x, y, text in ((0.5, 20.3, "GESCHLOSSEN"), (43, 20.3, "HALTEWUNSCH"), (86, 20.3, "LÖSCHEN"), (128.5, 20.3, "TÜR 1"), (172, 21.5, "FERNLICHT"),
                       (216, 21.3, "WISCHEN"), (203.5, 15.3, "EIN"), (237.5, 15.3, "INTERVALL"), (259, 21.3, "WASCHEN"), (302, 28.5, "SPIEGEL"), (302, 21.8, "WISCHEN"),
                       (0.5, -37, "TÜRFREIGABE"), (47.5, -30.5, "FREIGABE"), (47.5, -37, "LÖSCHEN"), (94.5, -30.5, "ZENTRAL"), (94.5, -37, "ÖFFNEN"),
                       (141.5, -30.5, "ZENTRAL"), (141.5, -37, "SCHLIESSEN"), (188.5, -36.5, "LICHTHUPE"), (328, -28.8, "RECHTS"), (328, -37, "EIN/AUSKLAPPEN"),
                       (2, -95.6, "FUNK"), (46.5, -95.6, "ELA"), (91, -95.6, "DURCHS. AUSSEN"), (180, -95.5, "WARNGLOCKE"),
                       (215, -95.6, "LINKS"), (240, -95.6, "RECHTS"), (315, -95.6, "WARNBLINKEN"), (362, 24, "NOT-HALT")):
        f.schrift(x, y, text, 2.7)
    f.ablegen(1.6)


def schalterplatte():
    """Angenommen: Auf den Fotos ist nur die leere vordere Ecke dieser Platte zu sehen. Links im Bild ist hinten im Wagen."""
    f = Feld(LINKS, 0, 75, 2.43, PLATTE)
    f.rahmen([(3, 72), (322, 72), (347, 47), (347, 3), (3, 3)], rund=9, breit=0.6, farbe=(168, 158, 128))
    for x0, x1, text in ((10, 168, "STROMVERSORGUNG UND LICHT"), (174, 300, "FAHREN UND BREMSEN")):
        f.rahmen([(x0, 66), (x1, 66), (x1, 9), (x0, 9)], rund=5)
        f.linie([(x0, 57.5), (x1, 57.5)])
        f.schrift((x0 + x1) / 2, 61.8, text, 2.9)
    for i, text in enumerate(("STROMABN.", "BATTERIE", "FAHRLICHT", "INNENLICHT")):
        f.schrift(30 + 39.5 * i, 52.5, text, 2.7)
    for i, text in enumerate(("SANDEN", "HALT", "SCHLUPF", "TOTMANN")):
        f.schrift(190 + 31.3 * i, 52.5, text, 2.7)
    f.ablegen(1.6)


def aufkleber():
    f = Feld(AUFKLEBER, 0, 17, 4.0, (150, 28, 32))
    f.schrift(106.5, 11.8, "Befahren von Gleisen mit Dacharbeitsständen Vmax 3km/h,", 4.3, (238, 232, 230))
    f.schrift(106.5, 4.6, "Spiegel anklappen.", 4.3, (238, 232, 230))
    f.ablegen()
    f = Feld(ROT, 0, 16, 4.0, (24, 25, 28))
    for x, oben, unten in ((20, "FESTSTELL-", "BREMSE"), (60, "", "STÖRUNG")):
        f.schrift(x, 11.5, oben, 2.7)
        f.schrift(x, 5.0, unten, 2.7)
    f.ablegen()


def tacho():
    """Skala 0 bis 100 km/h von 195 bis -15 Grad, nach den Fotos. Ziffernblatt 118 mm breit."""
    f = Feld(TACHO, -61, 61, 4.0, (20, 21, 23))
    f.scheibe(0, 0, 60, (15, 16, 18))
    ort = lambda kmh, r: (r * math.cos(math.radians(195 - 2.1 * kmh)), r * math.sin(math.radians(195 - 2.1 * kmh)))
    for v in range(0, 101, 2):
        gross = v % 10 == 0
        f.linie([ort(v, 51), ort(v, 45.5 if gross else 48.3)], 0.9 if gross else 0.5)
    for v in range(0, 101, 20):
        f.schrift(*ort(v, 38.5), str(v), 5.2)
    f.schrift(0, 21, "km/h", 4.0)
    # zwei Anzeigefenster und vier Tasten
    f.d.rectangle((*f.p(-36, -12.5), *f.p(14, -22.5)), fill=(10, 12, 9), outline=(44, 46, 48), width=3)
    f.d.rectangle((*f.p(17, -12.5), *f.p(44, -22.5)), fill=(70, 78, 60), outline=(44, 46, 48), width=3)
    f.linie([(-44, -28), (44, -28)], 0.4, (60, 62, 66))
    for i in range(4):
        f.scheibe(-22 + 11.5 * i, -38, 4.1, (196, 198, 200), (110, 112, 115))
        f.scheibe(-22 + 11.5 * i, -38, 1.5, (40, 42, 45))
    f.ablegen()


def stoff():
    """Sitzbezug: schwarze Splitter auf Grau und Weiß, dünne helle Fäden, bunte Punkte."""
    zufall = random.Random(703)
    px = STOFF[2] * 2
    feld = Image.new("RGB", (px, px), (138, 139, 150))
    d = ImageDraw.Draw(feld)
    toene = [(25, 25, 28), (22, 22, 25), (30, 31, 37), (188, 187, 193), (170, 170, 179), (118, 119, 134), (146, 146, 160)]
    for schicht in range(3):
        for _ in range(150):
            x, y, w = zufall.uniform(-40, px + 40), zufall.uniform(-40, px + 40), zufall.uniform(-0.6, 0.3)
            l, b, n = zufall.uniform(56, 128), zufall.uniform(36, 66), 10
            punkte = []
            for k in range(n):
                a = 2 * math.pi * k / n
                r = zufall.uniform(0.62, 1.12)
                u, v = l * r * math.cos(a) / 2, b * r * math.sin(a) / 2
                punkte.append((x + u * math.cos(w) - v * math.sin(w), y + u * math.sin(w) + v * math.cos(w)))
            d.polygon(punkte, fill=toene[zufall.choice((0, 1, 2, 0, 1, 2, 3, 4, 5, 6))])
    for _ in range(90):
        x, y, a = zufall.uniform(0, px), zufall.uniform(0, px), zufall.uniform(0, 6.3)
        weg = [(x, y)]
        for _ in range(6):
            a += zufall.uniform(-0.5, 0.5)
            x, y = x + 15 * math.cos(a), y + 15 * math.sin(a)
            weg.append((x, y))
        d.line(weg, fill=(212, 212, 216), width=2)
    for _ in range(420):
        x, y = zufall.uniform(0, px), zufall.uniform(0, px)
        d.ellipse((x - 2.4, y - 2.4, x + 2.4, y + 2.4), fill=zufall.choice([(214, 48, 52), (226, 190, 60), (52, 150, 170), (120, 190, 214), (70, 96, 190)]))
    bild.paste(feld.resize(STOFF[2:], Image.LANCZOS), STOFF[:2])


def koerner(platz, grund, hell, dunkel, dicht, weich=0.5):
    zufall = np.random.default_rng(713 + platz[2])
    feld = np.full((platz[3], platz[2], 3), grund, dtype=np.float32)
    wurf = zufall.random((platz[3], platz[2]))
    feld[wurf < dicht] = hell
    feld[wurf > 1 - dicht] = dunkel
    feld += zufall.normal(0, 5, (platz[3], platz[2], 1))
    fertig = Image.fromarray(np.clip(feld, 0, 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(weich))
    bild.paste(fertig, platz[:2])


def steinplatte():
    koerner(STEIN, (98, 97, 100), (138, 137, 140), (62, 62, 67), 0.22)
    # Halbmond des Richtungsschalters
    lage = Image.new("RGBA", (STEIN[2] * 3, STEIN[3] * 3), (0, 0, 0, 0))
    d = ImageDraw.Draw(lage)
    s = 1.6 * 3                                       # Bildpunkte je mm, oben im Bild ist vorn
    mx, my = 146 * s, 111 * s                         # Mitte des Schalters, mm ab links vorn
    d.pieslice((mx - 27 * s, my - 27 * s, mx + 27 * s, my + 27 * s), 205, 335, fill=(70, 74, 80, 255))
    art = ImageFont.truetype(SCHRIFT, round(7 * s))
    for text, grad in (("V", 135), ("0", 90), ("R", 45)):
        d.text((mx + 21.5 * s * math.cos(math.radians(grad)), my - 21.5 * s * math.sin(math.radians(grad))), text, font=art, fill=(232, 234, 236), anchor="mm")
    klein = lage.resize(STEIN[2:], Image.LANCZOS)
    bild.paste(klein, STEIN[:2], klein)


def linsen():
    """Farbige Tastenkappen 60 x 60 px mit Zeichen."""
    gruen, gelb, blau, weiss, orange, rot, hell = (28, 128, 86), (214, 158, 40), (28, 86, 178), (196, 198, 200), (214, 74, 22), (170, 26, 32), (74, 138, 214)
    dunkel, licht = (36, 40, 46), (206, 214, 226)
    liste = [(gruen, ""), (gelb, "halt"), (gelb, "x"), (blau, "tuer"), (blau, "fern"), (weiss, "wasch"), (blau, "frei"), (hell, "frei-x"),
             (weiss, "auf"), (weiss, "zu"), (blau, "hupe"), (weiss, ""), (orange, "funk"), (weiss, "ela"), (weiss, "aussen"), (orange, "glocke"),
             (gruen, "pfeile"), (rot, "dreieck"), (rot, "p"), (rot, "!"), (gelb, "sand"), ((112, 84, 26), ""), ((96, 22, 26), ""), (weiss, "")]
    for i, (farbe, zeichen) in enumerate(liste):
        k = 60 * FEIN
        feld = Image.new("RGB", (k, k), farbe)
        d = ImageDraw.Draw(feld)
        ink = dunkel if farbe in (weiss, gelb, orange) else licht
        m, w = k / 2, 2 * FEIN
        pf = lambda x, r: d.polygon([(x - r * 14, m - 18), (x - r * 14, m + 18), (x + r * 16, m)], fill=ink)
        if zeichen == "halt":
            d.ellipse((m - 27, m - 27, m + 27, m + 27), outline=ink, width=w); d.line((m, m - 15, m, m + 15), fill=ink, width=w)
        elif zeichen == "x":
            for s in (-1, 1): d.line((m - 20, m - 20 * s, m + 20, m + 20 * s), fill=ink, width=w)
        elif zeichen in ("tuer", "frei", "frei-x"):
            d.rectangle((m - 20, m - 28, m + 20, m + 28), outline=ink, width=w); d.line((m, m - 28, m, m + 28), fill=ink, width=w)
            if zeichen == "frei-x": d.line((m - 32, m + 30, m + 32, m - 30), fill=ink, width=w)
        elif zeichen in ("fern", "hupe"):
            d.chord((m - 6, m - 24, m + 34, m + 24), 270, 90, fill=ink)
            for y in (-18, -6, 6, 18): d.line((m - 32, m + y + (0 if zeichen == "fern" else 5), m + 4, m + y), fill=ink, width=w - 1)
        elif zeichen == "wasch":
            d.arc((m - 34, m - 20, m + 34, m + 50), 200, 340, fill=ink, width=w); d.line((m, m + 20, m + 14, m - 16), fill=ink, width=w)
            for x in (-10, 0, 10): d.line((m + x, m - 32, m + x * 1.4, m - 22), fill=ink, width=w - 1)
        elif zeichen in ("auf", "zu"):
            r = 1 if zeichen == "auf" else -1
            pf(m - 22, -r); pf(m + 22, r)
        elif zeichen == "funk":
            d.rounded_rectangle((m - 11, m - 14, m + 11, m + 30), 5, fill=ink); d.line((m + 7, m - 32, m + 7, m - 12), fill=ink, width=w)
        elif zeichen in ("ela", "aussen"):
            d.polygon([(m - 24, m - 9), (m - 12, m - 9), (m + 6, m - 25), (m + 6, m + 25), (m - 12, m + 9), (m - 24, m + 9)], outline=ink, width=w - 1)
            d.arc((m - 4, m - 20, m + 28, m + 20), 300, 60, fill=ink, width=w - 1)
            if zeichen == "aussen": d.rectangle((m - 36, m - 34, m + 36, m + 34), outline=ink, width=w - 2)
        elif zeichen == "glocke":
            d.pieslice((m - 22, m - 26, m + 22, m + 26), 180, 360, fill=ink); d.polygon([(m - 22, m), (m + 22, m), (m + 29, m + 17), (m - 29, m + 17)], fill=ink); d.ellipse((m - 6, m + 17, m + 6, m + 28), fill=ink)
        elif zeichen == "pfeile":
            pf(m - 20, -1.2); pf(m + 20, 1.2)
        elif zeichen == "dreieck":
            for r in (30, 16): d.polygon([(m, m - r), (m + r * 0.95, m + r * 0.7), (m - r * 0.95, m + r * 0.7)], outline=ink, width=w - 1)
        elif zeichen in ("p", "!"):
            d.text((m, m), zeichen.upper(), font=ImageFont.truetype(SCHRIFT, 78), fill=ink, anchor="mm")
            if zeichen == "p": d.ellipse((m - 36, m - 36, m + 36, m + 36), outline=ink, width=w - 1)
        elif zeichen == "sand":
            d.polygon([(m - 24, m - 24), (m + 24, m - 24), (m, m + 4)], outline=ink, width=w)
            for x, y in ((0, 14), (-9, 24), (9, 24), (0, 32)): d.ellipse((m + x - 3, m + y - 3, m + x + 3, m + y + 3), fill=ink)
        # feine Riffelung der Kappe und dunkler Rand
        d.ellipse((4, 4, k - 4, k - 4), outline=tuple(int(c * 0.72) for c in farbe), width=9)
        bild.paste(feld.resize((60, 60), Image.LANCZOS), (LINSEN[0] + 60 * (i % 8), LINSEN[1] + 60 * (i // 8)))


if __name__ == "__main__":
    for teil in (tastenfeld, schalterplatte, aufkleber, tacho, stoff, steinplatte, linsen):
        teil()
    koerner(TRITT, (78, 77, 75), (112, 111, 108), (54, 53, 52), 0.05, 0.6)
    bild.save(ORDNER / "pult_erfurt.webp", quality=90, method=6)
    print(ORDNER / "pult_erfurt.webp", (ORDNER / "pult_erfurt.webp").stat().st_size // 1024, "KB")
