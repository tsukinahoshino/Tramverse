#include "tv_track_kernel.h"

#include "tv_sqlite.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>

#include <algorithm>
#include <cmath>
#include <memory>

using namespace godot;

namespace tramverse {

namespace {

constexpr double PI = 3.14159265358979323846;
constexpr double STEP_M = 2.0;
constexpr double NODES[5] = { -0.9061798459386640, -0.5384693101056831, 0.0, 0.5384693101056831, 0.9061798459386640 };
constexpr double WEIGHTS[5] = { 0.2369268850561891, 0.4786286704993665, 0.5688888888888889, 0.4786286704993665, 0.2369268850561891 };

struct Point {
	double x, y, phi;
};

// Lage nach s Metern auf einem Element mit linear veränderlicher Krümmung.
Point advance(double x, double y, double phi, double k0, double slope, double s) {
	const double end = phi + k0 * s + 0.5 * slope * s * s;
	if (slope == 0.0) {
		if (k0 == 0.0) {
			return { x + s * std::cos(phi), y + s * std::sin(phi), phi };
		}
		return { x + (std::sin(end) - std::sin(phi)) / k0, y - (std::cos(end) - std::cos(phi)) / k0, end };
	}
	const int parts = std::max(1, (int)std::ceil(s / STEP_M));
	const double h = s / parts;
	double dx = 0.0;
	double dy = 0.0;
	for (int i = 0; i < parts; i++) {
		const double mid = (i + 0.5) * h;
		for (int n = 0; n < 5; n++) {
			const double u = mid + 0.5 * h * NODES[n];
			const double a = phi + k0 * u + 0.5 * slope * u * u;
			dx += WEIGHTS[n] * std::cos(a);
			dy += WEIGHTS[n] * std::sin(a);
		}
	}
	return { x + 0.5 * h * dx, y + 0.5 * h * dy, end };
}

} // namespace

Error TvTrackKernel::load_network(const String &db_path) {
	segments.clear();
	elements.clear();
	gradients.clear();
	cants.clear();
	index_by_id.clear();

	Database db;
	const Error opened = db.open(db_path);
	if (opened != OK) {
		return opened;
	}

	Query rows(db.handle, "SELECT s.id, s.length_m, s.start_azimuth_deg, n.east_m, n.north_m, n.height_m FROM segment s JOIN node n ON n.id = s.from_node ORDER BY s.idx");
	Query alignment(db.handle, "SELECT length_m, radius_start_m, radius_end_m, turn FROM alignment WHERE segment_id = ? ORDER BY seq");
	Query gradient(db.handle, "SELECT from_m, to_m, start_permille, end_permille FROM gradient WHERE segment_id = ? ORDER BY from_m");
	Query cant(db.handle, "SELECT from_m, to_m, start_mm, end_mm FROM cant WHERE segment_id = ? ORDER BY from_m");
	ERR_FAIL_COND_V_MSG(!rows.stmt || !alignment.stmt || !gradient.stmt || !cant.stmt, ERR_FILE_CORRUPT, sqlite3_errmsg(db.handle));

	while (rows.step()) {
		const char *id = rows.text(0);
		Segment segment;
		segment.id = StringName(String::utf8(id));
		segment.length = rows.number(1);

		Point at = { rows.number(3), rows.number(4), (90.0 - rows.number(2)) * PI / 180.0 };
		double s = 0.0;
		segment.elements = (uint32_t)elements.size();
		for (alignment.restart(id); alignment.step();) {
			const double length = alignment.number(0);
			const double sign = !alignment.empty(3) && alignment.text(3)[0] == 'r' ? -1.0 : 1.0;
			const double k0 = alignment.empty(1) ? 0.0 : sign / alignment.number(1);
			const double k1 = alignment.empty(2) ? 0.0 : sign / alignment.number(2);
			const double slope = (k1 - k0) / length;
			elements.push_back({ s, length, at.x, at.y, at.phi, k0, slope });
			at = advance(at.x, at.y, at.phi, k0, slope, length);
			s += length;
		}
		segment.elements_end = (uint32_t)elements.size();

		double height = rows.number(5);
		segment.gradients = (uint32_t)gradients.size();
		for (gradient.restart(id); gradient.step();) {
			const Interval part = { gradient.number(0), gradient.number(1), gradient.number(2), gradient.number(3), height };
			gradients.push_back(part);
			height += (part.start + part.end) * 0.0005 * (part.to - part.from);
		}
		segment.gradients_end = (uint32_t)gradients.size();
		segment.cants = (uint32_t)cants.size();
		for (cant.restart(id); cant.step();) {
			cants.push_back({ cant.number(0), cant.number(1), cant.number(2), cant.number(3), 0.0 });
		}
		segment.cants_end = (uint32_t)cants.size();
		ERR_FAIL_COND_V_MSG(segment.elements == segment.elements_end || segment.gradients == segment.gradients_end, ERR_FILE_CORRUPT, "Segment ohne Trassierung oder Neigung.");

		index_by_id[segment.id] = (int)segments.size();
		segments.push_back(segment);
	}
	// Ein Lesefehler sieht sonst wie das Ende der Daten aus: lieber gar kein Netz als ein halbes.
	if (rows.failed || alignment.failed || gradient.failed || cant.failed) {
		segments.clear();
		elements.clear();
		gradients.clear();
		cants.clear();
		index_by_id.clear();
		ERR_FAIL_V_MSG(ERR_FILE_CORRUPT, sqlite3_errmsg(db.handle));
	}
	return segments.empty() ? ERR_FILE_CORRUPT : OK;
}

int TvTrackKernel::segment_index(const StringName &id) const {
	const HashMap<StringName, int>::ConstIterator found = index_by_id.find(id);
	return found ? found->value : -1;
}

StringName TvTrackKernel::segment_id(int index) const {
	ERR_FAIL_INDEX_V(index, segment_count(), StringName());
	return segments[index].id;
}

double TvTrackKernel::segment_length_m(int index) const {
	ERR_FAIL_INDEX_V(index, segment_count(), 0.0);
	return segments[index].length;
}

void TvTrackKernel::evaluate(const Segment &segment, double at, double *out) const {
	at = std::clamp(at, 0.0, segment.length);

	const Element *element = &elements[segment.elements];
	const Element *last = &elements[segment.elements_end - 1];
	while (element < last && at > element->at + element->length) {
		element++;
	}
	const double s = at - element->at;
	const Point p = advance(element->x, element->y, element->phi, element->k0, element->slope, s);

	const Interval *part = &gradients[segment.gradients];
	const Interval *steepest = &gradients[segment.gradients_end - 1];
	while (part < steepest && at > part->to) {
		part++;
	}
	const double d = at - part->from;
	const double change = (part->end - part->start) / (part->to - part->from);

	double cant = 0.0;
	for (uint32_t i = segment.cants; i < segment.cants_end; i++) {
		const Interval &c = cants[i];
		if (at >= c.from && at <= c.to) {
			cant = c.start + (c.end - c.start) * (at - c.from) / (c.to - c.from);
			break;
		}
	}

	double azimuth = std::fmod(90.0 - p.phi * 180.0 / PI, 360.0);
	out[0] = p.x;
	out[1] = p.y;
	out[2] = part->height + (part->start * d + 0.5 * change * d * d) * 0.001;
	out[3] = azimuth < 0.0 ? azimuth + 360.0 : azimuth;
	out[4] = part->start + change * d;
	out[5] = element->k0 + element->slope * s;
	out[6] = cant;
}

PackedFloat64Array TvTrackKernel::sample(const PackedFloat64Array &positions) const {
	const int64_t count = positions.size() / 2;
	PackedFloat64Array out;
	out.resize(count * SAMPLE_STRIDE);
	const double *in = positions.ptr();
	double *to = out.ptrw();
	for (int64_t i = 0; i < count; i++) {
		const int index = (int)in[i * 2];
		ERR_FAIL_INDEX_V(index, segment_count(), PackedFloat64Array());
		evaluate(segments[index], in[i * 2 + 1], to + i * SAMPLE_STRIDE);
	}
	return out;
}

void TvTrackKernel::_bind_methods() {
	ClassDB::bind_method(D_METHOD("load_network", "db_path"), &TvTrackKernel::load_network);
	ClassDB::bind_method(D_METHOD("segment_count"), &TvTrackKernel::segment_count);
	ClassDB::bind_method(D_METHOD("segment_index", "id"), &TvTrackKernel::segment_index);
	ClassDB::bind_method(D_METHOD("segment_id", "index"), &TvTrackKernel::segment_id);
	ClassDB::bind_method(D_METHOD("segment_length_m", "index"), &TvTrackKernel::segment_length_m);
	ClassDB::bind_method(D_METHOD("sample", "positions"), &TvTrackKernel::sample);
}

} // namespace tramverse
