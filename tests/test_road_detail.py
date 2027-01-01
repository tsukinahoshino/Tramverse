import sys
import pathlib
import numpy as np
import pytest
ROOT=pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'))
from tramverse.geoimport import roads, road_mesh
from tramverse import contracts


def test_road_lane_widths_and_directions():
    assert roads.lane_geometry({'lanes':'4','width':'13.3','surface':'asphalt'},True)=={'width_m':13.3,'forward_m':4.99,'reverse_m':4.99,'surface':'asphalt'}
    assert roads.lane_geometry({'oneway':'yes','lanes':'1'},False)['forward_m']==0
    assert roads.lane_geometry({'oneway':'yes','lanes':'2'},False)['forward_m']==1.75
    assert roads.lane_geometry({'width':'n/a','lanes':'bad'},True)['width_m']==7
    assert roads.lane_geometry({'width':'2.5'},True)['forward_m']==0


def test_road_mesh_never_covers_track():
    origin={'easting_m':0,'northing_m':0}
    profile={'width_m':7.,'forward_m':1.75,'reverse_m':1.75,'surface':'asphalt'}
    road={'kind':'car','points':[[25,5,0],[25,100,0]],'lane_geometry':profile}
    rail=np.array([[20,m] for m in range(0,120)])
    ribbons=road_mesh.ribbons([road],origin,rail)
    assert ribbons
    assert all(min(abs(xy[:,0]-20))>1.5 for parts in ribbons.values() for xy,_,_ in parts)
    local=np.linspace(0,250,51); heights=np.zeros((51,51))
    model=road_mesh.model(ribbons[(0,0)],np.array([0,0]),local,heights,[])
    assert model.triangles>0
    assert all(p[1]==pytest.approx(.035) for m in model.values() for p in m.positions)
    blocked=road_mesh.model(ribbons[(0,0)],np.array([0,0]),local,heights,[np.array([[10,0],[40,0],[40,150],[10,150]])])
    assert blocked.triangles==0


def test_detailed_roads_keep_short_connector_out_of_simulation_but_visible():
    from tramverse.geoimport.osm import Extract
    from tramverse.geoimport.common import Report
    class Identity:
        def wgs84(self,x,y): return np.array(x),np.array(y)
    extract=Extract()
    for i,xy in enumerate([(0,50),(40,50),(45,50),(90,50),(40,10),(45,90)],1):
        extract.nodes[i]=(*xy,{})
    for i,refs in enumerate(([1,2],[2,3],[3,4],[5,2],[3,6]),1):
        extract.ways[i]=(refs,{'highway':'residential','name':str(i),'lanes':'2'})
    origin={'easting_m':0,'northing_m':0,'height_m':0}
    area=(-100,-100,200,200)
    built=roads.network(extract,Identity(),origin,None,area,{'nodes':[],'segments':[],'crossings':[]},'mt-test',Report(),detailed=True)
    assert built
    assert all(roads._length([p[:2] for p in road['points']])>=18 for road in built)
    ids={road['id'] for road in built}
    assert all(link['to_road_id'] in ids for road in built for link in road.get('links',[]))
    raw=roads.visual_network(extract,Identity(),origin,None,area,'mt-test')
    assert len(raw)==5
    assert any(roads._length([p[:2] for p in item['points']])==5 for item in raw)
