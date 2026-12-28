extends RefCounted
## Adressen der offiziellen Veröffentlichungen auf GitHub. Alles läuft über HTTPS und ohne Konto.
##
## Die App und die Städte liegen getrennt: Neue Fassungen der App stehen als v<Version> mit verzeichnis.json, die Städte in der
## festen Veröffentlichung "stadtdaten", deren Adresse sich mit der App-Version nicht ändert.

const PROJECT := "tsukinahoshino/Tramverse"
const PAGE := "https://github.com/%s/releases" % PROJECT
const LIST := "https://api.github.com/repos/%s/releases?per_page=10" % PROJECT
const CATALOG := "verzeichnis.json"
const SIGNATURE := "verzeichnis.sig"
## Name der Städteablage. Sie ist nie ein App-Update.
const DATA_TAG := "stadtdaten"
const CITY_CATALOG := "https://github.com/%s/releases/download/stadtdaten/stadtverzeichnis.json" % PROJECT
const ENVELOPE := "tramverse.signed-catalog"


static func app_version() -> String:
	return ProjectSettings.get_setting("application/config/version")


## Ist a neuer als b? 0.1.0-rc5 < 0.1.0-rc5.1 < 0.1.0-rc6 < 0.1.0.
static func newer(a: String, b: String) -> bool:
	var left := _key(a)
	var right := _key(b)
	for i in maxi(left.size(), right.size()):
		# Fehlt links eine Stelle, ist rc5 die ältere Fassung von rc5.1.
		var x: int = left[i] if i < left.size() else 0
		var y: int = right[i] if i < right.size() else 0
		if x != y:
			return x > y
	return false


## Haupt-, Neben-, Korrekturstelle, Stufe (dev 0, beta 1, rc 2, fertig 3) und die Zahlen dahinter.
static func _key(version: String) -> Array[int]:
	var out: Array[int] = []
	var core := version.trim_prefix("v").get_slice("-", 0)
	for i in 3:
		out.append(core.get_slice(".", i).to_int() if i < core.get_slice_count(".") else 0)
	var suffix := version.substr(version.find("-") + 1) if version.contains("-") else ""
	out.append(3 if suffix == "" else 2 if suffix.begins_with("rc") else 1 if suffix.begins_with("beta") else 0)
	for hit in RegEx.create_from_string("[0-9]+").search_all(suffix):
		out.append(hit.get_string().to_int())
	return out


## Aus der Antwort von LIST: Veröffentlichungen mit Verzeichnis, neueste zuerst. Je Eintrag version, catalog, signature und page.
static func releases(text: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var data: Variant = JSON.parse_string(text)
	if not data is Array:
		return out
	for item: Variant in data:
		if not item is Dictionary or item.get("draft", false) or String(item.get("tag_name", "")) == DATA_TAG or not item.get("assets") is Array:
			continue
		var links := {}
		for asset: Variant in item.assets:
			if asset is Dictionary:
				links[String(asset.get("name", ""))] = String(asset.get("browser_download_url", ""))
		if links.has(CATALOG):
			out.append({"version": String(item.get("tag_name", "")).trim_prefix("v"), "catalog": links[CATALOG], "signature": links.get(SIGNATURE, ""), "page": String(item.get("html_url", PAGE))})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return newer(a.version, b.version))
	return out


## Öffnet ein signiertes Verzeichnis: {data, error}. data ist der geprüfte Inhalt.
static func open_signed(envelope: Variant, key: CryptoKey) -> Dictionary:
	if not envelope is Dictionary or envelope.get("format") != ENVELOPE or not envelope.get("catalog") is String or not envelope.get("signature") is String:
		return {"data": null, "error": "Das Stadtverzeichnis ist unvollständig oder kein Verzeichnis"}
	var raw := Marshalls.base64_to_raw(envelope.catalog)
	var signature := Marshalls.base64_to_raw(envelope.signature)
	if raw.is_empty() or signature.is_empty() or key == null or not TvPackageVerifier.signed(raw, signature, key):
		return {"data": null, "error": "Das Stadtverzeichnis trägt keine gültige Signatur"}
	return {"data": JSON.parse_string(raw.get_string_from_utf8()), "error": ""}
