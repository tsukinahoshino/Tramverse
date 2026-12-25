#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/templates/hash_map.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>

#include <cstdint>
#include <vector>

namespace tramverse {

// Gleisgeometrie im Simulationskern. Lädt die Trassierung aus network.sqlite und wertet
// viele Stellen in einem Aufruf aus. Rechenweg und Vorzeichen wie tools/tramverse/geometry.py.
class TvTrackKernel : public godot::RefCounted {
	GDCLASS(TvTrackKernel, godot::RefCounted)

public:
	static constexpr int SAMPLE_STRIDE = 7;

	godot::Error load_network(const godot::String &db_path);
	int segment_count() const { return (int)segments.size(); }
	int segment_index(const godot::StringName &id) const;
	godot::StringName segment_id(int index) const;
	double segment_length_m(int index) const;
	godot::PackedFloat64Array sample(const godot::PackedFloat64Array &positions) const;

protected:
	static void _bind_methods();

private:
	struct Element {
		double at, length; // Meter ab Segmentanfang
		double x, y, phi; // Lage und Richtung am Elementanfang
		double k0, slope; // Krümmung und ihre Änderung je Meter
	};
	struct Interval {
		double from, to, start, end, height; // height: Höhe am Abschnittsanfang, nur bei Neigung
	};
	struct Segment {
		godot::StringName id;
		double length;
		uint32_t elements, elements_end;
		uint32_t gradients, gradients_end;
		uint32_t cants, cants_end;
	};

	std::vector<Segment> segments;
	std::vector<Element> elements;
	std::vector<Interval> gradients;
	std::vector<Interval> cants;
	godot::HashMap<godot::StringName, int> index_by_id;

	void evaluate(const Segment &segment, double at, double *out) const;
};

} // namespace tramverse
