"""Road surface ribbons in existing city tiles. Width is modelled from OSM tags.

These are deliberately visual-only: road agents use the same source centreline
and lane profile. Existing rail heads, platform surfaces and bridge decks are
not painted over. No invented road markings, kerbs or sidewalks.
"""
from collections import defaultdict
import math
import numpy as np
from scipy.spatial import cKDTree
from .mesh import Model
from .ortho import MARGIN_M

CHUNK = 250.0
ROAD_STEP_M = 2.5
ROAD_LIFT_M = 0.035
RAIL_CLEAR_M = 3.5  # also keep assumed platforms free, existing rail bed stays authoritative
COLOURS = {"asphalt": (88, 88, 90), "concrete": (135, 132, 125), "paving": (121, 112, 105), "gravel": (123, 115, 104), "unknown": (101, 100, 97)}


def ribbons(roads, origin, track_axis):
    """Per-tile road pieces, sliced into longitudinal/lateral quads.
    Only safe pieces outside the rail corridor are rendered; the aerial photo
    remains visible across genuine crossings and shared track surfaces.
    """
    out = defaultdict(list)
    pending = []
    shift = np.array((origin['easting_m'], origin['northing_m']))
    rail_tree = cKDTree(track_axis) if len(track_axis) else None
    for road in roads:
        profile = road.get('lane_geometry')
        if road['kind'] != 'car' or not profile:
            continue
        points = np.array(road['points'], float)
        colour = COLOURS.get(profile.get('surface','unknown'), COLOURS['unknown'])
        width = profile['width_m']
        # Narrow lateral strips allow the safe half of a street next to a reservation.
        offsets = np.linspace(-width / 2, width / 2, max(2, math.ceil(width / 1.5) + 1))
        for a,b in zip(points, points[1:]):
            v = b[:2] - a[:2]; length = np.linalg.norm(v)
            if length < 1e-4:
                continue
            right = np.array((v[1], -v[0])) / length
            count = max(1, math.ceil(length / ROAD_STEP_M))
            for k in range(count):
                x,y = a + (b-a)*k/count, a + (b-a)*(k+1)/count
                for lo,hi in zip(offsets, offsets[1:]):
                    xy = np.array([x[:2]+right*lo, y[:2]+right*lo, y[:2]+right*hi, x[:2]+right*hi])
                    pending.append((xy,(x[2]+y[2])/2,colour))
    if not pending:
        return out
    # Batch spatial checks to avoid hundreds of thousands of Python tree calls.
    quads = np.array([item[0] for item in pending])
    centres = quads.mean(axis=1)
    radius = np.linalg.norm(quads-centres[:,None,:],axis=2).max(axis=1)
    valid = np.ones(len(pending),dtype=bool) if rail_tree is None else rail_tree.query(centres)[0] >= RAIL_CLEAR_M + radius + 0.6
    for index in np.flatnonzero(valid):
        low = np.floor((quads[index].min(axis=0)+shift)/CHUNK).astype(int)
        high = np.floor((quads[index].max(axis=0)+shift-1e-8)/CHUNK).astype(int)
        for x in range(low[0],high[0]+1):
            for y in range(low[1],high[1]+1):
                out[x,y].append(pending[index])
    return out


def _ground(xy, local, heights):
    """Height on the same triangles that build the terrain grid (not smoothed interpolation)."""
    step = local[1] - local[0]
    coords = np.clip(xy/step, 0, len(local)-1-1e-8)
    i,j = np.floor(coords).astype(int).T
    u,v = (coords-np.floor(coords)).T
    a,b,c,d=heights[j,i],heights[j,i+1],heights[j+1,i+1],heights[j+1,i]
    return np.where(u>=v,a*(1-u)+b*(u-v)+c*v,a*(1-v)+c*u+d*(v-u))


def _clip_triangle(polygon, triangle):
    """Clip a convex road quad to a CCW terrain triangle, retaining exact seams."""
    out = list(polygon)
    for a,b in zip(triangle, triangle[1:]+triangle[:1]):
        if not out:
            break
        dx,dy=b[0]-a[0],b[1]-a[1]
        side=lambda p: dx*(p[1]-a[1])-dy*(p[0]-a[0])
        before=out[-1]; old=side(before); clipped=[]
        for current in out:
            now=side(current)
            if (old>=-1e-8)!=(now>=-1e-8):
                t=old/(old-now)
                clipped.append(before+(current-before)*t)
            if now>=-1e-8: clipped.append(current)
            before,old=current,now
        out=clipped
    return np.array(out)


def model(pieces, corner, local, heights, buildings, photo=None):
    out=Model()
    mesh=out[photo or 'farbe']
    lows=np.array([ring.min(axis=0) for ring in buildings]).reshape(-1,2)
    highs=np.array([ring.max(axis=0) for ring in buildings]).reshape(-1,2)
    for xy, road_h, colour in pieces:
        relative=xy-corner
        # No bridge overlays; existing aerial and deck remain.
        h=_ground(relative,local,heights)
        if abs(h.mean()-road_h)>0.8:
            continue
        # Conservatively omit any ribbon that reaches a footprint's bounding rectangle.
        lo,hi=xy.min(axis=0),xy.max(axis=0)
        if np.any(np.all(hi>=lows,axis=1) & np.all(lo<=highs,axis=1)):
            continue
        step=local[1]-local[0]
        first=np.maximum(0,np.floor(relative.min(axis=0)/step).astype(int))
        last=np.minimum(len(local)-2,np.floor(relative.max(axis=0)/step).astype(int))
        for i in range(first[0],last[0]+1):
            for j in range(first[1],last[1]+1):
                a,b,c,d=(local[i],local[j]),(local[i+1],local[j]),(local[i+1],local[j+1]),(local[i],local[j+1])
                for tri in ((a,b,c),(a,c,d)):
                    clipped=_clip_triangle(relative,tri)
                    if len(clipped)<3: continue
                    area=abs(np.dot(clipped[:,0],np.roll(clipped[:,1],-1))-np.dot(clipped[:,1],np.roll(clipped[:,0],-1)))/2
                    if area<1e-5: continue
                    heights_at=_ground(clipped,local,heights)
                    size=CHUNK+2*MARGIN_M
                    uv=[((p[0]+MARGIN_M)/size,1.0-(p[1]+MARGIN_M)/size) for p in clipped] if photo else None
                    # Preserve real source markings and asphalt appearance from the
                    # existing official ortho tile rather than making them up.
                    mesh.face([(p[0],Z+ROAD_LIFT_M,-p[1]) for p,Z in zip(clipped,heights_at)],[(0,k,k+1) for k in range(1,len(clipped)-1)],(0,1,0),(255,255,255) if photo else colour,uv)
    return out
