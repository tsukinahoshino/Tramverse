extends "res://addons/gut/test.gd"
## Paketprüfung: Signatur, Vollständigkeit, Prüfsummen, fremde Dateien, Verträglichkeit, Versionen und Dateinamen.

const Downloader := preload("res://systems/packages/downloader.gd")
const ReleaseSource := preload("res://systems/packages/release_source.gd")
const FOLDER := "user://gut-paket"

static var _key: CryptoKey


func before_all() -> void:
	_key = Crypto.new().generate_rsa(2048)


func before_each() -> void:
	_wipe()
	DirAccess.make_dir_recursive_absolute(FOLDER.path_join("cabs"))


func after_all() -> void:
	_wipe()


func _wipe(folder := FOLDER) -> void:
	if not DirAccess.dir_exists_absolute(folder):
		return
	for name in DirAccess.get_directories_at(folder):
		_wipe(folder.path_join(name))
	for name in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(name))
	DirAccess.remove_absolute(folder)


func _write(name: String, text: String) -> void:
	var file := FileAccess.open(FOLDER.path_join(name), FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _entry(name: String, text: String, platform := "all") -> Dictionary:
	_write(name, text)
	return {"path": name, "bytes": text.to_utf8_buffer().size(), "sha256": text.sha256_text(), "platform": platform, "role": "data"}


## Schreibt ein kleines, gültig signiertes Paket. needs überschreibt Angaben zur Verträglichkeit.
func _package(needs := {}) -> void:
	var compatibility := {"contract": "1.2.0", "app_min": "0.1.0", "app_max_exclusive": null, "godot": "4.8"}
	compatibility.merge(needs, true)
	var manifest := {"format": "tramverse.package-manifest", "package_id": "gut-paket", "compatibility": compatibility,
		"files": [_entry("network.sqlite", "daten"), _entry("cabs/a.json", "{}"),
			{"path": "nur-android.bin", "bytes": 3, "sha256": "abc".sha256_text(), "platform": "android", "role": "data"}]}
	_write("manifest.json", JSON.stringify(manifest))
	_sign()


func _sign() -> void:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(FileAccess.get_file_as_bytes(FOLDER.path_join("manifest.json")))
	var signature := Crypto.new().sign(HashingContext.HASH_SHA256, context.finish(), _key)
	var file := FileAccess.open(FOLDER.path_join("manifest.sig"), FileAccess.WRITE)
	file.store_buffer(signature)
	file.close()


func _verify(platform := "windows", key: CryptoKey = null) -> String:
	return TvPackageVerifier.verify(FOLDER, key if key else _key, platform)


func test_valid_package_passes_and_other_platform_files_may_be_missing() -> void:
	_package()
	assert_eq(_verify("windows"), "")
	assert_eq(_verify("android"), "nur-android.bin fehlt")


func test_changed_contents_are_rejected() -> void:
	_package()
	_write("network.sqlite", "datem")
	assert_eq(_verify(), "network.sqlite ist beschädigt")
	_write("network.sqlite", "mehr daten")
	assert_eq(_verify(), "network.sqlite hat die falsche Größe")
	DirAccess.remove_absolute(FOLDER.path_join("network.sqlite"))
	assert_eq(_verify(), "network.sqlite fehlt")


func test_files_outside_the_manifest_are_rejected() -> void:
	_package()
	_write("cabs/fremd.gd", "extends Node")
	assert_eq(_verify(), "cabs/fremd.gd steht nicht im Manifest")


func test_signature_must_match_manifest_and_key() -> void:
	_package()
	assert_eq(_verify("windows", Crypto.new().generate_rsa(2048)), "Signatur ist ungültig")
	_write("manifest.json", FileAccess.get_file_as_string(FOLDER.path_join("manifest.json")).replace("gut-paket", "gut-pakat"))
	assert_eq(_verify(), "Signatur ist ungültig")
	DirAccess.remove_absolute(FOLDER.path_join("manifest.sig"))
	assert_eq(_verify(), "Manifest oder Signatur fehlt")


func test_incompatible_packages_are_named() -> void:
	for case: Array in [[{"contract": "2.0.0"}, "Vertragsversion"], [{"app_min": "99.0.0"}, "mindestens App-Version"],
			[{"app_max_exclusive": "0.0.1"}, "vor 0.0.1"], [{"godot": "4.99"}, "neueren Godot"]]:
		_package(case[0])
		assert_string_contains(_verify(), case[1])


func test_version_order() -> void:
	assert_true(TvPackageVerifier.older("0.9.9", "0.10.0"))
	assert_true(TvPackageVerifier.older("1.2.3", "2.0.0"))
	assert_false(TvPackageVerifier.older("1.2.3", "1.2.3"))
	assert_false(TvPackageVerifier.older("1.3.0", "1.2.9"))


func test_download_paths_cannot_leave_the_package() -> void:
	for good: String in ["manifest.json", "vehicles/vh-1.json"]:
		assert_true(Downloader.safe_path(good), good)
	for bad: String in ["", "/etc/passwd", "../x", "a/../../x", "a//b", "C:/x", "a\\b", "./a"]:
		assert_false(Downloader.safe_path(bad), bad)
	assert_eq(Downloader.resolve("https://host:8443/pakete/verzeichnis.json", "stadt/1.0.0/"), "https://host:8443/pakete/stadt/1.0.0/")
	assert_eq(Downloader.split("ftp://host/x"), {})


## Eine Vorabversion der App nimmt Pakete für die fertige Version an, eine kleinere Nummer nicht.
func test_release_candidate_counts_as_its_version() -> void:
	assert_false(TvPackageVerifier.older("0.1.0-rc1", "0.1.0"))
	assert_false(TvPackageVerifier.older("0.1.0", "0.1.0-rc1"))
	assert_true(TvPackageVerifier.older("0.1.0-rc1", "0.1.1"))


func test_app_versions_are_ordered() -> void:
	var order := ["0.1.0-dev", "0.1.0-beta1", "0.1.0-rc4", "0.1.0-rc5", "0.1.0-rc5.1", "0.1.0-rc5.2", "0.1.0-rc6", "0.1.0-rc10", "0.1.0", "0.1.1-rc1", "0.2.0", "1.0.0"]
	for i in order.size():
		for k in order.size():
			assert_eq(ReleaseSource.newer(order[i], order[k]), i > k, "%s neuer als %s" % [order[i], order[k]])
	assert_true(ReleaseSource.newer("v0.1.0-rc6", "0.1.0-rc5.1"))


func test_release_list_reads_only_usable_entries() -> void:
	var asset := func(name: String) -> Dictionary: return {"name": name, "browser_download_url": "https://github.com/x/%s" % name}
	var found := ReleaseSource.releases(JSON.stringify([
		{"tag_name": "v0.1.0-rc5.1", "assets": [asset.call("verzeichnis.json"), asset.call("verzeichnis.sig")]},
		{"tag_name": "v0.1.0-rc4", "assets": [asset.call("Tramverse.apk")]},
		{"tag_name": "v9.0.0", "draft": true, "assets": [asset.call("verzeichnis.json")]},
		{"tag_name": "v0.1.0-rc6", "assets": [asset.call("verzeichnis.json")]}, "unsinn"]))
	assert_eq(found.map(func(r: Dictionary) -> String: return r.version), ["0.1.0-rc6", "0.1.0-rc5.1"])
	assert_eq(found[0].signature, "")
	assert_eq(ReleaseSource.releases("{}"), [] as Array[Dictionary])


func test_optional_part_may_be_missing_but_not_wrong() -> void:
	_package()
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FOLDER.path_join("manifest.json")))
	var extra := _entry("bild.bin", "scharf")
	extra.part = "luftbild"
	manifest.files.append(extra)
	_write("manifest.json", JSON.stringify(manifest))
	_sign()
	assert_eq(TvPackageVerifier.verify(FOLDER, _key, "windows"), "", "mit dem Teil")
	_write("bild.bin", "falsch")
	assert_string_contains(TvPackageVerifier.verify(FOLDER, _key, "windows"), "beschädigt")
	DirAccess.remove_absolute(FOLDER.path_join("bild.bin"))
	assert_eq(TvPackageVerifier.verify(FOLDER, _key, "windows"), "", "ohne den Teil")
