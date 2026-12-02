#!/bin/bash
# Baut das Image „dev_infra“ – gemeinsam für alle Entwicklungs-Container.
# Der Benutzer im Container bekommt dieselbe UID/GID wie du auf dem VPS – so gehören die Dateien in
# ~/projects beiden gleichermaßen.
set -euo pipefail
cd "$(dirname "$0")"

# --pull: neuere Basis-Images (Debian, Node.js, uv) holen – so kommen auch Sicherheitskorrekturen an
docker build --pull -t dev_infra:latest \
  --build-arg USER_UID="$(id -u)" \
  --build-arg USER_GID="$(id -g)" \
  .

echo "Image gebaut. Starten mit: ./start.sh <projekt> [port], z. B. ./start.sh talevium"
