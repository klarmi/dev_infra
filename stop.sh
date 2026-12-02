#!/bin/bash
# Stoppt den Entwicklungs-Container. Alle Zustände in ~/docker/talevium-entwicklung bleiben erhalten.
set -euo pipefail

NAME=talevium-entwicklung
if docker ps -a --format '{{.Names}}' | grep -qx "$NAME"; then
  docker stop "$NAME" >/dev/null
  docker rm "$NAME" >/dev/null
  echo "Gestoppt."
else
  echo "Container läuft nicht."
fi
