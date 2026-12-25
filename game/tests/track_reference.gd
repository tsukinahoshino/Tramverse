class_name TvTrackReference
extends RefCounted
## Gleisgeometrie in reinem GDScript. Dient als Gegenprobe zum C++-Kern und als Vergleich im Benchmark.

const STEP_M := 2.0
const NODES: PackedFloat64Array = [-0.9061798459386640, -0.5384693101056831, 0.0, 0.5384693101056831, 0.9061798459386640]
const WEIGHTS: PackedFloat64Array = [0.2369268850561891, 0.4786286704993665, 0.5688888888888889, 0.4786286704993665, 0.2369268850561891]
## Je Element: Anfang, Länge, x, y, phi, Krümmung, Änderung der Krümmung.
const ELEMENT := 7
## Je Neigungsabschnitt: von, bis, Anfang, Ende, Höhe.
const GRADIENT := 5

var _elements := PackedFloat64Array()
var _gradients := PackedFloat64Array()
var _first_element := PackedInt32Array()
var _first_gradient := PackedInt32Array()
var _length := PackedFloat64Array()
var _x: float
var _y: float
var _phi: float


func load_json(path: String) -> void:
	var track: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var nodes := {}
	for node: Dictionary in track.nodes:
		nodes[node.id] = node.position
	for segment: Dictionary in track.segments:
		var start: Array = nodes[segment.from_node]
		_x = start[0]
		_y = start[1]
		_phi = deg_to_rad(90.0 - segment.start_azimuth_deg)
		_first_element.append(_elements.size())
		var at := 0.0
		for element: Dictionary in segment.alignment:
			var side := -1.0 if element.get("turn") == "right" else 1.0
			var r0: Variant = element.get("radius_start_m", element.get("radius_m"))
			var r1: Variant = element.get("radius_end_m", element.get("radius_m"))
			var k0: float = side / r0 if r0 else 0.0
			var k1: float = side / r1 if r1 else 0.0
			var slope: float = (k1 - k0) / element.length_m
			_elements.append_array([at, element.length_m, _x, _y, _phi, k0, slope])
			_advance(_x, _y, _phi, k0, slope, element.length_m)
			at += element.length_m
		_length.append(at)
		_first_gradient.append(_gradients.size())
		var height: float = start[2]
		for part: Dictionary in segment.gradient:
			_gradients.append_array([part.from_m, part.to_m, part.start_permille, part.end_permille, height])
			height += (part.start_permille + part.end_permille) * 0.0005 * (part.to_m - part.from_m)
	_first_element.append(_elements.size())
	_first_gradient.append(_gradients.size())


func _advance(x: float, y: float, phi: float, k0: float, slope: float, s: float) -> void:
	var end := phi + k0 * s + 0.5 * slope * s * s
	if slope == 0.0:
		if k0 == 0.0:
			_x = x + s * cos(phi)
			_y = y + s * sin(phi)
		else:
			_x = x + (sin(end) - sin(phi)) / k0
			_y = y - (cos(end) - cos(phi)) / k0
		_phi = end
		return
	var parts := maxi(1, ceili(s / STEP_M))
	var h := s / parts
	var dx := 0.0
	var dy := 0.0
	for i in parts:
		var mid := (i + 0.5) * h
		for n in 5:
			var u := mid + 0.5 * h * NODES[n]
			var a := phi + k0 * u + 0.5 * slope * u * u
			dx += WEIGHTS[n] * cos(a)
			dy += WEIGHTS[n] * sin(a)
	_x = x + 0.5 * h * dx
	_y = y + 0.5 * h * dy
	_phi = end


## Gleiche Ein- und Ausgabe wie TvTrackApi.sample().
func sample(positions: PackedFloat64Array) -> PackedFloat64Array:
	@warning_ignore("integer_division")
	var count := positions.size() / 2
	var out := PackedFloat64Array()
	out.resize(count * TvTrackApi.SAMPLE_STRIDE)
	for i in count:
		var segment := int(positions[i * 2])
		var at := clampf(positions[i * 2 + 1], 0.0, _length[segment])
		var e := _first_element[segment]
		var last := _first_element[segment + 1] - ELEMENT
		while e < last and at > _elements[e] + _elements[e + 1]:
			e += ELEMENT
		var s := at - _elements[e]
		_advance(_elements[e + 2], _elements[e + 3], _elements[e + 4], _elements[e + 5], _elements[e + 6], s)
		var g := _first_gradient[segment]
		last = _first_gradient[segment + 1] - GRADIENT
		while g < last and at > _gradients[g + 1]:
			g += GRADIENT
		var d := at - _gradients[g]
		var change := (_gradients[g + 3] - _gradients[g + 2]) / (_gradients[g + 1] - _gradients[g])
		var o := i * TvTrackApi.SAMPLE_STRIDE
		out[o] = _x
		out[o + 1] = _y
		out[o + 2] = _gradients[g + 4] + (_gradients[g + 2] * d + 0.5 * change * d * d) * 0.001
		out[o + 3] = fposmod(90.0 - rad_to_deg(_phi), 360.0)
		out[o + 4] = _gradients[g + 2] + change * d
		out[o + 5] = _elements[e + 5] + _elements[e + 6] * s
	return out
