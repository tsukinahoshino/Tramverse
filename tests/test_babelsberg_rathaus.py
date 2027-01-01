"""Known LoD2 Rathaus parts use the documented material instead of a random facade."""
from pathlib import Path
import sys
import numpy as np
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from tramverse.geoimport.scene import _facade, KLINKER, RATHAUS_BABELSBERG_PARTS
from tramverse.geoimport.buildings import Building

def test_all_six_rathaus_parts_are_brick():
    assert len(RATHAUS_BABELSBERG_PARTS) == 6
    ring = np.array([[0, 0], [10, 0], [10, 10], [0, 10]], dtype=float)
    for object_id in RATHAUS_BABELSBERG_PARTS:
        b = {"source": Building(object_id), "id": object_id, "ring": ring, "area": 100}
        assert _facade(b) == KLINKER[0]
