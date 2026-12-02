#!/bin/bash
# Startet einen Entwicklungs-Container für ein Projekt unter ~/projects.
#
#   Aufruf:  ./start.sh <projekt> [port]
#     projekt  Verzeichnisname unter ~/projects, z. B. talevium – wird auch der Name des Containers
#     port     SSH-Port auf der Tailscale-Adresse des VPS (Standard: 2222)
#
#   Beispiel für zwei Container parallel:  ./start.sh talevium   und   ./start.sh anderes-projekt 2223
#
# Im Container ist nur ~/projects/<projekt> sichtbar. Gemeinsam für alle Container (auf dem VPS):
#   ~/vc-auth/id_rsa.pub   Anmeldung von VS Code
#   ~/github-auth          Schlüssel für Git (nur lesend)
#   ~/.env                 Variablen für alle Sitzungen, z. B. CLAUDE_CODE_OAUTH_TOKEN (nur lesend)
#   ~/cli-auth             Anmeldungen weiterer CLIs – bleiben für den nächsten Container erhalten
# Je Container: ~/docker/<projekt> (Home mit Claude-Konfiguration, Git-Einstellungen, VS-Code-Server;
# SSH-Schlüssel des Containers). Getrennt wird über den Projektnamen.
set -euo pipefail

if [ $# -lt 1 ] || [ "$1" = "-h" ] || [ "$1" = "--help" ]; then
  sed -n '3,8p' "$0" | sed 's/^# \{0,1\}//'
  exit 1
fi

PROJEKT="$1"
SSH_PORT="${2:-2222}"
IMAGE=entwicklung:latest
VERZEICHNIS="$HOME/projects/$PROJEKT"
DATEN="$HOME/docker/$PROJEKT"
LOGIN_SCHLUESSEL="${LOGIN_SCHLUESSEL:-$HOME/vc-auth/id_rsa.pub}"
GITHUB_SSH_KEY="${GITHUB_SSH_KEY:-id_ed25519}"

if ! [[ "$PROJEKT" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; then
  echo "FEHLER: Ungültiger Projektname „$PROJEKT“ (erlaubt: Buchstaben, Ziffern, . _ -)." >&2
  exit 1
fi
if [ ! -d "$VERZEICHNIS" ]; then
  echo "FEHLER: $VERZEICHNIS gibt es nicht." >&2
  exit 1
fi
if ! [[ "$SSH_PORT" =~ ^[0-9]+$ ]]; then
  echo "FEHLER: Port „$SSH_PORT“ ist keine Zahl." >&2
  exit 1
fi

BIND_IP="${BIND_IP:-$(tailscale ip -4 2>/dev/null | head -n1 || true)}"
if [ -z "$BIND_IP" ]; then
  echo "FEHLER: Tailscale-Adresse des VPS nicht gefunden (Befehl: tailscale ip -4)." >&2
  exit 1
fi
if [ ! -s "$LOGIN_SCHLUESSEL" ]; then
  echo "FEHLER: $LOGIN_SCHLUESSEL fehlt oder ist leer (öffentlicher Schlüssel, mit dem sich VS Code anmeldet)." >&2
  exit 1
fi
if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
  echo "FEHLER: Image fehlt – zuerst ./build.sh ausführen." >&2
  exit 1
fi

# Port belegt von einem anderen Container?
BELEGT_VON="$(docker ps --format '{{.Names}} {{.Ports}}' | grep ":$SSH_PORT->" | awk '{print $1}' | grep -vx "$PROJEKT" || true)"
if [ -n "$BELEGT_VON" ]; then
  echo "FEHLER: Port $SSH_PORT wird schon von „$BELEGT_VON“ benutzt – anderen Port angeben: ./start.sh $PROJEKT <port>" >&2
  exit 1
fi

mkdir -p "$DATEN/home" "$DATEN/ssh-hostkeys"
mkdir -p "$HOME/cli-auth" && chmod 700 "$HOME/cli-auth"

# Variablen aus ~/.env (z. B. CLAUDE_CODE_OAUTH_TOKEN) – der Container setzt sie für alle SSH-Sitzungen
ENV_DATEI="${ENV_DATEI:-$HOME/.env}"
ZUSATZ=()
if [ -f "$ENV_DATEI" ]; then
  ZUSATZ+=(-v "$ENV_DATEI:/run/secrets/env:ro")
else
  echo "HINWEIS: $ENV_DATEI fehlt – Claude Code muss sich im Container selbst anmelden." >&2
fi

docker rm -f "$PROJEKT" >/dev/null 2>&1 || true

docker run -d --name "$PROJEKT" --hostname "$PROJEKT" --restart unless-stopped \
  "${ZUSATZ[@]}" \
  -p "$BIND_IP:$SSH_PORT:22" \
  -e PROJEKT="$PROJEKT" \
  -e GITHUB_SSH_KEY="$GITHUB_SSH_KEY" \
  -v "$DATEN/home:/home/dev" \
  -v "$DATEN/ssh-hostkeys:/etc/ssh/hostkeys" \
  -v "$LOGIN_SCHLUESSEL:/etc/ssh/authorized_keys/dev:ro" \
  -v "$VERZEICHNIS:/home/dev/projects/$PROJEKT" \
  -v "$HOME/github-auth:/run/secrets/github:ro" \
  -v "$HOME/cli-auth:/home/dev/cli-auth" \
  "$IMAGE" >/dev/null

cat <<EOF
Gestartet: Container „$PROJEKT“, SSH auf $BIND_IP Port $SSH_PORT.
Beim ersten Start wird Claude Code installiert – Fortschritt: docker logs -f $PROJEKT

Eintrag für VS Code (C:\\Users\\<dein Name>\\.ssh\\config):
  Host $PROJEKT
    HostName $BIND_IP
    Port $SSH_PORT
    User dev
    IdentityFile ~/.ssh/id_rsa
Ordner in VS Code: /home/dev/projects/$PROJEKT

Direkt im Projekt öffnen (auf deinem Rechner, z. B. als Verknüpfung):
  code --folder-uri "vscode-remote://ssh-remote+$PROJEKT/home/dev/projects/$PROJEKT"
EOF
