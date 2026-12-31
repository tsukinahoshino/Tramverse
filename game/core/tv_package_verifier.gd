class_name TvPackageVerifier
extends RefCounted
## Prüft einen Paketordner: Signatur, Versionen, Vollständigkeit, Prüfsummen und Pack-Inhalt.

const CONTRACT_MAJOR := "1"
const HASH_BLOCK := 1 << 20
const ROLE_ASSETS := "assets"


## Leerer Text, wenn alles stimmt, sonst der Grund der Ablehnung. Weglassbare Teile (part) dürfen fehlen, sind aber geprüft, wenn sie da sind.
static func verify(folder: String, public_key: CryptoKey, platform: String) -> String:
	var raw := FileAccess.get_file_as_bytes(folder.path_join("manifest.json"))
	var signature := FileAccess.get_file_as_bytes(folder.path_join("manifest.sig"))
	if raw.is_empty() or signature.is_empty():
		return "Manifest oder Signatur fehlt"
	if not signed(raw, signature, public_key):
		return "Signatur ist ungültig"
	var manifest: Variant = JSON.parse_string(raw.get_string_from_utf8())
	if not manifest is Dictionary or manifest.get("format") != "tramverse.package-manifest":
		return "Manifest hat ein unbekanntes Format"
	var mismatch := compatible(manifest.compatibility)
	if mismatch != "":
		return mismatch
	var known := {"manifest.json": true, "manifest.sig": true}
	for entry: Dictionary in manifest.files:
		known[entry.path] = true
		if entry.platform != "all" and entry.platform != platform:
			continue
		var path := folder.path_join(entry.path)
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null and entry.has("part"):
			continue
		if file == null:
			return "%s fehlt" % entry.path
		if file.get_length() != int(entry.bytes):
			return "%s hat die falsche Größe" % entry.path
		if hash_file(file).hex_encode() != entry.sha256:
			return "%s ist beschädigt" % entry.path
		if entry.role == ROLE_ASSETS:
			var problem := TvPackIndex.check(path, "city/%s/" % manifest.package_id)
			if problem != "":
				return problem
	for path in _files(folder, ""):
		if not known.has(path):
			return "%s steht nicht im Manifest" % path
	return ""


## Stammt data vom Herausgeber, dessen Schlüssel in der App liegt?
static func signed(data: PackedByteArray, signature: PackedByteArray, public_key: CryptoKey) -> bool:
	return Crypto.new().verify(HashingContext.HASH_SHA256, _sha256(data), signature, public_key)


## Passen Vertrag, App-Version und Engine zum Block compatibility? Leerer Text oder Grund.
static func compatible(needs: Dictionary) -> String:
	if String(needs.contract).get_slice(".", 0) != CONTRACT_MAJOR:
		return "Paket braucht Vertragsversion %s" % needs.contract
	var app: String = ProjectSettings.get_setting("application/config/version")
	if older(app, needs.app_min):
		return "Paket braucht mindestens App-Version %s" % needs.app_min
	if needs.app_max_exclusive != null and not older(app, needs.app_max_exclusive):
		return "Paket läuft nur mit App-Versionen vor %s" % needs.app_max_exclusive
	if String(needs.godot).get_slice(".", 1).to_int() > Engine.get_version_info().minor:
		return "Paket ist mit einem neueren Godot gebaut als diese App"
	return ""


## Ist version älter als than? Verglichen werden Haupt-, Neben- und Korrekturstelle.
static func older(version: String, than: String) -> bool:
	for i in 3:
		var a := version.get_slice("-", 0).get_slice(".", i).to_int()
		var b := than.get_slice("-", 0).get_slice(".", i).to_int()
		if a != b:
			return a < b
	return false


## Leer, wenn sich die Datei nicht bis zum Ende lesen lässt.
static func hash_file(file: FileAccess) -> PackedByteArray:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	while file.get_position() < file.get_length():
		var block := file.get_buffer(HASH_BLOCK)
		if block.is_empty():
			return PackedByteArray()
		context.update(block)
	return context.finish()


static func _sha256(data: PackedByteArray) -> PackedByteArray:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(data)
	return context.finish()


static func _files(folder: String, prefix: String) -> PackedStringArray:
	var out: PackedStringArray = []
	for name in DirAccess.get_files_at(folder.path_join(prefix)):
		out.append(prefix.path_join(name))
	for name in DirAccess.get_directories_at(folder.path_join(prefix)):
		out.append_array(_files(folder, prefix.path_join(name)))
	return out
