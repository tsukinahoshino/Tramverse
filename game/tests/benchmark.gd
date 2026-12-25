extends Node
## Misst die Gleisrechnung in GDScript und C++ und die Prüfsummen für den Paketimport.
## Auf dem Handy als Startszene exportieren (tests/benchmark.tscn), die Werte stehen dann im Bild und im Log.

const VEHICLES := 60
const BOGIES := 4
const TICKS := 2000
const HASH_MIB := 64


func _ready() -> void:
	var lines := PackedStringArray()
	lines.append("%s | %s | %s" % [OS.get_name(), OS.get_processor_name(), "Debug" if OS.is_debug_build() else "Release"])
	var reference := TvTrackReference.new()
	reference.load_json("res://tests/data/track.json")
	var random := RandomNumberGenerator.new()
	random.seed = 1
	var positions := PackedFloat64Array()
	for i in VEHICLES * BOGIES:
		var segment := random.randi_range(0, reference._length.size() - 1)
		positions.append_array([segment, random.randf() * reference._length[segment]])
	lines.append("%d Fahrzeuge mit je %d Drehgestellen, %d Ticks" % [VEHICLES, BOGIES, TICKS])
	lines.append("GDScript:           %8.1f µs je Tick" % _time(func() -> void: reference.sample(positions)))
	if ClassDB.class_exists(&"TvTrackKernel"):
		var kernel: Object = ClassDB.instantiate(&"TvTrackKernel")
		var target := "user://benchmark.sqlite"
		FileAccess.open(target, FileAccess.WRITE).store_buffer(FileAccess.get_file_as_bytes("res://tests/data/network.sqlite"))
		if kernel.load_network(target) == OK:
			lines.append("C++ im Block:       %8.1f µs je Tick" % _time(func() -> void: kernel.sample(positions)))
			lines.append("C++ einzeln gerufen:%8.1f µs je Tick" % _time(func() -> void:
				for i in VEHICLES * BOGIES:
					kernel.sample(positions.slice(i * 2, i * 2 + 2))))
			var a := reference.sample(positions)
			var b: PackedFloat64Array = kernel.sample(positions)
			var worst := 0.0
			for i in VEHICLES * BOGIES:
				var o := i * TvTrackApi.SAMPLE_STRIDE
				worst = maxf(worst, Vector3(a[o] - b[o], a[o + 1] - b[o + 1], a[o + 2] - b[o + 2]).length())
			lines.append("Größte Abweichung:  %8.6f mm" % (worst * 1000.0))
	else:
		lines.append("C++-Bibliothek nicht geladen")
	var block := PackedByteArray()
	block.resize(1 << 20)
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	var begin := Time.get_ticks_usec()
	for i in HASH_MIB:
		context.update(block)
	context.finish()
	lines.append("SHA-256:            %8.0f MiB/s" % (HASH_MIB * 1e6 / (Time.get_ticks_usec() - begin)))
	print("\n".join(lines))
	var label := Label.new()
	label.text = "\n".join(lines)
	add_child(label)
	if DisplayServer.get_name() == "headless":
		get_tree().quit()


## Median aus fünf Läufen in Mikrosekunden je Tick.
func _time(work: Callable) -> float:
	var runs: Array[float] = []
	for run in 5:
		@warning_ignore("integer_division")
		var ticks := TICKS / 5
		var begin := Time.get_ticks_usec()
		for i in ticks:
			work.call()
		runs.append(float(Time.get_ticks_usec() - begin) / ticks)
	runs.sort()
	return runs[2]
