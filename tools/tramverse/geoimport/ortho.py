"""Luftbildkacheln. Dateiname <Ost>_<Nord>.jpg oder .png: südwestliche Ecke in Metern, Kantenlänge wie eine Paketkachel."""
import math
import re

import numpy as np
from PIL import Image

from .common import GeoImportError

CHUNK = 250
MARGIN_M = 20.0          # Rand um die Kachel, damit Dächer über die Kachelgrenze ragen dürfen und Texturen nicht ausfransen
PIXELS, PIXELS_AWAY, PIXELS_FAR = 1024, 512, 256   # am Gleis, abseits davon, aus der Ferne
NEAR_TRACK_M = 30.0      # so weit vom Gleis gilt eine Kachel als nah


def texture_bytes(pixels):
    """Speicherbedarf mit 4 Bit je Bildpunkt (ETC2 RGB8 oder BC1) samt Mipmaps."""
    total, size = 0, pixels
    while True:
        total += math.ceil(size / 4) ** 2 * 8
        if size == 1:
            return total
        size //= 2


class Ortho:
    def __init__(self, files):
        self.tiles, self.source_of, self.cache = {}, {}, {}
        for path, source_id in files:
            name = re.fullmatch(r"(\d+)_(\d+)", path.stem)
            if not name or int(name[1]) % CHUNK or int(name[2]) % CHUNK:
                raise GeoImportError(f"{path.name}: Luftbilder heißen <Ost>_<Nord> nach ihrer Südwestecke im {CHUNK}-m-Raster")
            key = (int(name[1]) // CHUNK, int(name[2]) // CHUNK)
            self.tiles[key], self.source_of[key] = path, source_id

    def _tile(self, key):
        if key not in self.cache:
            if len(self.cache) > 12:
                self.cache.pop(next(iter(self.cache)))
            self.cache[key] = np.asarray(Image.open(self.tiles[key]).convert("RGB")) if key in self.tiles else None
        return self.cache[key]

    def picture(self, key, pixels=PIXELS):
        """Bild der Kachel samt Rand oder None. Fehlt eine Nachbarkachel, wird der Bildrand fortgesetzt."""
        middle = self._tile(key)
        if middle is None:
            return None
        size = middle.shape[0]
        reach = int(round(size * MARGIN_M / CHUNK))
        out = np.pad(middle, ((reach, reach), (reach, reach), (0, 0)), mode="edge")
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                other = self._tile((key[0] + dx, key[1] + dy)) if dx or dy else None
                if other is None or other.shape != middle.shape:
                    continue
                take = lambda d: (slice(size - reach, size), slice(0, reach)) if d < 0 else (slice(0, reach), slice(size + reach, size + 2 * reach)) if d > 0 else (slice(0, size), slice(reach, size + reach))
                (sx, tx), (sy, ty) = take(dx), take(-dy)      # Bildzeilen laufen von Nord nach Süd
                out[ty, tx] = other[sy, sx]
        return Image.fromarray(out).resize((pixels, pixels), Image.LANCZOS)
