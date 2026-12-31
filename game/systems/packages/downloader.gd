extends RefCounted
## Lädt Verzeichnisse, einzelne Dateien und Teile eines Archivs. Die Methoden blockieren und gehören in einen eigenen Faden.
##
## Angefangene Dateien heißen .part und werden beim nächsten Versuch per HTTP-Range fortgesetzt. Signatur und Prüfsummen
## schützen den Inhalt, deshalb ist für Stadtpakete auch http erlaubt, etwa im eigenen Netz. App-Updates setzen https_only.

const TIMEOUT_MS := 30000
const CHUNK := 1 << 16
const MAX_REDIRECTS := 5
## Obergrenze für Manifest, Signatur und Verzeichnis.
const SMALL_LIMIT := 4 << 20

## Wird vom Hauptfaden gesetzt. Bereits Geladenes bleibt liegen.
var cancelled := false
## Lehnt alles ab, was nicht über HTTPS kommt, auch nach einer Umleitung.
var https_only := false
## HTTP-Code der letzten Antwort, 0 ohne Antwort.
var last_code := 0

const STOP := "genug"


## {tls, host, port, path} zu einer http- oder https-Adresse, leer bei anderen.
static func split(url: String) -> Dictionary:
	var tls := url.begins_with("https://")
	if not tls and not url.begins_with("http://"):
		return {}
	var rest := url.substr(8 if tls else 7)
	var slash := rest.find("/")
	var authority := rest if slash < 0 else rest.substr(0, slash)
	var colon := authority.rfind(":")
	var bracket := authority.rfind("]")
	var host := authority if colon < 0 or colon < bracket else authority.substr(0, colon)
	var port := (443 if tls else 80) if colon < 0 or colon < bracket else authority.substr(colon + 1).to_int()
	if host == "" or port <= 0:
		return {}
	return {"tls": tls, "host": host.trim_prefix("[").trim_suffix("]"), "port": port, "path": "/" if slash < 0 else rest.substr(slash)}


## Löst eine Angabe wie in einem Verweis gegen die Adresse base auf.
static func resolve(base: String, reference: String) -> String:
	if reference.begins_with("http://") or reference.begins_with("https://"):
		return reference
	var parts := split(base)
	if parts.is_empty():
		return reference
	var origin := "%s://%s" % ["https" if parts.tls else "http", base.get_slice("://", 1).get_slice("/", 0)]
	if reference.begins_with("/"):
		return origin + reference
	var folder := String(parts.path).get_slice("?", 0)
	folder = folder.substr(0, folder.rfind("/") + 1)
	return origin + folder + reference


## Leerzeichen und Zeichen außerhalb von ASCII für die Anfragezeile verschlüsseln, alles andere bleibt.
static func escape(path: String) -> String:
	var out := ""
	for byte in path.to_utf8_buffer():
		out += "%%%02X" % byte if byte <= 32 or byte >= 127 else String.chr(byte)
	return out


## Ist path ein Dateiname innerhalb des Pakets, ohne Sprünge nach außen?
static func safe_path(path: String) -> bool:
	if path == "" or path.begins_with("/") or path.contains("\\") or path.contains(":"):
		return false
	for part in path.split("/"):
		if part in ["", ".", ".."]:
			return false
	return true


## Ganze Antwort als Bytes: {data, error}. Mit first nur der Anfang der Datei, mindestens so viele Bytes, wenn es sie gibt.
func fetch(url: String, first := 0) -> Dictionary:
	var out := PackedByteArray()
	var error := _request(url, ["Range: bytes=0-%d" % (first - 1)] if first > 0 else [], func(code: int, _headers: Dictionary) -> String:
		return "" if code == 200 or first > 0 and code == 206 else _refusal(code), func(chunk: PackedByteArray) -> String:
		out.append_array(chunk)
		if first > 0 and out.size() >= first:
			return STOP
		return "" if out.size() <= SMALL_LIMIT else "Antwort ist zu groß")
	return {"data": out, "error": "" if error == STOP else error}


static func _refusal(code: int) -> String:
	match code:
		404:
			return "Die Datei gibt es dort nicht (404)"
		403, 429:
			return "Der Server nimmt gerade keine weiteren Anfragen an (%d). Bitte später noch einmal versuchen" % code
	return "Der Server antwortet mit %d" % code


## Lädt aufeinanderfolgende Stücke einer großen Datei in einem Zug. Je Stück {offset, bytes, sha256, target}. Das erste darf
## angefangen sein. got(bytes) meldet, wie viel aller Stücke schon da ist.
func stream(url: String, pieces: Array, got: Callable) -> String:
	var part: String = pieces[0].target + ".part"
	var have := _size(part)
	if have >= int(pieces[0].bytes):
		DirAccess.remove_absolute(part)
		have = 0
	var from: int = pieces[0].offset + have
	var last: int = pieces[-1].offset + pieces[-1].bytes - 1
	# at: Stück, in: Bytes darin, done: Bytes aller fertigen Stücke, skip: Bytes vor dem Anfang, wenn der Server kein Range kennt
	var state := {"at": 0, "in": have, "done": 0, "skip": 0, "file": null}
	var open := func() -> bool:
		var path: String = pieces[state.at].target + ".part"
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		state.file = FileAccess.open(path, FileAccess.READ_WRITE if state.in > 0 else FileAccess.WRITE)
		if state.file:
			(state.file as FileAccess).seek(state.in)
		return state.file != null
	var error := _request(url, ["Range: bytes=%d-%d" % [from, last]], func(code: int, answer: Dictionary) -> String:
		if code == 200:
			state.skip = from
		elif code != 206 or not String(answer.get("content-range", "")).begins_with("bytes %d-" % from):
			return _refusal(code)
		return "" if open.call() else "Zielordner ist nicht beschreibbar", func(chunk: PackedByteArray) -> String:
		var start := mini(state.skip, chunk.size())
		state.skip -= start
		while start < chunk.size():
			if state.at >= pieces.size():
				return STOP
			var piece: Dictionary = pieces[state.at]
			var take := mini(chunk.size() - start, int(piece.bytes) - state.in)
			(state.file as FileAccess).store_buffer(chunk.slice(start, start + take))
			if (state.file as FileAccess).get_error() != OK:
				return "Zu wenig Speicherplatz"
			start += take
			state.in += take
			if state.in == int(piece.bytes):
				(state.file as FileAccess).close()
				state.file = null
				var problem := _finish(piece)
				if problem != "":
					return problem
				state.done += int(piece.bytes)
				state.at += 1
				state.in = 0
				if state.at < pieces.size() and not open.call():
					return "Zielordner ist nicht beschreibbar"
			got.call(state.done + state.in)
		return "")
	if state.file:
		(state.file as FileAccess).close()
	if error != "" and error != STOP:
		return error
	return "" if state.at == pieces.size() else "Der Download ist unvollständig"


## Prüft ein fertiges Stück und gibt ihm seinen Namen.
static func _finish(piece: Dictionary) -> String:
	var part: String = piece.target + ".part"
	if _hash(part) != piece.sha256:
		DirAccess.remove_absolute(part)
		return "Die Prüfsumme stimmt nicht, die Datei wird beim nächsten Versuch neu geladen"
	if FileAccess.file_exists(piece.target):
		DirAccess.remove_absolute(piece.target)
	return "" if DirAccess.rename_absolute(part, piece.target) == OK else "Datei lässt sich nicht ablegen"


## Lädt url nach target, setzt einen Teil fort und prüft Größe und SHA-256. got(bytes) meldet den Fortschritt.
func file(url: String, target: String, bytes: int, sha256: String, got: Callable) -> String:
	if FileAccess.file_exists(target) and _size(target) == bytes and _hash(target) == sha256:
		got.call(bytes)
		return ""
	var part := target + ".part"
	var have := _size(part)
	if have > bytes:
		DirAccess.remove_absolute(part)
		have = 0
	DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	if have < bytes:
		var sink: Array = [null, have]
		var headers: PackedStringArray = ["Range: bytes=%d-" % have] if have > 0 else []
		var error := _request(url, headers, func(code: int, answer: Dictionary) -> String:
			if code == 206 and String(answer.get("content-range", "")).begins_with("bytes %d-" % sink[1]):
				sink[0] = FileAccess.open(part, FileAccess.READ_WRITE)
				if sink[0]:
					sink[0].seek(sink[1])
			elif code == 200:
				sink[0] = FileAccess.open(part, FileAccess.WRITE)
				sink[1] = 0
			else:
				return _refusal(code)
			return "" if sink[0] else "Zielordner ist nicht beschreibbar", func(chunk: PackedByteArray) -> String:
			sink[0].store_buffer(chunk)
			if sink[0].get_error() != OK:
				return "Zu wenig Speicherplatz"
			sink[1] += chunk.size()
			if sink[1] > bytes:
				return "Die Datei ist größer als angegeben"
			got.call(sink[1])
			return "")
		if sink[0]:
			sink[0].close()
		if error != "":
			return error
	if _size(part) != bytes:
		return "Der Download ist unvollständig"
	return _finish({"target": target, "sha256": sha256})


static func _size(path: String) -> int:
	var file := FileAccess.open(path, FileAccess.READ)
	return file.get_length() if file else 0


static func matches(path: String, sha256: String) -> bool:
	return _hash(path) == sha256


static func _hash(path: String) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	return TvPackageVerifier.hash_file(file).hex_encode() if file else ""


## GET mit Umleitungen. head(code, headers) und body(chunk) geben einen Fehlertext oder "" zurück.
func _request(url: String, headers: PackedStringArray, head: Callable, body: Callable, redirects := MAX_REDIRECTS) -> String:
	var parts := split(url)
	if parts.is_empty():
		return "Keine gültige Adresse: %s" % url
	if https_only and not parts.tls:
		return "Diese Adresse ist nicht über HTTPS gesichert"
	last_code = 0
	var client := HTTPClient.new()
	client.read_chunk_size = CHUNK
	if client.connect_to_host(parts.host, parts.port, TLSOptions.client() if parts.tls else null) != OK:
		return "Keine Verbindung zu %s" % parts.host
	var problem := _wait(client, [HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING])
	if problem != "":
		return problem
	if client.get_status() != HTTPClient.STATUS_CONNECTED:
		return "Keine Verbindung zu %s" % parts.host
	var send := PackedStringArray(["User-Agent: Tramverse", "Accept-Encoding: identity"]) + headers
	if client.request(HTTPClient.METHOD_GET, escape(parts.path), send) != OK:
		return "Anfrage schlägt fehl"
	problem = _wait(client, [HTTPClient.STATUS_REQUESTING])
	if problem != "":
		return problem
	if not client.has_response():
		return "Keine Antwort von %s" % parts.host
	var code := client.get_response_code()
	last_code = code
	var answer := {}
	var raw := client.get_response_headers_as_dictionary()
	for key: String in raw:
		answer[key.to_lower()] = raw[key]
	if code in [301, 302, 303, 307, 308] and answer.has("location"):
		if redirects <= 0:
			return "Zu viele Umleitungen"
		return _request(resolve(url, answer.location), headers, head, body, redirects - 1)
	problem = head.call(code, answer)
	if problem != "":
		return problem
	var last := Time.get_ticks_msec()
	var expected := client.get_response_body_length()
	var received := 0
	while client.get_status() == HTTPClient.STATUS_BODY:
		if cancelled:
			return "Angehalten"
		client.poll()
		var chunk := client.read_response_body_chunk()
		if chunk.is_empty():
			if Time.get_ticks_msec() - last > TIMEOUT_MS:
				return "Der Server antwortet nicht mehr"
			OS.delay_msec(5)
			continue
		last = Time.get_ticks_msec()
		received += chunk.size()
		problem = body.call(chunk)
		if problem != "":
			return problem
	if cancelled:
		return "Angehalten"
	# Ohne angekündigte Länge endet eine Antwort regulär mit dem Schließen, dann ist der Status nicht CONNECTION_ERROR.
	if client.get_status() == HTTPClient.STATUS_CONNECTION_ERROR or expected >= 0 and received < expected:
		return "Die Verbindung brach ab"
	return ""


func _wait(client: HTTPClient, states: Array) -> String:
	var began := Time.get_ticks_msec()
	while client.get_status() in states:
		if cancelled:
			return "Angehalten"
		if Time.get_ticks_msec() - began > TIMEOUT_MS:
			return "Zeitüberschreitung"
		client.poll()
		OS.delay_msec(10)
	return ""
