"""Known open station roofs stored as closed LoD2 solids.

Babelsberg qigG: verified from DB's 15 Dec 2025 press release and photo.
The LGB source has a flat 9-vertex roof at 43.20 m NHN; retain that
geometry instead of guessing the actual (butterfly) cross-section.
"""
import numpy as np
import mapbox_earcut

BABELSBERG_ID = "DEBBAL540000qigG"
DB_REFERENCE = "https://www.deutschebahn.com/de/presse/presse-regional/pr-berlin-de/aktuell/presseinformationen/Denkmalgerechte-Dachsanierung-des-historischen-S-Bahnhofs-in-Babelsberg-abgeschlossen-13696324"
NOTE = ("Offenes Bahnsteigdach Babelsberg: LGB-LoD2-Dachfläche und Grundriss unverändert; "
        "DB Presse 15.12.2025 belegt Schmetterlingsdach, grüne Stahltragwerke, 19 Träger "
        "mit 13 Einzel- und 6 Doppelstützen. Position, Querschnitt und Verteilung der "
        "Stützen nur angenähert, genaue V-Dachtiefe unbekannt; LGB-Flachdach beibehalten. "
        + DB_REFERENCE)


def is_babelsberg(package_id, building):
    return package_id == "potsdam-current" and building.object_id == BABELSBERG_ID and any(
        kind == "roof" for kind, _ in building.surfaces)


def _faces(mesh, xyz, triangles, normal, color):
    pts = np.asarray(xyz)[:, [0, 2, 1]] * (1., 1., -1.)
    mesh.face(pts, triangles, normal, color)


def _post(mesh, center, low, high, width=.24):
    """Illustrative steel box, dimensions not surveyed."""
    half = width / 2
    ring = np.array([[-half,-half],[half,-half],[half,half],[-half,half]]) + center
    for a,b in zip(ring, np.roll(ring,-1,axis=0)):
        e=b-a
        normal=np.array((e[1],0.,e[0])) / np.linalg.norm(e)
        _faces(mesh, [(a[0],a[1],low),(a[0],a[1],high),(b[0],b[1],high),(b[0],b[1],low)],
               [(0,1,2),(0,2,3)], normal, (60,96,79))


def _crossings(ring, east):
    """North coordinates of a horizontal intersection through source roof polygon."""
    hits=[]
    for a,b in zip(ring,np.roll(ring,-1,axis=0)):
        if min(a[0],b[0]) <= east < max(a[0],b[0]):
            hits.append(a[1] + (east-a[0])*(b[1]-a[1])/(b[0]-a[0]))
    return sorted(hits)


def add(model, building, origin, corner, supports=True):
    """Exact source roof triangles, open underside, no enclosing faces."""
    shift = np.array([origin["easting_m"]+corner[0],origin["northing_m"]+corner[1],origin["height_m"]])
    for kind,rings in building.surfaces:
        if kind != "roof":
            continue
        local=[r-shift for r in rings]
        ends=np.cumsum([len(r) for r in local],dtype=np.uint32)
        triangles=mapbox_earcut.triangulate_float64(np.vstack(local)[:,:2].copy(),ends).reshape(-1,3)
        xyz=np.vstack(local)
        _faces(model["farbe"], xyz, triangles, (0,1,0), (111,110,109))
        # Roof underside is visible from the street/platform. Thickness illustrative.
        underside=xyz.copy()
        underside[:,2]-=.12
        _faces(model["farbe"], underside, triangles, (0,-1,0), (99,63,46))
        # No fake facade. Only narrow roof fascia connects top to underside.
        for ring in local:
            for a,b in zip(ring,np.roll(ring,-1,axis=0)):
                e=b-a
                length=np.linalg.norm(e[:2])
                if length<1.e-6:
                    continue
                normal=np.array((e[1],0.,e[0]))/length
                _faces(model["farbe"],[a,b,b-[0,0,.12],a-[0,0,.12]],[(0,1,2),(0,2,3)],normal,(99,63,46))
        if not supports:
            continue
        # DB confirms 19 supports locations in total, 13 single and 6 double.
        # Exact layout unavailable: evenly spaced rows, representative six doubled.
        low=min(r[:,2].min() for _,rs in building.surfaces for r in rs)-origin["height_m"]
        roof=local[0]
        x0,x1=roof[:,0].min(),roof[:,0].max()
        for i,x in enumerate(np.linspace(x0+4,x1-4,19)):
            hits=_crossings(roof,x)
            if len(hits)!=2:
                continue
            center=np.array([x,(hits[0]+hits[1])/2])
            for dx in ((-.35,.35) if i in (2,5,8,11,14,17) else (0.,)):
                _post(model["farbe"],center+[dx,0],low,roof[:,2].mean()-.12)
