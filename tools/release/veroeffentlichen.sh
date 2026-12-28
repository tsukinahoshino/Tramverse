#!/usr/bin/env bash
# Veröffentlicht einen Bau in zwei Teilen: zuerst die Städte in die feste Veröffentlichung "stadtdaten", dann die App.
#
#   tools/release/veroeffentlichen.sh <Ordner mit den Dateien> <Version> <Commit> <Datei mit dem Text, darf fehlen>
#
# Reihenfolge: Neue Stadtarchive hochladen (vorhandene werden nie überschrieben), jedes beim Server nachprüfen, erst dann
# das Stadtverzeichnis ersetzen, zuletzt die App. Bricht ein Schritt ab, bleibt das bisherige Verzeichnis stehen.
# Braucht gh mit GH_TOKEN und GH_REPO.
set -euo pipefail
: "${1:?Ordner fehlt}" "${2:?Version fehlt}" "${3:?Commit fehlt}"
files=$1 version=$2 commit=$3 notes=${4:-}
DATA=stadtdaten

# Zeilen "Name<Tab>Größe<Tab>Digest<Tab>Zustand" der Dateien in der Städteablage.
assets() {
	gh api "repos/{owner}/{repo}/releases/tags/$DATA" --jq '.assets[] | [.name, (.size | tostring), (.digest // ""), .state] | @tsv'
}

if ! gh release view "$DATA" > /dev/null 2>&1; then
	gh release create "$DATA" --target "$commit" --title "Stadtdaten" --prerelease --latest=false \
		--notes "Reine Datenablage: Die App lädt die Städte selbst von hier. Zum Installieren brauchst du nur die Veröffentlichung von Tramverse."
fi

present=$(assets)
new=()
for path in "$files"/staedte/*.tvpaket; do
	name=$(basename "$path")
	# Ein abgebrochener Upload ("starter") hat keinen brauchbaren Inhalt und wird ersetzt.
	state=$(awk -F'\t' -v n="$name" '$1 == n { print $4 }' <<< "$present")
	if [ "$state" = uploaded ]; then
		echo "Schon da: $name"
	else
		[ -z "$state" ] || gh release delete-asset "$DATA" "$name" --yes
		new+=("$path")
	fi
done
[ ${#new[@]} -eq 0 ] || gh release upload "$DATA" "${new[@]}"

present=$(assets)
for path in "$files"/staedte/*.tvpaket; do
	name=$(basename "$path")
	read -r size digest state < <(awk -F'\t' -v n="$name" '$1 == n { print $2, ($3 == "" ? "-" : $3), $4 }' <<< "$present") || true
	[ "${state:-}" = uploaded ] || { echo "$name fehlt in der Städteablage" >&2; exit 1; }
	for sent in "${new[@]}"; do
		[ "$sent" = "$path" ] || continue
		[ "$size" = "$(stat -c %s "$path")" ] || { echo "$name kam mit falscher Größe an" >&2; exit 1; }
		[ "$digest" = - ] || [ "$digest" = "sha256:$(sha256sum "$path" | cut -d' ' -f1)" ] || { echo "$name kam beschädigt an" >&2; exit 1; }
	done
done

gh release upload "$DATA" "$files/staedte/stadtverzeichnis.json" --clobber

opt=(--generate-notes)
[ -n "$notes" ] && [ -s "$notes" ] && opt=(--notes-file "$notes")
# Alles vor 1.0 ist eine Vorabversion.
case "$version" in 0.* | *-*) opt+=(--prerelease) ;; esac
gh release create "v$version" --target "$commit" --title "Tramverse $version" "${opt[@]}" "$files"/*.*
