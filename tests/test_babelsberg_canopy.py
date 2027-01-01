"""A referenced open canopy never becomes a closed building volume."""
from pathlib import Path
import sys
import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from tramverse.geoimport.canopies import add,is_babelsberg,BABELSBERG_ID
from tramverse.geoimport.buildings import Building
from tramverse.geoimport.mesh import Model


def test_open_canopy_roof_and_posts():
    roof=np.array([[0,0,6],[160,0,6],[160,10,6],[0,10,6]],dtype=float)
    ground=roof.copy(); ground[:,2]=0
    wall=np.array([[0,0,0],[160,0,0],[160,0,6],[0,0,6]],dtype=float)
    b=Building(BABELSBERG_ID,surfaces=[("roof",[roof]),("ground",[ground]),("wall",[wall])])
    assert is_babelsberg("potsdam-current",b)
    assert not is_babelsberg("other",b)
    origin={"easting_m":0,"northing_m":0,"height_m":0}
    model=Model()
    add(model,b,origin,np.zeros(2),True)
    # top, underside, fascia and 25 approximate columns (4 sides each)
    assert model.triangles==12 + 25*8
    assert "wand" not in model
    p=np.asarray(model["farbe"].positions)
    assert set(map(tuple,p[p[:,1]==6][:4])) == {(0,6,0),(160,6,0),(160,6,-10),(0,6,-10)}
    # Low vertices can only belong to narrow internal column bases, not perimeter walls.
    low=p[p[:,1]==0]
    assert len(low)==25*8
    assert (low[:,2]<-4.8).all() and (low[:,2]>-5.2).all()
    far=Model()
    add(far,b,origin,np.zeros(2),False)
    assert far.triangles==12
    assert min(far.heights)>5
