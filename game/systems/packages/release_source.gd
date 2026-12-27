extends RefCounted
## Findet das Verzeichnis der offiziellen Veröffentlichungen auf GitHub. Alles läuft über HTTPS und ohne Konto.

const PROJECT := "tsukinahoshino/Tramverse"
const PAGE := "https://github.com/%s/releases" % PROJECT
const LIST := "https://api.github.com/repos/%s/releases?per_page=10" % PROJECT
const CATALOG := "verzeichnis.json"
const SIGNATURE := "verzeichnis.sig"

const Downloader := preload("res://systems/packages/downloader.gd")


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
		if not item is Dictionary or item.get("draft", false) or not item.get("assets") is Array:
			continue
		var links := {}
		for asset: Variant in item.assets:
			if asset is Dictionary:
				links[String(asset.get("name", ""))] = String(asset.get("browser_download_url", ""))
		if links.has(CATALOG):
			out.append({"version": String(item.get("tag_name", "")).trim_prefix("v"), "catalog": links[CATALOG], "signature": links.get(SIGNATURE, ""), "page": String(item.get("html_url", PAGE))})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return newer(a.version, b.version))
	return out


## Verzeichnis der Städte für diese App: das ihrer eigenen Fassung, sonst das neueste. {url, data, error}. Läuft im Faden.
static func city_catalog(job: Downloader) -> Dictionary:
	job.https_only = true
	var own := "%s/download/v%s/%s" % [PAGE, app_version(), CATALOG]
	var answer := job.fetch(own)
	if answer.error == "":
		return {"url": own, "data": answer.data, "error": ""}
	if job.last_code != 404:
		return {"url": own, "data": PackedByteArray(), "error": answer.error}
	answer = job.fetch(LIST)
	if answer.error != "":
		return {"url": LIST, "data": PackedByteArray(), "error": answer.error}
	var found := releases((answer.data as PackedByteArray).get_string_from_utf8())
	if found.is_empty():
		return {"url": LIST, "data": PackedByteArray(), "error": "Auf GitHub sind noch keine Städte zum Laden veröffentlicht. Eine Stadtdatei (.tvpaket) lässt sich trotzdem öffnen"}
	answer = job.fetch(found[0].catalog)
	return {"url": found[0].catalog, "data": answer.data, "error": answer.error}
