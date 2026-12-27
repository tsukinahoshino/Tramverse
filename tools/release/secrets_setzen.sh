#!/usr/bin/env bash
# Setzt die drei Repository-Secrets für den Workflow „Release bauen“ auf dem Rechner des Owners:
#   PAKET_SCHLUESSEL          Inhalt der privaten PEM-Datei für die Stadtpakete
#   ANDROID_KEYSTORE_BASE64   Android-Schlüsselspeicher als Base64 in einer Zeile
#   ANDROID_KEYSTORE_PASSWORD Passwort des Schlüsselspeichers (wird abgefragt, nie als Argument)
#
# Aufruf:
#   tools/release/secrets_setzen.sh [--repo OWNER/NAME] [--pem DATEI] [--keystore DATEI]
# Fehlende Angaben werden abgefragt. Werte werden nicht ausgegeben und nicht in Dateien geschrieben.
# Vor dem Setzen wird geprüft, ob die PEM-Datei zu game/core/paket-schluessel.pub passt.
set -euo pipefail

die() { echo "Abbruch: $*" >&2; exit 1; }

repo=""
pem=""
keystore=""
while [ $# -gt 0 ]; do
	case "$1" in
		--repo)     repo="${2:?--repo braucht OWNER/NAME}"; shift 2 ;;
		--pem)      pem="${2:?--pem braucht einen Pfad}"; shift 2 ;;
		--keystore) keystore="${2:?--keystore braucht einen Pfad}"; shift 2 ;;
		-h|--help)
			sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'
			exit 0 ;;
		*) die "unbekannte Option: $1" ;;
	esac
done

for werkzeug in gh openssl; do
	command -v "$werkzeug" >/dev/null || die "$werkzeug ist nicht installiert."
done
gh auth status >/dev/null 2>&1 || die "gh ist nicht angemeldet (gh auth login)."

root=$(git rev-parse --show-toplevel 2>/dev/null) || die "bitte im Repository-Ordner ausführen."
pub="$root/game/core/paket-schluessel.pub"
[ -r "$pub" ] || die "öffentlicher Schlüssel fehlt: $pub"

if [ -z "$repo" ]; then
	standard=$(gh repo view --json nameWithOwner --jq .nameWithOwner 2>/dev/null || true)
	read -rp "Repository [${standard:-OWNER/NAME}]: " repo || die "keine Eingabe."
	repo=${repo:-$standard}
fi
[[ "$repo" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || die "Repository muss OWNER/NAME sein."

if [ -z "$pem" ]; then
	read -rp "Pfad zur PEM-Datei (privater Paketschlüssel): " pem || die "keine Eingabe."
fi
pem=${pem/#\~/$HOME}
if [ -z "$keystore" ]; then
	read -rp "Pfad zur Android-Keystore-Datei: " keystore || die "keine Eingabe."
fi
keystore=${keystore/#\~/$HOME}

[ -f "$pem" ] && [ -r "$pem" ] || die "PEM-Datei nicht lesbar."
[ -s "$keystore" ] && [ -r "$keystore" ] || die "Keystore-Datei fehlt, ist leer oder nicht lesbar."

# Dieselbe Prüfung wie tools/release/bauen.sh: öffentlichen Teil aus dem privaten Schlüssel ableiten
# und mit der Projektdatei vergleichen. Eine Datei, die kein privater Schlüssel ist, scheitert ebenfalls.
if ! cmp -s <(openssl pkey -in "$pem" -pubout 2>/dev/null) \
            <(openssl pkey -pubin -in "$pub" -pubout 2>/dev/null); then
	die "die PEM-Datei passt nicht zu game/core/paket-schluessel.pub (oder ist kein privater Schlüssel)."
fi
echo "Paketschlüssel passt zu game/core/paket-schluessel.pub."

read -rsp "Passwort des Keystores (wird nicht angezeigt): " passwort || die "keine Eingabe."
echo
[ -n "$passwort" ] || die "das Passwort ist leer."

echo "Setze PAKET_SCHLUESSEL in $repo …"
gh secret set PAKET_SCHLUESSEL --repo "$repo" --body-file "$pem"

echo "Setze ANDROID_KEYSTORE_BASE64 in $repo …"
openssl base64 -A -in "$keystore" | gh secret set ANDROID_KEYSTORE_BASE64 --repo "$repo" --body-file -

echo "Setze ANDROID_KEYSTORE_PASSWORD in $repo …"
printf '%s' "$passwort" | gh secret set ANDROID_KEYSTORE_PASSWORD --repo "$repo" --body-file -
unset passwort

echo
echo "Vorhandene Repository-Secrets (nur Namen und Datum, keine Werte):"
gh secret list --repo "$repo"
