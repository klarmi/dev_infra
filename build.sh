#!/bin/bash
# Baut das Image des Entwicklungs-Containers.
# Der Benutzer im Container bekommt dieselbe UID/GID wie du auf dem VPS – so gehören die Dateien in
# ~/projects beiden gleichermaßen.
set -euo pipefail
cd "$(dirname "$0")"

docker build -t talevium-entwicklung:latest \
  --build-arg USER_UID="$(id -u)" \
  --build-arg USER_GID="$(id -g)" \
  .

echo "Image gebaut. Starten mit: ./start.sh"
