"""Lizenzen und Quellenprofile. Jede Eingabedatei wird eine Quelle mit Prüfsumme und eigenem Nachweis."""
from .common import GeoImportError, sha256, slug

LICENSES = {
    "dl-de-by-lgb": {"id": "lic-dl-de-by-lgb", "spdx": "DL-DE-BY-2.0", "name": "Datenlizenz Deutschland Namensnennung 2.0",
                     "url": "https://www.govdata.de/dl-de/by-2-0", "share_alike": False, "redistribution": "allowed", "commercial_use": "allowed",
                     "attribution": "© GeoBasis-DE/LGB {year}, dl-de/by-2-0 (https://www.govdata.de/dl-de/by-2-0), https://data.geobasis-bb.de (Daten geändert)"},
    "cc-by-gdi-th": {"id": "lic-cc-by-gdi-th", "spdx": "CC-BY-4.0", "name": "Creative Commons Namensnennung 4.0",
                     "url": "https://creativecommons.org/licenses/by/4.0/", "share_alike": False, "redistribution": "allowed", "commercial_use": "allowed",
                     "attribution": "© GDI-Th {year}, CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/), https://www.geoportal-th.de (Daten geändert)"},
    "odbl-osm": {"id": "lic-odbl-osm", "spdx": "ODbL-1.0", "name": "Open Database License 1.0",
                 "url": "https://opendatacommons.org/licenses/odbl/1-0/", "share_alike": True, "redistribution": "allowed", "commercial_use": "allowed",
                 "attribution": "© OpenStreetMap-Mitwirkende, ODbL 1.0 (https://www.openstreetmap.org/copyright)"},
    "cc-by-vbb": {"id": "lic-cc-by-vbb", "spdx": "CC-BY-4.0", "name": "Creative Commons Namensnennung 4.0",
                  "url": "https://creativecommons.org/licenses/by/4.0/", "share_alike": False, "redistribution": "allowed", "commercial_use": "allowed",
                  "attribution": "Fahrplandaten: VBB Verkehrsverbund Berlin-Brandenburg GmbH {year}, CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/), gefiltert und umgerechnet"},
    "cc-by-vmt": {"id": "lic-cc-by-vmt", "spdx": "CC-BY-4.0", "name": "Creative Commons Namensnennung 4.0",
                  "url": "https://creativecommons.org/licenses/by/4.0/", "share_alike": False, "redistribution": "allowed", "commercial_use": "allowed",
                  "attribution": "Fahrplandaten: VMT GmbH {year}, CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/), gefiltert und umgerechnet"},
    "projekt": {"id": "lic-projekt", "spdx": None, "name": "Eigene Projektdaten", "url": None, "share_alike": False,
                "redistribution": "allowed", "commercial_use": "allowed", "attribution": ""},
}

PRESETS = {
    "lgb-lod2": {"kind": "official_geodata", "title": "3D-Gebäudemodelle LoD2 Brandenburg", "publisher": "Landesvermessung und Geobasisinformation Brandenburg (LGB)",
                 "reference": "https://data.geobasis-bb.de/geobasis/daten/3d_gebaeude/lod2_gml/", "license": "dl-de-by-lgb", "crs": "EPSG:25833", "vertical": "EPSG:7837", "quality": 1},
    "lgb-dgm": {"kind": "official_geodata", "title": "Digitales Geländemodell Brandenburg", "publisher": "Landesvermessung und Geobasisinformation Brandenburg (LGB)",
                "reference": "https://data.geobasis-bb.de/geobasis/daten/dgm/", "license": "dl-de-by-lgb", "crs": "EPSG:25833", "vertical": "EPSG:7837", "quality": 1},
    "th-lod2": {"kind": "official_geodata", "title": "3D-Gebäudemodelle LoD2 Thüringen", "publisher": "Thüringer Landesamt für Bodenmanagement und Geoinformation",
                "reference": "https://geoportal.geoportal-th.de/", "license": "cc-by-gdi-th", "crs": "EPSG:25832", "vertical": "EPSG:7837", "quality": 1,
                "check": "Thüringen: Lizenzangabe beim Download prüfen. Das Download-Portal nannte noch dl-de/by-2-0, der ATOM-Feed CC BY 4.0."},
    "th-dgm": {"kind": "official_geodata", "title": "Digitales Geländemodell Thüringen", "publisher": "Thüringer Landesamt für Bodenmanagement und Geoinformation",
               "reference": "https://www.geoportal-th.de/", "license": "cc-by-gdi-th", "crs": "EPSG:25832", "vertical": "EPSG:7837", "quality": 1,
               "check": "Thüringen: Lizenzangabe beim Download prüfen. Das Download-Portal nannte noch dl-de/by-2-0, der ATOM-Feed CC BY 4.0."},
    "th-dop": {"kind": "official_geodata", "title": "Digitale Orthophotos DOP20 Thüringen", "publisher": "Thüringer Landesamt für Bodenmanagement und Geoinformation",
               "reference": "https://www.geoproxy.geoportal-th.de/geoproxy/services/DOP20", "license": "cc-by-gdi-th", "crs": "EPSG:25832", "vertical": None, "quality": 1},
    "osm": {"kind": "community_map", "title": "OpenStreetMap-Auszug", "publisher": "OpenStreetMap-Mitwirkende",
            "reference": "https://www.openstreetmap.org/", "license": "odbl-osm", "crs": "EPSG:4326", "vertical": None, "quality": 4},
    "lgb-dop": {"kind": "official_geodata", "title": "Digitale Orthophotos DOP20 Brandenburg", "publisher": "Landesvermessung und Geobasisinformation Brandenburg (LGB)",
                "reference": "https://isk.geobasis-bb.de/mapproxy/dop20c/service/wms", "license": "dl-de-by-lgb", "crs": "EPSG:25833", "vertical": None, "quality": 1},
    "lgb-alkis-karte": {"kind": "official_geodata", "title": "Gebäudekarte aus ALKIS (WMS-Bild), nachgezeichnet", "publisher": "Landesvermessung und Geobasisinformation Brandenburg (LGB)",
                        "reference": "https://isk.geobasis-bb.de/ows/alkis_wms", "license": "dl-de-by-lgb", "crs": "EPSG:25833", "vertical": None, "quality": 5,
                        "evidence": "assumed", "remark": "Platzhaltergebäude: Grundriss aus der amtlichen Gebäudekarte nachgezeichnet (0,38 m je Bildpunkt), Höhe pauschal angenommen, Fassade erfunden."},
    "vbb-gtfs": {"kind": "timetable", "title": "Fahrplandaten VBB (GTFS), Auszug", "publisher": "VBB Verkehrsverbund Berlin-Brandenburg GmbH",
                 "reference": "https://www.vbb.de/vbb-services/api-open-data/datensaetze/", "license": "cc-by-vbb", "crs": None, "vertical": None, "quality": 2},
    "vmt-gtfs": {"kind": "timetable", "title": "Fahrplandaten VMT (GTFS), Auszug", "publisher": "VMT GmbH",
                 "reference": "https://www.vmt-thueringen.de/fileadmin/VMT_Redaktion/OPEN_DATA/VMT_GTFS.zip", "license": "cc-by-vmt", "crs": None, "vertical": None, "quality": 2},
    "synthetic": {"kind": "synthetic", "title": "Erfundene Testdaten", "publisher": "Tramverse", "reference": "tests/geofixtures.py",
                  "license": "projekt", "crs": "EPSG:25833", "vertical": "EPSG:7837", "quality": 5},
}

# Stolperdraht gegen den naheliegenden Fehler. Er ersetzt keine Prüfung durch Menschen.
BANNED = ("google", "googleapis", "gstatic")


class Provenance:
    def __init__(self, package_id, format_version, report):
        self.head = {"format": "tramverse.provenance", "format_version": format_version, "package_id": package_id}
        self.report = report
        self.licenses, self.sources, self.metas, self.special = {}, {}, {}, {}
        self.crs = None

    def license(self, key, year):
        data = dict(LICENSES[key]) if isinstance(key, str) else dict(key)
        data["attribution"] = data["attribution"].replace("{year}", year)
        old = self.licenses.get(data["id"])
        if old and old["attribution"] != data["attribution"]:  # mehrere Abrufjahre: beide nennen
            data["attribution"] = f"{old['attribution']}; {data['attribution']}"
        self.licenses[data["id"]] = data
        return data["id"]

    def source(self, spec, path):
        """Eine Datei als Quelle eintragen. Gibt (Quellen-ID, Profil) zurück."""
        preset = spec.get("preset")
        if preset and preset not in PRESETS:
            raise GeoImportError(f"Unbekanntes Quellenprofil {preset}. Bekannt: {', '.join(PRESETS)}")
        profile = {**PRESETS.get(preset, {}), **{k: v for k, v in spec.items() if k not in ("files", "type", "preset") and v is not None}}
        missing = [k for k in ("kind", "title", "publisher", "reference", "license", "retrieved_on") if not profile.get(k)]
        if missing:
            raise GeoImportError(f"{path.name}: in der Quelle fehlt {', '.join(missing)}. Nichts davon wird geraten.")
        haystack = " ".join(str(profile.get(k, "")) for k in ("title", "publisher", "reference")) + " " + path.name
        if any(word in haystack.lower() for word in BANNED):
            raise GeoImportError(f"{path.name}: Google-Inhalte dürfen nicht übernommen werden, auch nicht als Vorlage")
        licence = profile["license"]
        if isinstance(licence, str) and licence not in LICENSES:
            raise GeoImportError(f"Unbekannte Lizenz {licence}. Eigene Lizenzen als vollständiges Objekt angeben.")
        license_id = self.license(licence, profile["retrieved_on"][:4])
        source_id = f"src-{slug(path.stem)}"
        number = 2
        digest = sha256(path)
        while source_id in self.sources and self.sources[source_id]["file_sha256"] != digest:
            source_id = f"src-{slug(path.stem)}-{number}"
            number += 1
        crs = None if not profile.get("crs") else {"horizontal": profile["crs"], "vertical": profile.get("vertical")}
        self.sources[source_id] = {"id": source_id, "kind": profile["kind"], "title": profile["title"], "publisher": profile["publisher"],
                                   "reference": profile["reference"], "license_id": license_id, "source_date": profile.get("source_date"),
                                   "retrieved_on": profile["retrieved_on"], "crs": crs, "file_sha256": digest, "note": f"Datei {path.name}"}
        if profile.get("evidence"):     # Quellen, deren Inhalt nur zum Teil belegt ist
            self.special[source_id] = (profile["evidence"], profile["quality"], profile.get("remark"))
        if profile.get("check"):
            self.report.warn(profile["check"])
        return source_id, profile

    def meta(self, key, source_ids, evidence, quality, note, captured_on=None):
        """Nachweis anlegen. Rohimporte sind nie abgenommen: workflow bleibt raw."""
        meta_id = f"mt-{key}"
        if meta_id not in self.metas:
            self.metas[meta_id] = {"id": meta_id, "source_ids": sorted(set(source_ids)), "evidence": evidence, "captured_on": captured_on,
                                   "valid_from": None, "valid_to": None, "quality": quality, "workflow": "raw", "note": note}
        return meta_id

    def grade(self, source_ids):
        """(Beleggrad, Qualitätsstufe) für unverändert übernommene Daten, je nach Art der Quellen."""
        weakest = max((self.special[s] for s in source_ids if s in self.special), key=lambda g: g[1], default=None)
        if weakest:
            return weakest[0], weakest[1]
        kinds = {self.sources[s]["kind"] for s in source_ids}
        if kinds == {"official_geodata"}:
            return "confirmed", 1
        if "synthetic" in kinds:
            return "assumed", 5
        return "single_source", 4

    def remark(self, source_id):
        return self.special.get(source_id, (None, None, None))[2]

    def document(self):
        used = {s for m in self.metas.values() for s in m["source_ids"]}
        sources = [s for k, s in sorted(self.sources.items()) if k in used]
        licences = {s["license_id"] for s in sources}
        return {**self.head, "licenses": [l for k, l in sorted(self.licenses.items()) if k in licences],
                "sources": sources, "metas": [m for _, m in sorted(self.metas.items())]}
