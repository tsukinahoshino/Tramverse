class_name TvFault
extends RefCounted
## Störung an einem Fahrzeug. Arten wie in contracts/catalogs/faults.json, run_tests.gd vergleicht beide Listen.

const CATALOG := {
	&"door-jam": {"label": "Tür klemmt", "place": &"doors", "sign": "Ein Türblatt läuft ruckelnd und bleibt halb offen stehen.", "effect": "Die Tür schließt nicht, die Türschleife bleibt dunkel.", "bypass": true, "unfit": false},
	&"door-sensor": {"label": "Lichtschranke verschmutzt", "place": &"doors", "sign": "Die Tür öffnet beim Schließen immer wieder.", "effect": "Die Tür braucht mehrere Anläufe zum Schließen.", "bypass": true, "unfit": false},
	&"sand-empty": {"label": "Sandkasten leer", "place": &"running-gear", "sign": "Unter dem Sandrohr rieselt nichts.", "effect": "Sanden wirkt nicht.", "bypass": false, "unfit": false},
	&"headlight-out": {"label": "Scheinwerfer defekt", "place": &"front", "sign": "Ein Scheinwerfer bleibt dunkel.", "effect": "Das Fahrlicht leuchtet nur schwach.", "bypass": false, "unfit": false},
	&"indicator-out": {"label": "Blinker defekt", "place": &"front", "sign": "Eine Seite blinkt nicht.", "effect": "Der Blinker dieser Seite bleibt dunkel.", "bypass": false, "unfit": false},
	&"bell-out": {"label": "Klingel stumm", "place": &"cab", "sign": "Das Pedal klackt, es klingelt nicht.", "effect": "Die Klingel gibt keinen Ton.", "bypass": false, "unfit": true},
	&"wiper-out": {"label": "Scheibenwischer defekt", "place": &"front", "sign": "Das Wischerblatt hängt lose.", "effect": "Der Wischer bewegt sich nicht.", "bypass": false, "unfit": false},
	&"battery-weak": {"label": "Batterie schwach", "place": &"cab", "sign": "Die Anzeige steht unter 21 V.", "effect": "Ohne Stromabnehmer ist die Batterie nach kurzer Zeit leer.", "bypass": false, "unfit": false},
	&"motor-out": {"label": "Fahrmotor ausgefallen", "place": &"running-gear", "sign": "Am Motor eines Drehgestells riecht es verschmort.", "effect": "Ein Triebdrehgestell zieht und bremst elektrisch nicht mehr.", "bypass": true, "unfit": false},
	&"brake-weak": {"label": "Bremsbeläge verschlissen", "place": &"running-gear", "sign": "Die Beläge sind bis an die Marke abgefahren.", "effect": "Die Scheibenbremse wirkt nur noch zum Teil.", "bypass": false, "unfit": true},
	&"flat-wheel": {"label": "Flachstelle am Rad", "place": &"running-gear", "sign": "Auf der Lauffläche ist eine blanke Stelle.", "effect": "Das Rad schlägt bei jeder Umdrehung.", "bypass": false, "unfit": false},
	&"pantograph-worn": {"label": "Schleifstück verschlissen", "place": &"roof", "sign": "Die Kohle am Stromabnehmer ist ausgebrochen.", "effect": "Der Kontakt zum Fahrdraht setzt aus.", "bypass": false, "unfit": false},
	&"deadman-out": {"label": "Totmann ohne Wirkung", "place": &"cab", "sign": "Beim Loslassen fehlt der Warnton.", "effect": "Die Sicherheitsfahrschaltung bremst nicht.", "bypass": false, "unfit": true},
	&"converter-out": {"label": "Umrichter gestört", "place": &"cab", "sign": "Die Störlampe leuchtet, der Wagen zieht nicht.", "effect": "Keine Zugkraft. Rücksetzen hilft manchmal.", "bypass": true, "unfit": true},
}

var id: StringName
## Nummer der Tür oder des Drehgestells im Profil, bei Blinkern 0 links und 1 rechts, sonst -1.
var part := -1
## Überbrückt: Tür abgesperrt, Motorgruppe abgetrennt oder Umrichter zurückgesetzt.
var bypassed := false


func _init(p_id := &"", p_part := -1, p_bypassed := false) -> void:
	id = p_id
	part = p_part
	bypassed = p_bypassed


func save() -> Dictionary:
	return {"id": id, "part": part, "bypassed": bypassed}


static func restore(state: Dictionary) -> TvFault:
	return TvFault.new(StringName(state.id), int(state.part), state.bypassed)
