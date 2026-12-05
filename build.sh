#!/bin/bash
# Baut das Image „dev_infra“ – gemeinsam für alle Entwicklungs-Container (und die Portbrücke) – und das Image
# „dev_infra-waechter“ für den Wächter.
# Der Benutzer im Container bekommt dieselbe UID/GID wie du auf dem VPS – so gehören die Dateien in
# ~/projects beiden gleichermaßen.
set -euo pipefail
cd "$(dirname "$0")"

# --pull: neuere Basis-Images (Debian, Node.js, uv) holen – so kommen auch Sicherheitskorrekturen an
docker build --pull -t dev_infra:latest \
  --build-arg USER_UID="$(id -u)" \
  --build-arg USER_GID="$(id -g)" \
  .

# Wächter: eigenes kleines Image mit docker compose und Python – passend zur Docker-Version des VPS
DOCKER_VERSION="$(docker version -f '{{.Server.Version}}' | cut -d. -f1)"
docker build --pull -t dev_infra-waechter:latest \
  --build-arg DOCKER_VERSION="$DOCKER_VERSION" \
  -f Dockerfile.waechter \
  .

echo "Images gebaut. Starten mit: ./start.sh <projekt> [port], z. B. ./start.sh talevium"
