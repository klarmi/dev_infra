#!/bin/bash
# Startet den Entwicklungs-Container „talevium“.
#   - SSH-Port nur auf der Tailscale-Adresse des VPS (Standard 2222), nicht im Internet.
#   - Anmeldung von VS Code mit dem Schlüssel aus ~/vc-auth (öffentlicher Teil: id_rsa.pub).
#   - Git im Container nutzt den Schlüssel aus ~/github-auth.
#   - Im Container ist nur das Projekt ~/projects/talevium sichtbar, keine anderen Projekte des VPS.
# Ein laufender Container wird ersetzt; alle Zustände liegen in ~/docker/talevium und bleiben erhalten.
set -euo pipefail

NAME=talevium
SSH_PORT="${SSH_PORT:-2222}"
DATEN="$HOME/docker/talevium"
PROJEKT="${PROJEKT:-$HOME/projects/talevium}"
LOGIN_SCHLUESSEL="${LOGIN_SCHLUESSEL:-$HOME/vc-auth/id_rsa.pub}"
GITHUB_SSH_KEY="${GITHUB_SSH_KEY:-id_ed25519}"

BIND_IP="${BIND_IP:-$(tailscale ip -4 2>/dev/null | head -n1 || true)}"
if [ -z "$BIND_IP" ]; then
  echo "FEHLER: Tailscale-Adresse des VPS nicht gefunden (Befehl: tailscale ip -4)." >&2
  exit 1
fi

if [ ! -s "$LOGIN_SCHLUESSEL" ]; then
  echo "FEHLER: $LOGIN_SCHLUESSEL fehlt oder ist leer." >&2
  echo "        Dort wird der öffentliche Schlüssel erwartet, mit dem sich VS Code anmeldet." >&2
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
  -v "$LOGIN_SCHLUESSEL:/etc/ssh/authorized_keys/dev:ro" \
  -v "$PROJEKT:/home/dev/projects/talevium" \
  -v "$HOME/github-auth:/run/secrets/github:ro" \
  "$NAME:latest" >/dev/null

echo "Gestartet. In VS Code verbinden mit: dev@$BIND_IP, Port $SSH_PORT"
echo "Beim ersten Start wird Claude Code installiert – Fortschritt: docker logs -f $NAME"
