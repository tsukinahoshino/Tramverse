# -*- coding: utf-8 -*-
"""
Tramverse-Fuhrpark: baut 14 Straßenbahnen nacheinander auf und exportiert jede als
<Name>.fbx, <Name>.glb und <Name>_config.txt. Für Blender 4.x.

Ausführen:  Blender > Scripting > Text öffnen > Run Script (Alt+P)
            oder:  blender --background --python build_tramverse_fleet.py

ACHTUNG: Löscht vor jedem Fahrzeug alle Objekte der aktuellen Szene.

Koordinaten (1 Einheit = 1 m)
    Front zeigt nach -Y, Z = 0 ist die Schienenoberkante, Y = 0 die Fahrzeugmitte.
    In Fahrtrichtung rechts ist -X (Seite 'R'), links +X (Seite 'L').
    s = Abstand von der Fahrzeugspitze, u = Abstand vom Kopf des Wagenteils.

Hierarchie
    <Name>_Root
        Wagon_XX              Origin im Gelenkpunkt (Wagon_01: hinteres, sonst vorderes Gelenk)
            Door_XX           ein Objekt je Türblatt, Origin unten an der äußeren Führungskante
            Coupler_XX        Origin am Drehbolzen
            Light_*           leuchtende Linsen, einzeln schaltbar
            Cockpit_Interior  Origin unter dem Fahrersitz
            Pantograph_Base > Pantograph_LowerArm > Pantograph_UpperArm > Pantograph_Head
        Bellows_XX            Origin im Gelenkpunkt
        Bogie_XX > Wheel_XX   Origin in der Fahrwerksmitte bzw. auf der Radachse
    Ein zweiter Stromabnehmer oder Fahrerstand trägt die Endung _02.
"""

import math
import os

import bmesh
import bpy
from bpy_extras.io_utils import axis_conversion
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

SCHRIFTEN = os.path.join(os.path.dirname(os.path.abspath(__file__)), "schrift")
EXPORT_ORDNER = os.environ.get("TRAMVERSE_EXPORT", "C:/Temp/Tramverse_Export/")
FAHRDRAHT_Z = 5.50             # Oberkante der Schleifleisten bei gehobenem Bügel
BALG = 0.62                    # Länge der Faltenbälge zwischen zwei Wagenkästen
GLATT_BIS = math.radians(28)   # Kanten mit größerem Winkel bleiben scharf

# =============================================================================
# 1. MATERIALIEN
# =============================================================================
# Schlüssel: (Blender-Name, lineare Farbe, Rauheit, Metallisch, Klarlack, Emission, Alpha)
MATERIALIEN = {
    'beige': ("Lack_Elfenbein", (0.83, 0.70, 0.38), 0.30, 0.0, 0.6, 0.0, 1.0),
    'weiss': ("Lack_Reinweiss", (0.86, 0.87, 0.87), 0.30, 0.0, 0.6, 0.0, 1.0),
    'verkehrsgruen': ("Lack_Verkehrsgruen", (0.09, 0.38, 0.045), 0.30, 0.0, 0.6, 0.0, 1.0),
    'vipgruen': ("Lack_Potsdam_Gruen", (0.0, 0.20, 0.15), 0.30, 0.0, 0.6, 0.0, 1.0),
    'hellgruen': ("Lack_Potsdam_Hellgruen", (0.22, 0.52, 0.05), 0.30, 0.0, 0.6, 0.0, 1.0),
    'rot': ("Lack_Rot", (0.60, 0.010, 0.012), 0.30, 0.0, 0.6, 0.0, 1.0),
    'karminrot': ("Lack_Karminrot", (0.42, 0.006, 0.016), 0.30, 0.0, 0.6, 0.0, 1.0),
    'orange': ("Lack_Orange", (0.78, 0.17, 0.008), 0.34, 0.0, 0.5, 0.0, 1.0),
    'hellgrau': ("Lack_Hellgrau", (0.45, 0.47, 0.48), 0.32, 0.0, 0.5, 0.0, 1.0),
    'dunkelgrau': ("Lack_Dunkelgrau", (0.055, 0.060, 0.066), 0.35, 0.0, 0.5, 0.0, 1.0),
    'schwarz': ("Lack_Schwarz", (0.008, 0.008, 0.009), 0.30, 0.0, 0.6, 0.0, 1.0),
    'glas': ("Glas_Getoent", (0.018, 0.028, 0.032), 0.05, 0.0, 1.0, 0.0, 0.62),
    'gummi': ("Gummi_Schwarz", (0.012, 0.012, 0.012), 0.80, 0.0, 0.0, 0.0, 1.0),
    'wischerarm': ("Metall_Wischerarm", (0.023, 0.026, 0.028), 0.65, 0.0, 0.0, 0.0, 1.0),
    'wischerblatt': ("Gummi_Wischerblatt", (0.012, 0.012, 0.012), 0.80, 0.0, 0.0, 0.0, 1.0),
    'metall': ("Metall_Grau", (0.32, 0.33, 0.34), 0.40, 0.8, 0.0, 0.0, 1.0),
    'dach': ("Dach_Grau", (0.21, 0.22, 0.23), 0.55, 0.0, 0.0, 0.0, 1.0),
    'fahrwerk': ("Fahrwerk_Dunkel", (0.035, 0.032, 0.029), 0.60, 0.4, 0.0, 0.0, 1.0),
    'innen': ("Innenraum_Boden", (0.10, 0.10, 0.11), 0.85, 0.0, 0.0, 0.0, 1.0),
    'polster': ("Innenraum_Sitz", (0.035, 0.075, 0.16), 0.90, 0.0, 0.0, 0.0, 1.0),
    'linse': ("Lampenglas_Aus", (0.30, 0.31, 0.32), 0.10, 0.0, 1.0, 0.0, 1.0),
    'licht_weiss': ("Licht_Weiss", (1.0, 0.86, 0.66), 0.20, 0.0, 0.0, 3.0, 1.0),
    'licht_rot': ("Licht_Rot", (0.80, 0.010, 0.006), 0.20, 0.0, 0.0, 3.0, 1.0),
    'licht_orange': ("Licht_Orange", (1.0, 0.20, 0.005), 0.20, 0.0, 0.0, 1.8, 1.0),
    'licht_innen': ("Licht_Innen", (1.0, 0.96, 0.88), 0.40, 0.0, 0.0, 1.5, 1.0),
    'licht_warm': ("Licht_Innen_Warm", (1.0, 0.62, 0.22), 0.40, 0.0, 0.0, 1.5, 1.0),
    'mint': ("Lack_Frankfurt_Mint", (0.39, 0.67, 0.48), 0.30, 0.0, 0.6, 0.0, 1.0),
    'gruen46mitte': ("Lack_Frankfurt_Uebergang", (0.14, 0.49, 0.20), 0.30, 0.0, 0.6, 0.0, 1.0),
    'gruen46': ("Lack_Frankfurt_Gruen", (0.022, 0.33, 0.055), 0.30, 0.0, 0.6, 0.0, 1.0),
    'creme001': ("Lack_Creme_001", (0.74, 0.64, 0.34), 0.35, 0.0, 0.6, 0.0, 1.0),
    'rot001': ("Lack_Rot_001", (0.42, 0.008, 0.010), 0.35, 0.0, 0.6, 0.0, 1.0),
    'gold001': ("Lack_Gold_001", (0.55, 0.34, 0.05), 0.35, 0.3, 0.4, 0.0, 1.0),
    'buegelrot': ("Metall_Buegel_Rot", (0.12, 0.006, 0.008), 0.50, 0.4, 0.0, 0.0, 1.0),
    'led': ("LED_Bernstein", (1.0, 0.30, 0.01), 0.40, 0.0, 0.0, 1.8, 1.0),
    'led_gruen': ("LED_Gruen", (0.35, 1.0, 0.06), 0.40, 0.0, 0.0, 1.8, 1.0),
    'led_weiss': ("LED_Weiss", (0.95, 0.98, 1.0), 0.40, 0.0, 0.0, 1.8, 1.0),
}


# Innenraumfarben je Stadt, nach Fotos angenähert (linearer Farbraum).
# Brandenburg: Der 48T hat das neue Konzept, Düwag und Tatra behalten ihr altes Original (eigene Einträge).
# Die Tatra weichen von Wagen zu Wagen ab; Vorbild sind Aufnahmen der Tw 172 und 181.
_STAEDTE = {  # Kürzel: (Ort, Bezug, Muster, Stange, Boden, Entwerter)
    'BRB': ('Brandenburg', (0.17, 0.36, 0.07), (0.55, 0.66, 0.36), (0.42, 0.43, 0.44), (0.40, 0.31, 0.16), 'rot001'),
    'FFO': ('Frankfurt', (0.10, 0.13, 0.12), (0.12, 0.42, 0.04), (0.42, 0.43, 0.44), (0.045, 0.045, 0.048), None),
    'CB': ('Cottbus', (0.34, 0.006, 0.012), (0.62, 0.20, 0.20), (0.42, 0.43, 0.44), (0.12, 0.12, 0.125), None),
    'Potsdam': ('Potsdam', (0.012, 0.055, 0.060), (0.42, 0.16, 0.24), (0.80, 0.52, 0.01), (0.055, 0.055, 0.060), 'gold001'),
    'Erfurt': ('Erfurt', (0.008, 0.016, 0.11), (0.30, 0.05, 0.09), (0.42, 0.43, 0.44), (0.14, 0.14, 0.145), 'orange_innen'),
    'BRB_DUEWAG_MGT6D': ('Duewag', (0.30, 0.018, 0.012), (0.55, 0.16, 0.08), (0.45, 0.010, 0.008), (0.065, 0.066, 0.070), 'rot001'),
    'Potsdam_Stadler_Tramlink': ('PotsdamTramlink', (0.006, 0.022, 0.026), (0.015, 0.095, 0.065), (0.80, 0.52, 0.01), (0.30, 0.27, 0.20), 'gold001'),
    'BRB_Tatra_KTNF6': ('Tatra', (0.020, 0.22, 0.24), (0.35, 0.55, 0.55), (0.45, 0.010, 0.008), (0.025, 0.045, 0.085), 'orange_innen'),
}
# Fahrkartenautomaten: Fahrzeug: [(Wagenteil, u, Seite, Farbe)]. Seite +1 = rechts (Türseite).
# Belegt ist nur, dass es sie gibt: MGT6D und KTNF6 nach Fotos, Variobahn "an den Mitteltüren" (signalarchiv),
# Tramlink laut Stadt Potsdam, Brandenburg/Cottbus/Frankfurt laut VBB-Tarif mobile Automaten im Fahrzeug.
# Die genauen Lagen sind angenähert. Erfurt hat laut EVAG Automaten nur an den Haltestellen.
AUTOMATEN = {
    'BRB_DUEWAG_MGT6D': [(0, 11.30, -1, 'rot001')],
    'BRB_Tatra_KTNF6': [(0, 3.75, 1, 'orange_innen')],
    'BRB_Skoda_48T': [(0, 8.68, 1, 'rot001')],
    'FFO_Skoda_46T': [(0, 8.68, 1, 'rot001')],
    'CB_Skoda_47T': [(0, 8.68, 1, 'rot001')],
    'Potsdam_Stadler_Variobahn': [(1, 2.75, 1, 'gold001'), (3, 2.75, 1, 'gold001')],
    'Potsdam_Stadler_Tramlink': [(3, 3.05, -1, 'gold001')],
    'Potsdam_Combino_5Teilig': [(2, 2.06, -1, 'gold001')],
    'Potsdam_Combino_XL': [(2, 2.06, -1, 'gold001')],
}
INNENRAUM = {}
for _k, (_ort, _bezug, _muster, _stange, _boden, _entwerter) in _STAEDTE.items():
    INNENRAUM[_k] = dict(ort=_ort.lower(), entwerter=_entwerter)
    for _teil, _farbe, _rau in (('bezug', _bezug, 0.9), ('muster', _muster, 0.9),
                                ('stange', _stange, 0.4), ('boden', _boden, 0.8)):
        MATERIALIEN[f'{_teil}_{_ort.lower()}'] = (f'Innenraum_{_teil.title()}_{_ort}', _farbe, _rau,
                                                  0.0, 0.0, 0.0, 1.0)
# Lautsprecher: Lage an der Decke über jeder Tür ist eine Annahme (assumed), auf Fotos nicht erkennbar.
# Trennwände: kleine weiße Wände beiderseits der Doppeltüren; Vorbild ist eine Aufnahme eines MGT6D aus Halle.
# Rollstuhlrampe: in Brandenburg silbern und von Hand anzulegen (Angabe der Projektleitung). Der Ablageplatz
# an der Wand hinter der ersten Doppeltür ist angenommen.
# Türschrägen: in Brandenburg steigt der Boden an jeder Tür leicht nach innen an (Angabe der Projektleitung);
# 5 cm auf 40 cm sind angenommen. KTNF6 nur am Niederflurteil.
TUERSCHRAEGE = {'BRB_DUEWAG_MGT6D': None, 'BRB_Skoda_48T': None, 'BRB_Tatra_KTNF6': (1,)}   # None = alle Wagenteile
TRENNWAENDE = ('BRB_DUEWAG_MGT6D',)
RAMPE = {'BRB_DUEWAG_MGT6D': [(0, 7.65, 1), (2, 7.65, -1)]}   # (Wagenteil, u des Ablageplatzes, Seite)
MATERIALIEN['trennwand'] = ('Innenraum_Trennwand', (0.62, 0.63, 0.64), 0.5, 0.0, 0.0, 0.0, 1.0)
MATERIALIEN['warnkante'] = ('Innenraum_Warnkante', (0.80, 0.52, 0.01), 0.5, 0.0, 0.0, 0.0, 1.0)
# MGT6D: silberne Stangen, gerahmte rote Kästen, rote Anzeige nach einem Foto der Projektleitung aus Brandenburg.
# Abweichende Bauteile je Fahrzeug, nach Fotos: Tramlink Potsdam (Tagesspiegel 2025), MGT6D Brandenburg Tw 104 (transphoto).
DETAILS = {
    'Potsdam_Stadler_Tramlink': dict(mast='silbergelb', sockel='kasten', licht='voute', streifen='senkrecht', griff='keine'),
    'BRB_DUEWAG_MGT6D': dict(griff='schlaufe_chrom', haengegriffe=False, mast='gebogen', sitzform='einzeln',
                            streifen='karo', anzeige=True, rohr='metall', anzeigefarbe='rot001',
                            kastenrahmen=True, deckenkanal=True, wandhoehe=1.10),
    'BRB_Tatra_KTNF6': dict(griff='buegel_schwarz', haengegriffe=False),
}
# Erfurt nach Innenaufnahmen (Combino 624, 636; Tramlink zur Vorstellung): blauer Bezug auf hellen Sitzkästen.
for _n in ('Erfurt_Combino_Classic_3Teilig', 'Erfurt_Combino_Classic_5Teilig', 'Erfurt_Combino_Advanced_5Teilig',
           'Erfurt_Combino_Classic_Doppeltraktion', 'Erfurt_Combino_Advanced_3Teilig', 'Erfurt_Combino_Basic_5Teilig'):
    DETAILS[_n] = dict(sockel='kasten', griff='buegel_schwarz')
DETAILS['Erfurt_Stadler_Tramlink'] = dict(sockel='kasten')
DETAILS['Erfurt_Combino_Advanced_Doppeltraktion'] = DETAILS['Erfurt_Combino_Advanced_3Teilig']
MATERIALIEN['schale'] = ('Innenraum_Schale', (0.30, 0.31, 0.32), 0.6, 0.0, 0.0, 0.0, 1.0)
MATERIALIEN['schlaufe'] = ('Innenraum_Schlaufe', (0.55, 0.55, 0.52), 0.6, 0.0, 0.0, 0.0, 1.0)
MATERIALIEN['orange_innen'] = ('Innenraum_Entwerter', (0.80, 0.20, 0.005), 0.5, 0.0, 0.0, 0.0, 1.0)
# 46T und 48T sind 2,30 m breit: Doppelsitze nur auf einer Seite (Wikipedia, ForCity Plus FCB).
INNENRAUM_EINZELSITZ = ('BRB_Skoda_48T', 'FFO_Skoda_46T')

def material(schluessel):
    """Principled-BSDF-Material holen oder anlegen."""
    name, farbe, rauheit, metall, lack, emission, alpha = MATERIALIEN[schluessel]
    mat = bpy.data.materials.get(name)
    if mat:
        return mat
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == 'BSDF_PRINCIPLED')
    werte = {'Base Color': (*farbe, 1.0), 'Roughness': rauheit, 'Metallic': metall,
             'Coat Weight': lack, 'Coat Roughness': 0.08, 'Alpha': alpha,
             'Emission Color': (*farbe, 1.0), 'Emission Strength': emission}
    for eingang, wert in werte.items():
        bsdf.inputs[eingang].default_value = wert
    if alpha < 1.0:
        if hasattr(mat, 'surface_render_method'):      # ab Blender 4.2
            mat.surface_render_method = 'BLENDED'
        else:
            mat.blend_method = 'BLEND'
    mat.diffuse_color = (*farbe, alpha)
    mat.roughness, mat.metallic = rauheit, metall
    return mat


# =============================================================================
# 2. MESH-WERKZEUGE
# =============================================================================
def rechteck(breite, hoehe, radius, n=3):
    """Abgerundetes Rechteck um (0, 0) als [(x, y), ...] gegen den Uhrzeigersinn."""
    r = max(1e-4, min(radius, breite / 2 - 1e-4, hoehe / 2 - 1e-4))
    return [(sx * (breite / 2 - r) + r * math.cos(math.radians(w0 + 90 * i / n)),
             sy * (hoehe / 2 - r) + r * math.sin(math.radians(w0 + 90 * i / n)))
            for sx, sy, w0 in ((1, 1, 0), (-1, 1, 90), (-1, -1, 180), (1, -1, 270))
            for i in range(n + 1)]


class Netz:
    """Sammelt Geometrie in Fahrzeugkoordinaten und erzeugt daraus ein Objekt."""

    def __init__(self):
        self.bm = bmesh.new()
        self.mats = []

    def mi(self, schluessel):
        if schluessel not in self.mats:
            self.mats.append(schluessel)
        return self.mats.index(schluessel)

    def loft(self, ringe, mat, deckel=True, zyklisch=False):
        """Verbindet Punktringe gleicher Länge (ein Ring darf ein Einzelpunkt sein)."""
        vr = [[self.bm.verts.new(p) for p in ring] for ring in ringe]
        n, flaechen = max(len(r) for r in vr), []
        for a, b in zip(vr, vr[1:] + (vr[:1] if zyklisch else [])):
            for i in range(n):
                j = (i + 1) % n
                flaechen.append(self.bm.faces.new(dict.fromkeys(
                    (a[i % len(a)], a[j % len(a)], b[j % len(b)], b[i % len(b)]))))
        if deckel and not zyklisch:
            flaechen += [self.bm.faces.new(r) for r in (vr[0], vr[-1]) if len(r) > 2]
        for f in flaechen:
            f.material_index = self.mi(mat)
        bmesh.ops.recalc_face_normals(self.bm, faces=flaechen)
        return flaechen

    def quader(self, mitte, groesse, mat):
        x, y, z = (g / 2 for g in groesse)
        m = Vector(mitte)
        return self.loft([[m + Vector((px, py, pz)) for px, py in
                           ((-x, -y), (x, -y), (x, y), (-x, y))] for pz in (-z, z)], mat)

    def prisma(self, poly, a, b, achse, mat):
        """Zieht ein Vieleck entlang 'x' (y, z), 'y' (x, z) oder 'z' (x, y) von a nach b."""
        lage = {'x': lambda p, w: (w, p[0], p[1]), 'y': lambda p, w: (p[0], w, p[1]),
                'z': lambda p, w: (p[0], p[1], w)}[achse]
        return self.loft([[Vector(lage(p, w)) for p in poly] for w in (a, b)], mat)

    def drehen(self, profil, mat, ort, achse, segmente=16):
        """Rotationskörper aus [(radius, höhe), ...] um die Achse durch ort."""
        m = Matrix.Translation(ort) @ Vector(achse).to_track_quat('Z', 'Y').to_matrix().to_4x4()
        kreis = [2 * math.pi * i / segmente for i in range(segmente)]
        return self.loft([[m @ Vector((r * math.cos(w), r * math.sin(w), h))
                           for w in (kreis if r > 1e-6 else (0.0,))] for r, h in profil],
                         mat, deckel=False)

    def stab(self, p1, p2, radius, mat, radius2=None, segmente=8):
        """Zylinder oder Kegelstumpf zwischen zwei Punkten."""
        p1, p2 = Vector(p1), Vector(p2)
        l = (p2 - p1).length
        return self.drehen([(0, 0), (radius, 0), (radius2 or radius, l), (0, l)],
                           mat, p1, p2 - p1, segmente)

    def rohr(self, punkte, radius, mat, segmente=8):
        """Gebogenes Rohr entlang eines Linienzugs ohne Verdrehung."""
        punkte, ringe, u = [Vector(p) for p in punkte], [], None
        for i, p in enumerate(punkte):
            t = (punkte[min(i + 1, len(punkte) - 1)] - punkte[max(i - 1, 0)]).normalized()
            u = (u - t * u.dot(t)).normalized() if u else t.orthogonal().normalized()
            v = t.cross(u)
            ringe.append([p + (u * math.cos(w) + v * math.sin(w)) * radius for w in
                          (2 * math.pi * k / segmente for k in range(segmente))])
        return self.loft(ringe, mat)

    def fenster(self, flaechen, rand=0.03, radius=0.07, tiefe=0.012, rahmen=None, mat='glas'):
        """
        Setzt in ein ebenes Feld ein abgerundetes Fenster mit Gummidichtung.
        rahmen: optionales Material des Blechrands um die Dichtung.
        """
        bm = self.bm
        f = bmesh.utils.face_join(flaechen) if len(flaechen) > 1 else flaechen[0]
        blech = f.material_index if rahmen is None else self.mi(rahmen)
        aussen = [l.vert for l in f.loops]
        ecken = [i for i, l in enumerate(f.loops) if l.calc_angle() < math.radians(150)]
        aussen = aussen[ecken[0]:] + aussen[:ecken[0]]
        ecken = [i - ecken[0] for i in ecken] + [len(aussen)]
        bm.faces.remove(f)
        # Abgerundeter Innenring, je Ecke vier Punkte
        n, innen = 3, []
        for i in range(4):
            p = aussen[ecken[i]].co
            vor = (aussen[ecken[i - 1] if i else ecken[3]].co - p).normalized()
            nach = (aussen[ecken[i + 1] % len(aussen)].co - p).normalized()
            for k in range(n + 1):
                w = math.pi / 2 * k / n
                innen.append(bm.verts.new(p + (vor + nach) * (rand + radius) - radius
                                          * (nach * math.cos(w) + vor * math.sin(w))))
        for i in range(4):                             # vier Blechstreifen um das Fenster
            streifen = [aussen[k % len(aussen)] for k in range(ecken[i], ecken[i + 1] + 1)]
            bis, von = (i + 1) * (n + 1) + 1, i * (n + 1) + 1
            streifen += [innen[k % len(innen)] for k in range(bis, von - 1, -1)]
            bm.faces.new(streifen).material_index = blech
        f = bm.faces.new(innen)
        bm.normal_update()
        for dicke, versatz in ((0.018, 0.005), (0.005, -tiefe - 0.005)):
            for r in bmesh.ops.inset_region(bm, faces=[f], thickness=dicke, depth=versatz,
                                            use_boundary=True, use_even_offset=True)['faces']:
                r.material_index = self.mi('gummi')
        f.material_index = self.mi(mat)

    def einlassen(self, flaechen, mat, rand=0.03, tiefe=0.012, rahmen='schwarz'):
        """Wie fenster(), aber für gewölbte Felder aus mehreren Flächen."""
        for dicke, versatz in ((rand, 0.0), (0.004, -tiefe)):
            for r in bmesh.ops.inset_region(self.bm, faces=flaechen, thickness=dicke,
                                            depth=versatz, use_boundary=True,
                                            use_even_offset=True)['faces']:
                r.material_index = self.mi(rahmen)
        for f in flaechen:
            f.material_index = self.mi(mat)

    def farbschnitt(self, punkt, normale, von, nach, bereich=lambda p: True):
        """Färbt Lackflächen auf der Seite um, in die die Normale der Ebene zeigt."""
        punkt, normale = Vector(punkt), Vector(normale).normalized()
        alt = self.mi(von)
        treffer = [f for f in self.bm.faces
                   if f.material_index == alt and bereich(f.calc_center_median())]
        geom = dict.fromkeys((*treffer, *(e for f in treffer for e in f.edges),   # feste Reihenfolge
                              *(v for f in treffer for v in f.verts)))
        neu = bmesh.ops.bisect_plane(self.bm, geom=list(geom), dist=1e-4,
                                     plane_co=punkt, plane_no=normale)['geom']
        for f in (*(g for g in neu if isinstance(g, bmesh.types.BMFace)),
                  *(f for f in treffer if f.is_valid)):
            if f.material_index == alt and \
                    max(((v.co - punkt).dot(normale) for v in f.verts), key=abs) > 0:
                f.material_index = self.mi(nach)

    def mesh(self, name, ursprung=(0, 0, 0), gewichtet=False):
        """Fertiges Mesh relativ zum Ursprung, mit Schattierung und UV-Karte."""
        bm = self.bm
        bmesh.ops.translate(bm, verts=bm.verts, vec=-Vector(ursprung))
        bmesh.ops.dissolve_degenerate(bm, dist=2e-5, edges=bm.edges)
        for f in [f for f in bm.faces if f.calc_area() < 1e-8]:   # Splitter der Schriftzerlegung
            bm.faces.remove(f)
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context='VERTS')
        bm.normal_update()
        for f in bm.faces:
            f.smooth = True
        for e in bm.edges:
            e.smooth = len(e.link_faces) == 2 and e.calc_face_angle(0.0) <= GLATT_BIS
        uv = bm.loops.layers.uv.new("UVMap")          # Würfelprojektion, 1 Einheit = 1 m
        for f in bm.faces:
            n = [abs(k) for k in f.normal]
            a, b = ((1, 2), (0, 2), (0, 1))[n.index(max(n))]
            for l in f.loops:
                l[uv].uv = (l.vert.co[a], l.vert.co[b])
        mesh = bpy.data.meshes.new(name)
        bm.to_mesh(mesh)
        bm.free()
        for schluessel in self.mats:
            mesh.materials.append(material(schluessel))
        if hasattr(mesh, 'use_auto_smooth'):           # nur Blender 4.0
            mesh.use_auto_smooth = True
            mesh.auto_smooth_angle = math.pi
        return flaechennormalen(mesh) if gewichtet else mesh


def flaechennormalen(mesh):
    """Backt flächengewichtete Normalen ein, damit große Bleche eben schattiert werden."""
    name = mesh.name
    hilfs = bpy.data.objects.new(name + "_tmp", mesh)
    bpy.context.scene.collection.objects.link(hilfs)
    mod = hilfs.modifiers.new("Normalen", 'WEIGHTED_NORMAL')
    mod.keep_sharp = True
    dg = bpy.context.evaluated_depsgraph_get()
    dg.update()
    neu = bpy.data.meshes.new_from_object(hilfs.evaluated_get(dg), depsgraph=dg)
    bpy.data.objects.remove(hilfs)
    bpy.data.meshes.remove(mesh)
    neu.name = name
    return neu


# =============================================================================
# 3. FAHRZEUG: Objektverwaltung und Protokoll für die Konfigurationsdatei
# =============================================================================
class Fahrzeug:
    """Hält Objekte, ihre Ursprünge in Fahrzeugkoordinaten und die Exportdaten."""

    def __init__(self, name, daten):
        self.name, self.d = name, daten
        self.laenge = daten['laenge']
        self.orte, self.objekte, self.zaehler = {}, {}, {}
        self.protokoll = []                            # [(Abschnitt, {Feld: Wert}), ...]
        self.vorlagen = {}                             # geteilte Meshes (Räder, Fahrwerke)
        self.sammlung = bpy.data.collections.new(name)
        bpy.context.scene.collection.children.link(self.sammlung)
        self.wurzel = self.objekt(name + "_Root", None, (0, 0, 0), None)

    def y(self, s):
        """Y-Koordinate zum Abstand s von der Fahrzeugspitze."""
        return s - self.laenge / 2

    def nummer(self, art):
        self.zaehler[art] = self.zaehler.get(art, 0) + 1
        return f"{art}_{self.zaehler[art]:02d}"

    def einmalig(self, name):
        """Erstes Vorkommen ohne Endung, weitere mit _02, _03, ..."""
        self.zaehler[name] = n = self.zaehler.get(name, 0) + 1
        return name if n == 1 else f"{name}_{n:02d}"

    def objekt(self, name, mesh, ursprung, eltern):
        obj = bpy.data.objects.new(name, mesh)
        ort = Vector(ursprung)
        obj.location = ort - (self.orte[eltern.name] if eltern else Vector())
        obj.parent = eltern
        self.sammlung.objects.link(obj)
        self.orte[name], self.objekte[name] = ort, obj
        return obj

    def aus_netz(self, name, netz, ursprung, eltern, gewichtet=False):
        return self.objekt(name, netz.mesh(name, ursprung, gewichtet), ursprung, eltern)

    def notiere(self, abschnitt, **felder):
        self.protokoll.append((abschnitt, felder))


# =============================================================================
# 4. WAGENKASTEN
# =============================================================================
class Kopf:
    """
    Form eines Wagenkopfs.

    tiefe     Länge des verjüngten Bereichs
    p, q      Exponenten der Superellipse im Grundriss (groß = kantig)
    profil    [(z, Rücksprung), ...] der Mittellinie von unten nach oben
    scheibe   (z unten, z oben) der Frontscheibe
    dach      zusätzlicher Rücksprung in der Dachrundung
    ecken     statt p und q: feste Grundrisspunkte [(Breitenanteil, Tiefenanteil), ...] einer kantigen Front aus ebenen Flächen
    bogen     dasselbe für eine gewölbte Front
    s_front   Breitenanteil, bis zu dem Frontscheibe und Maske reichen
    lichtband (x innen, x außen, z unten, z oben): schwarzes Band beiderseits, in dem die Lampen sitzen
    """

    def __init__(self, tiefe, profil, scheibe, p=3.0, q=2.2, dach=0.6, ecken=None, bogen=None,
                 s_front=0.74, lampen=(), anzeige=None, wischer=1, lichtband=None):
        self.tiefe, self.profil, self.scheibe, self.dach = tiefe, profil, scheibe, dach
        self.s_front, self.lampen, self.anzeige = s_front, lampen, anzeige
        self.wischer, self.eben, self.lichtband = wischer, ecken is not None, lichtband
        if ecken or bogen:
            self.punkte = list(ecken or bogen)
        else:
            self.punkte = [((1 - f ** q) ** (1 / p), f) for f in (0.12, 0.30, 0.48, 0.64, 0.72)]
            spitze = (1 - 0.16 ** p) ** (1 / q)        # innerste Spalte liegt genau vorn
            self.punkte += [(s, (1 - s ** p) ** (1 / q) / spitze)
                            for s in (s_front, 0.62, 0.48, 0.32, 0.16)]

    def ruecksprung(self, z):
        p = self.profil
        if z <= p[0][0]:
            return p[0][1]
        for (z1, r1), (z2, r2) in zip(p, p[1:]):
            if z <= z2:
                return r1 + (r2 - r1) * (z - z1) / (z2 - z1)
        return p[-1][1]


SITZBREITE, EINZELSITZ = 0.84, 0.54
# gang_eben: ebener Gang durch den ganzen Wagen. Combino laut Siemens-Referenzliste und Tramlink laut Stadler (Potsdam) und Kiepe (Erfurt)
# zu 100 % niederflurig, Variobahn laut Quelle im Nachweis. 'mitte': MGT6D und ForCity Plus haben 70 %, dort liegt der Boden nur über den
# angetriebenen Drehgestellen der Endwagen höher. Höhe und Stufen dort sind angenommen.


def innenraum_stil(fz):
    """Eintrag in INNENRAUM oder None: Arbeitswagen und 001 bleiben schlicht."""
    return None if fz.d.get('zierde_001') else INNENRAUM.get(fz.name, INNENRAUM.get(fz.name.split('_')[0]))


class Kasten(Netz):
    """
    Wagenkasten auf einem Raster aus Zeilen (Höhen) und Spalten (Längspositionen).
    u läuft vom Kopf (bei Mittelteilen vom vorderen Gelenk) zum anderen Gelenk.
    """

    def __init__(self, fz, w):
        super().__init__()
        self.fz, self.w, self.kopf, self.h = fz, w, w['kopf'], w['hoehen']
        self.richtung = 1 if w['art'] != 'heck' else -1          # Vorzeichen von dy/du
        self.y0 = fz.y(w['s0'] if self.richtung > 0 else w['s0'] + w['laenge'])
        h, kopf = self.h, self.kopf
        self.halb = fz.d['breite'] / 2
        self.gang_eben = fz.d.get('gang_eben') in (True, w['art'])
        self.spalt = 0.0 if fz.d.get('einteilig') else BALG / 2   # Einteilige Kästen haben kein Gelenk

        zonen = [z for b, z1, z2, _ in fz.d['farben'] for z in (z1, z2)]
        hoehen = {h['unten'], h['schwelle'], h['fenster_u'], h['fenster_o'], h['traufe'], *zonen}
        if 'rahmen' in h:
            hoehen |= {h['rahmen'], h['kopf_unten']}
        if kopf:
            hoehen |= {*kopf.scheibe, *(z for z, _ in kopf.profil)}
        gerade = sorted(z for z in hoehen if h['unten'] <= z <= h['traufe'])
        self.zeilen = [(z, self.breite(z), 0.0) for z in gerade]
        for grad in (25, 50, 72, 90):                             # Dachrundung
            c = 1 - math.cos(math.radians(grad))
            self.zeilen.append((h['traufe'] + (h['dach'] - h['traufe'])
                                * math.sin(math.radians(grad)),
                                self.breite(h['traufe']) - h['einzug'] * c, c))

        self.u_a = 0.0 if kopf else self.spalt
        self.u_b = w['laenge'] - self.spalt
        anfang = kopf.tiefe if kopf else self.u_a
        self.tueren = w['tueren']
        self.stationen = self._stationen(anfang)
        us = {anfang, self.u_b, *(u for f in self.stationen for u in f[:2])}
        radkasten = fz.d['radkasten'] / 2
        self.kaesten = w.get('kaesten') or [(u - radkasten, u + radkasten) for u, _ in w['fahrwerke']]
        us |= {u for k in self.kaesten for u in k}
        us = sorted(round(u, 4) for u in us)
        us = [u for i, u in enumerate(us) if i == 0 or u - us[i - 1] > 5e-4]
        self.spalten = [(u, None, None) for u in reversed(us)]
        self.n_gerade = len(self.spalten)
        if kopf:
            self.spalten += [(None, s, f) for s, f in kopf.punkte]
        self._netz()

    def breite(self, z):
        """Halbe Breite: ebene Seitenwand mit leichter Neigung nach innen."""
        h = self.h
        return self.halb - 0.030 * (z - h['unten']) / (h['traufe'] - h['unten'])

    def y(self, u):
        return self.y0 + self.richtung * u

    def _stationen(self, anfang):
        """Teilt die Seitenwand in Türen und Fenster auf: [(u1, u2, Tür oder None), ...]."""
        felder = [(u - b / 2, u + b / 2, (u, b, n)) for u, b, n in self.tueren]
        if self.w['fenster'] is not None:              # vermessene Fensterbänder: Pfostenlagen
            felder += [(a, b, None) for band in self.w['fenster'] for a, b in zip(band, band[1:])]
            return sorted(felder, key=lambda f: f[0])
        grenzen = [anfang + 0.06] + [w for f in sorted(felder) for w in f[:2]] + [self.u_b - 0.12]
        for a, b in zip(grenzen[::2], grenzen[1::2]):
            a, b = a + 0.07, b - 0.07
            if b - a < 0.35:
                continue
            n = max(1, round((b - a) / 1.45))
            for i in range(n):
                teil = (b - a + 0.10) / n
                felder.append((a + i * teil, a + (i + 1) * teil - 0.10, None))
        return sorted(felder, key=lambda f: f[0])

    # --- Raster ---------------------------------------------------------------
    def _punkt(self, seite, spalte, zeile):
        u, s, f = spalte
        z, hb, rund = zeile
        if u is None:
            sprung = self.kopf.ruecksprung(z) + self.kopf.dach * rund
            u = self.kopf.tiefe - (self.kopf.tiefe - sprung) * f
            hb *= s
        return Vector((-hb if seite == 'R' else hb, self.y(u), z))

    def farbe(self, teil, z, c=None):
        """Letzte passende Farbzone aus den Fahrzeugdaten. c: Spalte, der Streifen neben der Frontscheibe heißt auch „pfosten“."""
        art = self.w['art']
        pfosten = ('pfosten',) if c is not None and teil == 'kopf' and abs(self.spalten[c + 1][1] - self.kopf.s_front) < 1e-6 else ()
        passend = [mat for bereich, z1, z2, mat in self.fz.d['farben'] if z1 <= z <= z2
                   and bereich in ('alles', teil, art, f"{art}-{teil}", *pfosten)]
        return passend[-1]

    def _netz(self):
        bm, ns, nz = self.bm, len(self.spalten), len(self.zeilen)
        self.v, self.f = {}, {}

        def ecke(*k):
            if k not in self.v:
                self.v[k] = bm.verts.new(self._punkt(k[0], self.spalten[k[1]], self.zeilen[k[2]]))
            return self.v[k]

        def neu(key, ecken, mat):
            self.f[key] = f = bm.faces.new([ecke(*e) for e in ecken])
            f.material_index = self.mi(mat)

        hochflur = 'rahmen' in self.h
        unten, offen = [], []
        for c in range(ns - 1):
            z, frei = self.h['unten'], False
            if c >= self.n_gerade - 1:
                z = self.h.get('kopf_unten', z)
            else:
                m = (self.spalten[c][0] + self.spalten[c + 1][0]) / 2
                if any(a < m < b for a, b in self.kaesten):
                    z, frei = self.h.get('rahmen', z), not hochflur
            unten.append(self.zeile(z))
            offen.append(frei)
        for c in range(ns - 1):
            if c < self.n_gerade - 1:
                teil = 'seite'
            else:
                teil = 'stirn' if self.spalten[c][1] and \
                    self.spalten[c][1] <= self.kopf.s_front + 1e-6 else 'kopf'
            for r in range(unten[c], nz - 1):
                zm = (self.zeilen[r][0] + self.zeilen[r + 1][0]) / 2
                for s in 'RL':
                    neu((s, c, r), [(s, c, r), (s, c + 1, r), (s, c + 1, r + 1), (s, c, r + 1)],
                        self.farbe(teil, zm, c))
            for key, r, mat in (('boden', unten[c], 'fahrwerk'), ('dach', nz - 1, 'dach')):
                if key == 'dach' or not offen[c]:
                    neu((key, c), [('R', c, r), ('R', c + 1, r), ('L', c + 1, r), ('L', c, r)],
                        mat)
            if c and unten[c] != unten[c - 1]:
                for r in range(*sorted((unten[c], unten[c - 1]))):
                    neu(('schott', c, r), [('R', c, r), ('R', c, r + 1), ('L', c, r + 1),
                                           ('L', c, r)], 'fahrwerk')
        for art, c, r0 in (('ende', 0, unten[0]), ('stirn', ns - 1, unten[-1])):
            for r in range(r0, nz - 1):
                zm = (self.zeilen[r][0] + self.zeilen[r + 1][0]) / 2
                neu((art, r), [('R', c, r), ('R', c, r + 1), ('L', c, r + 1), ('L', c, r)],
                    self.farbe('stirn', zm) if art == 'stirn' and self.kopf else 'schwarz')
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        if not hochflur:                              # Radkästen über den Losradfahrwerken
            stil = innenraum_stil(self.fz)
            for a, b in self.kaesten:
                x, z1, z2 = self.halb - 0.08, self.h['unten'], self.fz.d['rad'] * 2 + 0.09
                y1, y2 = self.y(a), self.y(b)
                # Durchgehend niederflurig: Der Gang bleibt zwischen den Kästen eben. Sonst ist der Boden hier eine Stufe höher.
                rand = lambda breit: min(self.halb - 0.07 - breit - 0.04, self.fz.d['spur'] / 2 - 0.10)      # die Räder bleiben im Kasten
                einzeln = self.fz.name in INNENRAUM_EINZELSITZ
                for xa, xb in ((-x, -rand(SITZBREITE)), (rand(EINZELSITZ if einzeln else SITZBREITE), x)) if self.gang_eben else ((-x, x),):
                    kasten = self.loft([[Vector((px, py, pz)) for px, py in ((xa, y1), (xb, y1), (xb, y2), (xa, y2))]
                                        for pz in (z1, z2)], 'boden_' + stil['ort'] if stil else 'fahrwerk')
                    bm.faces.remove(min(kasten, key=lambda f: f.calc_center_median().z))
                if stil and not self.gang_eben:           # Zwischenstufe, angenommen, wo neben der Tür Platz ist
                    for ua, ub in ((a - 0.28, a), (b, b + 0.28)):
                        if ua > self.u_a + 0.10 and ub < self.u_b - 0.10 and not any(ua < t[0] + t[1] / 2 and ub > t[0] - t[1] / 2 for t in self.tueren):
                            hoch = (self.h['boden'] + z2) / 2
                            self.quader((0, self.y((ua + ub) / 2), (z1 + hoch) / 2), (2 * x, 0.28, hoch - z1), 'boden_' + stil['ort'])

    def zeile(self, z):
        return next(i for i, zz in enumerate(self.zeilen) if abs(zz[0] - z) < 1e-4)

    def zeilen_von(self, z1, z2):
        return range(self.zeile(z1), self.zeile(z2))

    def klappe(self, z_oben):
        """Löst die Schürze unter der Nase als Bugklappe heraus. Zurück bleiben die Seitenwangen und eine dunkle Nische.
        Liefert die Klappe als eigenes Netz, geschlossen sitzt sie genau wie die Schürze des einzelnen Wagens."""
        n, ns = self.n_gerade, len(self.spalten)
        reihen = self.zeilen_von(self.h['unten'], z_oben)
        felder = [((s, c, r), 'stirn' if self.spalten[c][1] and self.spalten[c][1] <= self.kopf.s_front + 1e-6 else 'kopf')
                  for s in 'RL' for c in range(n, ns - 1) for r in reihen] + [(('stirn', r), 'stirn') for r in reihen]
        teil, weg = Netz(), []
        for key, art in felder:
            f = self.f[key]
            z = f.calc_center_median().z
            neu = teil.bm.faces.new([teil.bm.verts.new(v.co) for v in f.verts])
            neu.material_index = teil.mi(self.farbe(art, z))
            weg.append(f)
        weg += [self.f['boden', c] for c in range(n, ns - 1) if ('boden', c) in self.f]
        bmesh.ops.remove_doubles(teil.bm, verts=teil.bm.verts[:], dist=1e-5)
        rand = lambda z: [self._punkt(s, self.spalten[c], (z, self.breite(z), 0.0)) for s, cs in
                          (('R', range(n, ns)), ('L', range(ns - 1, n - 1, -1))) for c in cs]
        unten, oben = self.h['unten'], z_oben
        bmesh.ops.delete(self.bm, geom=weg, context='FACES')
        flach = min(oben, self.h['boden'] + 0.20)       # unter dem Boden des Fahrerraums, dessen Fußraum vorn erst bei u = 0,48 beginnt
        stufe = self.y(0.46)
        def teil_von(ecken, vorn):                      # Vieleck an der Stufe abschneiden
            innen = lambda p: (p.y - stufe) * self.richtung * (-1 if vorn else 1) >= 0
            out = []
            for a, b in zip(ecken, ecken[1:] + ecken[:1]):
                if innen(a):
                    out.append(a)
                if innen(a) != innen(b):
                    out.append(a.lerp(b, (stufe - a.y) / (b.y - a.y)))
            return out
        senke = lambda p, z: Vector((p.x, p.y, z))
        vorn, hinten = teil_von(rand(oben), True), teil_von(rand(flach), False)
        kante = sorted((p for p in vorn if abs(p.y - stufe) < 1e-4), key=lambda p: p.x)
        x1 = self._punkt('R', self.spalten[n], (unten, self.breite(unten), 0.0))
        x2 = self._punkt('R', self.spalten[n], (flach, self.breite(flach), 0.0))
        for ecken in (vorn, hinten, [kante[0], kante[-1], senke(kante[-1], flach), senke(kante[0], flach)],   # Decke in zwei Höhen mit Stufe
                      [x1, Vector((-x1.x, x1.y, x1.z)), Vector((-x2.x, x2.y, x2.z)), x2]):                    # Rückwand der Nische
            for folge in (ecken, ecken[::-1]):
                self.bm.faces.new([self.bm.verts.new(p) for p in folge]).material_index = self.mi('fahrwerk')
        return teil

    def seitenfeld(self, seite, u1, u2, z1, z2):
        sp = [c for c in range(self.n_gerade - 1) if self.spalten[c][0] <= u2 + 1e-3
              and self.spalten[c + 1][0] >= u1 - 1e-3]
        return [self.f[seite, c, r] for c in sp for r in self.zeilen_von(z1, z2)]

    def kopfseite(self, seite, z1, z2):
        """Seitenscheibe des Fahrerraums im verjüngten Bereich."""
        n = self.n_gerade
        sp = [n - 1] if self.kopf.eben else [n, n + 1, n + 2]
        return [self.f[seite, c, r] for c in sp for r in self.zeilen_von(z1, z2)]

    def stirnfeld(self, z1, z2):
        sp = [c for c in range(self.n_gerade, len(self.spalten) - 1)
              if self.spalten[c][1] <= self.kopf.s_front + 1e-6]
        reihen = self.zeilen_von(z1, z2)
        return [self.f[s, c, r] for s in 'RL' for c in sp for r in reihen] + \
            [self.f['stirn', r] for r in reihen]

    # --- Ausstattung ----------------------------------------------------------
    def durchbruch(self, flaechen, richtung, tiefe, mat='schwarz'):
        """Schneidet ein Feld aus und zieht seinen Rand als Laibung nach innen."""
        rand = [e for e in dict.fromkeys(e for f in flaechen for e in f.edges)
                if sum(f in flaechen for f in e.link_faces) == 1]
        bmesh.ops.delete(self.bm, geom=flaechen, context='FACES')
        geo = bmesh.ops.extrude_edge_only(self.bm, edges=rand)['geom']
        for g in geo:
            if isinstance(g, bmesh.types.BMVert):
                g.co += Vector(richtung) * tiefe
            elif isinstance(g, bmesh.types.BMFace):
                g.material_index = self.mi(mat)

    def ausbauen(self):
        """Fenster, Türöffnungen, Frontscheibe und Wagenübergang."""
        h, eben = self.h, self.kopf.eben if self.kopf else self.fz.d['kopf'].eben
        radius, rahmen = (0.08, 'schwarz') if eben else (0.05, None)
        seiten = self.fz.d.get('tuerseiten', 'R')
        for a, b, tuer in self.stationen:
            for s in 'RL':
                if tuer and s in seiten:
                    self.durchbruch(self.seitenfeld(s, a, b, h['schwelle'], h['fenster_o']),
                                    (1 if s == 'R' else -1, 0, 0), 0.055)
                else:
                    feld = self.seitenfeld(s, a, b, h['fenster_u'], h['fenster_o'])
                    if self.w['fenster'] is not None:
                        for f in feld:
                            f.material_index = self.mi('schwarz')
                    self.fenster(feld, rand=0.022, radius=radius, rahmen=rahmen)
        if self.fz.d.get('einteilig'):                 # Naht zur anderen Hälfte bleibt ganz offen
            bmesh.ops.delete(self.bm, geom=[f for k, f in self.f.items() if k[0] == 'ende'],
                             context='FACES')
        for art in () if self.fz.d.get('einteilig') else ('ende',) if self.kopf else ('ende', 'stirn'):
            self.uebergang(art)
        if not self.kopf:
            return
        for s in 'RL':
            feld = self.kopfseite(s, h['fenster_u'], h['fenster_o'])
            if eben:
                self.fenster(feld, rand=0.03, radius=0.07, rahmen='schwarz')
            else:
                self.einlassen(feld, 'glas', rand=0.025)
        feld = self.stirnfeld(*self.kopf.scheibe)
        if eben:
            self.fenster(feld, rand=0.035, radius=0.09, rahmen='schwarz')
        else:
            self.einlassen(feld, 'glas', rand=0.025)

    def uebergang(self, art):
        """Durchgang zum Nachbarwagen: vom Boden bis etwa 2 m darüber, angenommen. Ohne Schwelle, der Boden läuft durch."""
        h = self.h
        reihen = self.zeilen_von(h['schwelle'], h['traufe'])
        alte = [self.f[art, r] for r in reihen]
        aussen = alte[0].normal.y
        c = 0 if art == 'ende' else len(self.spalten) - 1
        y = self._punkt('R', self.spalten[c], self.zeilen[reihen[0]]).y
        bmesh.ops.delete(self.bm, geom=alte, context='FACES')
        boden = max(h['boden'], self.fz.d['hoehen']['boden'])      # beim KTNF6 liegt der Nachbarwagen höher
        x, z1, z2 = self.breite(h['fenster_o']) - 0.30, boden, min(boden + 2.00, h['traufe'] - 0.02)
        rund = 0.10                                    # oben abgeschrägte Ecken
        oeffnung = [(-x, z1), (-x, z2 - rund), (-x + rund, z2)]   # rechte Hälfte von unten nach oben
        rand = [self._punkt('R', self.spalten[c], self.zeilen[r]) for r in (*reihen, reihen[-1] + 1)]
        wand = [(p.x, p.z) for p in rand]
        for s in (1, -1):
            f = self.bm.faces.new([self.bm.verts.new((s * px, y, pz)) for px, pz in wand + oeffnung[::-1]])
            f.material_index = self.mi('schwarz')
            f.normal_update()
            if f.normal.y * aussen < 0:
                f.normal_flip()
        for (ax, az), (bx, bz) in ((wand[0], oeffnung[0]), (wand[-1], oeffnung[-1])):
            f = self.bm.faces.new([self.bm.verts.new((px, y, pz)) for px, pz in ((ax, az), (-ax, az), (-bx, bz), (bx, bz))])
            f.material_index = self.mi('schwarz')
            f.normal_update()
            if f.normal.y * aussen < 0:
                f.normal_flip()

    def innenraum(self):
        """Fußboden, Sitze, Haltestangen und Entwerter, durch die getönten Scheiben sichtbar.

        Farben, Muster und Sitzteilung je Stadt nach INNENRAUM; Arbeitswagen bleiben schlicht."""
        z, x = self.h['boden'], self.halb - 0.07
        u1 = self.kopf.tiefe + 0.55 if self.kopf else self.u_a
        ya, yb = sorted((self.y(u1), self.y(self.u_b)))
        stil = innenraum_stil(self.fz)
        for s in (-1, 1):                              # Deckenleuchten
            self.quader((s * 0.45, (ya + yb) / 2, self.h['dach'] - 0.03),
                        (0.12, (yb - ya) * 0.86, 0.02), 'licht_innen')
        einzeln = self.fz.name in INNENRAUM_EINZELSITZ
        det = DETAILS.get(self.fz.name, {})
        if det.get('licht') == 'voute':                # durchgehende Lichtbänder in den Deckenkanten
            for s in (-1, 1):
                # breites Band, schräg in der Kante zwischen Wand und Decke (Foto Tagesspiegel 2025)
                d = self.h['dach']
                self.prisma([(s * 0.62, d - 0.075), (s * 0.86, d - 0.185), (s * 0.85, d - 0.20),
                             (s * 0.61, d - 0.09)], ya + 0.05, yb - 0.05, 'y', 'licht_warm')
        teil, anfang = 0, 0.0                          # Nummer dieses Wagenteils
        for laenge in self.fz.d['module']:
            if abs(anfang - self.w['s0']) < 0.01:
                break
            teil, anfang = teil + 1, anfang + laenge
        self.fussboden(u1, teil, z, x, 'boden_' + stil['ort'] if stil else 'innen')
        automaten = [a for a in AUTOMATEN.get(self.fz.name, []) if a[0] == teil]
        for _, u, s, farbe in automaten:
            self.automat(s * (x - 0.17), u, s, z, farbe)
        rampen = [r for r in RAMPE.get(self.fz.name, []) if r[0] == teil]
        for _, u, s in rampen:                         # silberne Rampe, an der Wand abgestellt
            self.quader((s * (x - 0.04), self.y(u), z + 0.36), (0.05, 0.80, 0.70), 'metall')
            self.quader((s * (x - 0.07), self.y(u), z + 0.62), (0.012, 0.18, 0.04), 'schwarz')
        u = u1 + 0.75
        while u < self.u_b - 0.45:
            for s in (-1, 1):
                frei = 'RL'[s > 0] in self.fz.d.get('tuerseiten', 'R')
                if frei and any(abs(u - t[0]) < t[1] / 2 + 0.42 for t in self.tueren):
                    continue
                if any(s == a[2] and abs(u - a[1]) < 0.55 for a in automaten):
                    continue
                if any(s == r[2] and abs(u - r[1]) < 0.64 for r in rampen):
                    continue
                zs = z
                if any(a - 0.3 < u < b + 0.3 for a, b in self.kaesten):
                    zs = max(z, self.fz.d['rad'] * 2 + 0.09)
                breit = EINZELSITZ if einzeln and s > 0 else SITZBREITE     # 46T/48T: links Einzelsitze
                mitte = s * (x - breit / 2 - 0.02)
                if stil:
                    self.sitz(mitte, u, zs, breit, stil)
                else:
                    self.quader((mitte, self.y(u), zs + 0.40), (breit, 0.42, 0.10), 'polster')
                    self.quader((mitte, self.y(u + 0.23), zs + 0.68), (breit, 0.07, 0.58), 'polster')
            u += 0.85
        if not stil:
            return
        stange = det.get('rohr', 'stange_' + stil['ort'])
        decke = self.h['dach'] - 0.05
        if det.get('anzeige') and self.fz.d['module'][teil] > 6:   # Anzeige "Wagen hält" vor dem Gelenk
            u = self.u_b - 0.22
            self.quader((0, self.y(u), decke - 0.13), (0.72, 0.07, 0.15), 'schwarz')
            self.quader((0, self.y(u - 0.037), decke - 0.13), (0.46, 0.004, 0.035), det.get('anzeigefarbe', 'warnkante'))
        if det.get('deckenkanal'):                     # Kanal in der Deckenmitte
            self.quader((0, (ya + yb) / 2, decke + 0.005), (0.20, yb - ya, 0.03), 'metall')
            for dx in (-0.07, 0.07):
                self.quader((dx, (ya + yb) / 2, decke - 0.012), (0.012, yb - ya, 0.006), 'schwarz')
        for s in (-1, 1):                              # Deckenstangen mit Halteschlaufen
            silber = det.get('mast') == 'silbergelb'
            self.stab((s * 0.48, ya, z + 1.90), (s * 0.48, yb, z + 1.90), 0.018,
                      'metall' if silber else stange, segmente=10)
            u = u1 + 0.5
            while det.get('haengegriffe', True) and u < self.u_b - 0.3:   # Gurt mit rundem Griff
                self.quader((s * 0.48, self.y(u), z + 1.82), (0.010, 0.028, 0.13), 'schlaufe')
                self.rohr([(s * 0.48, self.y(u) + 0.052 * math.sin(w), z + 1.70 + 0.056 * math.cos(w))
                           for w in (2 * math.pi * i / 12 for i in range(13))], 0.012, 'schlaufe', segmente=6)
                u += 0.65
            if 'RL'[s > 0] not in self.fz.d.get('tuerseiten', 'R'):
                continue
            for t in self.tueren:                      # Stangen beiderseits jeder Tür
                for i, seite in enumerate((-1, 1)):
                    u = t[0] + seite * (t[1] / 2 + 0.10)
                    if not u1 < u < self.u_b - 0.1:
                        continue
                    px, py = s * (x - 0.30), self.y(u)
                    if det.get('mast') == 'silbergelb':  # silberne Stange, Mitte gelb, oben zur Decke gebogen
                        self.rohr([(px, py, z), (px, py, z + 1.70), (px - s * 0.04, py, z + 1.82),
                                   (px - s * 0.18, py, z + 1.90), (px - s * 0.20, py, decke)],
                                  0.019, 'metall', segmente=10)
                        self.stab((px, py, z + 0.45), (px, py, z + 1.40), 0.024, stange, segmente=10)
                    elif det.get('mast') == 'gebogen':   # oben zur Seite geschwungen (Tw 103/104)
                        self.rohr([(px, py, z), (px, py, z + 1.62), (px + s * 0.02, py, z + 1.72),
                                   (px + s * 0.11, py, z + 1.86), (px + s * 0.12, py, decke)],
                                  0.019, stange, segmente=10)
                    else:
                        self.stab((px, py, z), (px, py, decke), 0.019, stange, segmente=10)
                    if self.fz.name in TRENNWAENDE and t[1] > 1.0:
                        hoch = det.get('wandhoehe', 0.92)
                        self.quader((s * (x - 0.15), self.y(u), z + (hoch + 0.08) / 2),
                                    (0.30, 0.03, hoch - 0.08), 'trennwand')
                    if i == 0 and stil['entwerter'] and det.get('kastenrahmen'):
                        self.quader((s * (x - 0.30), self.y(u), z + 1.33), (0.10, 0.14, 0.34), 'schwarz')
                        self.quader((s * (x - 0.30), self.y(u), z + 1.33), (0.15, 0.10, 0.28), stil['entwerter'])
                    elif i == 0 and stil['entwerter']:
                        self.quader((s * (x - 0.30), self.y(u), z + 1.18), (0.13, 0.11, 0.30),
                                    stil['entwerter'])

            for t in self.tueren:                      # Lautsprecher über jeder Tür
                if u1 < t[0] < self.u_b - 0.1:
                    self.quader((s * (x - 0.24), self.y(t[0]), decke + 0.012), (0.17, 0.17, 0.018), 'schale')
                    for dx in (-0.045, 0.0, 0.045):
                        self.quader((s * (x - 0.24) + dx, self.y(t[0]), decke + 0.001), (0.018, 0.12, 0.004), 'schwarz')

    def fussboden(self, u1, teil, z, x, mat):
        """Boden; wo TUERSCHRAEGE gilt, liegt die Schwelle tiefer und der Boden steigt nach innen an."""
        if self.kopf:                                  # bis in die Nase, sonst sieht man neben Fahrerplatz und Heck ins Gleis
            zeile = (z, self.breite(z), 0.0)
            # Hinter einer Bugklappe ist die Nische schon gedeckt. Knapp unter dem übrigen Boden, damit nichts flimmert.
            nase = self.spalten[self.n_gerade:][:1 if self.fz.d.get('klappe') else None]
            rechts = [self._punkt('R', s, zeile) for s in nase]
            rand = [Vector((-x, self.y(u1), 0)), Vector((-x, self.y(self.kopf.tiefe), 0))]
            rand += [Vector((p.x * 0.97, p.y + self.richtung * 0.02, 0)) for p in rechts]
            rand = [Vector((p.x, p.y, z - 0.006)) for p in rand]
            rand += [Vector((-p.x, p.y, p.z)) for p in reversed(rand)]
            f = self.bm.faces.new([self.bm.verts.new(p) for p in rand])
            f.material_index = self.mi(mat)
            f.normal_update()
            if f.normal.z < 0:
                f.normal_flip()
        tueren = []
        if self.fz.name in TUERSCHRAEGE and TUERSCHRAEGE[self.fz.name] in (None, (teil,)):
            tueren = [(t[0] - t[1] / 2, t[0] + t[1] / 2) for t in self.tueren
                      if u1 < t[0] - t[1] / 2 and t[0] + t[1] / 2 < self.u_b]

        def platte(a, b, xa, xb):
            if b - a > 0.01 and xb - xa > 0.01:
                self.quader(((xa + xb) / 2, (self.y(a) + self.y(b)) / 2, z - 0.01),
                            (xb - xa, abs(self.y(b) - self.y(a)), 0.02), mat)

        u = u1
        for a, b in sorted(tueren):
            platte(u, a, -x, x)
            seiten = [s for s in (-1, 1) if 'RL'[s > 0] in self.fz.d.get('tuerseiten', 'R')]
            platte(a, b, -x + (0.40 if -1 in seiten else 0.0), x - (0.40 if 1 in seiten else 0.0))
            for s in seiten:
                innen, aussen = s * (x - 0.40), s * x
                self.prisma([(innen, z - 0.02), (aussen, z - 0.07), (aussen, z - 0.05), (innen, z)],
                            self.y(a), self.y(b), 'y', mat)
                self.quader((aussen - s * 0.025, (self.y(a) + self.y(b)) / 2, z - 0.045),
                            (0.04, b - a, 0.006), 'metall')
            u = b
        platte(u, self.u_b, -x, x)

    def automat(self, mitte, u, s, z, farbe):
        """Fahrkartenautomat an der Wand: Gehäuse, Bildschirm, Münzschlitz und Ausgabefach zum Gang."""
        self.quader((mitte, self.y(u), z + 0.87), (0.26, 0.46, 1.30), farbe)
        front = mitte - s * 0.135
        self.quader((front, self.y(u), z + 1.22), (0.012, 0.30, 0.24), 'schwarz')
        self.quader((front, self.y(u + 0.08), z + 0.98), (0.012, 0.08, 0.03), 'schale')
        self.quader((front, self.y(u), z + 0.62), (0.012, 0.22, 0.09), 'schwarz')

    def sitz(self, mitte, u, zs, breit, stil):
        """Gerundete graue Schale mit Bezug je Platz, Streifenmuster und Bügelgriff an der Lehne."""
        ort, y = stil['ort'], self.y(u)
        lehne = self.y(u + 0.25)

        def platte(cx, cz, b, h, radius, y_mitte, dicke, mat):     # stehend, Ecken gerundet
            self.prisma([(cx + px, cz + pz) for px, pz in rechteck(b, h, radius, 4)],
                        y_mitte - dicke / 2, y_mitte + dicke / 2, 'y', mat)

        def polster(cx, cy, b, t, radius, z_mitte, dicke, mat):    # liegend, Ecken gerundet
            self.prisma([(cx + px, cy + py) for px, py in rechteck(b, t, radius, 4)],
                        z_mitte - dicke / 2, z_mitte + dicke / 2, 'z', mat)

        det = DETAILS.get(self.fz.name, {})
        plaetze = 2 if breit > 0.7 else 1
        pb = breit / plaetze
        if det.get('sitzform') == 'einzeln':          # je Platz eine hohe Schale mit hellem Rand
            for i in range(plaetze):
                px = mitte - breit / 2 + pb * (i + 0.5)
                polster(px, y, pb - 0.025, 0.44, 0.08, zs + 0.37, 0.06, 'trennwand')
                platte(px, zs + 0.71, pb - 0.025, 0.70, 0.08, lehne, 0.05, 'trennwand')
        else:
            polster(mitte, y, breit, 0.44, 0.10, zs + 0.37, 0.06, 'schale')
            platte(mitte, zs + 0.68, breit, 0.62, 0.13, lehne, 0.05, 'schale')
        for i in range(plaetze):
            px = mitte - breit / 2 + pb * (i + 0.5)
            polster(px, y, pb - 0.08, 0.38, 0.08, zs + 0.425, 0.06, 'bezug_' + ort)
            platte(px, zs + 0.66, pb - 0.08, 0.50, 0.09, lehne, 0.075, 'bezug_' + ort)
            if det.get('streifen') == 'karo':          # feines Karo
                for k in range(-3, 4):
                    self.quader((px + k * 0.042, lehne, zs + 0.66), (0.004, 0.078, 0.44), 'muster_' + ort)
                for k in range(10):
                    self.quader((px, lehne, zs + 0.46 + k * 0.044), (pb - 0.13, 0.078, 0.004), 'muster_' + ort)
                continue
            if det.get('streifen') == 'senkrecht':
                for dx in (-0.06, 0.04):
                    self.quader((px + dx, lehne, zs + 0.66), (0.035, 0.079, 0.42), 'muster_' + ort)
                    self.quader((px + dx, y, zs + 0.456), (0.035, 0.30, 0.004), 'muster_' + ort)
                continue
            for dx, dz in ((-0.07, 0.53), (0.06, 0.64), (-0.03, 0.75), (0.06, 0.83)):
                self.quader((px + dx * pb / 0.42, lehne, zs + dz), (0.11, 0.079, 0.028), 'muster_' + ort)
            self.quader((px, self.y(u - 0.06), zs + 0.457), (pb - 0.16, 0.035, 0.002), 'muster_' + ort)
        halbe = breit * 0.27
        if det.get('griff') == 'schlaufe_chrom':       # aufrechte Schlaufe an der Gangecke
            ax = mitte - math.copysign(breit / 2 - 0.09, mitte)
            self.rohr([(ax - 0.055, lehne, zs + 0.98), (ax - 0.055, lehne, zs + 1.09), (ax - 0.03, lehne, zs + 1.13),
                       (ax + 0.03, lehne, zs + 1.13), (ax + 0.055, lehne, zs + 1.09), (ax + 0.055, lehne, zs + 0.98)],
                      0.014, 'metall', segmente=8)
        elif det.get('griff') != 'keine':
            self.rohr([(mitte - halbe, lehne, zs + 0.96), (mitte - halbe, lehne, zs + 1.03),
                   (mitte - halbe + 0.04, lehne, zs + 1.065), (mitte + halbe - 0.04, lehne, zs + 1.065),
                   (mitte + halbe, lehne, zs + 1.03), (mitte + halbe, lehne, zs + 0.96)],
                  0.016, 'stange_' + ort, segmente=8)
        if det.get('griff') == 'buegel_schwarz':       # schwarzes Griffstück auf dem roten Bügel
            self.stab((mitte - halbe * 0.75, lehne, zs + 1.065), (mitte + halbe * 0.75, lehne, zs + 1.065),
                      0.024, 'schwarz', segmente=10)
        if det.get('sockel') == 'kasten':              # weißer Sitzkasten statt Einzelfuß
            self.quader((mitte, y, zs + 0.17), (breit, 0.36, 0.34), 'trennwand')
        else:
            self.stab((mitte, y, zs), (mitte, y, zs + 0.34), 0.038, 'fahrwerk', segmente=10)

    def dachaufbauten(self, u_buegel):
        """Gerätekästen mit Lüftergittern; der Bereich des Stromabnehmers bleibt frei."""
        z0, z1 = self.zeilen[-1][0], self.h['geraete']
        a = self.kopf.tiefe + 0.75 if self.kopf else self.u_a + 0.25
        b = self.u_b - 0.25
        if self.fz.d.get('dachgeraete') is False:
            return
        frei, von = [], a
        for u in sorted(u_buegel):
            frei.append((von, u - 1.0))
            von = u + 1.0
        frei.append((von, b))
        x = self.halb * 0.58
        tief = 0.003 if x < self.zeilen[-1][1] else 0.018   # so tief, wie das Dach dort abfällt
        for a, b in frei:
            if b - a < 0.9:
                continue
            n = max(1, round((b - a) / 2.3))
            for i in range(n):
                y1, y2 = sorted((self.y(a + (b - a) * i / n + 0.08),
                                 self.y(a + (b - a) * (i + 1) / n - 0.08)))
                kasten = self.loft([[Vector((px, py, z)) for px, py in
                            ((-x + e, y1 + e), (x - e, y1 + e), (x - e, y2 - e), (-x + e, y2 - e))]
                           for z, e in ((z0 - tief, 0.0), (z1 - 0.10, 0.0), (z1 - 0.008, 0.09))],
                          'dach')
                self.bm.faces.remove(min(kasten, key=lambda f: f.calc_center_median().z))
                for k in (0.27, 0.73):                # Lüfter
                    self.quader((0, y1 + (y2 - y1) * k, z1 - 0.004),
                                (x * 1.1, min(0.5, (y2 - y1) * 0.32), 0.008), 'fahrwerk')


def strahl(bvh, ort, richtung):
    """Trefferpunkt und Außennormale auf dem Wagenkasten."""
    ziel, n, _, _ = bvh.ray_cast(Vector(ort), Vector(richtung))
    if ziel is None:
        raise RuntimeError(f"Kein Punkt auf der Außenhaut bei {tuple(ort)}")
    return ziel, n if n.dot(Vector(richtung)) < 0 else -n


def text_auf_flaeche(netz, bvh, text, ort, hoehe, blick, mat, breite=9.0, feinheit=1, rahmen=None, enge=1.0, schrift=None, neigung=0.0):
    """Schrift, die der Außenhaut folgt. blick: Richtung, in die der Betrachter schaut. enge: Breite gegenüber der Schriftart."""
    kurve = bpy.data.curves.new("Text_tmp", 'FONT')
    kurve.body, kurve.resolution_u = text, feinheit
    if schrift:
        kurve.font = bpy.data.fonts.load(os.path.join(SCHRIFTEN, schrift), check_existing=True)
        kurve.align_x, kurve.space_line = 'RIGHT', 0.62
    hilfs = bpy.data.objects.new("Text_tmp", kurve)
    bpy.context.scene.collection.objects.link(hilfs)
    dg = bpy.context.evaluated_depsgraph_get()
    dg.update()
    mesh = bpy.data.meshes.new_from_object(hilfs.evaluated_get(dg))
    bpy.data.objects.remove(hilfs)
    bpy.data.curves.remove(kurve)
    xs, ys = [v.co.x for v in mesh.vertices], [v.co.y for v in mesh.vertices]
    links = min(xs)

    def rechts_von(teil):                              # rechte Kante eines Textanfangs
        k2 = bpy.data.curves.new("Text_mass", 'FONT')
        k2.body = teil
        o2 = bpy.data.objects.new("Text_mass", k2)
        bpy.context.scene.collection.objects.link(o2)
        g2 = bpy.context.evaluated_depsgraph_get()
        g2.update()
        m2 = bpy.data.meshes.new_from_object(o2.evaluated_get(g2))
        wert = max((v.co.x for v in m2.vertices), default=links)
        bpy.data.meshes.remove(m2)
        bpy.data.objects.remove(o2)
        bpy.data.curves.remove(k2)
        return wert

    balken = []                                        # Rahmen um ein Zeichen im Ziel, etwa „P+R“
    if rahmen and rahmen in text:
        vor = text[:text.index(rahmen)]
        h = max(ys) - min(ys)
        a = rechts_von(vor.rstrip()) + 0.12 * h
        b = rechts_von(vor + rahmen) + 0.06 * h
        u, o, d = min(ys) - 0.08 * h, max(ys) + 0.08 * h, 0.07 * h
        teile = [(a + (b - a) * i / 8, a + (b - a) * (i + 1) / 8) for i in range(8)]
        balken = [(x1, x2, y1, y1 + d) for x1, x2 in teile for y1 in (u, o - d)]
        balken += [(a, a + d, u, o), (b - d, b, u, o)]
    faktor = min(hoehe / (max(ys) - min(ys)), breite / (max(xs) - min(xs)))
    mx, my = (max(xs) + min(xs)) / 2, (max(ys) + min(ys)) / 2
    blick = Vector(blick)
    rechts = blick.cross(Vector((0, 0, 1)))
    verts = []
    for v in mesh.vertices:
        start = Vector(ort) + rechts * (v.co.x - mx) * faktor * enge
        start.z += (v.co.y - my + (v.co.x - mx) * neigung) * faktor
        verts.append(netz.bm.verts.new(strahl(bvh, start, blick)[0] - blick * 0.004))
    for p in mesh.polygons:
        f = netz.bm.faces.new([verts[i] for i in p.vertices])
        f.normal_update()
        if f.normal.dot(blick) > 0:
            f.normal_flip()
        f.material_index = netz.mi(mat)
    bpy.data.meshes.remove(mesh)
    for x1, x2, y1, y2 in balken:
        ecken = []
        for vx, vy in ((x1, y1), (x2, y1), (x2, y2), (x1, y2)):
            start = Vector(ort) + rechts * (vx - mx) * faktor
            start.z += (vy - my) * faktor
            ecken.append(netz.bm.verts.new(strahl(bvh, start, blick)[0] - blick * 0.004))
        f = netz.bm.faces.new(ecken)
        f.normal_update()
        if f.normal.dot(blick) > 0:
            f.normal_flip()
        f.material_index = netz.mi(mat)


# =============================================================================
# 5. BAUGRUPPEN
# =============================================================================
def baue_wagen(fz, w, zug):
    """Wagon_XX samt Lampen, Türen, Fahrerstand und Kupplung."""
    name = fz.nummer("Wagon")
    k = Kasten(fz, w)
    bvh = BVHTree.FromBMesh(k.bm)
    k.ausbauen()
    klappe = k.klappe(fz.d['klappe']) if w['kopf'] and fz.d.get('klappe') else None
    for art, punkt, normale, von, nach, bereich in fz.d.get('schnitte', ()):
        if art == w['art']:                            # Angaben als (x, u, z)
            k.farbschnitt((punkt[0], k.y(punkt[1]), punkt[2]),
                          (normale[0], k.richtung * normale[1], normale[2]), von, nach,
                          lambda p, b=bereich: b(p.x, (p.y - k.y0) * k.richtung, p.z))
    k.innenraum()
    k.dachaufbauten(w['buegel'] + [u for art, u in w['zusatz'] if art in ('kanzel', 'dachkasten')])
    baue_zusatz(k, w['zusatz'])

    gelenk = w['s0'] + (w['laenge'] if w['erster'] else 0.0)
    ursprung = Vector((0, fz.y(gelenk), 0))
    lichter = {}
    if w['kopf']:
        lichter = baue_stirn(fz, k, bvh, w, zug)
    obj = fz.aus_netz(name, k, ursprung, fz.wurzel, gewichtet=True)
    fz.notiere(name, art=w['art'], modul_laenge_m=w['laenge'], origin=ursprung,
               vorderes_ende=Vector((0, fz.y(w['s0']), 0)),
               hinteres_ende=Vector((0, fz.y(w['s0'] + w['laenge']), 0)))
    for licht, netz in lichter.items():
        lname = fz.nummer(licht)
        orte = [v.co for v in netz.bm.verts]
        mitte = sum(orte, Vector()) / len(orte)
        # Grundzustand: vorn Weiß, hinten Rot; alles Übrige schaltet erst das Spiel ein
        an = licht == ("Light_Front" if w['art'] == 'bug' else "Light_Rear")
        leuchte = fz.aus_netz(lname, netz, mitte, obj)
        leuchte.hide_render = not an
        leuchte.hide_set(not an)
        fz.notiere(lname, wagen=name, origin=mitte, grundzustand="an" if an else "aus")
    for art, nr, netz in getattr(k, 'schilder', ()):
        sname = fz.nummer(art)
        fz.aus_netz(sname, netz, ursprung, obj)
        fz.notiere(sname, wagen=name, nummer=nr, zug=zug)
    baue_tueren(fz, k, obj)
    if w['kopf'] and (w['art'] == 'bug' or fz.d.get('zweirichter')):
        baue_fahrerstand(fz, k, obj)
    if w['kupplung']:
        baue_kupplung(fz, k, obj, w['kupplung'])
    if klappe:                                         # Drehpunkt an der Oberkante vorn: Das Spiel klappt sie nach innen weg
        fname = fz.nummer("Flap")
        drehpunkt = Vector((0, k.y(k.kopf.ruecksprung(fz.d['klappe'])), fz.d['klappe']))
        fz.aus_netz(fname, klappe, drehpunkt, obj)
        fz.notiere(fname, wagen=name, origin=drehpunkt)
    for u in w['buegel']:
        bauart = baue_scherenstromabnehmer if fz.d.get('schere') else baue_stromabnehmer
        bauart(fz, k.y(u), k.zeilen[-1][0], obj, w['buegel_oben'])
    if fz.d.get('zierde_001'):
        baue_zierde_001(fz, k, obj, w)
    return obj


def baue_zusatz(k, teile):
    """Ausrüstung der Arbeitswagen: (Art, u). Formen und Lagen sind Annahmen, belegt ist nur, dass es sie gibt."""
    d, h = k.richtung, k.h
    dach = k.zeilen[-1][0]

    def q(x, u, z, gx, gu, gz, mat):
        k.quader((x, k.y(u), z), (gx, gu, gz), mat)

    for art, u in teile:
        if art == 'raeumschild':
            k.prisma([(k.y0 - d * a, z) for a, z in ((0.10, 0.07), (0.34, 0.07), (0.42, 0.20), (0.36, 0.52), (0.30, 0.55),
                                                     (0.32, 0.22), (0.24, 0.11))], -1.06, 1.06, 'x', 'orange')
            for x in (-0.55, 0.55):
                k.stab((x, k.y0 + d * 0.35, 0.46), (x, k.y0 - d * 0.31, 0.32), 0.035, 'fahrwerk')
            for x in (-0.99, 0.99):                    # Kantenstäbe
                k.stab((x, k.y0 - d * 0.33, 0.52), (x, k.y0 - d * 0.33, 0.86), 0.010, 'rot', segmente=6)
        elif art == 'kanzel':                          # Beobachtungskanzel für die Fahrleitung
            q(0, u, dach + 0.05, 1.14, 1.34, 0.14, 'orange')
            q(0, u, dach + 0.27, 1.02, 1.22, 0.30, 'glas')
            q(0, u, dach + 0.44, 1.14, 1.34, 0.05, 'orange')
            for x in (-0.52, 0.52):
                for du in (-0.62, 0.62):
                    q(x, u + du, dach + 0.27, 0.05, 0.05, 0.30, 'orange')
        elif art == 'rundumleuchte':
            k.drehen([(0, 0), (0.075, 0), (0.075, 0.035), (0, 0.035)], 'schwarz', (0.42, k.y(u), dach - 0.03), (0, 0, 1), 14)
            k.drehen([(0, 0.035), (0.058, 0.035), (0.058, 0.13), (0.035, 0.155), (0, 0.155)], 'licht_orange',
                     (0.42, k.y(u), dach - 0.03), (0, 0, 1), 14)
        elif art == 'schleifgeraet':                   # Rahmen mit Schleifsteinen über beiden Schienen
            halb = k.fz.d['spur'] / 2
            for s in (-1, 1):
                q(s * (halb + 0.02), u, 0.30, 0.10, 1.10, 0.09, 'fahrwerk')
                for du in (-0.38, -0.13, 0.13, 0.38):
                    q(s * (halb + 0.02), u + du, 0.10, 0.085, 0.17, 0.13, 'metall')
                    k.stab((s * (halb + 0.02), k.y(u + du), 0.16), (s * (halb + 0.02), k.y(u + du), 0.34), 0.030, 'metall')
            for du in (-0.50, 0.50):
                q(0, u + du, 0.32, 2 * halb + 0.1, 0.07, 0.07, 'fahrwerk')
                q(0, u + du, 0.47, 0.10, 0.07, 0.30, 'fahrwerk')
        elif art == 'schmiergeraet':                   # Behälter und Düsen
            for s in (-1, 1):
                k.stab((s * 0.62, k.y(u - 0.22), 0.52), (s * 0.62, k.y(u + 0.22), 0.52), 0.13, 'metall', segmente=14)
                k.stab((s * (k.fz.d['spur'] / 2 + 0.02), k.y(u), 0.42), (s * (k.fz.d['spur'] / 2 + 0.02), k.y(u + 0.05), 0.09), 0.014,
                       'metall', segmente=6)
        elif art == 'dachkasten':
            q(0, u, dach + 0.10, 1.10, 1.30, 0.26, 'dach')
        elif art == 'unterflurkasten':
            for s in (-1, 1):
                q(s * (k.halb - 0.20), u, 0.62, 0.34, 1.10, 0.40, 'dunkelgrau')


def verschmelze(fz):
    """Fügt die beiden Hälften eines einteiligen Wagens zu Wagon_01 zusammen, Origin am hinteren Ende."""
    a, b = fz.objekte["Wagon_01"], fz.objekte.pop("Wagon_02")
    for kind in list(b.children):
        kind.parent = a
        kind.location = fz.orte[kind.name] - fz.orte[a.name]
    bpy.context.view_layer.update()
    with bpy.context.temp_override(active_object=a, object=a, selected_objects=[a, b],
                                   selected_editable_objects=[a, b]):
        bpy.ops.object.join()
    ende = Vector((0, fz.y(fz.laenge), 0))
    weg = ende - fz.orte[a.name]
    a.data.transform(Matrix.Translation(-weg))
    a.location += weg
    for kind in a.children:
        kind.location -= weg
    fz.orte[a.name] = ende
    fz.zaehler["Wagon"] = 1
    fz.zaehler.setdefault("Bellows", 0)
    protokoll = []
    for abschnitt, felder in fz.protokoll:
        if abschnitt == "Wagon_02":
            continue
        if abschnitt == "Wagon_01":
            felder = dict(felder, art='einteilig', modul_laenge_m=fz.laenge, origin=ende, hinteres_ende=ende)
        protokoll.append((abschnitt, {k: "Wagon_01" if v == "Wagon_02" else v for k, v in felder.items()}))
    fz.protokoll = protokoll


def baue_pantographwischer(k, bvh, front, blick, layout):
    """Fotobasierte Parklage, Koordinaten 0..1 auf der eigentlichen Fahrerscheibe.
    x=0/1 von vorn links/rechts, Höhe 0/1 Unter-/Oberkante ohne Zielanzeige.
    Eigene Geometrie, keine Foto-Textur. Die Lehren sind nicht vermessen.
    """
    kopf, d = k.kopf, k.richtung
    z1, z2 = kopf.scheibe
    if kopf.anzeige:
        z2 = min(z2, kopf.anzeige[0] - kopf.anzeige[1] / 2 - 0.045)

    def punkt(uv, versatz):
        u, v = uv
        z = z1 + (z2 - z1) * v
        # Schmale Randreserve: das Blatt endet innerhalb der eigentlichen Scheibe.
        halbe = k.breite(z) * kopf.s_front - 0.028
        ort, normal = strahl(bvh, (d * (2 * u - 1) * halbe, front, z), blick)
        return ort + normal * versatz

    for lager, gelenke, blatt in layout:
        for a, b in zip(lager, gelenke):
            p, q = punkt(a, 0.027), punkt(b, 0.052)
            k.stab(p, q, 0.011, 'wischerarm', segmente=8)
            k.stab(p, p - Vector(blick) * 0.024, 0.020, 'wischerarm', segmente=8)
        if len(gelenke) > 1:
            k.stab(punkt(gelenke[0], 0.052), punkt(gelenke[-1], 0.052),
                   0.012, 'wischerarm', segmente=8)
        # Entlang der realen Frontform in mehrere Teilstücke unterteilen, damit
        # das Wischerblatt auch bei leicht gebogener Scheibe nicht hineinragt.
        a, b = blatt
        punkte = [punkt((a[0] + (b[0] - a[0]) * i / 5,
                         a[1] + (b[1] - a[1]) * i / 5), 0.031) for i in range(6)]
        for p, q in zip(punkte, punkte[1:]):
            k.stab(p, q, 0.013, 'wischerblatt', segmente=8)


def baue_stirn(fz, k, bvh, w, zug):
    """Lampen, Zielanzeige, Wischer und Wagennummer. Liefert die schaltbaren Lichter."""
    kopf, d = k.kopf, k.richtung
    front = k.y0 - d * 1.0                             # Startebene der Suchstrahlen
    blick = (0, d, 0)
    bug, frei = w['art'] == 'bug', not w['gekuppelt']
    lichter = {}

    def linse(netz, ort, n, form, mat, dicke):
        m = Matrix.Translation(ort) @ n.to_track_quat('Z', 'Y').to_matrix().to_4x4()
        if len(form) == 1:
            netz.drehen([(0, -0.02), (form[0], -0.02), (form[0], dicke), (0, dicke + 0.006)],
                        mat, ort, n, 20)
        else:
            netz.loft([[m @ Vector((x, y, z)) for x, y in rechteck(*form, 0.03)]
                       for z in (-0.02, dicke)], mat)

    if kopf.lichtband:
        x1, x2, z1, z2 = kopf.lichtband
        for s in (-1, 1):
            for i in range(6):
                a, b = (z1 + (z2 - z1) * (i + j) / 6 for j in (0, 1))
                for j in range(4):
                    u, v = (x1 + (x2 - x1) * (j + h) / 4 for h in (0, 1))
                    ecken = [strahl(bvh, (s * x, front, z), blick) for x, z in ((u, a), (v, a), (v, b), (u, b))]
                    k.loft([[o + n * t for o, n in ecken] for t in (-0.004, 0.004)], 'schwarz')

    # Rollen: vorn = Scheinwerfer, spitze = drittes Spitzenlicht oben, hinten = Schlusslicht, brems, blink = Fahrtrichtung
    # Das Spiel schaltet Scheinwerfer und Schlusslicht gemeinsam. Mit einbahnlicht trägt jedes Ende nur eins davon.
    beide = fz.d.get('zweirichter') and not fz.d.get('einbahnlicht')
    for rolle, x, z, form in (fz.d.get('bug_lampen', kopf.lampen) if bug else kopf.lampen):
        zeigt = {'vorn': bug or beide, 'hinten': not bug or beide,
                 'brems': not bug or beide, 'blink': True, 'spitze': bug or beide}[rolle]
        if not zeigt:
            continue
        licht, mat = {'vorn': ("Light_Front", 'licht_weiss'), 'hinten': ("Light_Rear", 'licht_rot'),
                      'brems': ("Light_Brake", 'licht_rot'),
                      'blink': ("Light_Blinker", 'licht_orange'), 'spitze': ("Light_Front", 'licht_weiss')}[rolle]
        # Ein Licht in der Mitte gibt es einmal
        for s in ((1,) if abs(x) < 1e-6 else (-1, 1)):
            ort, n = strahl(bvh, (s * x, front, z), blick)
            if rolle == 'spitze' and fz.d.get('potsdam_wischer'):
                # Kleine aufgesetzte rechteckige Spitzenleuchte, mittig oberhalb der Anzeige.
                # Die Linse schaut nach vorn, nicht entlang der Dachnormalen nach oben.
                n = Vector((0, -d, 0))
                linse(k, ort, n, (0.17, 0.10), 'hellgrau', 0.034)
                ort += n * 0.034
            if kopf.lichtband and rolle != 'spitze':    # Linse mit schmaler grauer Fassung im schwarzen Band
                linse(k, ort, n, tuple(g + 0.005 for g in form), 'dunkelgrau', 0.008)
            else:
                linse(k, ort, n, tuple(g + 0.03 for g in form), 'schwarz', 0.006)
            linse(k, ort, n, form, 'linse', 0.012)
            # Gekuppelte Wagenenden bleiben dunkel, nur die Blinker sind überall aktiv
            if frei or rolle == 'blink':
                schluessel = licht + (("_R" if s < 0 else "_L") if rolle == 'blink' else "")
                linse(lichter.setdefault(schluessel, Netz()), ort, n, form, mat, 0.016)
    if kopf.anzeige:
        ziel = fz.d['ziel'] if bug or fz.d.get('zweirichter') else fz.d['ziel'].split()[0]
        text_auf_flaeche(k, bvh, ziel, (0, front, kopf.anzeige[0]), kopf.anzeige[1], blick,
                         fz.d.get('anzeige_led', 'led'), breite=kopf.anzeige[2], rahmen='P+R')
    if bug or fz.d.get('zweirichter'):
        z1, z2 = kopf.scheibe
        if fz.d.get('wischer_layout'):
            baue_pantographwischer(k, bvh, front, blick, fz.d['wischer_layout'])
        elif fz.d.get('potsdam_wischer'):
            # Foto Tw 415: Doppelarm am unteren Glasrand, Blatt seitlich
            # nahezu senkrecht. Die Parklage und Maße sind visuell angenähert.
            def auf_glass(x, z, abstand):
                p, n = strahl(bvh, (d * x, front, z), blick)
                return p + n * abstand
            # Doppelter sichtbarer Metallarm mit eigenen Lagern und Wischerblatt.
            # x negativ = von vorne gesehen links (Blender-Front -Y).
            lager = [auf_glass(-0.02, z1 + 0.075, 0.022),
                     auf_glass(0.10, z1 + 0.075, 0.022)]
            knoten = [auf_glass(-0.64, z1 + 0.52, 0.054),
                      auf_glass(-0.57, z1 + 0.57, 0.054)]
            for a, b in zip(lager, knoten):
                k.stab(a, b, 0.012, 'wischerarm', segmente=8)
                k.stab(a, a - Vector(blick) * 0.026, 0.026, 'wischerarm', segmente=10)
            k.stab(knoten[0], knoten[1], 0.014, 'wischerarm', segmente=8)
            unten = auf_glass(-0.60, z1 + 0.12, 0.028)
            oben = auf_glass(-0.64, z1 + 1.02, 0.028)
            k.stab(unten, oben, 0.016, 'wischerblatt', segmente=8)
        else:
            for i in range(kopf.wischer):
                x0 = 0.12 if kopf.wischer == 1 else (-0.42, 0.16)[i]
                punkte = [strahl(bvh, (d * (x0 + dx), front, z1 + dz), blick)[0]
                          - Vector(blick) * 0.022 for dx, dz in ((0, 0.03), (0.30, 0.08), (0.66, 0.10))]
                for p, q in zip(punkte, punkte[1:]):
                    k.stab(p, q, 0.006, 'gummi', segmente=5)
    k.schilder = []
    if fz.d.get('nummern'):
        # Eigener Knoten, damit das Spiel jedem Wagen seine Nummer geben kann. Einzelstücke tragen ihre eine Nummer fest.
        nr, fest = fz.d['nummern'][zug], fz.d.get('nummer_fest')
        schild = k if fest else Netz()
        fein, enge = fz.d.get('schrift_feinheit', 1), fz.d.get('nummer_enge', 1.0)
        if fz.d.get('nummer_stirn'):
            x, z, gross, mat = fz.d['nummer_stirn']
            text_auf_flaeche(schild, bvh, nr, (-d * x, front, z), gross, blick, mat, feinheit=fein, enge=enge)
        if fz.d.get('nummer_seite'):
            u, z, gross, mat = fz.d['nummer_seite']
            for s in (-1, 1):
                text_auf_flaeche(schild, bvh, nr, (s * 3.0, k.y(u), z), gross, (-s, 0, 0), mat, feinheit=fein, enge=enge)
        if not fest:
            k.schilder.append(("Nummer", nr, schild))
    if fz.d.get('wagenname') and bug:
        nr, text, u, z, gross = fz.d['wagenname']
        schild = Netz()
        for s in (-1, 1):
            text_auf_flaeche(schild, bvh, text, (s * 3.0, k.y(u), z), gross, (-s, 0, 0), 'schwarz', feinheit=3, schrift="KaushanScript-Regular.ttf", neigung=0.12)
        k.schilder.append(("Wagenname", nr, schild))
    if w.get('kupplung') and not kopf.eben:         # Öffnung der Bugschürze
        k.quader((0, k.y0 + d * 0.13, 0.52), (0.62, 0.30, 0.36), 'schwarz')
    return lichter


def baue_tueren(fz, k, wagen):
    """Ein Objekt je Türblatt; Origin unten an der Führungskante am äußeren Türrand."""
    h = k.h
    z1, z2 = h['schwelle'] + 0.012, h['fenster_o'] - 0.012
    for s in fz.d.get('tuerseiten', 'R'):
        vz = -1 if s == 'R' else 1
        for u, breite, blaetter in sorted(k.tueren, key=lambda t: k.y(t[0])):
            y_mitte = k.y(u)
            tuer = fz.nummer("Tuer")
            for i in range(blaetter):
                y1 = y_mitte - breite / 2 + breite * i / blaetter + 0.006
                y2 = y_mitte - breite / 2 + breite * (i + 1) / blaetter - 0.006
                # Führungskante: außen am Türrand, bei einflügeligen Türen hinten
                kante = y1 if blaetter == 2 and i == 0 else y2
                blatt = Netz()
                vorn, hinten = ([Vector((vz * (k.breite(z) - t), y, z)) for y, z in
                                 ((y1, z1), (y2, z1), (y2, z2), (y1, z2))] for t in (0.004, 0.044))
                blatt.loft([hinten, vorn], fz.d['tuerfarbe'])
                zg = fz.d.get('tuerglas_u') or (h['fenster_u'] if 'rahmen' in h else h['schwelle'] + 0.42)
                for innen in (False, True):            # außen Fenster, innen offener Ausschnitt
                    wand = max(blatt.bm.faces, key=lambda f: f.calc_center_median().x * vz
                               * (-1 if innen else 1))
                    schnitt = bmesh.ops.bisect_plane(
                        blatt.bm, geom=[wand, *wand.edges, *wand.verts], dist=1e-5,
                        plane_co=(0, 0, zg - 0.04), plane_no=(0, 0, 1))['geom']
                    oben = max((g for g in schnitt if isinstance(g, bmesh.types.BMFace)),
                               key=lambda f: f.calc_center_median().z)
                    if innen:
                        bmesh.ops.inset_region(blatt.bm, faces=[oben], thickness=0.075,
                                               use_boundary=True, use_even_offset=True)
                        blatt.bm.faces.remove(oben)
                    else:
                        blatt.fenster([oben], rand=0.075, radius=0.05, tiefe=0.008)
                if 'tuerfarbe_unten' in fz.d:
                    blatt.farbschnitt((0, 0, h['rahmen'] if 'rahmen' in h else 0.45), (0, 0, -1),
                                      fz.d['tuerfarbe'], fz.d['tuerfarbe_unten'])
                if fz.d.get('tuer_sprosse'):           # teilt die Scheibe in zwei schmale Fenster (Falttür)
                    ym = (y1 + y2) / 2
                    x = vz * (k.breite((zg + z2) / 2) - 0.002)
                    blatt.quader((x, ym, (zg + z2) / 2 - 0.02), (0.012, 0.075, z2 - zg - 0.06), fz.d['tuerfarbe'])
                name = fz.nummer("Door")
                ursprung = Vector((vz * k.breite(z1), kante, z1))
                fz.aus_netz(name, blatt, ursprung, wagen)
                fz.notiere(name, wagen=wagen.name, tuer=int(tuer[-2:]), blatt=i + 1,
                           seite="rechts" if s == 'R' else "links", origin=ursprung,
                           tuermitte=Vector((vz * k.breite(z1), y_mitte, z1)),
                           blattbreite_m=y2 - y1, oeffnet_y=-1 if kante == y1 else 1)


def baue_fahrerstand(fz, k, wagen):
    """Pult, Sitz, Hebel, Anzeigen und Rückwand; Origin unter dem Fahrersitz."""
    t, d = Netz(), k.richtung
    z = k.h['boden'] if 'rahmen' in k.h else k.h['boden'] + 0.22
    pult = fz.d.get('pult') or max(0.42, k.kopf.ruecksprung(1.1) + (0.55 if k.kopf.eben else 0.80))
    sitz = pult + 0.95
    wand = max(sitz + 0.42, k.kopf.tiefe)

    def q(x, u, zz, gx, gu, gz, mat):
        t.quader((x, k.y(u), z + zz), (gx, gu, gz), mat)

    q(0, (pult - 0.25 + wand) / 2, -0.03, 1.36, wand - pult + 0.25, 0.06, 'innen')
    y1, y2 = k.y(pult - 0.22), k.y(pult + 0.24)
    t.prisma([(y1, z), (y2 - d * 0.12, z), (y2 - d * 0.12, z + 0.62), (y2, z + 0.68),
              (y2, z + 0.74), (y1, z + 0.86)], -0.60, 0.60, 'x', 'dunkelgrau')
    q(-0.30, pult + 0.02, 0.90, 0.34, 0.05, 0.20, 'schwarz')         # Bildschirme
    q(0.12, pult + 0.02, 0.90, 0.34, 0.05, 0.20, 'schwarz')
    for i in range(5):                                              # Taster
        q(-0.44 + i * 0.10, pult + 0.17, 0.765, 0.035, 0.035, 0.02,
          ('licht_orange', 'metall', 'metall', 'licht_rot', 'metall')[i])
    t.stab((0.40, k.y(pult + 0.12), z + 0.74), (0.40, k.y(pult + 0.08), z + 0.92), 0.014, 'metall')
    t.stab((0.40, k.y(pult + 0.08), z + 0.91), (0.40, k.y(pult + 0.08), z + 0.97), 0.028,
           'schwarz', segmente=10)                                  # Fahrhebel
    t.stab((0, k.y(sitz), z), (0, k.y(sitz), z + 0.42), 0.05, 'metall')
    q(0, sitz, 0.46, 0.48, 0.46, 0.10, 'polster')
    q(0, sitz + 0.24, 0.83, 0.46, 0.09, 0.66, 'polster')
    q(0, sitz + 0.25, 1.24, 0.26, 0.07, 0.16, 'polster')
    q(0, wand, 0.52, 1.50, 0.04, 1.04, 'hellgrau')                  # Rückwand mit Glas
    q(0, wand, 1.35, 1.50, 0.015, 0.62, 'glas')
    name = fz.einmalig("Cockpit_Interior")
    ursprung = Vector((0, k.y(sitz), 0))
    fz.aus_netz(name, t, ursprung, wagen)
    fz.notiere(name, wagen=wagen.name, origin=ursprung,
               augpunkt=Vector((0, k.y(sitz - 0.05), z + 1.22)))


def baue_kupplung(fz, k, wagen, ueberstand):
    """Scharfenbergkupplung; ihre Kuppelebene liegt ueberstand vor der Stirn."""
    t, d = Netz(), -k.richtung                         # d zeigt vom Fahrzeug weg
    z, y_kopf = 0.41 if fz.d.get('schaku') else 0.52, k.y0 + d * ueberstand
    y_bolzen = k.y0 - d * 0.46

    def ring(y, b, h, mitte=0.03, rund=0.035):
        return [Vector((x, y, z + mitte + zz)) for x, zz in rechteck(b, h, rund)]

    if fz.d.get('schaku'):
        # Erfurter Combino, nach einem Foto der Wagen 713 und 723 (Bernd Kittendorf, 2014): wuchtiger Kopf, über der Kupplung des
        # vorderen Wagens eine schwarze Plane, darunter hängt das Kabel. Mitte rund 0,43 m über der Schiene. Maße geschätzt.
        t.stab((0, y_bolzen, z - 0.12), (0, y_bolzen, z + 0.14), 0.10, 'fahrwerk', segmente=14)
        t.loft([ring(y_bolzen, 0.24, 0.18, 0.0), ring(y_kopf - d * 0.34, 0.26, 0.20, 0.01), ring(y_kopf - d * 0.24, 0.46, 0.28),
                ring(y_kopf - d * 0.05, 0.54, 0.33), ring(y_kopf - d * 0.05, 0.58, 0.36), ring(y_kopf, 0.58, 0.36)], 'fahrwerk')
        t.drehen([(0, 0), (0.115, 0), (0.095, 0.03), (0.03, 0.10), (0, 0.10)], 'metall', (d * 0.14, y_kopf, z + 0.06), (0, d, 0), 18)
        t.drehen([(0.07, 0.001), (0.13, 0.001), (0.13, 0.014), (0.07, 0.004)], 'metall', (-d * 0.14, y_kopf, z + 0.06), (0, d, 0), 18)
        if d > 0:       # Plane, faltig und nach unten durchhängend
            t.loft([ring(y_kopf - d * tief, b, h, m, 0.09) for tief, b, h, m in
                    ((0.94, 0.50, 0.27, 0.04), (0.80, 0.56, 0.33, 0.01), (0.66, 0.53, 0.29, 0.04), (0.53, 0.60, 0.36, 0.0), (0.42, 0.57, 0.32, 0.04), (0.30, 0.66, 0.38, 0.0), (0.21, 0.63, 0.35, 0.03), (0.11, 0.68, 0.41, 0.0), (0.03, 0.65, 0.38, 0.02),
                     (-0.02, 0.60, 0.37, 0.03))], 'gummi')
        else:
            for s in (-1, 1):
                t.rohr([(s * 0.25, y_kopf + 0.02 + 0.60 * i / 10, z - 0.06 - 0.10 * math.sin(math.pi * i / 10)) for i in range(11)], 0.022, 'gummi', 7)
        name = fz.nummer("Coupler")
        ursprung = Vector((0, y_bolzen, z))
        fz.aus_netz(name, t, ursprung, wagen)
        fz.notiere(name, wagen=wagen.name, origin=ursprung, kuppelebene=Vector((0, y_kopf, z)))
        return

    t.stab((0, y_bolzen, z - 0.10), (0, y_bolzen, z + 0.12), 0.07, 'fahrwerk', segmente=12)
    t.stab((0, y_bolzen, z), (0, y_kopf - d * 0.14, z), 0.05, 'fahrwerk', segmente=12)
    t.stab((0, y_bolzen + d * 0.14, z), (0, y_bolzen + d * 0.32, z), 0.085, 'fahrwerk',
           segmente=12)
    t.loft([ring(y_kopf - d * 0.16, 0.19, 0.17), ring(y_kopf - d * 0.09, 0.32, 0.23),
            ring(y_kopf, 0.36, 0.26)], 'fahrwerk')
    # Kegel und Trichter liegen drehsymmetrisch, zwei gleiche Köpfe greifen ineinander
    t.drehen([(0, 0), (0.075, 0), (0.06, 0.02), (0.02, 0.07), (0, 0.07)], 'metall',
             (d * 0.085, y_kopf, z + 0.05), (0, d, 0), 14)
    t.drehen([(0.045, 0.001), (0.085, 0.001), (0.085, 0.012), (0.045, 0.004)], 'metall',
             (-d * 0.085, y_kopf, z + 0.05), (0, d, 0), 14)
    t.quader((0, y_kopf - d * 0.09, z - 0.15), (0.24, 0.16, 0.11), 'fahrwerk')
    name = fz.nummer("Coupler")
    ursprung = Vector((0, y_bolzen, z))
    fz.aus_netz(name, t, ursprung, wagen)
    fz.notiere(name, wagen=wagen.name, origin=ursprung, kuppelebene=Vector((0, y_kopf, z)))


def rad_mesh(fz, vz):
    """Rad mit Spurkranz; vz = -1 rechts, +1 links. Ursprung in der Radmitte."""
    schluessel = ('rad', vz)
    if schluessel not in fz.vorlagen:
        r, t = fz.d['rad'], Netz()
        x0 = vz * -0.027                               # Rückenfläche des Spurkranzes
        profil = [(0, 0), (r + 0.010, 0), (r + 0.022, 0.012), (r + 0.010, 0.026), (r, 0.030),
                  (r, 0.108), (r - 0.05, 0.112), (r - 0.07, 0.078), (0.11, 0.070),
                  (0.10, 0.118), (0, 0.118)]
        breit = fz.d.get('radbreite', 1.0)
        if breit != 1.0:                               # volle Radscheibe, breiter Radreifen
            profil = [(a, b if b <= 0.030 else b * breit) for a, b in profil]
            profil[7] = (r - 0.07, 0.100 * breit)
            profil[8] = (0.11, 0.100 * breit)
        t.drehen(profil, 'fahrwerk', (x0, 0, 0), (vz, 0, 0), 28)
        for f in t.bm.faces:                           # blanke Lauffläche
            if abs(f.calc_center_median().yz.length - r) < 0.006:
                f.material_index = t.mi('metall')
        for i in range(5):
            w = 2 * math.pi * i / 5
            p = Vector((x0 + vz * 0.112 * breit, 0.075 * math.cos(w), 0.075 * math.sin(w)))
            t.stab(p, p + Vector((vz * 0.014, 0, 0)), 0.012, 'metall', segmente=5)
        fz.vorlagen[schluessel] = t.mesh("Rad_rechts" if vz < 0 else "Rad_links")
    return fz.vorlagen[schluessel]


def rahmen_mesh(fz, achsen, angetrieben):
    """Drehgestellrahmen mit Federn, Motoren und Schienenbremsen; Ursprung mittig, Z = 0."""
    schluessel = ('rahmen', achsen, angetrieben)
    if schluessel in fz.vorlagen:
        return fz.vorlagen[schluessel]
    t, r = Netz(), fz.d['rad']
    a = fz.d['achsstand'] / 2 if achsen == 2 else 0.0
    halb, xr = fz.d['spur'] / 2, fz.d['spur'] / 2 + 0.165
    hochflur = 'rahmen' in fz.d['hoehen']
    for s in (-1, 1):
        x1, x2 = s * (xr - 0.04), s * (xr + 0.04)
        if achsen == 2:
            t.prisma([(-a - 0.18, r + 0.22), (-a + 0.18, r + 0.22), (-0.46, r + 0.10),
                      (0.46, r + 0.10), (a - 0.18, r + 0.22), (a + 0.18, r + 0.22),
                      (a + 0.18, r + 0.14), (a - 0.20, r + 0.12), (0.40, r - 0.06),
                      (-0.40, r - 0.06), (-a + 0.20, r + 0.12), (-a - 0.18, r + 0.14)],
                     x1, x2, 'x', 'fahrwerk')
            t.quader((s * (halb + 0.035), 0, 0.085), (0.07, 0.86, 0.09), 'fahrwerk')
            for y in (-0.12, 0.12):                    # Sekundärfedern
                t.stab((s * (xr + 0.01), y, r + 0.08), (s * (xr + 0.01), y, r + 0.28), 0.065,
                       'metall', segmente=12)
        else:
            t.quader((s * xr, 0, r + 0.16), (0.08, 0.80, 0.10), 'fahrwerk')
        for y in sorted({-a, a}):                              # Achslager und Primärfedern
            t.quader((s * xr, y, r), (0.13, 0.20, 0.17), 'fahrwerk')
            t.stab((s * (xr + 0.06), y, r), (s * (xr + 0.095), y, r), 0.062, 'metall', segmente=12)
            t.stab((s * xr, y, r + 0.07), (s * xr, y, r + 0.17), 0.05, 'metall', segmente=10)
    for y in ((-0.34, 0.34) if achsen == 2 else (-0.30, 0.30)):
        # Quertraverse; unter einem ebenen Gang liegt sie tiefer als der Boden
        t.quader((0, y, 0.25 if fz.d.get('gang_eben') is True or fz.d.get('gang_eben') and not angetrieben else r + 0.05), (2 * xr, 0.10, 0.12), 'fahrwerk')
    if hochflur:                                       # durchgehende Achsen, Längsmotoren
        t.quader((0, 0, r + 0.32), (2 * xr + 0.12, 0.32, 0.08), 'fahrwerk')
        for y, s in ((-a, -1), (a, 1)):
            t.stab((-xr, y, r), (xr, y, r), 0.05, 'metall', segmente=10)
            t.stab((s * 0.16, y * 0.88, r), (s * 0.16, y * 0.16, r + 0.02), 0.15, 'fahrwerk',
                   segmente=14)
    elif angetrieben:                                  # Motoren längs außen am Rahmen
        for s in (-1, 1):
            t.stab((s * (xr + 0.02), -0.36, r - 0.02), (s * (xr + 0.02), 0.36, r - 0.02), 0.115,
                   'fahrwerk', segmente=14)
    fz.vorlagen[schluessel] = t.mesh(f"Fahrwerk_{achsen}achsig_{'T' if angetrieben else 'L'}")
    return fz.vorlagen[schluessel]


def baue_fahrwerk(fz, s, wagen, achsen, angetrieben):
    """Bogie_XX mit einzeln drehbaren Rädern."""
    name, y = fz.nummer("Bogie"), fz.y(s)
    obj = fz.objekt(name, rahmen_mesh(fz, achsen, angetrieben), (0, y, 0), fz.wurzel)
    a, r, halb = fz.d['achsstand'] / 2, fz.d['rad'], fz.d['spur'] / 2
    raeder = []
    for dy in ((-a, a) if achsen == 2 else (0.0,)):
        for vz in (-1, 1):
            rad = fz.nummer("Wheel")
            fz.objekt(rad, rad_mesh(fz, vz), (vz * halb, y + dy, r), obj)
            raeder.append(rad)
    fz.notiere(name, wagen=wagen, origin=Vector((0, y, 0)), achsen=achsen,
               achsstand_m=2 * a if achsen == 2 else 0.0, raddurchmesser_m=2 * r,
               angetrieben=angetrieben, raeder=raeder)
    for rad in raeder:
        fz.notiere(rad, fahrwerk=name, origin=fz.orte[rad])


def baue_faltenbalg(fz, s, vorn, hinten):
    """Bellows_XX zwischen zwei Wagenkästen; Origin im Gelenkpunkt."""
    t, y, h = Netz(), fz.y(s), fz.d['hoehen']
    unten = min(h['schwelle'] + 0.04, 0.46, h['boden'] - 0.10)        # unter der Übergangsplatte
    oben, hb = h['traufe'] + 0.10, fz.d['breite'] / 2 - 0.09
    falten = 7
    l = BALG                                           # endet an den Stirnwänden, sonst steht er als dunkle Linie in den Fahrgastraum

    def ring(yy, einzug):
        return [Vector((x, y + yy, (unten + oben) / 2 + z)) for x, z in
                rechteck(2 * (hb - einzug), oben - unten - 2 * einzug, 0.22)]

    ringe = [ring(-l / 2 + l * i / (2 * falten), 0.0 if i % 2 else 0.06)
             for i in range(2 * falten + 1)]
    flaechen = t.loft(ringe, 'gummi', deckel=False)
    t.bm.normal_update()
    if max(flaechen, key=lambda f: f.calc_center_median().x).normal.x < 0:
        bmesh.ops.reverse_faces(t.bm, faces=flaechen)
    x = 0.86                                           # Übergangsplatte, breiter als der Durchgang
    t.quader((0, y, h['boden'] - 0.015), (2 * x, l + 0.02, 0.03), 'innen')
    name = fz.nummer("Bellows")
    fz.aus_netz(name, t, (0, y, 0), fz.wurzel)
    fz.notiere(name, wagen_vorn=vorn, wagen_hinten=hinten, origin=Vector((0, y, 0)),
               laenge_m=BALG)


# Spitze gegenüber dem Fuß, abgesenkt: (nach hinten, nach oben). Damit liegen beide Arme und die Wippe flach auf.
SENKLAGE = (-0.28, 0.045)


def baue_stromabnehmer(fz, y, z_dach, wagen, gehoben):
    """Einholm-Stromabnehmer aus vier Teilen mit Origins in den Knickgelenken."""
    l1, l2 = 1.28, 1.56
    fuss = Vector((0, y - 0.25, z_dach + 0.27))
    kopf = Vector((0, y - 0.05, FAHRDRAHT_Z - 0.10)) if gehoben else \
        fuss + Vector((0, *SENKLAGE))
    sehne = kopf - fuss
    a = (l1 ** 2 - l2 ** 2 + sehne.length ** 2) / (2 * sehne.length)
    hoehe2 = l1 ** 2 - a ** 2
    if hoehe2 <= 0:
        raise ValueError("Stromabnehmer erreicht die Fahrdrahthöhe nicht")
    e = sehne.normalized()
    knie = fuss + e * a + Vector((0, e.z, -e.y)) * math.sqrt(hoehe2)

    basis, unterarm, oberarm, wippe = Netz(), Netz(), Netz(), Netz()
    quer, hoch = Vector((1, 0, 0)), Vector((0, 0, 1))
    rahmen_z = z_dach + 0.165
    # Grundrahmen aus schmalen Rohren auf vier Rippenisolatoren
    ecken = [Vector((sx * 0.37, y + dy, rahmen_z)) for sx, dy in ((-1, -0.50), (1, -0.50), (1, 0.50), (-1, 0.50))]
    for p1, p2 in zip(ecken, ecken[1:] + ecken[:1]):
        basis.stab(p1, p2, 0.017, 'metall')
    for e4 in ecken:
        rippen = [(0.030, 0.0), (0.030, 0.045)]
        for i in range(3):
            rippen += [(0.026, 0.050 + i * 0.028), (0.046, 0.060 + i * 0.028), (0.026, 0.070 + i * 0.028)]
        basis.drehen([(0, -0.05), (0.036, -0.05)] + rippen + [(0.020, 0.150), (0, 0.150)], 'dach',
                     (e4.x, e4.y, z_dach), hoch, 10)
    lager = [fuss + quer * s * 0.17 for s in (-1, 1)]
    basis.stab((-0.37, fuss.y, rahmen_z), (0.37, fuss.y, rahmen_z), 0.017, 'metall')
    for l in lager:                                    # Lagerböcke der Hauptwelle
        basis.prisma([(fuss.y - 0.070, rahmen_z), (fuss.y + 0.070, rahmen_z), (fuss.y + 0.024, fuss.z + 0.026),
                      (fuss.y - 0.024, fuss.z + 0.026)], l.x - 0.007, l.x + 0.007, 'x', 'fahrwerk')
    basis.stab((-0.37, y + 0.30, rahmen_z), (0.37, y + 0.30, rahmen_z), 0.013, 'metall')
    # Senkantrieb mit Hubstange, daneben die Hubfeder
    basis.stab((0.10, y + 0.34, rahmen_z + 0.045), (0.10, y + 0.02, rahmen_z + 0.045), 0.030, 'fahrwerk', segmente=12)
    basis.stab((0.10, y + 0.02, rahmen_z + 0.045), (0.10, fuss.y + 0.03, fuss.z - 0.045), 0.009, 'metall')
    feder = [(0, 0.0), (0.014, 0.0)]
    for i in range(9):
        feder += [(0.016, 0.006 + i * 0.036), (0.027, 0.020 + i * 0.036), (0.016, 0.034 + i * 0.036)]
    basis.drehen(feder + [(0.014, 0.34), (0, 0.34)], 'metall', (-0.10, y - 0.04, rahmen_z + 0.045), (0, 1, 0), 10)
    for x in (-0.20, 0.20):                            # Auflager der abgesenkten Arme
        basis.stab((x, y + 0.50, rahmen_z), (x, y + 0.50, rahmen_z + 0.050), 0.010, 'gummi')
    basis.rohr([Vector((-0.37, y + 0.44, rahmen_z)), Vector((-0.43, y + 0.46, rahmen_z - 0.02)),
                Vector((-0.45, y + 0.47, z_dach + 0.02)), Vector((-0.45, y + 0.47, z_dach - 0.05))], 0.009, 'gummi', 6)

    # Unterarm: ein schlankes, zum Knie verjüngtes Rohr, darunter die dünne Kuppelstange
    r1 = (knie - fuss).normalized()
    n1 = Vector((0, r1.z, -r1.y))                      # senkrecht zum Arm, vom Kopf weg
    unterarm.stab(lager[0], lager[1], 0.019, 'metall', segmente=12)
    unterarm.stab(fuss, knie, 0.032, 'metall', radius2=0.022, segmente=12)
    for s in (-1, 1):                                  # Knotenbleche am Fuß
        unterarm.stab(fuss + quer * s * 0.13, fuss + r1 * 0.24, 0.011, 'metall')
    stange = [fuss + n1 * 0.075 + quer * 0.055, knie + n1 * 0.055 - r1 * 0.02 + quer * 0.055]
    unterarm.stab(*stange, 0.0085, 'fahrwerk')
    for q in stange:
        unterarm.stab(q - quer * 0.016, q + quer * 0.016, 0.016, 'fahrwerk')
    unterarm.stab(knie - quer * 0.085, knie + quer * 0.085, 0.013, 'metall')
    for s in (-1, 1):                                  # Gabel am Knie
        unterarm.stab(knie + quer * s * 0.040 - quer * 0.004, knie + quer * s * 0.040 + quer * 0.004, 0.034, 'fahrwerk', segmente=12)

    # Oberarm: zwei dünne Rohre, die sich zur Wippe öffnen, mit Querstreben und Führungsstange
    r2 = (kopf - knie).normalized()
    n2 = Vector((0, r2.z, -r2.y))
    holm = lambda s, f: knie.lerp(kopf, f) + quer * s * (0.065 + 0.215 * f)
    for s in (-1, 1):
        oberarm.stab(holm(s, 0), holm(s, 1), 0.0150, 'metall', radius2=0.0115)
        oberarm.stab(holm(s, 0) - quer * 0.014, holm(s, 0) + quer * 0.014, 0.026, 'fahrwerk', segmente=12)
    for f in (0.30, 0.66):
        oberarm.stab(holm(-1, f), holm(1, f), 0.0075, 'metall', segmente=6)
    oberarm.stab(holm(-1, 0.30), holm(1, 0.66), 0.0055, 'metall', segmente=6)
    oberarm.stab(holm(1, 0.30), holm(-1, 0.66), 0.0055, 'metall', segmente=6)
    oberarm.stab(knie + n2 * 0.045, kopf + n2 * 0.040, 0.0060, 'fahrwerk', segmente=6)
    litze = [knie + quer * 0.10 + r2 * (0.10 * math.cos(w)) - r1 * (0.10 * math.sin(w)) + n2 * 0.02 for w in
             (math.pi / 2 * i / 6 for i in range(7))]
    oberarm.rohr(litze, 0.0055, 'gummi', 5)            # Strombrücke am Knie

    # Wippe: zwei schmale Schleifleisten in Alu-Trägern, gefedert, mit rund gebogenen Hörnern
    wippe.stab(kopf - quer * 0.30, kopf + quer * 0.30, 0.0125, 'metall')
    for s in (-1, 1):
        mitte = kopf + quer * s * 0.30
        wippe.stab(mitte + Vector((0, -0.165, 0.028)), mitte + Vector((0, 0.165, 0.028)), 0.0090, 'metall')
        wippe.stab(mitte, mitte + hoch * 0.030, 0.014, 'fahrwerk')
        for dy in (-0.165, 0.165):                     # Federtöpfe
            wippe.stab(mitte + Vector((0, dy, 0.024)), mitte + Vector((0, dy, 0.066)), 0.0135, 'fahrwerk')
    for dy in (-0.165, 0.165):
        p = kopf + Vector((0, dy, 0))
        wippe.quader(p + hoch * 0.070, (1.08, 0.030, 0.012), 'metall')
        wippe.prisma([(p.y - 0.0165, p.z + 0.076), (p.y + 0.0165, p.z + 0.076), (p.y + 0.0125, p.z + 0.100),
                      (p.y - 0.0125, p.z + 0.100)], -0.50, 0.50, 'x', 'gummi')
        for s in (-1, 1):
            wippe.rohr([p + Vector((s * (0.50 + 0.28 * math.sin(w)), 0, 0.083 - 0.20 * (1 - math.cos(w)))) for w in
                        (math.pi / 2 * i / 8 for i in range(9))], 0.0095, 'metall', 7)
    for s in (-1, 1):                                  # Querverbindung der Hörner
        w = math.radians(50)
        p = kopf + Vector((s * (0.50 + 0.28 * math.sin(w)), 0, 0.083 - 0.20 * (1 - math.cos(w))))
        wippe.stab(p - Vector((0, 0.165, 0)), p + Vector((0, 0.165, 0)), 0.0065, 'metall', segmente=6)
    endung = fz.einmalig("Pantograph").replace("Pantograph", "")
    eltern = wagen
    for teil, netz, ort in (("Base", basis, Vector((0, y, z_dach))), ("LowerArm", unterarm, fuss),
                            ("UpperArm", oberarm, knie), ("Head", wippe, kopf)):
        name = f"Pantograph_{teil}{endung}"
        obj = fz.aus_netz(name, netz, ort, eltern)
        fz.notiere(name, wagen=wagen.name, eltern=eltern.name, origin=ort,
                   zustand="gehoben" if gehoben else "abgesenkt")
        eltern = obj


def baue_scherenstromabnehmer(fz, y, z_dach, wagen, gehoben):
    """Scherenstromabnehmer nach Fotos des Tw 001. Die hintere Hälfte heißt wie beim Einholm, die vordere ist ihr Spiegelbild
    (Pantograph_Front…). So kann die App beide Hälften gegenläufig falten. Maße angenähert."""
    rahmen_z = z_dach + 0.17
    fuss = Vector((0, y, rahmen_z + 0.03))
    oben_z = FAHRDRAHT_Z - 0.10
    weit = 0.78
    if not gehoben:     # Flach abgelegt: die Arme behalten ihre Länge, die Knie wandern nach außen.
        arm = math.hypot(weit - 0.08, (oben_z - fuss.z) / 2)
        oben_z = fuss.z + 0.10
        weit = 0.08 + math.sqrt(arm ** 2 - 0.05 ** 2)
    knie_z = (fuss.z + oben_z) / 2
    kopf = Vector((0, y, oben_z))
    basis, wippe = Netz(), Netz()
    unten, oben = {-1: Netz(), 1: Netz()}, {-1: Netz(), 1: Netz()}
    for x in (-0.55, 0.55):
        basis.stab((x, y - 0.75, rahmen_z), (x, y + 0.75, rahmen_z), 0.025, 'buegelrot')
        for dy in (-0.65, 0.65):
            basis.stab((x, y + dy, z_dach - 0.04), (x, y + dy, rahmen_z), 0.045, 'dach')
    for dy in (-0.75, 0.0, 0.75):
        basis.stab((-0.55, y + dy, rahmen_z), (0.55, y + dy, rahmen_z), 0.025, 'buegelrot')
    for s in (-1, 1):                          # vorderes und hinteres Knie
        k_ = Vector((0, y + s * weit, knie_z))
        for x in (-1, 1):
            unten[s].stab((x * 0.42, y + s * 0.08, fuss.z), (x * 0.34, k_.y, k_.z), 0.026, 'buegelrot')
            oben[s].stab((x * 0.34, k_.y, k_.z), (x * 0.14, y + s * 0.08, kopf.z), 0.020, 'buegelrot')
        unten[s].stab((-0.34, k_.y, k_.z), (0.34, k_.y, k_.z), 0.018, 'buegelrot')
        unten[s].stab((-0.42, y + s * 0.08, fuss.z), (0.34, k_.y, k_.z), 0.010, 'buegelrot')
    for dy in (-0.17, 0.17):                   # zwei Schleifleisten mit Hörnern
        p = kopf + Vector((0, dy, 0.06))
        wippe.quader(p, (1.10, 0.05, 0.03), 'fahrwerk')
        for s in (-1, 1):
            wippe.rohr([p + Vector((s * (0.55 + 0.28 * math.sin(w)), 0, -0.20 * (1 - math.cos(w))))
                        for w in (math.pi / 2 * i / 6 for i in range(7))], 0.014, 'metall', 7)
    for x in (-0.14, 0.14):
        wippe.stab((x, y - 0.17, kopf.z + 0.03), (x, y + 0.17, kopf.z + 0.03), 0.016, 'buegelrot')
    endung = fz.einmalig("Pantograph").replace("Pantograph", "")
    eltern = wagen
    stelle = lambda s, dy, hoch: Vector((0, y + s * dy, hoch))
    for teil, netz, ort in (("Base", basis, Vector((0, y, z_dach))), ("LowerArm", unten[1], stelle(1, 0.08, fuss.z)),
                            ("UpperArm", oben[1], stelle(1, weit, knie_z)), ("Head", wippe, stelle(1, 0.08, kopf.z)),
                            ("FrontLowerArm", unten[-1], stelle(-1, 0.08, fuss.z)), ("FrontUpperArm", oben[-1], stelle(-1, weit, knie_z))):
        name = f"Pantograph_{teil}{endung}"
        if teil == "FrontLowerArm":
            eltern = fz.objekte[f"Pantograph_Base{endung}"]
        obj = fz.aus_netz(name, netz, ort, eltern)
        fz.notiere(name, wagen=wagen.name, eltern=eltern.name, origin=ort,
                   zustand="gehoben" if gehoben else "abgesenkt")
        eltern = obj


def baue_zierde_001(fz, k, wagen_obj, w):
    """Längssicken, Wappen mit Flügeln und Stoßstange des Tw 001 als Aufsatzteile (angenähert nach Fotos)."""
    netz, d, L = Netz(), k.richtung, w['laenge']
    anfang = k.kopf.tiefe + 0.05 if k.kopf else 0.15
    belegt = sorted((u - b / 2 - 0.06, u + b / 2 + 0.06) for u, b, _ in k.tueren)
    frei, von = [], anfang
    for a, b in belegt:
        frei.append((von, a)); von = b
    frei.append((von, L - 0.22))
    erstes = True
    for a, b in frei:
        if b - a < 0.25:
            continue
        # vor der ersten Tür am Bug sitzt das Wappen statt der Sicken
        if w['art'] == 'bug' and erstes:
            erstes = False
            um = (a + b) / 2
            for s in (-1, 1):
                x = s * (k.breite(1.15) + 0.006)
                netz.quader((x, k.y(um), 1.13), (0.012, 0.15, 0.22), 'gold001')
                netz.quader((x + s * 0.007, k.y(um), 1.14), (0.006, 0.09, 0.15), 'rot001')
                for seite in (-1, 1):
                    for i, laenge in enumerate((0.30, 0.25, 0.19)):
                        netz.quader((x, k.y(um + seite * (0.08 + laenge / 2)), 1.20 - i * 0.045),
                                    (0.010, laenge, 0.028), 'gold001')
            continue
        erstes = False
        for s in (-1, 1):
            z = 0.97
            while z < 1.33:
                netz.quader((s * (k.breite(z) + 0.004), k.y((a + b) / 2), z), (0.014, b - a, 0.026), 'rot001')
                z += 0.065
    if w['art'] == 'bug':
        netz.quader((0, k.y0 + d * 0.085, 0.72), (1.94, 0.12, 0.16), 'dunkelgrau')
        # Zielkasten: dunkles Feld hinter der Anzeige
        netz.quader((0, k.y0 + d * (k.kopf.ruecksprung(2.54) + 0.012), 2.54), (1.30, 0.012, 0.21), 'schwarz')
        netz.quader((0, k.y0 + d * 0.10, 2.80), (0.16, 0.10, 0.07), 'metall')
    if netz.bm.verts:
        fz.aus_netz(fz.nummer("Zierde"), netz, Vector((0, k.y(L / 2), 0)), wagen_obj)
    else:
        netz.bm.free()


# =============================================================================
# 6. FAHRZEUGDATEN
# =============================================================================
# Maße in Metern. module: Längen von Gelenk zu Gelenk bzw. bis zur Fahrzeugspitze.
# tueren: je Modul [(Mitte u, Breite, Blätter), ...], fahrwerke: je Modul [(Mitte u, Achsen), ...],
# u zählt an beiden Enden vom Kopf aus, bei Mittelteilen vom vorderen Gelenk.
# farben: [(Bereich, z von, z bis, Material), ...], der letzte Treffer gilt.
#   Bereiche: alles | seite | kopf | stirn, auch als 'bug-stirn', 'heck-kopf' usw.
NIEDERFLUR = dict(unten=0.22, schwelle=0.32, fenster_u=1.00, fenster_o=2.40, traufe=2.80,
                  dach=3.12, einzug=0.42, geraete=3.50, boden=0.36)
HOCHFLUR = dict(unten=0.42, kopf_unten=0.62, rahmen=0.80, schwelle=0.42, fenster_u=1.42,
                fenster_o=2.46, traufe=2.68, dach=2.965, einzug=0.55, geraete=3.15, boden=0.90)
TATRA_ECKEN = [(0.8045, 0.830), (0.790, 0.915), (0.752, 0.970), (0.700, 0.994), (0.6545, 1.0),
               (0.273, 1.0)]


def lampen(x, z, **teile):
    """Lampenliste: rolle=(dx, dz, Form) relativ zur Grundposition."""
    return [(rolle.rstrip('0123456789'), x + dx, z + dz, form)
            for rolle, (dx, dz, form) in teile.items()]


# Aus Fotos gemessen: Seitenansicht von Wagen 1 und 2 in Cottbus bei Nacht, Fronten von 110 (Brandenburg) und 313 (Frankfurt).
# Maßstab ist die angenommene Dachkante bei 3,20 m. Schmale, stark gewölbte Front, daneben je ein farbiger Eckpfosten, das Zielfeld liegt
# schwarz über der Frontscheibe, die vier Scheinwerfer sitzen in der schwarzen Maske.
KOPF_FCB = Kopf(1.70, [(0.22, 0.05), (0.62, 0.0), (0.96, 0.02), (1.28, 0.09), (1.34, 0.21), (2.80, 0.54)], (1.34, 2.44),
                bogen=[(0.972, 0.18), (0.915, 0.34), (0.845, 0.50), (0.74, 0.66), (0.69, 0.717),
                       (0.62, 0.80), (0.50, 0.88), (0.36, 0.945), (0.20, 0.985), (0.08, 1.0)], s_front=0.62,
                dach=0.48, anzeige=(2.60, 0.14, 1.10), lampen=lampen(
                    0.55, 1.04, vorn1=(0, 0, (0.055,)), vorn2=(0, 0.16, (0.045,)),
                    hinten=(0, 0, (0.055,)), brems=(0, 0.16, (0.045,)),
                    blink=(-0.13, 0.08, (0.03, 0.10))) + [('spitze', 0.0, 2.98, (0.16, 0.040))])
KOPF_CLASSIC = Kopf(1.45, [(0.22, 0.12), (0.58, 0.0), (0.98, 0.03), (2.80, 0.44)], (1.12, 2.80),
                    p=2.8, q=2.4, dach=0.55, anzeige=(2.58, 0.15, 1.10), lampen=lampen(
                        0.62, 0.80, vorn1=(0, 0, (0.075,)), vorn2=(-0.17, 0, (0.055,)),
                        hinten=(0, 0, (0.070,)), brems=(-0.17, 0, (0.055,)),
                        blink=(0.17, 0, (0.050,))))
# Potsdamer Serien-Combino (5/7 Teile), nach ViP-Flyer 2016, S. 10–11,
# und Fotos der Wagen 410 und 415 vom 07.10.2026. Nur Form/Lage angenähert;
# keine Bildtexturen oder Zeichnungsdaten übernommen. Eigenes Modell der flachen, breiten
# geneigten Front mit gefasten Ecken und getrenntem Zielfeld über der Frontscheibe.
KOPF_COMBINO_POTSDAM = Kopf(
    1.18, [(0.22, 0.10), (0.58, 0.0), (1.15, 0.03), (2.47, 0.62), (2.80, 0.65)],
    (1.15, 2.47), dach=0.23, s_front=0.79,
    ecken=[(0.985, 0.54), (0.94, 0.83), (0.79, 1.0), (0.45, 1.0), (0.16, 1.0)],
    anzeige=(2.65, 0.17, 1.62), wischer=1,
    lampen=lampen(0.68, 0.88, vorn=(0, 0, (0.082,)), blink=(-0.16, -0.15, (0.052,)),
                  hinten=(0, 0, (0.070,)), brems=(-0.16, -0.15, (0.052,))) +
           [('spitze', 0.0, 2.90, (0.13, 0.069))])
KOPF_ADVANCED = Kopf(1.68, [(0.22, 0.20), (0.60, 0.0), (0.90, 0.05), (2.80, 0.86)], (1.00, 2.80),
                     p=2.7, q=2.2, dach=0.50, anzeige=(2.58, 0.15, 1.05), lampen=lampen(
                         0.62, 0.78, vorn1=(0, 0, (0.24, 0.085)), hinten=(0, 0, (0.24, 0.085)),
                         vorn2=(0, 0.11, (0.24, 0.030)), brems=(0, 0.11, (0.24, 0.045)),
                         blink=(0.17, 0.05, (0.06, 0.19))))
# Erfurter Combino Advanced nach Fotos (Wagen 654 und 701): flaches, breites Gesicht mit gerundeten Ecken,
# Frontscheibe nur leicht geneigt, unten eine vorstehende Schürze mit dunkler Stoßleiste. Maße angenähert.
KOPF_EF_ADVANCED = Kopf(1.05, [(0.22, 0.10), (0.50, 0.02), (0.68, 0.0), (1.05, 0.03), (2.47, 0.27), (2.80, 0.34)],
                        (1.15, 2.47), dach=0.30, s_front=0.79,
                        ecken=[(0.99, 0.46), (0.965, 0.70), (0.90, 0.88), (0.79, 0.975), (0.50, 1.0), (0.16, 1.0)],
                        anzeige=(2.65, 0.17, 1.50), lampen=KOPF_CLASSIC.lampen)
# Erfurter Combino Classic (713 bis 724) nach Fotos der Wagen 713/723 (Bernd Kittendorf, 2014) und 716 (trainspo.com, 2012): flache, kantige,
# stark geneigte Front, weiße Nase, beiderseits ein schmales schwarzes Band mit drei runden Linsen. Aus den Fotos geschätzt, etwa 5 cm genau.
# Welche Linse wofür leuchtet und dass das Heck gleich aussieht, ist angenommen.
KOPF_EF_CLASSIC = Kopf(1.05, [(0.22, 0.09), (0.44, 0.03), (0.74, 0.0), (1.22, 0.08), (2.80, 0.78)], (1.24, 2.80), dach=0.30, s_front=0.85,
                       ecken=[(0.99, 0.50), (0.97, 0.74), (0.925, 0.92), (0.85, 0.985), (0.50, 1.0), (0.16, 1.0)],
                       anzeige=(2.62, 0.17, 1.50), lichtband=(0.895, 1.005, 0.74, 1.21),
                       lampen=[('vorn', .95, 1.10, (.036,)), ('vorn', .95, .97, (.036,)), ('hinten', .95, 1.10, (.036,)), ('brems', .95, .97, (.036,)),
                               ('blink', .95, .84, (.036,)), ('spitze', 0., 2.755, (.043,))])
FARBEN_ERFURT_ADVANCED_STOSS = [('stirn', 0.50, 0.64, 'schwarz')]
# Basic, Serie 621–627: Foto Tw 622/624, schmalerer, nahezu flacher Kopf, orange
# LED-Anzeige seit der Sanierung, weiße Stirn und dunkler mittiger Stoßfänger.
# Eigenes Kopfmodell; Lage und Maße der Details sind foto-basierte Annahmen.
KOPF_EF_BASIC = Kopf(1.18, [(0.22, 0.13), (0.56, 0.0), (0.93, 0.02), (2.54, 0.48), (2.80, 0.52)],
                     (1.10, 2.49), p=5.0, q=2.3, dach=0.32, s_front=0.79,
                     anzeige=(2.65, 0.17, 1.50),
                     lampen=[('vorn', .71, .86, (.071,)), ('blink', .58, .69, (.050,)),
                             ('hinten', .71, .86, (.062,)), ('brems', .58, .69, (.050,)),
                             ('spitze', 0., 2.81, (.080, .055))])
KOPF_VARIO = Kopf(1.25, [(0.22, 0.10), (0.66, 0.0), (1.06, 0.0), (2.80, 0.56)], (1.16, 2.80),
                  p=5.0, q=2.8, dach=0.45, s_front=0.80, anzeige=(2.58, 0.16, 1.20), lampen=lampen(
                      0.70, 0.84, vorn1=(0, 0, (0.26, 0.10)), hinten=(0, 0, (0.26, 0.10)),
                      vorn2=(-0.26, 0, (0.16, 0.10)), brems=(-0.26, 0, (0.16, 0.10)),
                      blink=(0, 0.11, (0.26, 0.045))) + [('spitze', 0.0, 2.76, (0.044,))])
KOPF_TRAMLINK = Kopf(2.05, [(0.22, 0.28), (0.60, 0.0), (0.88, 0.05), (2.80, 1.06)], (1.00, 2.80),
                     p=2.6, q=2.0, dach=0.55, anzeige=(2.56, 0.15, 1.00), lampen=lampen(
                         0.62, 0.76, vorn1=(0, 0, (0.30, 0.060)), hinten=(0, 0, (0.30, 0.060)),
                         vorn2=(-0.02, 0.10, (0.30, 0.028)), brems=(-0.02, 0.10, (0.30, 0.040)),
                         blink=(0.02, -0.09, (0.26, 0.035))) + [('spitze', 0.0, 2.77, (0.044,))])
KOPF_TRAMLINK_VIP = Kopf(
    1.80, [(0.20, 0.06), (0.30, 0.0), (0.72, 0.10), (1.15, 0.18), (2.88, 0.60)], (1.15, 2.88),
    p=3.4, q=2.2, dach=0.35, anzeige=(2.74, 0.15, 1.05), lampen=lampen(
        0.72, 0.92, vorn1=(-0.09, 0, (0.055,)), blink=(0.05, 0, (0.055,)),
        hinten=(-0.09, 0, (0.055,)), brems=(-0.22, 0, (0.045,))) + [('spitze', 0.025, 2.91, (0.034, 0.028)), ('spitze', 0.075, 2.91, (0.034, 0.028))])
KOPF_MGT6D = Kopf(1.05, [(0.22, 0.08), (0.60, 0.0), (1.10, 0.0), (2.80, 0.30)], (1.20, 2.80),
                  p=4.2, q=2.8, dach=0.40, s_front=0.80, anzeige=(2.60, 0.16, 1.20), wischer=2,
                  lampen=lampen(0.66, 0.86, vorn=(0, 0, (0.080,)), hinten=(-0.19, 0.03, (0.045,)),
                                brems=(-0.19, -0.07, (0.045,)), blink=(0.17, 0, (0.050,))) + [('spitze', 0.0, 2.76, (0.14, 0.055))])
KOPF_KTNF6 = Kopf(1.0, [(0.42, 0.02), (0.80, 0.02), (0.81, 0.0), (1.42, 0.0), (2.68, 0.03)],
                  (1.42, 2.36), ecken=TATRA_ECKEN, s_front=0.6545, dach=0.55, wischer=2,
                  anzeige=(2.52, 0.14, 1.10), lampen=lampen(
                      0.52, 1.07, vorn=(-0.05, 0, (0.13, 0.17)), blink=(0.085, 0, (0.07, 0.17)),
                      hinten=(-0.09, 0, (0.07, 0.17)), brems=(0.0, 0, (0.07, 0.17))))
KOPF_KT4DM = Kopf(1.0, [(0.42, 0.10), (0.80, 0.10), (1.42, 0.0), (2.68, 0.24)], (1.42, 2.36),
                  ecken=TATRA_ECKEN, s_front=0.6545, dach=0.50, anzeige=(2.52, 0.15, 1.15),
                  lampen=lampen(0.51, 1.07, vorn1=(-0.075, 0, (0.062,)), vorn2=(0.075, 0, (0.062,)),
                                hinten=(-0.075, 0, (0.062,)), blink=(0.205, 0, (0.045, 0.13)),
                                brems=(0.075, 0, (0.062,))))

# Parklagen nach den Fahrzeugfotos in docs/wischer-referenzen.md.
# Je Wischer: zwei (oder ein) Lagerpunkte, Gelenkpunkt(e), Blattenden.
WISCHER_FCB = [(((.52, .035), (.57, .035)), ((.82, .53), (.85, .56)), ((.82, .035), (.85, .97)))]
WISCHER_TRAMLINK_VIP = [(((.49, .015), (.54, .015)), ((.90, .49), (.93, .53)), ((.92, .045), (.87, .83)))]
WISCHER_TRAMLINK_ERFURT = [(((.52, .02), (.57, .02)), ((.15, .52), (.18, .56)), ((.19, .12), (.10, .92)))]
WISCHER_VARIO = [(((.47, -.05), (.52, -.05)), ((.91, .36), (.94, .40)), ((.94, .10), (.94, .76)))]
WISCHER_MGT6D = [(((.53, .02), (.58, .02)), ((.91, .30), (.94, .33)), ((.94, .04), (.94, .61)))]
WISCHER_COMBINO_CLASSIC_EF = [(((.48, .015), (.52, .015)), ((.11, .38), (.14, .40)), ((.15, .09), (.10, .66)))]
WISCHER_COMBINO_ADVANCED_EF = [(((.38, .015), (.43, .015)), ((.08, .25), (.11, .28)), ((.10, .03), (.08, .78)))]
WISCHER_COMBINO_400 = [(((.47, .015), (.53, .015)), ((.15, .36), (.18, .40)), ((.19, .04), (.11, .63)))]
WISCHER_KTNF6_BRB = [
    (((.22, -.035), (.27, -.035)), ((.50, .47), (.54, .52)), ((.55, .10), (.51, .87))),
    (((.67, -.035), (.72, -.035)), ((.90, .47), (.94, .52)), ((.94, .10), (.90, .87))),
]
WISCHER_KTNF6_CB = [(((.38, -.10), (.43, -.10)), ((.10, .30), (.14, .34)), ((.15, .04), (.10, .48)))]
WISCHER_KT4DM_VIP = [(((.47, -.08), (.52, -.08)), ((.14, .33), (.18, .37)), ((.18, .04), (.13, .70)))]
# Belegte sichtbare Frontleuchten: Lage/Form angenähert, Schaltgruppen bleiben wie bisher.
FARBEN_ERFURT_CLASSIC = [('alles', 0.0, 9.0, 'weiss'), ('alles', 0.0, 0.25, 'dunkelgrau'), ('alles', 0.40, 0.46, 'karminrot'), ('seite', 1.00, 2.40, 'schwarz'), ('seite', 0.94, 1.00, 'karminrot'),
                         ('alles', 2.40, 9.0, 'karminrot'), ('kopf', 0.94, 2.80, 'karminrot'), ('stirn', 1.08, 1.22, 'weiss'), ('stirn', 1.22, 2.80, 'schwarz')]
LAMPEN_EF_CLASSIC = [('vorn', .72, .79, (.062,)), ('vorn', .76, .99, (.046,)),
                     ('blink', .76, .90, (.040,)), ('spitze', 0., 2.76, (.043,))]
LAMPEN_EF_ADVANCED = [('vorn', .68, .87, (.080,)), ('blink', .54, .71, (.050,)),
                      ('spitze', 0., 2.90, (.13, .055))]
LAMPEN_KTNF6_BRB = [('vorn', .57, 1.05, (.085,)), ('blink', .72, 1.05, (.042,)),
                    ('spitze', 0., 2.65, (.11, .05))]
LAMPEN_KTNF6_CB = [('vorn', .56, 1.07, (.13, .17)), ('blink', .66, 1.07, (.07, .17)),
                   ('spitze', 0., 2.65, (.12, .05))]
LAMPEN_KT4DM_VIP = [('vorn', .51, 1.07, (.14, .15)), ('blink', .68, 1.07, (.08, .15)),
                    ('spitze', 0., 2.65, (.12, .05))]



# --- Gruppe 1: Škoda ForCity Plus (gemeinsame Plattform) ----------------------
FCB = dict(gang_eben='mitte', wischer_layout=WISCHER_FCB, laenge=28.96, breite=2.30, spur=1.000, rad=0.30, achsstand=1.80, radkasten=2.70,
           hoehen=dict(NIEDERFLUR, geraete=3.60, dach=3.20, fenster_u=1.10), kopf=KOPF_FCB, tuerfarbe='schwarz', anzeige_led='led_weiss', schrift_feinheit=6, nummer_enge=0.88,
           module=[11.48, 6.00, 11.48], fahrwerke=[[(4.515, 2)], [(3.00, 2)], [(4.515, 2)]],
           laufwerke=(2,), buegel=(1, 3.00),
           tueren=[[(2.75, 0.80, 1), (7.35, 1.30, 2), (10.00, 1.30, 2)], [],
                   [(2.75, 0.80, 1), (7.35, 1.30, 2), (10.00, 1.30, 2)]])


def farben_fcb(grund, *eigene):
    """Farbschema der ForCity Plus: durchgehendes schwarzes Fensterband samt Türen, farbige Eckpfosten, schwarze Maske, Front und Heck gleich."""
    return [('alles', 0.0, 9.0, grund), ('alles', 1.10, 2.80, 'schwarz'), ('pfosten', 1.10, 2.80, grund), *eigene, ('stirn', 0.96, 9.0, 'schwarz')]


# --- Gruppe 2: Siemens Combino -------------------------------------------------
# Der Combino fährt allein ohne sichtbare Scharfenbergkupplung, nur in Doppeltraktion zwischen den Wagen.
COMBINO = dict(gang_eben=True, kupplung_nur_intern=True, breite=2.30, rad=0.30, achsstand=1.80, radkasten=2.60, hoehen=NIEDERFLUR,
               kopf=KOPF_CLASSIC)
COMBINO_TUER_KOPF = [(2.12, 0.80, 1)]
COMBINO_TUER_MITTE = [(1.72, 1.30, 2), (5.32, 1.30, 2)]
# Nach Fotos (Wagen 627 und 719): runde, geneigte Front, roter Rahmen um die Scheibe, weiße Nase, roter Zierstreifen.
FARBEN_ERFURT = [('alles', 0.0, 9.0, 'weiss'), ('alles', 0.0, 0.40, 'dunkelgrau'),
                 ('alles', 0.56, 0.66, 'karminrot'), ('seite', 1.00, 2.40, 'schwarz'),
                 ('alles', 2.40, 9.0, 'karminrot'), ('kopf', 1.05, 2.80, 'karminrot'),
                 ('stirn', 1.15, 2.80, 'schwarz')]
# Wagennummern in Erfurt nach Fotos von 645, 648, 701, 718 und 724: nur an den Seiten hinter der Front, schmale Ziffern über dem roten Streifen.
NUMMER_ERFURT = dict(schrift_feinheit=6, nummer_enge=0.80, nummer_seite=(0.85, 0.765, 0.15, 'dunkelgrau'))
ERFURT_3 = dict(COMBINO, **NUMMER_ERFURT, nummern=("713", "714"), kopf=KOPF_EF_CLASSIC, wischer_layout=WISCHER_COMBINO_CLASSIC_EF, laenge=20.04, spur=1.000, module=[6.50, 7.04, 6.50],
                fahrwerke=[[(4.25, 2)], [], [(4.25, 2)]], laufwerke=(), buegel=(1, 6.00),
                # Stromabnehmer nach Fotos der Wagen 701, 708 und 713 rund 1 m vor dem hinteren Gelenk (aus Fotos und Seitenzeichnung geschätzt).
                tueren=[COMBINO_TUER_KOPF, COMBINO_TUER_MITTE, COMBINO_TUER_KOPF],
                farben=FARBEN_ERFURT_CLASSIC, tuerfarbe='weiss', ziel="3 P+R Urbicher Kreuz", kupplung=0.50, schaku=True, klappe=0.74)
ERFURT_5 = dict(COMBINO, **NUMMER_ERFURT, nummern=("645",), wischer_layout=WISCHER_COMBINO_CLASSIC_EF, laenge=31.48, spur=1.000, module=[6.50, 7.04, 4.40, 7.04, 6.50],
                fahrwerke=[[(4.25, 2)], [], [(2.20, 2)], [], [(4.25, 2)]], laufwerke=(2,),
                buegel=(2, 2.20), farben=FARBEN_ERFURT, tuerfarbe='weiss', ziel="5 Zoopark",
                tueren=[COMBINO_TUER_KOPF, COMBINO_TUER_MITTE, [], COMBINO_TUER_MITTE,
                        COMBINO_TUER_KOPF])
# Teilung, Türen und Fahrwerke aus der Zeichnung in der Siemens-Broschüre MOUT-B10032-00-00AT gemessen, Genauigkeit etwa 5 cm.
POTSDAM_TUER_KOPF = [(1.62, 0.80, 1)]
POTSDAM_TUER_MITTE = [(2.03, 1.30, 2), (5.27, 1.30, 2)]
POTSDAM_COMBINO = dict(
    COMBINO, kopf=KOPF_COMBINO_POTSDAM, potsdam_wischer=True, laenge=30.52, spur=1.435, module=[5.90, 7.30, 4.12, 7.30, 5.90],
    fahrwerke=[[(3.82, 2)], [], [(2.06, 2)], [], [(3.82, 2)]], laufwerke=(2,), buegel=(2, 1.90),
    tueren=[POTSDAM_TUER_KOPF, POTSDAM_TUER_MITTE, [], POTSDAM_TUER_MITTE, POTSDAM_TUER_KOPF],
    tuerfarbe='vipgruen', ziel="99 Fontanestr.", nummern=("404",), schrift_feinheit=6, nummer_stirn=(0.0, 0.42, 0.13, 'weiss'), nummer_seite=(3.00, 0.42, 0.13, 'weiss'),
    farben=[('alles', 0.0, 9.0, 'weiss'), ('alles', 0.0, 0.62, 'dunkelgrau'),
            ('seite', 1.00, 2.40, 'schwarz'), ('kopf', 0.62, 2.80, 'vipgruen'),
            ('alles', 2.80, 9.0, 'weiss'), ('stirn', 1.15, 2.47, 'schwarz'),
            ('stirn', 2.48, 2.80, 'schwarz')],
    schnitte=[(art, (0, 2.95, 1.00), (0, -1.0, 0.55), 'weiss', 'vipgruen',
               lambda x, u, z: abs(x) > 0.95 and 1.4 < u < 4.2 and z < 2.81)
              for art in ('bug', 'heck')])
# Combino XL: hinter dem Fahrwerksteil mit dem Stromabnehmer sitzen zwei Teile des Avenio M, die etwa 16 cm höher sind.
AVENIO_M = dict(NIEDERFLUR, fenster_o=2.50, traufe=2.96, dach=3.28, geraete=3.66)
POTSDAM_COMBINO_XL = dict(
    POTSDAM_COMBINO, laenge=41.63, module=[5.90, 7.30, 4.12, 6.89, 4.22, 7.30, 5.90], hoehen_teil={3: AVENIO_M, 4: AVENIO_M},
    fahrwerke=[[(3.82, 2)], [], [(2.06, 2)], [], [(2.11, 2)], [], [(3.82, 2)]], laufwerke=(2, 3),
    tueren=[POTSDAM_TUER_KOPF, POTSDAM_TUER_MITTE, [], [(1.60, 1.30, 2), (5.29, 1.30, 2)], [], POTSDAM_TUER_MITTE, POTSDAM_TUER_KOPF],
    ziel="96 Campus Jungfernsee", nummern=("412",))

# --- Gruppe 3: weitere Niederflurbahnen ----------------------------------------
MGT6D = dict(
    gang_eben='mitte', wischer_layout=WISCHER_MGT6D,
    laenge=28.62, breite=2.30, spur=1.000, rad=0.30, achsstand=1.80, radkasten=2.60,
    hoehen=dict(NIEDERFLUR, geraete=3.377, dach=3.08), kopf=KOPF_MGT6D, module=[12.11, 4.40, 12.11],
    fahrwerke=[[(4.05, 2)], [(2.20, 1)], [(4.05, 2)]], laufwerke=(2,), buegel=(0, 8.05),
    tueren=[[(1.95, 0.80, 1), (6.45, 1.30, 2), (9.90, 1.30, 2)], [],
            [(1.95, 0.80, 1), (6.45, 1.30, 2), (9.90, 1.30, 2)]],
    tuerseiten='RL', zweirichter=True, tuerfarbe='verkehrsgruen', ziel="6 Hauptbahnhof",
    nummern=("103",), schrift_feinheit=6, nummer_stirn=(0.55, 0.47, 0.14, 'weiss'),      # Seite und Farbe nach Fotos von Wagen 103 mit Werbung, Höhe unter den Lampen angenommen
    farben=[('alles', 0.0, 9.0, 'beige'), ('alles', 0.0, 0.62, 'verkehrsgruen'),
            ('seite', 1.00, 2.40, 'schwarz'), ('kopf', 1.00, 2.40, 'schwarz'),
            ('alles', 2.80, 9.0, 'weiss'), ('alles', 2.62, 2.80, 'verkehrsgruen'),
            ('stirn', 1.10, 2.80, 'schwarz')])
VARIOBAHN = dict(
    gang_eben=True, wischer_layout=WISCHER_VARIO,
    laenge=29.97, breite=2.30, spur=1.435, rad=0.30, achsstand=1.80, radkasten=2.60,
    hoehen=NIEDERFLUR, kopf=KOPF_VARIO, module=[6.35, 6.50, 4.27, 6.50, 6.35],
    fahrwerke=[[(4.10, 2)], [], [(2.135, 2)], [], [(4.10, 2)]], laufwerke=(2,), buegel=(2, 2.135),
    tueren=[[(2.05, 0.80, 1)], [(1.60, 1.30, 2), (4.90, 1.30, 2)], [],
            [(1.60, 1.30, 2), (4.90, 1.30, 2)], [(2.05, 0.80, 1)]],
    tuerfarbe='hellgruen', ziel="92 Kirschallee", nummern=("425",), schrift_feinheit=6, nummer_stirn=(0.0, 0.45, 0.13, 'schwarz'),
    farben=[('alles', 0.0, 9.0, 'weiss'), ('alles', 0.0, 0.52, 'vipgruen'),
            ('alles', 0.52, 0.66, 'hellgruen'), ('seite', 1.00, 2.40, 'schwarz'),
            ('kopf', 1.00, 2.40, 'schwarz'), ('kopf', 0.66, 1.00, 'vipgruen'),
            ('kopf', 2.40, 2.80, 'vipgruen'), ('stirn', 0.0, 0.66, 'weiss'),      # Stoßfänger weiß nach Fotos von Wagen 425
            ('stirn', 1.06, 9.0, 'schwarz')])
TRAMLINK = dict(
    gang_eben=True, wischer_layout=WISCHER_TRAMLINK_ERFURT,
    laenge=42.49, breite=2.30, spur=1.000, rad=0.30, achsstand=1.80, radkasten=2.60,
    hoehen=dict(NIEDERFLUR, geraete=3.60, dach=3.18), kopf=KOPF_TRAMLINK,
    module=[6.90, 6.60, 4.30, 6.89, 4.30, 6.60, 6.90], laufwerke=(2, 3), buegel=(2, 2.15),
    fahrwerke=[[(4.62, 2)], [], [(2.15, 2)], [], [(2.15, 2)], [], [(4.62, 2)]],
    tueren=[[(2.72, 0.80, 1)], [(1.65, 1.30, 2), (4.95, 1.30, 2)], [],
            [(1.75, 1.30, 2), (5.14, 1.30, 2)], [], [(1.65, 1.30, 2), (4.95, 1.30, 2)],
            [(2.72, 0.80, 1)]],
    tuerfarbe='weiss', ziel="2 P+R Messe", nummern=("805",), schrift_feinheit=6, nummer_enge=0.80, nummer_seite=(1.05, 0.79, 0.17, 'dunkelgrau'),
    farben=[('alles', 0.0, 9.0, 'weiss'), ('alles', 0.0, 0.30, 'schwarz'),
            ('seite', 0.52, 0.64, 'rot'), ('kopf', 0.52, 0.64, 'rot'),
            ('alles', 1.00, 2.40, 'schwarz'), ('alles', 2.80, 9.0, 'rot'),
            ('kopf', 1.00, 2.80, 'rot'), ('stirn', 0.74, 2.80, 'schwarz')])  # Nase weiß, Maske schwarz (Wagen 801)
# Potsdam: Hauptmaße laut Stadler-Datenblatt TLViP0325d, Modulteilung, Türen, Fenster und Fahrwerke
# aus dessen Seitenansicht gemessen (auf etwa 2 cm). Angenommen sind Laufdrehgestell, Heck und Farbtöne.
TRAMLINK_BAND_ENDE = [[3.50, 4.26, 5.80, 6.56]]        # Endmodule, ab Fahrzeugende
TRAMLINK_BAND_FAHRWERK = [[0.74, 1.50, 3.04, 3.80]]
TRAMLINK_BAND_TUEREN = [[2.57, 3.53]]
TRAMLINK_VIP_TUEREN = [(1.62, 1.30, 2), (4.48, 1.30, 2)]
TRAMLINK_POTSDAM = dict(
    gang_eben=True, wischer_layout=WISCHER_TRAMLINK_VIP, anzeige_led='led_weiss',
    laenge=42.00, breite=2.30, spur=1.435, rad=0.3075, achsstand=1.76, radkasten=2.70,
    hoehen=dict(unten=0.20, schwelle=0.30, fenster_u=1.22, fenster_o=2.55, traufe=2.88, dach=3.38,
                einzug=0.30, geraete=3.61, boden=0.36), kopf=KOPF_TRAMLINK_VIP, pult=0.62,
    module=[7.31, 6.10, 4.54, 6.10, 4.54, 6.10, 7.31], laufwerke=(3,), buegel=(2, 2.27),
    fahrwerke=[[(5.04, 2)], [], [(2.27, 2)], [], [(2.27, 2)], [], [(5.04, 2)]],
    tueren=[[(2.49, 0.80, 1)], TRAMLINK_VIP_TUEREN, [], TRAMLINK_VIP_TUEREN, [],
            TRAMLINK_VIP_TUEREN, [(2.49, 0.80, 1)]],
    fenster=[TRAMLINK_BAND_ENDE, TRAMLINK_BAND_TUEREN, TRAMLINK_BAND_FAHRWERK, TRAMLINK_BAND_TUEREN,
             TRAMLINK_BAND_FAHRWERK, TRAMLINK_BAND_TUEREN, TRAMLINK_BAND_ENDE],
    tuerfarbe='schwarz', ziel="Potsdam", nummern=("441",), schrift_feinheit=6, nummer_stirn=(0.0, 0.93, 0.13, 'schwarz'),
    farben=[('alles', 0.0, 9.0, 'weiss'), ('kopf', 1.22, 2.55, 'schwarz'),
            ('stirn', 1.15, 3.30, 'schwarz')],
    schnitte=[('bug', (0, 3.09, 0), (0, -1, 0), 'weiss', 'vipgruen',
               lambda x, u, z: u < 7.0 and not (abs(x) < 0.83 and u < 1.0 and z < 1.2))])

# --- Gruppe 4: ČKD Tatra -------------------------------------------------------
KT4_TUEREN = [(2.55, 1.30, 2), (6.95, 1.30, 2)]
TATRA = dict(breite=2.20, rad=0.35, achsstand=1.90, radkasten=2.70, hoehen=HOCHFLUR)
KTNF6 = dict(
    TATRA, wischer_layout=WISCHER_KTNF6_BRB, bug_lampen=LAMPEN_KTNF6_BRB, laenge=26.00, spur=1.000, kopf=KOPF_KTNF6, module=[9.055, 7.89, 9.055],
    fahrwerke=[[(4.60, 2)], [(1.62, 1), (6.27, 1)], [(4.60, 2)]], laufwerke=(2, 3),
    buegel=(0, 4.60), tueren=[KT4_TUEREN, [(3.945, 1.30, 2)], KT4_TUEREN],
    hoehen_mitte=dict(NIEDERFLUR, unten=0.20, schwelle=0.30, fenster_u=1.05, fenster_o=2.46,
                      traufe=2.68, dach=2.965, einzug=0.55, geraete=3.15),
    tuerfarbe='beige', tuerfarbe_unten='verkehrsgruen', ziel="6 Hauptbahnhof",
    nummern=("183",), nummer_stirn=(0.0, 1.07, 0.15, 'schwarz'),
    nummer_seite=(1.45, 1.20, 0.13, 'schwarz'), kupplung=0.4525,
    farben=[('alles', 0.0, 9.0, 'beige'), ('alles', 0.0, 0.80, 'verkehrsgruen'),
            ('mitte', 0.45, 0.80, 'beige'), ('alles', 2.68, 2.80, 'verkehrsgruen'),
            ('alles', 2.80, 9.0, 'dach'), ('stirn', 1.36, 2.68, 'schwarz')],
    schnitte=[('mitte', (0, u, 1.00), (0, n, -1.25), 'beige', 'verkehrsgruen',
               lambda x, u, z, n=n: abs(x) > 0.9 and z < 1.06 and (u - 3.945) * n > 1.0)
              for u, n in ((0.31, -0.55), (7.58, 0.55))])
KT4DM = dict(
    TATRA, wischer_layout=WISCHER_KT4DM_VIP, bug_lampen=LAMPEN_KT4DM_VIP, laenge=18.11, spur=1.435, kopf=KOPF_KT4DM, module=[9.055, 9.055],
    fahrwerke=[[(4.60, 2)], [(4.60, 2)]], laufwerke=(), buegel=(0, 4.60),
    tueren=[KT4_TUEREN, KT4_TUEREN], tuerfarbe='weiss', ziel="92 Kirschallee",
    nummern=("161", "261"), nummer_stirn=(-0.45, 1.29, 0.10, 'schwarz'),
    nummer_seite=(1.45, 0.62, 0.15, 'schwarz'), kupplung=0.4525,
    farben=[('alles', 0.0, 9.0, 'weiss'), ('alles', 0.0, 0.80, 'hellgrau'),
            ('alles', 2.80, 9.0, 'dach'), ('stirn', 2.36, 2.68, 'schwarz'),
            ('bug-stirn', 2.68, 2.80, 'vipgruen'), ('bug-kopf', 2.68, 2.80, 'vipgruen')],
    schnitte=[('bug', (0, 0.60, 0.80), (0, -1.90, 4.10), 'weiss', 'vipgruen',
               lambda x, u, z: x < -0.71 and 0.80 < z < 2.69),
              ('bug', (0, 0.20, 1.42), (0, -1.26, 2.40), 'weiss', 'vipgruen',
               lambda x, u, z: x > 0.71 and 1.42 < z < 2.69),
              ('bug', (0.20, 0, 1.42), (-0.62, 0, 0.25), 'weiss', 'vipgruen',
               lambda x, u, z: abs(x) < 0.73 and u < 0.5 and 0.80 < z < 1.42)])

# --- Gruppe 5: Arbeitstriebwagen -----------------------------------------------
# Belegt sind Bauart, Baujahr, Farbe und Aufgabe (Wagenparklisten, siehe tools/vehicle_profiles.py) sowie die Hauptmaße der
# Bauarten. Kopfformen, Fensterteilung, Zubehör und Farbgrenzen sind Annahmen.
KOPF_T57 = Kopf(0.62, [(0.40, 0.06), (0.95, 0.0), (1.38, 0.0), (2.50, 0.10)], (1.38, 2.28), dach=0.42, s_front=0.62,
                ecken=[(0.94, 0.42), (0.86, 0.74), (0.76, 0.92), (0.62, 1.0), (0.273, 1.0)], wischer=1,
                anzeige=(2.39, 0.13, 0.80), lampen=lampen(
                    0.0, 1.02, vorn=(0.52, 0, (0.095,)), blink=(0.78, 0.0, (0.045,)), hinten=(0.60, -0.12, (0.05,)),
                    brems=(0.46, -0.12, (0.05,))))
T57 = dict(breite=2.20, rad=0.38, achsstand=3.20, radkasten=1.00, spur=1.000, laenge=10.90, einteilig=True, dachgeraete=False,
           zweirichter=True, einbahnlicht=True, kopf=KOPF_T57, module=[5.45, 5.45], fahrwerke=[[(5.45, 2)], []],
           hoehen=dict(unten=0.45, kopf_unten=0.45, rahmen=0.86, schwelle=0.45, fenster_u=1.38, fenster_o=2.28, traufe=2.50,
                       dach=3.00, einzug=0.60, geraete=3.115, boden=0.90),
           kaesten=[[(3.35, 4.35)], [(3.35, 4.35)]], laufwerke=(), buegel=(0, 4.60), tuerseiten='RL',
           tueren=[[(1.50, 1.00, 2)], [(1.50, 1.00, 2)]], tuerfarbe='orange', ziel="Dienstfahrt", kupplung=0.36, pult=0.42,
           nummer_stirn=(0.0, 1.10, 0.17, 'schwarz'), nummer_seite=(2.60, 1.12, 0.17, 'schwarz'))
FARBEN_ORANGE = [('alles', 0.0, 9.0, 'orange'), ('alles', 2.50, 9.0, 'dach'), ('stirn', 2.28, 2.50, 'schwarz')]
FARBEN_ORANGE_TATRA = [('alles', 0.0, 9.0, 'orange'), ('alles', 2.68, 9.0, 'dach'), ('stirn', 2.36, 2.68, 'schwarz')]
FARBEN_ROT_WEISS = [('alles', 0.0, 9.0, 'weiss'), ('alles', 0.0, 1.38, 'rot'), ('alles', 2.68, 9.0, 'dach')]
KT4D = dict(TATRA, laenge=18.11, spur=1.000, kopf=KOPF_KT4DM, module=[9.055, 9.055], fahrwerke=[[(4.605, 2)], [(4.605, 2)]],
            laufwerke=(), buegel=(0, 4.605), tueren=[KT4_TUEREN, KT4_TUEREN], ziel="Dienstfahrt",
            nummer_stirn=(-0.45, 1.29, 0.10, 'schwarz'), nummer_seite=(1.45, 0.62, 0.15, 'schwarz'), kupplung=0.4525)
T6A2 = dict(TATRA, laenge=14.50, spur=1.000, kopf=KOPF_KT4DM, module=[7.25, 7.25], einteilig=True,
            fahrwerke=[[(3.90, 2)], [(3.90, 2)]], laufwerke=(), buegel=[(0, 6.30), (1, 2.60)],
            tueren=[[(1.85, 1.30, 2), (7.25 - 0.70, 1.30, 2)], [(1.85, 1.30, 2)]], tuerfarbe='orange', ziel="Dienstfahrt",
            nummer_stirn=(-0.45, 1.29, 0.10, 'schwarz'), nummer_seite=(3.90, 1.20, 0.15, 'schwarz'), kupplung=0.421)
KOPF_SPF = Kopf(0.55, [(0.45, 0.04), (0.80, 0.0), (1.40, 0.0), (2.85, 0.16)], (1.40, 2.55), dach=0.20, s_front=0.80,
                ecken=[(0.97, 0.45), (0.93, 0.78), (0.87, 0.95), (0.80, 1.0), (0.30, 1.0)], wischer=2,
                anzeige=(2.70, 0.14, 1.00), lampen=lampen(
                    0.62, 0.98, vorn=(0, 0, (0.18, 0.13)), blink=(0.19, 0, (0.08, 0.13)), hinten=(0, 0, (0.12, 0.13)),
                    brems=(-0.14, 0, (0.12, 0.13))))
SPF60 = dict(breite=2.30, rad=0.33, achsstand=1.80, radkasten=2.55, spur=1.435, laenge=12.50, einteilig=True, zweirichter=True,
             einbahnlicht=True, kopf=KOPF_SPF, module=[6.25, 6.25], fahrwerke=[[(3.05, 2)], [(3.05, 2)]], laufwerke=(),
             hoehen=dict(unten=0.45, kopf_unten=0.45, rahmen=0.80, schwelle=0.45, fenster_u=1.45, fenster_o=2.40, traufe=2.85,
                         dach=3.12, einzug=0.28, geraete=3.40, boden=0.98),
             fenster=[[[1.75, 2.75]], [[1.75, 2.75]]], buegel=(0, 4.70), tuerseiten='RL',
             tueren=[[(1.15, 0.80, 1)], [(1.15, 0.80, 1)]], tuerfarbe='orange', ziel="Schienenpflege", kupplung=0.557, pult=0.42)
COMBINO_PROTOTYP = dict(
    COMBINO, wischer_layout=WISCHER_COMBINO_400, laenge=24.37, spur=1.435, module=[6.10, 7.05, 4.22, 7.00], zweirichter=True, einbahnlicht=True,
    fahrwerke=[[(3.92, 2)], [], [(2.11, 2)], [(3.92, 1)]], laufwerke=(3,), buegel=(2, 2.11), tuerseiten='RL',
    tueren=[COMBINO_TUER_KOPF, COMBINO_TUER_MITTE, [], [(2.12, 0.80, 1), (5.75, 1.30, 2)]],
    tuerfarbe='vipgruen', ziel="Fahrschule", farben=POTSDAM_COMBINO['farben'], schnitte=[])
ATW = {
    "ATW_Brandenburg_154": dict(
        KT4D, nummern=("154",), tuerfarbe='orange', buegel=[(0, 4.605), (1, 4.605)], farben=FARBEN_ORANGE_TATRA,
        zusatz=[(0, 'rundumleuchte', 2.4), (1, 'rundumleuchte', 1.6)]),
    "ATW_Brandenburg_174": dict(
        KT4D, nummern=("174",), tuerfarbe='verkehrsgruen', farben=[('alles', 0.0, 9.0, 'beige'), ('alles', 0.0, 1.38, 'verkehrsgruen'),
                                                                   ('alles', 2.68, 9.0, 'dach'), ('stirn', 2.36, 2.68, 'schwarz')],
        schnitte=[(art, (0, 0, 0), (1, 0, 0), 'verkehrsgruen', 'rot', lambda x, u, z: x > 0.0) for art in ('bug', 'heck')],
        zusatz=[(0, 'raeumschild', 0), (0, 'rundumleuchte', 2.4), (1, 'rundumleuchte', 1.6)]),
    "ATW_Brandenburg_306": dict(T57, nummern=("306",), farben=FARBEN_ORANGE,
                                zusatz=[(0, 'rundumleuchte', 1.2), (0, 'unterflurkasten', 2.7)]),
    "ATW_Cottbus_65": dict(
        KT4D, nummern=("65",), tuerfarbe='rot', buegel=[(0, 4.605), (1, 4.605)],
        farben=FARBEN_ROT_WEISS + [('stirn', 2.36, 2.68, 'schwarz')], zusatz=[(0, 'rundumleuchte', 2.4), (1, 'rundumleuchte', 1.6)]),
    "ATW_Cottbus_92": dict(T57, nummern=("92",), tuerfarbe='rot', farben=FARBEN_ROT_WEISS + [('alles', 2.50, 9.0, 'dach'),
                                                                                                ('stirn', 2.28, 2.50, 'schwarz')]),
    "ATW_Cottbus_901": dict(
        T57, nummern=("901",), farben=FARBEN_ORANGE,
        zusatz=[(0, 'raeumschild', 0), (1, 'raeumschild', 0), (0, 'schleifgeraet', 5.45), (0, 'schmiergeraet', 2.60),
                (0, 'rundumleuchte', 1.2), (1, 'rundumleuchte', 1.2)]),
    "ATW_Frankfurt_2": dict(
        T57, nummern=("2",), farben=FARBEN_ORANGE,
        zusatz=[(0, 'raeumschild', 0), (1, 'raeumschild', 0), (1, 'unterflurkasten', 2.7), (0, 'rundumleuchte', 1.2)]),
    "ATW_Frankfurt_501": dict(
        T6A2, nummern=("501",), farben=FARBEN_ORANGE_TATRA,
        zusatz=[(0, 'kanzel', 4.10), (0, 'schleifgeraet', 7.0), (1, 'schmiergeraet', 6.2), (0, 'rundumleuchte', 1.6),
                (1, 'rundumleuchte', 1.6)]),
    "ATW_Potsdam_301": dict(KT4DM, nummern=("301",), ziel="Fahrschule", zusatz=[(0, 'kanzel', 6.60), (0, 'rundumleuchte', 2.4), (1, 'rundumleuchte', 1.6)]),
    "ATW_Potsdam_303": dict(
        SPF60, nummern=("303",), farben=[('alles', 0.0, 9.0, 'orange'), ('alles', 0.0, 0.80, 'dunkelgrau'), ('alles', 2.85, 9.0, 'dach')],
        nummer_stirn=(0.0, 1.18, 0.15, 'schwarz'), nummer_seite=(3.60, 1.60, 0.24, 'schwarz'),
        zusatz=[(0, 'schleifgeraet', 6.0), (0, 'rundumleuchte', 0.9), (1, 'rundumleuchte', 0.9), (1, 'unterflurkasten', 5.4)]),
    "ATW_Potsdam_400": dict(COMBINO_PROTOTYP, nummern=("400",), nummer_stirn=(0.0, 0.70, 0.11, 'weiss'),
                            nummer_seite=(3.0, 2.60, 0.13, 'schwarz')),
    "ATW_Erfurt_1": dict(
        KT4D, nummern=("1",), tuerfarbe='rot', buegel=[(0, 4.605), (1, 4.605)],
        farben=FARBEN_ROT_WEISS + [('stirn', 2.36, 2.68, 'schwarz')],
        zusatz=[(0, 'raeumschild', 0), (1, 'schmiergeraet', 6.2), (0, 'rundumleuchte', 2.4), (1, 'rundumleuchte', 1.6)]),
    "ATW_Erfurt_2": dict(
        T57, zweirichter=False, einbahnlicht=False, tuerseiten='R', nummern=("2",), farben=FARBEN_ORANGE,
        zusatz=[(0, 'raeumschild', 0), (0, 'schmiergeraet', 2.60), (0, 'rundumleuchte', 1.2), (1, 'rundumleuchte', 1.2)]),
    "ATW_Erfurt_4": dict(
        KT4D, nummern=("4",), tuerfarbe='rot', farben=FARBEN_ROT_WEISS + [('stirn', 2.36, 2.68, 'schwarz')],
        zusatz=[(1, 'schmiergeraet', 6.2), (1, 'unterflurkasten', 2.7), (0, 'rundumleuchte', 2.4), (1, 'rundumleuchte', 1.6)]),
}

# Blenders Schrift braucht schrift_feinheit, sonst werden Nullen zu Rauten.
# Tw 001: KT4D-Prototyp in Potsdam. Nur Potsdam. Farben, Wappen und Bügel nach Fotos angenähert.
KOPF_001 = Kopf(1.0, [(0.42, 0.10), (0.80, 0.06), (1.40, 0.0), (2.68, 0.22)], (1.42, 2.40),
                ecken=TATRA_ECKEN, s_front=0.6545, dach=0.50, anzeige=(2.54, 0.15, 1.10),
                lampen=lampen(0.55, 1.03, vorn=(0, 0, (0.24, 0.15)), hinten=(0, 0, (0.062,)),
                              blink=(0.22, 0.04, (0.06, 0.13)), brems=(0.075, -0.16, (0.045,))))
KT4D_001 = dict(
    TATRA, kopf=KOPF_001, laenge=18.11, spur=1.435, module=[9.055, 9.055],
    fahrwerke=[[(4.60, 2)], [(4.60, 2)]], laufwerke=(), buegel=(0, 4.60), schere=True, zierde_001=True,
    wischer_layout=[(((.22, -.05), (.27, -.05)), ((.32, .34), (.36, .38)), ((.34, .06), (.27, .70))),
                    (((.64, -.05), (.69, -.05)), ((.74, .34), (.78, .38)), ((.76, .06), (.69, .70)))],
    tueren=[KT4_TUEREN, KT4_TUEREN], tuerfarbe='creme001', ziel="Kapellenberg", anzeige_led='led_weiss',      # Rollband, weiße Schrift angenommen
    nummern=("001",), nummer_fest=True, schrift_feinheit=6, tuerglas_u=1.00, radbreite=1.6, tuer_sprosse=True, nummer_stirn=(0.0, 1.03, 0.17, 'schwarz'), nummer_seite=(1.30, 0.62, 0.17, 'schwarz'),
    kupplung=0.4525,
    farben=[('alles', 0.0, 9.0, 'creme001'), ('alles', 0.92, 1.36, 'rot001'),
            ('stirn', 0.80, 1.36, 'rot001'), ('bug-kopf', 0.80, 1.36, 'rot001'),
            ('alles', 2.90, 9.0, 'dach')])

ATW = {name: dict(d, nummer_fest=True) for name, d in ATW.items()}
FUHRPARK = {
    "Potsdam_Tatra_KT4D_001": KT4D_001,
    # Farben der drei ForCity Plus nach Fotos der Wagen 110 (Brandenburg), 311 bis 314 (Frankfurt) und 1 und 2 (Cottbus), Farbwerte geschätzt
    "BRB_Skoda_48T": dict(FCB, farben=farben_fcb('beige', ('alles', 0.0, 0.66, 'verkehrsgruen'), ('alles', 3.05, 9.0, 'verkehrsgruen')),
                          nummern=("110",), nummer_stirn=(0.0, 0.80, 0.12, 'schwarz'), nummer_seite=(1.20, 2.60, 0.16, 'weiss'),
                          wagenname=("110", "Carl\nReichstein", 2.47, 2.945, 0.25),      # Schriftzug ohne das gezeichnete Porträt, dafür so hoch wie beides
                          ziel="6 Hauptbahnhof"),
    "FFO_Skoda_46T": dict(FCB, farben=farben_fcb('mint', ('alles', 2.80, 2.97, 'gruen46'), ('pfosten', 1.55, 2.05, 'gruen46mitte'),
                                                 ('pfosten', 2.05, 2.97, 'gruen46')),
                          nummern=("313",), nummer_stirn=(0.0, 0.80, 0.15, 'schwarz'), nummer_seite=(1.20, 2.62, 0.14, 'weiss'),
                          ziel="4 Markendorf Ort"),
    "CB_Skoda_47T": dict(FCB, breite=2.40, farben=farben_fcb('weiss', ('alles', 0.0, 0.28, 'rot'), ('alles', 2.80, 9.0, 'rot'),
                                                             ('pfosten', 0.0, 2.80, 'rot'), ('stirn', 0.0, 0.96, 'rot')),
                         nummern=("1",), nummer_stirn=(0.0, 0.80, 0.12, 'schwarz'), nummer_seite=(1.20, 0.84, 0.09, 'schwarz'),
                         ziel="4 Sachsendorf"),
    "Potsdam_Combino_5Teilig": POTSDAM_COMBINO,
    "Potsdam_Combino_XL": POTSDAM_COMBINO_XL,
    "Erfurt_Combino_Basic_5Teilig": dict(ERFURT_5, nummern=("624",), nummer_seite=(0.85, 0.48, 0.14, 'dunkelgrau'), kopf=KOPF_EF_BASIC, anzeige_led='led',
        bug_lampen=KOPF_EF_BASIC.lampen, wischer_layout=WISCHER_COMBINO_ADVANCED_EF,
        ziel="5 Brühler Garten", farben=FARBEN_ERFURT + [('stirn', .56, .64, 'schwarz')]),
    "Erfurt_Combino_Classic_3Teilig": dict(ERFURT_3, nummern=("713",)),
    "Erfurt_Combino_Classic_5Teilig": ERFURT_5,
    "Erfurt_Combino_Advanced_5Teilig": dict(ERFURT_5, anzeige_led='led_gruen', ziel="3 P+R Urbicher Kreuz", kopf=KOPF_EF_ADVANCED, farben=FARBEN_ERFURT + FARBEN_ERFURT_ADVANCED_STOSS, bug_lampen=LAMPEN_EF_ADVANCED, wischer_layout=WISCHER_COMBINO_ADVANCED_EF),
    "Erfurt_Combino_Advanced_3Teilig": dict(ERFURT_3, nummern=("703",), anzeige_led='led_gruen', klappe=0.68, kopf=KOPF_EF_ADVANCED, farben=FARBEN_ERFURT + FARBEN_ERFURT_ADVANCED_STOSS, bug_lampen=LAMPEN_EF_ADVANCED, wischer_layout=WISCHER_COMBINO_ADVANCED_EF),
    "Erfurt_Combino_Classic_Doppeltraktion": dict(ERFURT_3, wagen=2),
    "Erfurt_Combino_Advanced_Doppeltraktion": dict(ERFURT_3, nummern=("703", "704"), wagen=2, anzeige_led='led_gruen', klappe=0.68, kopf=KOPF_EF_ADVANCED, farben=FARBEN_ERFURT + FARBEN_ERFURT_ADVANCED_STOSS, bug_lampen=LAMPEN_EF_ADVANCED, wischer_layout=WISCHER_COMBINO_ADVANCED_EF),
    "BRB_DUEWAG_MGT6D": MGT6D,
    "Potsdam_Stadler_Variobahn": VARIOBAHN,
    "Erfurt_Stadler_Tramlink": TRAMLINK,
    "Potsdam_Stadler_Tramlink": TRAMLINK_POTSDAM,
    "BRB_Tatra_KTNF6": KTNF6,
    "CB_Tatra_KTNF6": dict(KTNF6, wischer_layout=WISCHER_KTNF6_CB, bug_lampen=LAMPEN_KTNF6_CB, nummern=("148",), ziel="4 Sachsendorf", tuerfarbe='rot', tuerfarbe_unten='rot', schnitte=[],
                           farben=FARBEN_ROT_WEISS + [('stirn', 1.36, 2.68, 'schwarz')]),      # Farben angenommen
    "Potsdam_Tatra_KT4DM_Solo": dict(KT4DM, nummern=("161",)),
    "Potsdam_Tatra_KT4DM_Doppeltraktion": dict(KT4DM, wagen=2),
    **ATW,
}


# =============================================================================
# 7. ABLAUF: bauen, exportieren, beschreiben
# =============================================================================
def szene_leeren():
    """Entfernt alle Szenenobjekte samt den dadurch verwaisten Daten."""
    aktiv = bpy.context.view_layer.objects.active
    if aktiv and aktiv.mode != 'OBJECT':
        bpy.ops.object.mode_set(mode='OBJECT')
    objekte = list(bpy.context.scene.objects)
    daten = {o.data for o in objekte if o.data}
    mats = {m.material for o in objekte for m in o.material_slots if m.material}
    bpy.data.batch_remove(objekte)
    bpy.data.batch_remove([d for d in daten if d.users == 0])
    bpy.data.batch_remove([m for m in mats if m.users == 0])
    for name in FUHRPARK:
        sammlung = bpy.data.collections.get(name)
        if sammlung and not sammlung.all_objects:
            bpy.data.collections.remove(sammlung)


def baue_fahrzeug(name, d):
    """Baut ein Fahrzeug oder einen gekuppelten Zug aus gleichen Fahrzeugen."""
    zuege, abstand = d.get('wagen', 1), 2 * d.get('kupplung', 0.0)
    einzeln = d['laenge']
    if abs(sum(d['module']) - einzeln) > 1e-6:
        raise ValueError(f"{name}: Module ergeben {sum(d['module']):.3f} statt {einzeln} m")
    d = dict(d, laenge=zuege * einzeln + (zuege - 1) * abstand)
    fz = Fahrzeug(name, d)
    fahrwerke, n = [], len(d['module'])
    for zug in range(zuege):
        s, namen = zug * (einzeln + abstand), []
        for i, l in enumerate(d['module']):
            art = 'bug' if i == 0 else 'heck' if i == n - 1 else 'mitte'
            innen = zug > 0 if art == 'bug' else zug < zuege - 1
            wagen = dict(art=art, laenge=l, s0=s, tueren=d['tueren'][i], fahrwerke=d['fahrwerke'][i],
                         fenster=d['fenster'][i] if 'fenster' in d else None,
                         kopf=d['kopf'] if art != 'mitte' else None, erster=i == 0 and zug == 0,
                         hoehen=d.get('hoehen_teil', {}).get(i) or (d.get('hoehen_mitte', d['hoehen']) if art == 'mitte' else d['hoehen']),
                         buegel=[u for m, u in ([d['buegel']] if isinstance(d['buegel'], tuple)
                                                else d['buegel']) if m == i],
                         zusatz=[(a, u) for m, a, u in d.get('zusatz', ()) if m == i],
                         kaesten=d['kaesten'][i] if 'kaesten' in d else None,
                         buegel_oben=zug == 0, gekuppelt=art != 'mitte' and innen,
                         kupplung=d.get('kupplung') if art != 'mitte' and (innen or d.get('klappe') or not d.get('kupplung_nur_intern')) else None)
            namen.append(baue_wagen(fz, wagen, zug).name)
            for u, achsen in d['fahrwerke'][i]:
                fahrwerke.append((s + (l - u if art == 'heck' else u), namen[-1], achsen))
            if i and not d.get('einteilig'):
                baue_faltenbalg(fz, s, namen[-2], namen[-1])
            s += l
    je_zug = len(fahrwerke) // zuege
    for i, (s, wagen, achsen) in enumerate(sorted(fahrwerke)):
        baue_fahrwerk(fz, s, wagen, achsen, i % je_zug + 1 not in d['laufwerke'])
    if d.get('einteilig'):
        verschmelze(fz)
    bpy.context.view_layer.update()
    return fz


def wert(v):
    """Schreibweise, die Godots ConfigFile und Python (json) gleichermaßen lesen."""
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, str):
        return f'"{v}"'
    if isinstance(v, (list, tuple, Vector)):
        return "[" + ", ".join(wert(k) for k in v) + "]"
    return f"{round(v, 4) + 0.0:.4f}" if isinstance(v, float) else str(v)


def schreibe_config(fz, pfad):
    """Textdatei mit allen Gelenk-, Tür-, Fahrwerks- und Stromabnehmerkoordinaten."""
    d = fz.d
    kopf = [
        f"; {fz.name}: erzeugt von build_tramverse_fleet.py",
        "; Einheit Meter. *_blender: x, y, z in Blender (Front -Y, Z oben).",
        "; *_godot: x, y, z in der GLB-Datei und in Godot (Front +Z, Y oben).",
        "; offset_m: Abstand von der Fahrzeugspitze. Alle Lagen gelten ab <Name>_Root.",
        "; Länge, Breite und Teilezahl sind Vorgaben, alle übrigen Lagen Annahmen für das Modell.",
        ""]
    abschnitte = [("Fahrzeug", dict(
        name=fz.name, root=fz.name + "_Root", laenge_m=float(fz.laenge),
        breite_m=float(d['breite']), hoehe_dachgeraete_m=float(d['hoehen']['geraete']),
        fahrdrahthoehe_m=FAHRDRAHT_Z, spurweite_mm=int(d['spur'] * 1000),
        zweirichter=bool(d.get('zweirichter')), gekuppelte_fahrzeuge=d.get('wagen', 1),
        kuppelabstand_m=2 * d['kupplung'] if d.get('wagen', 1) > 1 else 0.0,
        wagenteile=fz.zaehler["Wagon"], faltenbaelge=fz.zaehler["Bellows"],
        fahrwerke=fz.zaehler["Bogie"], raeder=fz.zaehler["Wheel"], tueren=fz.zaehler["Tuer"],
        tuerblaetter=fz.zaehler["Door"]))]
    zeilen = list(kopf)
    for abschnitt, felder in abschnitte + fz.protokoll:
        zeilen.append(f"[{abschnitt}]")
        for feld, v in felder.items():
            if isinstance(v, Vector):
                zeilen.append(f"{feld}_blender={wert(v)}")
                zeilen.append(f"{feld}_godot={wert((v.x, v.z, -v.y))}")
                if feld == 'origin':
                    zeilen.append(f"offset_m={wert(v.y + fz.laenge / 2)}")
            else:
                zeilen.append(f"{feld}={wert(v)}")
        zeilen.append("")
    with open(pfad, "w", encoding="utf-8", newline="\n") as datei:
        datei.write("\n".join(zeilen))


def achsen_drehen(fz, m):
    """Dreht alle Netze und Ursprünge um m und das Root zurück; die Lage im Raum bleibt gleich."""
    for obj in fz.objekte.values():
        if obj is fz.wurzel:
            obj.matrix_local = m.inverted() @ obj.matrix_local
        else:
            obj.location = m @ obj.location
            obj.data.transform(m)
    bpy.context.view_layer.update()


def exportiere(fz):
    """Schreibt FBX, GLB und Konfigurationsdatei."""
    ziel = os.path.join(EXPORT_ORDNER, fz.name)
    bpy.ops.export_scene.gltf(filepath=ziel + ".glb", export_format='GLB', export_yup=True,
                              export_animations=False)
    # GLB teilt sich die Netze gleicher Räder, der FBX-Export verlangt eigene je Objekt
    for obj in fz.objekte.values():
        if obj.data and obj.data.users > 1:
            obj.data = obj.data.copy()
    # Der FBX-Export legt den Wechsel auf Y-oben sonst als -90° auf das Root. Vorab gedrehte
    # Netze heben das auf: In der Engine haben dann alle Knoten Rotation 0.
    y_oben = axis_conversion(to_forward='-Z', to_up='Y').to_4x4()
    achsen_drehen(fz, y_oben)
    bpy.ops.export_scene.fbx(
        filepath=ziel + ".fbx", object_types={'EMPTY', 'MESH'}, use_selection=False,
        apply_unit_scale=True, apply_scale_options='FBX_SCALE_ALL', axis_forward='-Z',
        axis_up='Y', use_mesh_modifiers=True, mesh_smooth_type='FACE', add_leaf_bones=False,
        bake_anim=False)
    achsen_drehen(fz, y_oben.inverted())
    fz.wurzel.matrix_local = Matrix.Identity(4)
    schreibe_config(fz, ziel + "_config.txt")


def main():
    os.makedirs(EXPORT_ORDNER, exist_ok=True)
    einheiten = bpy.context.scene.unit_settings
    einheiten.system, einheiten.scale_length = 'METRIC', 1.0
    nur = os.environ.get("TRAMVERSE_NUR", "")         # nur Fahrzeuge, deren Name so beginnt
    for i, (name, daten) in enumerate(FUHRPARK.items(), 1):
        if not name.startswith(nur):
            continue
        szene_leeren()
        fz = baue_fahrzeug(name, daten)
        exportiere(fz)
        dreiecke = sum(len(p.vertices) - 2 for o in fz.objekte.values() if o.data
                       for p in o.data.polygons)
        print(f"[{i:2d}/{len(FUHRPARK)}] {name}: {len(fz.objekte)} Objekte, "
              f"{dreiecke} Dreiecke, {fz.laenge:.2f} m")
    print(f"Fertig. Dateien liegen in {os.path.abspath(EXPORT_ORDNER)}")


if __name__ == "__main__":
    main()
