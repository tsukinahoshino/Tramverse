#!/usr/bin/env bash
# Baut alle fünf Städte als ladbare Archive und die App ohne Städte: APK, Setup-EXE und MSI. Läuft auf GitHub (.github/workflows/release.yml) und unter Linux von Hand.
#
#   tools/release/bauen.sh pakete <privater Paketschlüssel>
#   tools/release/bauen.sh export <Zielordner>
#   tools/release/bauen.sh verzeichnis <Zielordner> <privater Paketschlüssel>
#
# GODOT: Pfad zu Godot 4.8, die Exportvorlagen liegen am üblichen Ort. Für "export" zusätzlich ANDROID_HOME, JAVA_HOME und die drei Variablen
# GODOT_ANDROID_KEYSTORE_RELEASE_PATH, _USER und _PASSWORD. Pakete: nsis, wixl.
# Beide Schlüssel müssen die bisherigen sein, sonst nehmen installierte Apps weder Updates noch Stadtpakete an. Das prüft das Skript.
set -euo pipefail
cd "$(dirname "$0")/../.."
: "${GODOT:?Pfad zu Godot fehlt}"
CITIES="brandenburg-havel cottbus erfurt frankfurt-oder potsdam"
APK_CERT=bf1c082bcb2e89c3af58e0c7e435de737e2fc3d281fa7ef9780a1e6eba08f293

schluessel_pruefen() {
	local key=$1
	if ! cmp -s <(openssl pkey -in "$key" -pubout) <(openssl pkey -pubin -in game/core/paket-schluessel.pub -pubout); then
		echo "Der Paketschlüssel passt nicht zu game/core/paket-schluessel.pub" >&2; exit 1
	fi
}

# Die Pakete liegen danach auch in game/packages. Das brauchen die Tests, die Exportvorlagen lassen sie weg.
pakete() {
	local key=$1 city jobs=()
	schluessel_pruefen "$key"
	mkdir -p game/.godot
	echo "res://bin/tram_core.gdextension" > game/.godot/extension_list.cfg
	for city in $CITIES; do
		[ -e "packages-src/$city-current/package.json" ] || python tools/tv_import.py run "configs/import/$city-current.json" --data "data/$city" --out "packages-src/$city-current"
	done
	for city in $CITIES; do
		python tools/tv.py build "packages-src/$city-current" --key "$key" --godot "$GODOT" --bundle --out "dist/$city" & jobs+=($!)
	done
	for job in "${jobs[@]}"; do wait "$job"; done
	for city in $CITIES; do echo "$city-current"; done > game/packages/pakete.txt
}

exportieren() {
	local target version settings tools
	: "${ANDROID_HOME:?}" "${JAVA_HOME:?}" "${GODOT_ANDROID_KEYSTORE_RELEASE_PATH:?}"
	mkdir -p "$1/win"; target=$(cd "$1" && pwd)
	version=$(sed -n 's/^version\/name="\(.*\)"/\1/p' game/export_presets.cfg | head -1)
	settings=${XDG_CONFIG_HOME:-$HOME/.config}/godot/editor_settings-4.8.tres
	if [ ! -e "$settings" ]; then
		mkdir -p "$(dirname "$settings")"
		printf '[gd_resource type="EditorSettings" format=3]\n\n[resource]\nexport/android/android_sdk_path = "%s"\nexport/android/java_sdk_path = "%s"\n' "$ANDROID_HOME" "$JAVA_HOME" > "$settings"
	fi
	"$GODOT" --headless --path game --import > "$target/import.log" 2>&1
	"$GODOT" --headless --path game --export-release Windows "$target/win/Tramverse.exe" 2>&1 | tail -3
	"$GODOT" --headless --path game --export-release Android "$target/Tramverse-$version.apk" 2>&1 | tail -3
	tools=$ANDROID_HOME/build-tools/36.1.0
	"$tools/apksigner" verify --print-certs "$target/Tramverse-$version.apk" | grep -q "$APK_CERT" || { echo "Das APK trägt nicht die bisherige Signatur" >&2; exit 1; }
	# Städte gehören nicht in die App: Schon ein beigelegtes manifest.json lässt sie wie mitgeliefert aussehen.
	if unzip -l "$target/Tramverse-$version.apk" | grep -E "assets/packages/[a-z]"; then echo "Im APK stecken Teile von Stadtpaketen" >&2; exit 1; fi
	if grep -aoE "packages/[a-z0-9-]+-current/[a-z./-]+" "$target/win/Tramverse.pck" | sort -u | grep .; then echo "In der Windows-Fassung stecken Teile von Stadtpaketen" >&2; exit 1; fi
	python tools/installer/bauen.py "$target/win" "$target"
	rm -f "$target/Tramverse-$version.apk.idsig"
}

# Stadtarchive und die unterschriebenen Verzeichnisse. <Ziel> wird die Veröffentlichung der App: EXE, MSI, APK und verzeichnis.json für
# den App-Updater. Die Städte kommen nach <Ziel>/staedte und in die feste Veröffentlichung "stadtdaten", deren signiertes Verzeichnis
# die bisherigen Einträge behält. Schlägt das Holen des bisherigen fehl, bricht der Bau ab, damit nichts verloren geht.
verzeichnis() {
	local url old code previous=()
	schluessel_pruefen "$2"
	url=https://github.com/${GITHUB_REPOSITORY:-tsukinahoshino/Tramverse}/releases/download/stadtdaten/
	old=$(mktemp)
	code=$(curl -sSL --retry 3 -o "$old" -w '%{http_code}' "${STADTVERZEICHNIS:-${url}stadtverzeichnis.json}") || { echo "Das bisherige Stadtverzeichnis ist nicht erreichbar" >&2; exit 1; }
	case $code in
		200 | 000) previous=(--previous "$old") ;;   # 000: eine Datei (STADTVERZEICHNIS=file://…)
		404) echo "Noch kein Stadtverzeichnis, es wird neu angelegt" ;;
		*) echo "Das bisherige Stadtverzeichnis antwortet mit $code" >&2; exit 1 ;;
	esac
	python tools/tv.py catalog game/packages --out "$1" --app "$1" --key "$2" --cities-url "$url" --cities-out "$1/staedte" "${previous[@]}"
	rm -f "$old"
	(cd "$1" && sha256sum Tramverse-* verzeichnis.json verzeichnis.sig > SHA256SUMS.txt && cat SHA256SUMS.txt)
}

case ${1:-} in
	pakete) pakete "${2:?privater Paketschlüssel fehlt}" ;;
	export) exportieren "${2:?Zielordner fehlt}" ;;
	verzeichnis) verzeichnis "${2:?Zielordner fehlt}" "${3:?privater Paketschlüssel fehlt}" ;;
	*) sed -n '2,10p' "$0"; exit 2 ;;
esac
