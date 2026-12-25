#include "tv_database.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>

#include <cstring>
#include <vector>

using namespace godot;

namespace tramverse {

namespace {

constexpr int CONTRACT_MAJOR = 1;
constexpr int APPLICATION_ID = 0x54565253; // "TVRS"

bool bind(sqlite3_stmt *stmt, int index, const Variant &value) {
	switch (value.get_type()) {
		case Variant::NIL:
			return sqlite3_bind_null(stmt, index) == SQLITE_OK;
		case Variant::BOOL:
		case Variant::INT:
			return sqlite3_bind_int64(stmt, index, (int64_t)value) == SQLITE_OK;
		case Variant::FLOAT:
			return sqlite3_bind_double(stmt, index, (double)value) == SQLITE_OK;
		case Variant::STRING:
		case Variant::STRING_NAME: {
			const CharString text = String(value).utf8();
			return sqlite3_bind_text(stmt, index, text.get_data(), (int)text.length(), SQLITE_TRANSIENT) == SQLITE_OK;
		}
		default:
			return false;
	}
}

Variant column(sqlite3_stmt *stmt, int index) {
	switch (sqlite3_column_type(stmt, index)) {
		case SQLITE_INTEGER:
			return (int64_t)sqlite3_column_int64(stmt, index);
		case SQLITE_FLOAT:
			return sqlite3_column_double(stmt, index);
		case SQLITE_TEXT:
			return String::utf8((const char *)sqlite3_column_text(stmt, index), sqlite3_column_bytes(stmt, index));
		case SQLITE_BLOB: {
			PackedByteArray bytes;
			bytes.resize(sqlite3_column_bytes(stmt, index));
			if (!bytes.is_empty()) {
				std::memcpy(bytes.ptrw(), sqlite3_column_blob(stmt, index), bytes.size());
			}
			return bytes;
		}
		default:
			return Variant();
	}
}

} // namespace

Error Database::open(const String &path) {
	sqlite3_close_v2(handle);
	handle = nullptr;
	const CharString file = ProjectSettings::get_singleton()->globalize_path(path).utf8();
	if (sqlite3_open_v2(file.get_data(), &handle, SQLITE_OPEN_READONLY, nullptr) != SQLITE_OK) {
		sqlite3_close_v2(handle);
		handle = nullptr;
		return ERR_CANT_OPEN;
	}
	Query application(handle, "PRAGMA application_id");
	Query version(handle, "PRAGMA user_version");
	if (!application.step() || (int)application.number(0) != APPLICATION_ID || !version.step() || (int)version.number(0) / 10000 != CONTRACT_MAJOR) {
		return ERR_FILE_UNRECOGNIZED;
	}
	return OK;
}

Error TvDatabase::open(const String &path) {
	return db.open(path);
}

TypedArray<Dictionary> TvDatabase::rows(const String &sql, const Array &arguments) const {
	TypedArray<Dictionary> out;
	ERR_FAIL_NULL_V_MSG(db.handle, out, "Datenbank ist nicht offen.");
	Query query(db.handle, sql.utf8().get_data());
	ERR_FAIL_NULL_V_MSG(query.stmt, out, sqlite3_errmsg(db.handle));
	ERR_FAIL_COND_V_MSG(sqlite3_bind_parameter_count(query.stmt) != arguments.size(), out, "Anzahl der Werte passt nicht zu den Fragezeichen.");
	for (int i = 0; i < arguments.size(); i++) {
		ERR_FAIL_COND_V_MSG(!bind(query.stmt, i + 1, arguments[i]), out, "Wert lässt sich nicht übergeben.");
	}
	std::vector<String> names;
	for (int i = 0; i < sqlite3_column_count(query.stmt); i++) {
		names.push_back(String::utf8(sqlite3_column_name(query.stmt, i)));
	}
	int state;
	while ((state = sqlite3_step(query.stmt)) == SQLITE_ROW) {
		Dictionary row;
		for (size_t i = 0; i < names.size(); i++) {
			row[names[i]] = column(query.stmt, (int)i);
		}
		out.push_back(row);
	}
	ERR_FAIL_COND_V_MSG(state != SQLITE_DONE, TypedArray<Dictionary>(), sqlite3_errmsg(db.handle));
	return out;
}

void TvDatabase::_bind_methods() {
	ClassDB::bind_method(D_METHOD("open", "path"), &TvDatabase::open);
	ClassDB::bind_method(D_METHOD("rows", "sql", "arguments"), &TvDatabase::rows, DEFVAL(Array()));
}

} // namespace tramverse
