#!/bin/zsh
# Installiert Sunshine Teams für den angemeldeten Benutzer und startet es bei jeder Anmeldung.
cd "${0:A:h}"
ZIEL="$HOME/Applications/Sunshine Teams"; AGENTS="$HOME/Library/LaunchAgents"; LOGS="$HOME/.config/teamzeiger"; U="gui/$(id -u)"
HOST=local.sunshine-teams.host; ZEIGER=local.sunshine-teams.zeiger
[[ -d "dist/Sunshine Teams.app" && -x dist/TeamZeiger ]] || { echo "Bitte zuerst ./bauen.sh ausführen."; exit 1; }

weg() { launchctl bootout "$U/$1" 2>/dev/null; for i in {1..30}; do launchctl print "$U/$1" >/dev/null 2>&1 || return 0; sleep 0.5; done; return 1 }
if ! launchctl print "$U/$HOST" >/dev/null 2>&1 && nc -z 127.0.0.1 47989 2>/dev/null; then
  echo "Es läuft schon ein anderes Sunshine. Bitte zuerst beenden, zum Beispiel mit: brew services stop sunshine-beta"; exit 1
fi
weg $HOST && weg $ZEIGER || { echo "Die laufende Version ließ sich nicht beenden."; exit 1; }

eintrag() { # Name, Protokoll, Programm + Argumente
  local label=$1 log=$2 p="$AGENTS/$1.plist"; shift 2
  rm -f "$p"
  plutil -create xml1 "$p"
  plutil -insert Label -string "$label" "$p"
  plutil -insert ProgramArguments -array "$p"
  for x in "$@"; do plutil -insert ProgramArguments -string "$x" -append "$p"; done
  plutil -insert RunAtLoad -bool true "$p"
  plutil -insert KeepAlive -dictionary "$p"
  plutil -insert KeepAlive.SuccessfulExit -bool false "$p"
  plutil -insert ProcessType -string Interactive "$p"
  plutil -insert LimitLoadToSessionType -string Aqua "$p"
  plutil -insert StandardOutPath -string "$log" "$p"
  plutil -insert StandardErrorPath -string "$log" "$p"
  plutil -lint -s "$p"
}
set -e
mkdir -p "$ZIEL" "$AGENTS" "$LOGS" "$HOME/.config/sunshine"; chmod 700 "$LOGS"
rm -rf "$ZIEL/Sunshine Teams.app"
cp -R "dist/Sunshine Teams.app" dist/TeamZeiger dist/steuerseite.html "$ZIEL/"
[[ -e "$HOME/.config/sunshine/sunshine.conf" ]] || : > "$HOME/.config/sunshine/sunshine.conf"
eintrag $ZEIGER "$LOGS/teamzeiger.log" "$ZIEL/TeamZeiger"
eintrag $HOST "$LOGS/sunshine.log" "$ZIEL/Sunshine Teams.app/Contents/MacOS/sunshine-teams" "$HOME/.config/sunshine/sunshine.conf"
launchctl bootstrap "$U" "$AGENTS/$ZEIGER.plist"
launchctl bootstrap "$U" "$AGENTS/$HOST.plist"
cat <<T
Installiert. Jetzt unter Systemeinstellungen → Datenschutz & Sicherheit einschalten:
  - Bildschirmaufnahme:                Sunshine Teams
  - Gerätesteuerung und Datenzugriff:  Sunshine Teams und TeamZeiger (auf älteren Systemen: Bedienungshilfen)
Danach ./neustarten.sh ausführen.
T
open "$ZIEL"
