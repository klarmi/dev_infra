#!/bin/bash
# Baut das Image „entwicklung“ – gemeinsam für alle Entwicklungs-Container.
# Der Benutzer im Container bekommt dieselbe UID/GID wie du auf dem VPS – so gehören die Dateien in
# ~/projects beiden gleichermaßen.
set -euo pipefail
cd "$(dirname "$0")"

docker build -t entwicklung:latest \
  --build-arg USER_UID="$(id -u)" \
  --build-arg USER_GID="$(id -g)" \
  .

echo "Image gebaut. Starten mit: ./start.sh <projekt> [port], z. B. ./start.sh talevium"
