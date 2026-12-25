"""Bezugssysteme. Intern wird in [Ost, Nord, Höhe] des Paket-CRS gerechnet, Godot bekommt x=Ost, y=Höhe, z=-Nord."""
import re

import numpy as np
from pyproj import CRS, Transformer

from .common import GeoImportError

HEIGHT_CODES = {"DHHN2016": "EPSG:7837", "DHHN92": "EPSG:5783"}


def parse_srs(name):
    """srsName aus CityGML oder CityJSON -> (horizontal, vertikal). Kennt auch die Kurznamen der Vermessungsämter."""
    if not name:
        return None, None
    vertical = next((code for key, code in HEIGHT_CODES.items() if key in name), None)
    adv = re.search(r"ETRS89_UTM(3[23])", name)
    if adv:
        return f"EPSG:258{adv[1]}", vertical
    compound = re.findall(r"EPSG(?:::|/0/|:)(\d{4,5})", name)
    if compound:
        horizontal = f"EPSG:{compound[0]}"
        if len(compound) > 1:
            vertical = f"EPSG:{compound[1]}"
        return horizontal, vertical
    return None, vertical


class Projector:
    """Rechnet Lagekoordinaten in das CRS des Pakets um."""

    def __init__(self, target):
        self.target = target
        if not CRS.from_user_input(target).is_projected:
            raise GeoImportError(f"Paket-CRS {target} muss in Metern rechnen, zum Beispiel EPSG:25833")
        self._cache = {}

    def to_target(self, source, x, y):
        x, y = np.asarray(x, dtype=float), np.asarray(y, dtype=float)
        if source == self.target:
            return x, y
        if source not in self._cache:
            self._cache[source] = Transformer.from_crs(source, self.target, always_xy=True)
        return self._cache[source].transform(x, y)

    def from_target(self, source, x, y):
        x, y = np.asarray(x, dtype=float), np.asarray(y, dtype=float)
        if source == self.target:
            return x, y
        key = ("back", source)
        if key not in self._cache:
            self._cache[key] = Transformer.from_crs(self.target, source, always_xy=True)
        return self._cache[key].transform(x, y)

    def wgs84(self, lon, lat):
        """WGS84 -> Paket-CRS. pyproj setzt WGS84 und ETRS89 gleich; der Fehler liegt unter einem Meter."""
        return self.to_target("EPSG:4326", lon, lat)


def strip_zone_prefix(xy, report, where):
    """Manche Dateien schreiben die UTM-Zone vor den Rechtswert (33334000 statt 334000)."""
    if xy.size and np.nanmin(xy[..., 0]) > 1_000_000:
        zone = int(np.nanmin(xy[..., 0]) // 1_000_000)
        if zone in (32, 33):
            xy[..., 0] -= zone * 1_000_000
            report.warn(f"{where}: Zonenziffer {zone} vor dem Rechtswert entfernt")
    return xy
