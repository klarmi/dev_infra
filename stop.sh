#!/bin/bash
# Stoppt den Entwicklungs-Container eines Projekts.
#   Aufruf:  ./stop.sh <projekt>        Ohne Angabe: Liste der laufenden Entwicklungs-Container
# Zustände (~/docker/<projekt>) und Anmeldungen (~/cli-auth) bleiben erhalten.
set -euo pipefail

if [ $# -lt 1 ]; then
  echo "Aufruf: ./stop.sh <projekt>"
  echo "Laufende Entwicklungs-Container:"
  docker ps --filter "ancestor=entwicklung:latest" --format '  {{.Names}}  ({{.Ports}})'
  exit 1
fi

PROJEKT="$1"
if docker ps -a --format '{{.Names}}' | grep -qx "$PROJEKT"; then
  docker stop "$PROJEKT" >/dev/null
  docker rm "$PROJEKT" >/dev/null
  echo "Gestoppt: $PROJEKT"
else
  echo "Container „$PROJEKT“ läuft nicht."
fi
