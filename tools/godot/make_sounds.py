#!/usr/bin/env python3
"""Rechnet die Töne der App. Bis auf die echte Straßenbahnglocke sind die Töne aus Schwingungen und gefiltertem Rauschen zusammengesetzt.

python3 tools/godot/make_sounds.py [Zielordner]

Schleifen sind im Frequenzbereich gebaut und passen deshalb ohne Knacken aneinander. Fester Zufallskeim, gleiche Ausgabe bei
jedem Lauf. Welche Töne wann laufen, steht in game/systems/rendering/sounds.gd.
"""
import sys
import shutil
import wave
from pathlib import Path

import numpy as np

RATE = 32000
ROOT = Path(__file__).resolve().parents[2]
rng = np.random.default_rng(23)


def time(seconds):
    return np.arange(int(seconds * RATE)) / RATE


def noise(seconds, shape):
    """Rauschen, dessen Spektrum shape(f) folgt. Läuft als Schleife ohne Sprung."""
    n = int(seconds * RATE)
    f = np.fft.rfftfreq(n, 1 / RATE)
    out = np.fft.irfft(np.fft.rfft(rng.standard_normal(n)) * shape(np.maximum(f, 1.0)), n)
    return out / np.abs(out).max()


def band(low, high, slope=2.0):
    return lambda f: 1 / (1 + (low / f) ** (2 * slope)) ** 0.5 / (1 + (f / high) ** (2 * slope)) ** 0.5


def modes(t, parts):
    """Ausklingende Eigenschwingungen: (Frequenz, Stärke, Abklingrate)."""
    return sum(a * np.sin(2 * np.pi * f * t + i) * np.exp(-t * d) for i, (f, a, d) in enumerate(parts))


def hum(seconds, parts, wobble=0.0):
    """Dauerton aus ganzen Schwingungen je Schleife. wobble: Schwankung der Lautstärke."""
    t = time(seconds)
    out = sum(a * np.sin(2 * np.pi * round(f * seconds) / seconds * t + i * 1.7) for i, (f, a) in enumerate(parts))
    if wobble:
        out = out * (1 + wobble * noise(seconds, band(0.5, 9.0)))
    return out / np.abs(out).max()


def edge(sound, attack=0.002, release=0.02):
    n = len(sound)
    ramp = np.minimum(np.arange(n) / (attack * RATE), 1) * np.minimum(np.arange(n)[::-1] / (release * RATE), 1)
    return sound * ramp


def roll_low():
    return 0.8 * noise(3.0, band(28, 150)) + 0.35 * noise(3.0, band(180, 420))


def roll_high():
    # Laufgeräusch der Räder: Rauschen mit schwach ausgeprägten Eigentönen des Rades
    ring = lambda f: band(350, 2600)(f) * (1 + sum(3.0 * np.exp(-((f - c) / 35) ** 2) for c in (560, 1240, 2070)))
    return noise(3.0, ring) * (1 + 0.25 * noise(3.0, band(0.5, 7)))


# Rollgeräusch im Wagen, Energie je Terzband in dB, gemessen an zwei Fahrten in Brandenburger 48T (Videos 2026): tief und dumpf.
# Das Band um 400 Hz ist ohne den Fahrton eingesetzt. Die Aufnahmen selbst liegen nicht im Projekt.
ROLL_SKODA_HZ = [31, 39, 49, 62, 78, 98, 124, 156, 197, 248, 312, 394, 496, 625, 787, 992, 1250, 1575, 2000, 2500, 3150, 4000, 5000, 6300]
ROLL_SKODA_DB = [-19, -13, -13.6, -15.4, -12.8, -5.1, -6.4, -6.8, -13.1, -23, -25.8, -26.5, -27, -30.6, -32, -36, -39, -40, -41, -43, -44, -44, -46, -46]


def roll_skoda():
    def shape(f):
        level = np.interp(np.log2(f), np.log2(ROLL_SKODA_HZ), ROLL_SKODA_DB, left=-40.0, right=-60.0)
        return 10 ** (level / 20) / np.sqrt(f) * (f > 25)       # Terzbänder werden nach oben breiter
    return noise(4.0, shape)


def motor():
    # Grundton 100 Hz bei Tonhöhe 1, Oberwellen und Seitenbänder des Umrichters
    return hum(2.0, [(100, 0.50), (200, 0.42), (300, 0.12), (600, 0.22), (612, 0.12), (588, 0.12), (1200, 0.10), (1212, 0.05)], 0.12)


def converter():
    # Ton des Umrichters: 4000 Hz bei Tonhöhe 1, schwache Oberwelle bei 8000 Hz wie in der Aufnahme der Variobahn 435
    return hum(2.0, [(4000, 1.0), (4006, 0.25), (3994, 0.25), (8000, 0.03)], 0.45)


def gear():
    return hum(2.0, [(740, 0.5), (1480, 0.25), (2220, 0.10), (735, 0.2), (745, 0.2)], 0.35) + 0.10 * noise(2.0, band(600, 1800))


def squeal():
    t = 3.0
    tone = hum(t, [(1385, 0.6), (2770, 0.22), (3910, 0.30), (3925, 0.2), (5420, 0.08)], 0.5)
    gate = np.clip(noise(t, band(0.4, 5)) * 1.6 + 0.35, 0, 1)
    return tone * gate + 0.12 * noise(t, band(900, 5000)) * gate


def knock(seed):
    t = time(0.42)
    pitch = 1 + 0.05 * (seed - 1)
    steel = modes(t, [(212 * pitch, 0.8, 26), (431 * pitch, 0.5, 34), (905 * pitch, 0.28, 48), (1720 * pitch, 0.16, 70)])
    body = modes(t, [(58, 1.0, 13), (83, 0.6, 16)])
    snap = noise(0.42, band(700, 4200)) * np.exp(-t * 130) * 0.6
    return edge(0.75 * steel + 0.9 * body + snap, 0.001, 0.08)


def bell():
    t = time(1.7)
    strike = noise(1.7, band(1500, 7000)) * np.exp(-t * 160) * 0.25
    return edge(modes(t, [(872, 0.55, 2.6), (876, 0.30, 2.9), (1755, 0.34, 4.0), (2390, 0.24, 5.5), (3340, 0.16, 8.0), (4710, 0.08, 13)]) + strike, 0.001, 0.2)


def door():
    # Türantrieb: kurz anlaufender Motor mit Zahnriemen
    t = time(1.6)
    run = np.clip(t / 0.2, 0, 1) * np.clip((1.6 - t) / 0.25, 0, 1)
    phase = 2 * np.pi * np.cumsum(150 + 170 * run) / RATE
    return run * (0.30 * np.sin(phase) + 0.18 * np.sin(2 * phase) + 0.10 * np.sin(3.02 * phase) + 0.45 * noise(1.6, band(500, 2400)))


def thud():
    t = time(0.35)
    return edge(modes(t, [(74, 1.0, 18), (131, 0.7, 24), (290, 0.3, 40)]) + 0.35 * noise(0.35, band(300, 1800)) * np.exp(-t * 45), 0.001, 0.05)


def chime():
    # Türwarnton: Höhe, Takt und Tastverhältnis gemessen am 48T in Brandenburg (Video von 2026). Vier Pulse, die App reiht sie aneinander.
    pulse, gap = 0.0615, 0.0615
    t = time(pulse)
    one = edge(0.6 * np.sin(2 * np.pi * 1901 * t) + 0.01 * np.sin(2 * np.pi * 3802 * t), 0.004, 0.012)
    return np.concatenate([np.concatenate([one, np.zeros(int(gap * RATE))]) for _ in range(4)])


def push():
    # Quittungston am Türtaster. Dass es ihn gibt, sagt ein Fahrgast, im Video geht er unter: Höhe und Länge sind angenommen.
    t = time(0.09)
    return edge(np.sin(2 * np.pi * 1901 * t), 0.003, 0.015)


def alarm():
    # Totmann: zwei Töne nah beieinander, schwebend und durchdringend
    t = time(0.16)
    return edge(0.5 * np.sign(np.sin(2 * np.pi * 2350 * t)) * 0.4 + 0.5 * np.sin(2 * np.pi * 2350 * t) + 0.4 * np.sin(2 * np.pi * 2480 * t), 0.003, 0.02)


def siren():
    # Martinshorn: a' und d'' im Wechsel, dazu Obertöne eines Horns. DIN 14610 nennt nur den Quartabstand, die Klangfarbe ist gerechnet.
    parts, phase = [], 0.0
    for f in (435, 580):
        t = time(0.7)
        horn = sum(a * np.sin(2 * np.pi * f * k * t) for k, a in ((1, 1.0), (2, 0.8), (3, 0.6), (4, 0.35), (5, 0.25), (6, 0.12)))
        parts.append(edge(horn, 0.02, 0.02))
    return np.concatenate(parts)


def crash():
    t = time(1.3)
    body = modes(t, [(62, 1.0, 9), (97, 0.7, 11), (188, 0.5, 14), (377, 0.35, 18), (911, 0.2, 22)])
    glass = noise(1.3, band(2200, 11000)) * (np.exp(-t * 14) * 0.6 + 0.35 * np.exp(-((t - 0.22) / 0.09) ** 2) + 0.2 * np.exp(-((t - 0.5) / 0.14) ** 2))
    return edge(body + 0.8 * noise(1.3, band(120, 2400)) * np.exp(-t * 7) + glass, 0.001, 0.2)


def flat():
    t = time(0.09)
    return edge(modes(t, [(118, 1.0, 55), (243, 0.5, 70), (620, 0.25, 110)]), 0.001, 0.02)


def click():
    t = time(0.12)
    return edge(modes(t, [(420, 0.8, 70), (1150, 0.5, 120)]) + 0.3 * noise(0.12, band(800, 5000)) * np.exp(-t * 90), 0.0005, 0.02)


def lift_drive():
    """Stellantrieb des Stromabnehmers, solange er fährt. Angenommen, keine Aufnahme."""
    return hum(1.0, [(180, 0.5), (360, 0.8), (541, 0.35), (1260, 0.12)], 0.05) + 0.12 * noise(1.0, band(900, 3500))


def lift_stop():
    """Die Wippe schlägt an den Draht oder legt sich ab. Angenommen."""
    t = time(0.35)
    return edge(modes(t, [(96, 1.0, 22), (310, 0.6, 30), (870, 0.35, 45), (2350, 0.2, 60)]), 0.001, 0.05)


def brake():
    # Löse- und Anlegegeräusch der Bremszangen: Schlag und kurzes Zischen
    t = time(0.6)
    return edge(0.8 * modes(t, [(165, 0.8, 30), (520, 0.35, 45)]) + 0.5 * noise(0.6, band(1400, 7000)) * np.exp(-t * 7) * np.clip(t / 0.03, 0, 1), 0.001, 0.15)


def tick():
    t = time(0.05)
    return edge(modes(t, [(1900, 0.6, 140), (3100, 0.5, 190), (820, 0.4, 110)]), 0.0005, 0.01)


def rain():
    out = 0.5 * noise(3.0, band(1200, 9000, 1.0))
    for _ in range(420):
        at, n = rng.integers(0, len(out)), 260
        drop = np.sin(2 * np.pi * rng.uniform(900, 3200) * np.arange(n) / RATE) * np.exp(-np.arange(n) / 45) * rng.uniform(0.1, 0.5)
        out[np.arange(at, at + n) % len(out)] += drop
    return out


def arc():
    """Lichtbogen am vereisten Fahrdraht: Prasseln im Takt der Entladungen über hellem Zischen."""
    seconds = 1.5
    t = time(seconds)
    bursts = np.zeros_like(t)
    for start in rng.uniform(0, seconds, 95):
        k = int(start * RATE)
        ring = np.exp(-np.arange(int(0.012 * RATE)) / RATE * 420) * rng.uniform(0.3, 1.0)
        bursts[np.arange(k, k + len(ring)) % len(t)] += ring
    return 0.85 * bursts * noise(seconds, band(1400, 9000)) + 0.12 * noise(seconds, band(3000, 11000))


def drive_tone():
    # Fahrton des 48T: 400 Hz bei Tonhöhe 1, zweite und dritte Oberwelle 14 und 23 dB leiser. Gemessen an zwei Fahrten in Brandenburg
    # (Video von 2026); die Aufnahme selbst liegt nicht im Projekt.
    return hum(2.0, [(400, 1.0), (800, 0.2), (1200, 0.07)], 0.15)


# Rollgeräusch des KTNF6, Energie je Terzband in dB, gemessen an einer Aufnahme von Tw 178 in Brandenburg (YouTube). Von der
# Aufnahme liegt nichts im Projekt, nur diese Messwerte.
ROLL_TATRA_DB = [-20.5, -15.0, -8.7, -5.0, -17.5, -23.6, -20.6, -16.9, -16.6, -20.9, -19.2, -19.9, -21.4, -26.5, -28.6, -28.8, -31.5, -31.7, -33.5, -36.5, -36.5, -39.0, -42.2, -45.6]


def roll_tatra():
    def shape(f):
        level = np.interp(np.log2(f), np.log2(ROLL_SKODA_HZ), ROLL_TATRA_DB, left=-40.0, right=-60.0)
        return 10 ** (level / 20) / np.sqrt(f) * (f > 25)
    return noise(4.0, shape)


def tatra_gear():
    # Pfeifton des KTNF6: 400 Hz bei Tonhöhe 1, zwei leisere Töne beim 1,28- und 1,35-Fachen (dieselbe Aufnahme)
    return hum(2.0, [(400, 1.0), (512, 0.3), (540, 0.25), (800, 0.06)], 0.15)


NEW = {"totmann": alarm, "martinshorn": siren, "aufprall": crash, "flachstelle": flat, "schuetz": click, "lichtbogen": arc, "taster": push, "umrichter": converter,
       "buegel": lift_drive, "anschlag": lift_stop, "fahrton": drive_tone, "rollen_skoda": roll_skoda,
       "getriebe_tatra": tatra_gear, "rollen_tatra": roll_tatra}
SOUNDS = {
    "rollen_tief": roll_low, "rollen_hoch": roll_high, "motor": motor, "getriebe": gear, "quietschen": squeal,
    "schlag_1": lambda: knock(0), "schlag_2": lambda: knock(1), "schlag_3": lambda: knock(2), "glocke": bell, "tuer": door,
    "tuer_zu": thud, "warnton": chime, "bremse": brake, "blinker": tick, "regen": rain,
    "sand": lambda: noise(2.0, band(1800, 8000)), "schleifen": lambda: noise(2.0, lambda f: band(250, 5000, 1.0)(f) * (1 + 6 * np.exp(-((f - 640) / 60) ** 2) + 5 * np.exp(-((f - 1910) / 90) ** 2))),
    "wind": lambda: noise(4.0, band(60, 700, 1.0)) * (1 + 0.3 * noise(4.0, band(0.3, 2.0)))}


SOUNDS.update(NEW)       # zuletzt, damit die älteren Töne bei gleichem Zufallskeim gleich bleiben


def main(target):
    target.mkdir(parents=True, exist_ok=True)
    for name, make in SOUNDS.items():
        sound = make()  # auch bei glocke, damit der Zufallszustand für alle folgenden Töne gleich bleibt
        if name == "glocke":
            # Aufnahme (CC0), siehe QUELLEN.md. Nie durch die synthetische Glocke überschreiben.
            source = ROOT / "game/systems/rendering/sounds/glocke.wav"
            destination = target / "glocke.wav"
            if source.resolve() != destination.resolve():
                shutil.copyfile(source, destination)
            continue
        sound = sound / np.abs(sound).max() * 0.85
        with wave.open(str(target / f"{name}.wav"), "wb") as out:
            out.setnchannels(1)
            out.setsampwidth(2)
            out.setframerate(RATE)
            out.writeframes((sound * 32767).astype("<i2").tobytes())


if __name__ == "__main__":
    main(Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "game/systems/rendering/sounds")
