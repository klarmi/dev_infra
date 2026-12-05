#!/bin/bash
# Stoppt den Entwicklungs-Container eines Projekts.
#   Aufruf:  ./stop.sh <projekt>        Ohne Angabe: Liste der laufenden Entwicklungs-Container
#            ./stop.sh dev_infra-portbruecke   stoppt die Portbrücke (start.sh startet sie wieder)
#            ./stop.sh dev_infra-waechter      stoppt den Wächter (start.sh startet ihn wieder)
# Die Container einer Anwendung stoppt: docker compose -p <projekt>-app down
# Zustände (~/docker/<projekt>) und Anmeldungen (~/cli-auth) bleiben erhalten.
set -euo pipefail

if [ $# -lt 1 ]; then
  echo "Aufruf: ./stop.sh <projekt>"
  echo "Laufende Entwicklungs-Container:"
  docker ps --filter "ancestor=dev_infra:latest" --format '  {{.Names}}  ({{.Ports}})' | grep -v '^  dev_infra-portbruecke ' || true
  if docker ps --format '{{.Names}}' | grep -qx dev_infra-portbruecke; then
    echo "Portbrücke läuft (dev_infra-portbruecke, für alle gemeinsam) – stoppen mit: ./stop.sh dev_infra-portbruecke"
  fi
  if docker ps --format '{{.Names}}' | grep -qx dev_infra-waechter; then
    echo "Wächter läuft (dev_infra-waechter, für alle gemeinsam) – stoppen mit: ./stop.sh dev_infra-waechter"
  fi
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
