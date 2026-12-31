#pragma once

#include <godot_cpp/classes/project_settings.hpp>

#include <sqlite3.h>

// Kleine Hüllen um SQLite: Verbindung und Abfrage schließen sich selbst.
namespace tramverse {

struct Database {
	sqlite3 *handle = nullptr;

	Database() = default;
	Database(const Database &) = delete;
	Database &operator=(const Database &) = delete;
	~Database() { sqlite3_close_v2(handle); }

	// Öffnet network.sqlite nur lesend und prüft die Hauptversion des Vertrags.
	godot::Error open(const godot::String &path);
};

struct Query {
	sqlite3_stmt *stmt = nullptr;

	Query(sqlite3 *db, const char *sql) { sqlite3_prepare_v2(db, sql, -1, &stmt, nullptr); }
	Query(const Query &) = delete;
	Query &operator=(const Query &) = delete;
	~Query() { sqlite3_finalize(stmt); }

	// Wird wahr, wenn eine Abfrage anders als mit SQLITE_DONE endet. Bleibt über restart() hinweg stehen.
	bool failed = false;

	bool step() {
		if (!stmt) {
			return false;
		}
		const int state = sqlite3_step(stmt);
		failed = failed || (state != SQLITE_ROW && state != SQLITE_DONE);
		return state == SQLITE_ROW;
	}
	void restart(const char *key) {
		sqlite3_reset(stmt);
		sqlite3_bind_text(stmt, 1, key, -1, SQLITE_TRANSIENT);
	}
	double number(int column) const { return sqlite3_column_double(stmt, column); }
	const char *text(int column) const { return (const char *)sqlite3_column_text(stmt, column); }
	bool empty(int column) const { return sqlite3_column_type(stmt, column) == SQLITE_NULL; }
};

} // namespace tramverse
