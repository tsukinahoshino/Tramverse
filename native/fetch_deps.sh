#!/bin/sh
# Holt die festgeschriebenen Abhängigkeiten von tram_core nach native/tram_core/third_party.
set -eu
GODOT_CPP=7d69bf214ce5f4bd2a75ce9047f606bdd536e679
SQLITE=sqlite-amalgamation-3540100
SQLITE_SHA256=0a9c8e34352dad46006aa82836d5383bff9dc6bc9ce5a60553c05aa30e6ad1f9
cd "$(dirname "$0")/tram_core"
mkdir -p third_party
if [ ! -d third_party/godot-cpp ]; then
	git init -q third_party/godot-cpp
	git -C third_party/godot-cpp fetch -q --depth 1 https://github.com/godotengine/godot-cpp "$GODOT_CPP"
	git -C third_party/godot-cpp checkout -q FETCH_HEAD
fi
if [ ! -f third_party/sqlite/sqlite3.c ]; then
	curl -fsSL -o third_party/sqlite.zip "https://sqlite.org/2026/$SQLITE.zip"
	echo "$SQLITE_SHA256  third_party/sqlite.zip" | sha256sum -c -
	unzip -q third_party/sqlite.zip -d third_party
	mv "third_party/$SQLITE" third_party/sqlite
	rm third_party/sqlite.zip
fi
