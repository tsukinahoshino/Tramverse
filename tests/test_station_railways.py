"""Non-driveable LGB-derived station ribbons; regression independent of GIS downloads."""
from pathlib import Path
import json
import sys

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))

from tramverse.geoimport.station_railways import models


class FakeTerrain:
    def sample(self, east, north):
        return np.ones(len(east)) * 38


def test_station_railways_babelsberg():
    config = json.loads((ROOT / "configs/import/potsdam-current.json").read_text())
    entries = config["station_railways"]
    traces = np.array(entries[0]["centerlines_utm"])
    assert traces.shape == (4, 8, 2)
    assert np.min(traces[:, :, 0]) > 370120
    assert np.max(traces[:, :, 0]) < 370310
    assert np.min(traces[:, :, 1]) > 5806250
    assert np.max(traces[:, :, 1]) < 5806300
    results = models(entries, FakeTerrain(), config["origin"])
    assert set(results) == {(1480, 23225), (1481, 23225)}
    assert sum(m.triangles for m in results.values()) == 128
    for model in results.values():
        assert model.surfaces == 1
        assert np.allclose(model.heights, 8.13)
    assert not models(entries, None, config["origin"])
