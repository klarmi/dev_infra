#!/bin/bash
# Startet den Entwicklungs-Container. Der SSH-Port wird nur auf der Tailscale-Adresse des VPS geöffnet,
# nicht im Internet. Ein laufender Container wird ersetzt – alle Zustände liegen in ~/docker/talevium-entwicklung.
set -euo pipefail

NAME=talevium-entwicklung
SSH_PORT="${SSH_PORT:-2222}"                         # Port auf dem VPS
GITHUB_SSH_KEY="${GITHUB_SSH_KEY:-id_ed25519}"       # Dateiname des Schlüssels in ~/github-auth
DATEN="$HOME/docker/talevium-entwicklung"

BIND_IP="${BIND_IP:-$(tailscale ip -4 2>/dev/null | head -n1 || true)}"
if [ -z "$BIND_IP" ]; then
  echo "FEHLER: Tailscale-Adresse des VPS nicht gefunden (Befehl: tailscale ip -4)." >&2
  echo "        Läuft Tailscale? Sonst Adresse angeben: BIND_IP=100.x.y.z ./start.sh" >&2
  exit 1
fi

if [ ! -s "$DATEN/authorized_keys" ]; then
  echo "FEHLER: $DATEN/authorized_keys fehlt – dort deinen öffentlichen SSH-Schlüssel ablegen (README)." >&2
  exit 1
fi

if ! docker image inspect "$NAME:latest" >/dev/null 2>&1; then
  echo "FEHLER: Image fehlt – zuerst ./build.sh ausführen." >&2
  exit 1
fi

mkdir -p "$DATEN/home" "$DATEN/ssh-hostkeys"
docker rm -f "$NAME" >/dev/null 2>&1 || true

docker run -d --name "$NAME" --restart unless-stopped \
  -p "$BIND_IP:$SSH_PORT:22" \
  -e GITHUB_SSH_KEY="$GITHUB_SSH_KEY" \
  -v "$DATEN/home:/home/dev" \
  -v "$DATEN/ssh-hostkeys:/etc/ssh/hostkeys" \
  -v "$DATEN/authorized_keys:/etc/ssh/authorized_keys/dev:ro" \
  -v "$HOME/projects:/home/dev/projects" \
  -v "$HOME/github-auth:/home/dev/github-auth:ro" \
  "$NAME:latest" >/dev/null

echo "Gestartet. SSH: dev@$BIND_IP Port $SSH_PORT"
echo "Beim ersten Start wird Claude Code installiert – Fortschritt: docker logs -f $NAME"
