-- Tramverse network.sqlite, Vertrag 1.1.0
-- Laufzeitformat eines Stadtpakets: Gleise, Signale, Fahrplan, Stadtindex und Nachweise.
-- Die App öffnet die Datei nur lesend. Quelle der Daten sind die JSON-Dateien, nie diese Datei.
-- Längen in Metern, Geschwindigkeiten in km/h, Neigungen in Promille, Zeiten in Sekunden seit Beginn des Betriebstags.

PRAGMA application_id = 1414943315;  -- "TVRS"
PRAGMA user_version = 11400;         -- Haupt*10000 + Neben*100 + Fehlerkorrektur

CREATE TABLE package (key TEXT PRIMARY KEY, value TEXT NOT NULL) STRICT, WITHOUT ROWID;

-- Herkunft -------------------------------------------------------------------
CREATE TABLE license (
  id TEXT PRIMARY KEY, spdx TEXT, name TEXT NOT NULL, url TEXT, attribution TEXT NOT NULL,
  share_alike INTEGER NOT NULL CHECK (share_alike IN (0, 1)),
  redistribution TEXT NOT NULL CHECK (redistribution IN ('allowed', 'forbidden', 'unclear')),
  commercial_use TEXT NOT NULL CHECK (commercial_use IN ('allowed', 'forbidden', 'unclear'))
) STRICT, WITHOUT ROWID;
CREATE TABLE source (
  id TEXT PRIMARY KEY, kind TEXT NOT NULL, title TEXT NOT NULL, publisher TEXT NOT NULL, reference TEXT NOT NULL,
  license_id TEXT NOT NULL REFERENCES license (id), source_date TEXT, retrieved_on TEXT NOT NULL,
  crs_horizontal TEXT, crs_vertical TEXT, file_sha256 TEXT, note TEXT
) STRICT, WITHOUT ROWID;
CREATE TABLE meta (
  id TEXT PRIMARY KEY,
  evidence TEXT NOT NULL CHECK (evidence IN ('confirmed', 'single_source', 'derived', 'disputed', 'assumed', 'unknown')),
  captured_on TEXT, valid_from TEXT, valid_to TEXT,
  quality INTEGER NOT NULL CHECK (quality BETWEEN 1 AND 5),
  workflow TEXT NOT NULL CHECK (workflow IN ('raw', 'in_progress', 'in_review', 'accepted', 'superseded')),
  reviewed_by TEXT, note TEXT
) STRICT, WITHOUT ROWID;
CREATE TABLE meta_source (meta_id TEXT NOT NULL REFERENCES meta (id), seq INTEGER NOT NULL, source_id TEXT NOT NULL REFERENCES source (id), PRIMARY KEY (meta_id, seq)) STRICT, WITHOUT ROWID;
CREATE TABLE meta_claim (meta_id TEXT NOT NULL REFERENCES meta (id), seq INTEGER NOT NULL, statement TEXT NOT NULL, source_id TEXT NOT NULL REFERENCES source (id), PRIMARY KEY (meta_id, seq)) STRICT, WITHOUT ROWID;

-- Gleise ---------------------------------------------------------------------
CREATE TABLE track_info (gauge_mm REAL NOT NULL, gauge_meta TEXT NOT NULL REFERENCES meta (id)) STRICT;
CREATE TABLE node (
  id TEXT PRIMARY KEY, kind TEXT NOT NULL CHECK (kind IN ('joint', 'switch', 'end', 'boundary')),
  east_m REAL NOT NULL, north_m REAL NOT NULL, height_m REAL NOT NULL, meta_id TEXT NOT NULL REFERENCES meta (id)
) STRICT, WITHOUT ROWID;
CREATE TABLE segment (
  idx INTEGER PRIMARY KEY,             -- dichter Index ab 0 für den Simulationskern
  id TEXT NOT NULL UNIQUE,
  from_node TEXT NOT NULL REFERENCES node (id), to_node TEXT NOT NULL REFERENCES node (id),
  start_azimuth_deg REAL NOT NULL, length_m REAL NOT NULL CHECK (length_m > 0),
  direction TEXT NOT NULL CHECK (direction IN ('forward', 'backward', 'both')),
  track_body TEXT NOT NULL CHECK (track_body IN ('street', 'separate', 'independent')),
  surface TEXT NOT NULL, status TEXT NOT NULL CHECK (status IN ('in_service', 'out_of_service', 'depot')),
  meta_id TEXT NOT NULL REFERENCES meta (id)
) STRICT;
CREATE TABLE alignment (
  segment_id TEXT NOT NULL REFERENCES segment (id), seq INTEGER NOT NULL,
  kind TEXT NOT NULL CHECK (kind IN ('line', 'arc', 'clothoid')), length_m REAL NOT NULL CHECK (length_m > 0),
  radius_start_m REAL, radius_end_m REAL, turn TEXT CHECK (turn IN ('left', 'right')),
  PRIMARY KEY (segment_id, seq)
) STRICT, WITHOUT ROWID;
CREATE TABLE gradient (segment_id TEXT NOT NULL REFERENCES segment (id), from_m REAL NOT NULL, to_m REAL NOT NULL, start_permille REAL NOT NULL, end_permille REAL NOT NULL, PRIMARY KEY (segment_id, from_m)) STRICT, WITHOUT ROWID;
CREATE TABLE cant (segment_id TEXT NOT NULL REFERENCES segment (id), from_m REAL NOT NULL, to_m REAL NOT NULL, start_mm REAL NOT NULL, end_mm REAL NOT NULL, PRIMARY KEY (segment_id, from_m)) STRICT, WITHOUT ROWID;
CREATE TABLE speed (
  segment_id TEXT NOT NULL REFERENCES segment (id), seq INTEGER NOT NULL, from_m REAL NOT NULL, to_m REAL NOT NULL,
  direction TEXT NOT NULL CHECK (direction IN ('forward', 'backward', 'both')), limit_kmh REAL NOT NULL,
  basis TEXT NOT NULL CHECK (basis IN ('posted', 'rule', 'road_traffic', 'operator', 'assumed')), meta_id TEXT NOT NULL REFERENCES meta (id),
  PRIMARY KEY (segment_id, seq)
) STRICT, WITHOUT ROWID;
CREATE TABLE feeding_section (id TEXT PRIMARY KEY, nominal_voltage_v REAL, voltage_meta TEXT NOT NULL REFERENCES meta (id), meta_id TEXT NOT NULL REFERENCES meta (id)) STRICT, WITHOUT ROWID;
CREATE TABLE overhead (
  segment_id TEXT NOT NULL REFERENCES segment (id), seq INTEGER NOT NULL, from_m REAL NOT NULL, to_m REAL NOT NULL,
  kind TEXT NOT NULL CHECK (kind IN ('trolley_wire', 'catenary', 'none')), feeding_section_id TEXT REFERENCES feeding_section (id),
  wire_height_m REAL, wire_height_meta TEXT REFERENCES meta (id), PRIMARY KEY (segment_id, seq)
) STRICT, WITHOUT ROWID;
CREATE TABLE switch (
  id TEXT PRIMARY KEY, node_id TEXT NOT NULL UNIQUE REFERENCES node (id), tip_segment TEXT NOT NULL REFERENCES segment (id), tip_end TEXT NOT NULL CHECK (tip_end IN ('start', 'end')),
  drive TEXT NOT NULL, locked INTEGER CHECK (locked IN (0, 1)), default_side TEXT CHECK (default_side IN ('left', 'straight', 'right')), meta_id TEXT NOT NULL REFERENCES meta (id)
) STRICT, WITHOUT ROWID;
CREATE TABLE switch_branch (
  switch_id TEXT NOT NULL REFERENCES switch (id), side TEXT NOT NULL CHECK (side IN ('left', 'straight', 'right')), seq INTEGER NOT NULL,
  segment_id TEXT NOT NULL REFERENCES segment (id), segment_end TEXT NOT NULL CHECK (segment_end IN ('start', 'end')), max_speed_kmh REAL NOT NULL, PRIMARY KEY (switch_id, side)
) STRICT, WITHOUT ROWID;
CREATE TABLE crossing (id TEXT PRIMARY KEY, kind TEXT NOT NULL CHECK (kind IN ('tram', 'railway', 'road', 'pedestrian')), protection TEXT NOT NULL, meta_id TEXT NOT NULL REFERENCES meta (id)) STRICT, WITHOUT ROWID;
CREATE TABLE crossing_track (crossing_id TEXT NOT NULL REFERENCES crossing (id), seq INTEGER NOT NULL, segment_id TEXT NOT NULL REFERENCES segment (id), from_m REAL NOT NULL, to_m REAL NOT NULL, PRIMARY KEY (crossing_id, seq)) STRICT, WITHOUT ROWID;
CREATE TABLE single_track_section (id TEXT PRIMARY KEY, protection TEXT NOT NULL CHECK (protection IN ('signals', 'token', 'timetable', 'unknown')), meta_id TEXT NOT NULL REFERENCES meta (id)) STRICT, WITHOUT ROWID;
CREATE TABLE single_track_segment (section_id TEXT NOT NULL REFERENCES single_track_section (id), seq INTEGER NOT NULL, segment_id TEXT NOT NULL REFERENCES segment (id), PRIMARY KEY (section_id, seq)) STRICT, WITHOUT ROWID;
CREATE TABLE stop (id TEXT PRIMARY KEY, name TEXT NOT NULL, dhid TEXT, gtfs_ids TEXT NOT NULL, meta_id TEXT NOT NULL REFERENCES meta (id)) STRICT, WITHOUT ROWID;
CREATE TABLE platform (
  id TEXT PRIMARY KEY, stop_id TEXT NOT NULL REFERENCES stop (id), label TEXT, side TEXT NOT NULL CHECK (side IN ('left', 'right')), travel TEXT NOT NULL CHECK (travel IN ('forward', 'backward', 'both')),
  usable_length_m REAL, usable_length_meta TEXT NOT NULL REFERENCES meta (id), height_mm REAL, height_meta TEXT NOT NULL REFERENCES meta (id),
  stop_segment TEXT NOT NULL REFERENCES segment (id), stop_at_m REAL NOT NULL, meta_id TEXT NOT NULL REFERENCES meta (id)
) STRICT, WITHOUT ROWID;
CREATE TABLE platform_span (platform_id TEXT NOT NULL REFERENCES platform (id), seq INTEGER NOT NULL, segment_id TEXT NOT NULL REFERENCES segment (id), from_m REAL NOT NULL, to_m REAL NOT NULL, PRIMARY KEY (platform_id, seq)) STRICT, WITHOUT ROWID;

-- Signale --------------------------------------------------------------------
CREATE TABLE controller (
  id TEXT PRIMARY KEY, kind TEXT NOT NULL, target_id TEXT, program_claim TEXT NOT NULL CHECK (program_claim IN ('documented', 'generic')),
  program TEXT NOT NULL CHECK (json_valid(program)), meta_id TEXT NOT NULL REFERENCES meta (id)
) STRICT, WITHOUT ROWID;
CREATE TABLE signal (
  id TEXT PRIMARY KEY, segment_id TEXT NOT NULL REFERENCES segment (id), at_m REAL NOT NULL, applies_to TEXT NOT NULL CHECK (applies_to IN ('forward', 'backward')),
  mount TEXT NOT NULL, side TEXT NOT NULL, offset_m REAL, offset_meta TEXT NOT NULL REFERENCES meta (id), height_m REAL, height_meta TEXT NOT NULL REFERENCES meta (id), value_kmh REAL, controller_id TEXT REFERENCES controller (id),
  position_claim TEXT NOT NULL CHECK (position_claim IN ('original', 'unconfirmed', 'fictional')), meta_id TEXT NOT NULL REFERENCES meta (id)
) STRICT, WITHOUT ROWID;
-- Benutzte Begriffe aus dem Signalkatalog der Epoche. Die App braucht keinen eigenen Katalog.
-- glyph ab 1.2.0: Aussehen des Leuchtbilds laut Katalog, NULL wenn es keins gibt
CREATE TABLE signal_type (code TEXT PRIMARY KEY, form TEXT NOT NULL, effect TEXT NOT NULL, image TEXT NOT NULL, meaning TEXT NOT NULL, asset_path TEXT NOT NULL, glyph TEXT) STRICT, WITHOUT ROWID;
CREATE TABLE signal_aspect (signal_id TEXT NOT NULL REFERENCES signal (id), head_id TEXT NOT NULL, seq INTEGER NOT NULL, code TEXT NOT NULL REFERENCES signal_type (code), is_initial INTEGER NOT NULL CHECK (is_initial IN (0, 1)), PRIMARY KEY (signal_id, head_id, seq)) STRICT, WITHOUT ROWID;
CREATE TABLE single_track_entry (section_id TEXT NOT NULL REFERENCES single_track_section (id), node_id TEXT NOT NULL REFERENCES node (id), seq INTEGER NOT NULL, signal_id TEXT REFERENCES signal (id), PRIMARY KEY (section_id, node_id)) STRICT, WITHOUT ROWID;
CREATE TABLE detector (id TEXT PRIMARY KEY, segment_id TEXT NOT NULL REFERENCES segment (id), at_m REAL NOT NULL, applies_to TEXT NOT NULL, kind TEXT NOT NULL CHECK (kind IN ('request', 'release', 'switch_request')), meta_id TEXT NOT NULL REFERENCES meta (id)) STRICT, WITHOUT ROWID;
CREATE TABLE controller_signal (controller_id TEXT NOT NULL REFERENCES controller (id), seq INTEGER NOT NULL, signal_id TEXT NOT NULL REFERENCES signal (id), PRIMARY KEY (controller_id, seq)) STRICT, WITHOUT ROWID;
-- Weitere Übergänge einer Kreuzung neben controller.target_id, ab 1.3.0. In älteren Paketen fehlt die Tabelle.
CREATE TABLE controller_crossing (controller_id TEXT NOT NULL REFERENCES controller (id), seq INTEGER NOT NULL, crossing_id TEXT NOT NULL REFERENCES crossing (id), PRIMARY KEY (controller_id, seq)) STRICT, WITHOUT ROWID;
CREATE TABLE controller_detector (controller_id TEXT NOT NULL REFERENCES controller (id), seq INTEGER NOT NULL, detector_id TEXT NOT NULL REFERENCES detector (id), PRIMARY KEY (controller_id, seq)) STRICT, WITHOUT ROWID;

-- Fahrleitungsmasten, ab 1.6.0. In älteren Paketen fehlen die Tabellen. Wo keiner steht, stellt die App Masten nach Regel auf.
CREATE TABLE mast (id TEXT PRIMARY KEY, east_m REAL NOT NULL, north_m REAL NOT NULL, height_m REAL NOT NULL, shape TEXT NOT NULL CHECK (shape IN ('tube', 'polygon', 'spun_concrete', 'unknown')), support TEXT NOT NULL CHECK (support IN ('bracket', 'cross_span', 'unknown')), top_m REAL, top_meta TEXT NOT NULL REFERENCES meta (id), partner_id TEXT REFERENCES mast (id) DEFERRABLE INITIALLY DEFERRED, weights INTEGER NOT NULL CHECK (weights IN (0, 1)), lamp TEXT NOT NULL CHECK (lamp IN ('none', 'track', 'away')), number TEXT, position_claim TEXT NOT NULL CHECK (position_claim IN ('original', 'unconfirmed', 'fictional')), meta_id TEXT NOT NULL REFERENCES meta (id)) STRICT, WITHOUT ROWID;
CREATE TABLE mast_track (mast_id TEXT NOT NULL REFERENCES mast (id), seq INTEGER NOT NULL, segment_id TEXT NOT NULL REFERENCES segment (id), at_m REAL NOT NULL, PRIMARY KEY (mast_id, seq)) STRICT, WITHOUT ROWID;

-- Straßen, ab 1.2.0 ------------------------------------------------------------
-- points: JSON [[Ost, Nord, Höhe], ...] relativ zum Paketursprung. Ohne roads.json bleiben die Tabellen leer.
CREATE TABLE road (id TEXT PRIMARY KEY, kind TEXT NOT NULL CHECK (kind IN ('car', 'foot')), speed_kmh REAL, both_ways INTEGER NOT NULL CHECK (both_ways IN (0, 1)), claim TEXT NOT NULL CHECK (claim IN ('documented', 'derived', 'assumed', 'fictional')), points TEXT NOT NULL CHECK (json_valid(points)), meta_id TEXT NOT NULL REFERENCES meta (id)) STRICT, WITHOUT ROWID;
CREATE TABLE road_lane (road_id TEXT PRIMARY KEY REFERENCES road(id), width_m REAL NOT NULL, forward_m REAL NOT NULL, reverse_m REAL NOT NULL) STRICT, WITHOUT ROWID;
CREATE TABLE road_crossing (road_id TEXT NOT NULL REFERENCES road (id), seq INTEGER NOT NULL, crossing_id TEXT NOT NULL REFERENCES crossing (id), from_m REAL NOT NULL, to_m REAL NOT NULL, PRIMARY KEY (road_id, seq)) STRICT, WITHOUT ROWID;
-- Ab 1.5.0: wohin ein Weg an seinem Anfang oder Ende weiterführt. junction fasst die Anschlüsse eines Knotens zusammen.
CREATE TABLE road_link (road_id TEXT NOT NULL REFERENCES road (id), seq INTEGER NOT NULL, leaves_at TEXT NOT NULL CHECK (leaves_at IN ('start', 'end')), to_road_id TEXT NOT NULL REFERENCES road (id), enters_at TEXT NOT NULL CHECK (enters_at IN ('start', 'end')), junction TEXT NOT NULL, control TEXT NOT NULL CHECK (control IN ('free', 'yield', 'signals')), PRIMARY KEY (road_id, seq)) STRICT, WITHOUT ROWID;

-- Fahrplan -------------------------------------------------------------------
CREATE TABLE service (id TEXT PRIMARY KEY, label TEXT NOT NULL, weekdays TEXT NOT NULL CHECK (length(weekdays) = 7), valid_from TEXT NOT NULL, valid_to TEXT NOT NULL, meta_id TEXT NOT NULL REFERENCES meta (id)) STRICT, WITHOUT ROWID;
CREATE TABLE service_exception (service_id TEXT NOT NULL REFERENCES service (id), date TEXT NOT NULL, runs INTEGER NOT NULL CHECK (runs IN (0, 1)), PRIMARY KEY (service_id, date)) STRICT, WITHOUT ROWID;
CREATE TABLE line (id TEXT PRIMARY KEY, number TEXT NOT NULL, meta_id TEXT NOT NULL REFERENCES meta (id)) STRICT, WITHOUT ROWID;
CREATE TABLE pattern (id TEXT PRIMARY KEY, line_id TEXT NOT NULL REFERENCES line (id), destination TEXT NOT NULL, meta_id TEXT NOT NULL REFERENCES meta (id)) STRICT, WITHOUT ROWID;
CREATE TABLE pattern_platform (pattern_id TEXT NOT NULL REFERENCES pattern (id), seq INTEGER NOT NULL, platform_id TEXT NOT NULL REFERENCES platform (id), PRIMARY KEY (pattern_id, seq)) STRICT, WITHOUT ROWID;
CREATE TABLE pattern_leg (pattern_id TEXT NOT NULL REFERENCES pattern (id), seq INTEGER NOT NULL, segment_id TEXT NOT NULL REFERENCES segment (id), travel TEXT NOT NULL CHECK (travel IN ('forward', 'backward')), PRIMARY KEY (pattern_id, seq)) STRICT, WITHOUT ROWID;
CREATE TABLE trip (id TEXT PRIMARY KEY, pattern_id TEXT NOT NULL REFERENCES pattern (id), service_id TEXT NOT NULL REFERENCES service (id), start_s INTEGER NOT NULL, end_s INTEGER NOT NULL, meta_id TEXT NOT NULL REFERENCES meta (id)) STRICT, WITHOUT ROWID;
CREATE TABLE call (trip_id TEXT NOT NULL REFERENCES trip (id), seq INTEGER NOT NULL, arrival_s INTEGER NOT NULL, departure_s INTEGER NOT NULL CHECK (departure_s >= arrival_s), PRIMARY KEY (trip_id, seq)) STRICT, WITHOUT ROWID;
CREATE TABLE course (id TEXT PRIMARY KEY, number TEXT NOT NULL, service_id TEXT NOT NULL REFERENCES service (id), claim TEXT NOT NULL CHECK (claim IN ('documented', 'derived', 'assumed')), meta_id TEXT NOT NULL REFERENCES meta (id)) STRICT, WITHOUT ROWID;
CREATE TABLE course_trip (course_id TEXT NOT NULL REFERENCES course (id), seq INTEGER NOT NULL, trip_id TEXT NOT NULL UNIQUE REFERENCES trip (id), PRIMARY KEY (course_id, seq)) STRICT, WITHOUT ROWID;
CREATE TABLE course_vehicle (course_id TEXT NOT NULL REFERENCES course (id), seq INTEGER NOT NULL, vehicle_id TEXT NOT NULL, PRIMARY KEY (course_id, seq)) STRICT, WITHOUT ROWID;

-- Stadt ----------------------------------------------------------------------
CREATE TABLE chunk (id TEXT PRIMARY KEY, x INTEGER NOT NULL, y INTEGER NOT NULL, height_min_m REAL NOT NULL, height_max_m REAL NOT NULL, UNIQUE (x, y)) STRICT, WITHOUT ROWID;
CREATE TABLE cluster (id TEXT PRIMARY KEY, path TEXT NOT NULL, kind TEXT NOT NULL, lod INTEGER NOT NULL, triangles INTEGER NOT NULL, surfaces INTEGER NOT NULL, texture_bytes INTEGER NOT NULL, meta_ids TEXT NOT NULL) STRICT, WITHOUT ROWID;
CREATE TABLE cluster_chunk (cluster_id TEXT NOT NULL REFERENCES cluster (id), chunk_id TEXT NOT NULL REFERENCES chunk (id), PRIMARY KEY (cluster_id, chunk_id)) STRICT, WITHOUT ROWID;
CREATE TABLE chunk_asset (
  chunk_id TEXT NOT NULL REFERENCES chunk (id), seq INTEGER NOT NULL, kind TEXT NOT NULL CHECK (kind IN ('terrain', 'street', 'track', 'buildings', 'occluder', 'far')), lod INTEGER NOT NULL CHECK (lod BETWEEN 0 AND 3),
  path TEXT NOT NULL, triangles INTEGER NOT NULL, surfaces INTEGER NOT NULL, texture_bytes INTEGER NOT NULL, meta_ids TEXT NOT NULL, PRIMARY KEY (chunk_id, seq)
) STRICT, WITHOUT ROWID;
CREATE TABLE prototype (id TEXT PRIMARY KEY, kind TEXT NOT NULL, path TEXT NOT NULL, triangles INTEGER NOT NULL, visible_to_m REAL NOT NULL, meta_id TEXT NOT NULL REFERENCES meta (id)) STRICT, WITHOUT ROWID;
CREATE TABLE instance_set (chunk_id TEXT NOT NULL REFERENCES chunk (id), seq INTEGER NOT NULL, prototype_id TEXT NOT NULL REFERENCES prototype (id), count INTEGER NOT NULL, path TEXT NOT NULL, position_claim TEXT NOT NULL, meta_id TEXT NOT NULL REFERENCES meta (id), PRIMARY KEY (chunk_id, seq)) STRICT, WITHOUT ROWID;
CREATE TABLE building (
  id TEXT PRIMARY KEY, chunk_id TEXT NOT NULL REFERENCES chunk (id), source_object_id TEXT, name TEXT, footprint TEXT NOT NULL CHECK (json_valid(footprint)),
  ground_height_m REAL NOT NULL, lod1_height_m REAL NOT NULL, lod2_path TEXT, roof_type TEXT, meta_id TEXT NOT NULL REFERENCES meta (id)
) STRICT, WITHOUT ROWID;
CREATE TABLE visibility (id INTEGER PRIMARY KEY, segment_id TEXT NOT NULL REFERENCES segment (id), from_m REAL NOT NULL, to_m REAL NOT NULL) STRICT;
CREATE TABLE visibility_chunk (visibility_id INTEGER NOT NULL REFERENCES visibility (id), chunk_id TEXT NOT NULL REFERENCES chunk (id), lod INTEGER NOT NULL CHECK (lod BETWEEN 0 AND 2), PRIMARY KEY (visibility_id, chunk_id)) STRICT, WITHOUT ROWID;
CREATE TABLE visibility_cluster (visibility_id INTEGER NOT NULL REFERENCES visibility (id), cluster_id TEXT NOT NULL REFERENCES cluster (id), PRIMARY KEY (visibility_id, cluster_id)) STRICT, WITHOUT ROWID;

CREATE INDEX segment_from ON segment (from_node);
CREATE INDEX segment_to ON segment (to_node);
CREATE INDEX signal_on_segment ON signal (segment_id, applies_to, at_m);
CREATE INDEX detector_on_segment ON detector (segment_id, at_m);
CREATE INDEX trip_by_time ON trip (service_id, start_s);
CREATE INDEX building_in_chunk ON building (chunk_id);
CREATE INDEX visibility_on_segment ON visibility (segment_id, from_m);
