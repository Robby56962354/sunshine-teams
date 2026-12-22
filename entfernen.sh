#!/bin/zsh
# Entfernt Sunshine Teams. Einstellungen und Kopplungen in ~/.config/sunshine bleiben erhalten.
U="gui/$(id -u)"
for l in local.sunshine-teams.host local.sunshine-teams.zeiger; do
  launchctl bootout "$U/$l" 2>/dev/null
  rm -f "$HOME/Library/LaunchAgents/$l.plist"
done
rm -rf "$HOME/Applications/Sunshine Teams"
echo "Entfernt. Das normale Sunshine startet ihr wieder mit: brew services start sunshine-beta"
