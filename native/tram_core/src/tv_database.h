#pragma once

#include "tv_sqlite.h"

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/typed_array.hpp>

namespace tramverse {

// Lesezugriff auf network.sqlite für alle Systeme. Im Spiel geht der Weg über TvCityPackage.rows().
class TvDatabase : public godot::RefCounted {
	GDCLASS(TvDatabase, godot::RefCounted)

public:
	godot::Error open(const godot::String &path);
	godot::TypedArray<godot::Dictionary> rows(const godot::String &sql, const godot::Array &arguments) const;

protected:
	static void _bind_methods();

private:
	Database db;
};

} // namespace tramverse
