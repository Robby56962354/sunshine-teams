#!/bin/zsh
U="gui/$(id -u)"
launchctl kickstart -k "$U/local.sunshine-teams.zeiger" && launchctl kickstart -k "$U/local.sunshine-teams.host" && echo "Neu gestartet."
