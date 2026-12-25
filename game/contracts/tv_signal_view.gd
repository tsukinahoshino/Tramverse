class_name TvSignalView
extends RefCounted
## Ein Signal voraus, wie es die Fahrzeugführung sieht.

var signal_id: StringName
var distance_m: float
## Gezeigte Begriffe je Signalkopf, zum Beispiel ["F 0"]. Nur für die Anzeige.
var aspects: PackedStringArray
## Wirkung je Signalkopf, zum Beispiel ["stop"], siehe effect in signal-catalog.schema.json.
## Fahrlogik richtet sich nur danach, denn Signalnamen hängen am Regelwerk der Epoche.
var effects: PackedStringArray
## Geschwindigkeit bei Signalen mit Kennziffer, sonst 0.
var value_kmh := 0.0
## original, unconfirmed oder fictional. Die Oberfläche kennzeichnet alles außer original.
var position_claim: StringName
## Art der Steuerung dahinter (single_track, switch, road_intersection, departure …), leer für Tafeln.
var controller_kind: StringName
