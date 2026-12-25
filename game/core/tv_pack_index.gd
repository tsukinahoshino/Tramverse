class_name TvPackIndex
extends RefCounted
## Liest das Inhaltsverzeichnis eines Godot-Packs, ohne es einzubinden. Format siehe core/io/file_access_pack.cpp in Godot 4.8.
##
## load_resource_pack(pack, false) reicht als Schutz nicht: Einträge zum Entfernen und Delta-Einträge
## wirken trotzdem auf vorhandene Dateien. Deshalb wird das Verzeichnis vorher geprüft.

const MAGIC := 0x43504447
const DIRECTORY_ENCRYPTED := 1
const MAX_FILES := 200000
const ALLOWED: PackedStringArray = ["res", "scn", "ctex", "stex", "bin", "sample", "oggvorbisstr", "mp3str"]


## Leerer Text, wenn jeder Eintrag unter prefix liegt, eine erlaubte Endung hat und nur Daten hinzufügt.
static func check(path: String, prefix: String) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return "Pack nicht lesbar"
	if file.get_32() != MAGIC:
		return "kein Godot-Pack"
	var version := file.get_32()
	if version != 3 and version != 4:
		return "Pack-Format %d nicht unterstützt" % version
	file.seek(file.get_position() + 12)
	if file.get_32() & DIRECTORY_ENCRYPTED:
		return "Verzeichnis ist verschlüsselt"
	file.get_64()
	file.seek(file.get_64())
	var count := file.get_32()
	if count == 0 or count > MAX_FILES:
		return "Verzeichnis ist leer oder zu groß"
	for i in count:
		var name_length := file.get_32()
		if name_length == 0 or name_length > 1024:
			return "ungültiger Eintrag %d" % i
		var entry := file.get_buffer(name_length).get_string_from_utf8().trim_prefix("res://")
		file.seek(file.get_position() + 32)
		var flags := file.get_32()
		if file.get_error() != OK or file.eof_reached():
			return "Verzeichnis ist abgeschnitten"
		if flags != 0:
			return "%s ändert oder entfernt vorhandene Dateien" % entry
		if entry != entry.simplify_path() or not entry.begins_with(prefix):
			return "%s liegt außerhalb von %s" % [entry, prefix]
		if not ALLOWED.has(entry.get_extension()):
			return "%s hat keine erlaubte Endung" % entry
	return ""
