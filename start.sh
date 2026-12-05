#!/bin/bash
# Startet einen Entwicklungs-Container für ein Projekt unter ~/projects.
#
#   Aufruf:  ./start.sh <projekt> [port] [netz]
#     projekt  Verzeichnisname unter ~/projects, z. B. talevium – wird auch der Name des Containers
#     port     SSH-Port auf dem VPS (Standard: 2222)
#     netz     extern (Standard): Port auch öffentlich | tailscale: Port nur auf der Tailscale-Adresse (VPN)
#   Beispiele:  ./start.sh talevium      ./start.sh anderes-projekt 2223      ./start.sh talevium 2222 tailscale
#
# Im Container ist nur ~/projects/<projekt> sichtbar. Gemeinsam für alle Container (auf dem VPS):
#   ~/vc-auth/id_rsa.pub   Anmeldung von VS Code
#   ~/github-auth          Schlüssel für Git (nur lesend)
#   ~/.env                 Variablen für alle Sitzungen, z. B. CLAUDE_CODE_OAUTH_TOKEN (nur lesend)
#   ~/cli-auth             Anmeldungen weiterer CLIs – bleiben für den nächsten Container erhalten
# Je Container: ~/docker/<projekt> (Home mit Claude-Konfiguration, Git-Einstellungen, VS-Code-Server;
# SSH-Schlüssel des Containers). Getrennt wird über den Projektnamen.
#
# Netz: Alle Entwicklungs-Container laufen im Docker-Netz „dev_infra“ (legt start.sh bei Bedarf an). Fremde
# Container erreichen sie nicht, und sie sehen sich auch untereinander nicht.
#
# Portbrücke (gemeinsam für alle Container): Ports, die andere Container auf 127.0.0.1 des Hosts freigeben,
# sind im Container unter host.docker.internal:<port> erreichbar und von deinem Rechner über das VPN unter
# <Tailscale-Adresse des VPS>:<port> – für den Bereich PORTBEREICH (Standard 8000-9000, ändern:
# PORTBEREICH=8000-8099 ./start.sh …). Läuft als Container „dev_infra-portbruecke“.
#
# Wächter (gemeinsam für alle Projekte): baut und startet die Container der Anwendung, wenn sich
# ~/projects/<projekt>/anwendung/<dienst>.version ändert. Läuft als Container „dev_infra-waechter“.
set -euo pipefail

if [ $# -lt 1 ] || [ "$1" = "-h" ] || [ "$1" = "--help" ]; then
  sed -n '3,8p' "$0" | sed 's/^# \{0,1\}//'
  exit 1
fi

PROJEKT="$1"
SSH_PORT="${2:-2222}"
NETZ="${3:-extern}"
IMAGE=dev_infra:latest
VERZEICHNIS="$HOME/projects/$PROJEKT"
DATEN="$HOME/docker/$PROJEKT"
LOGIN_SCHLUESSEL="${LOGIN_SCHLUESSEL:-$HOME/vc-auth/id_rsa.pub}"
GITHUB_SSH_KEY="${GITHUB_SSH_KEY:-id_ed25519}"
PORTBEREICH="${PORTBEREICH:-8000-9000}"
BRUECKE=dev_infra-portbruecke
DOCKER_NETZ=dev_infra          # Docker-Netz der Entwicklungs-Container (nicht verwechseln mit NETZ = 3. Parameter)
VPN_NETZ=100.64.0.0/10         # Adressbereich von Tailscale: Geräte im VPN, die die Portbrücke nutzen dürfen
WAECHTER=dev_infra-waechter
WAECHTER_IMAGE=dev_infra-waechter:latest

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
if ! [[ "$PORTBEREICH" =~ ^([0-9]+)-([0-9]+)$ ]] || [ "${BASH_REMATCH[1]}" -lt 1024 ] \
   || [ "${BASH_REMATCH[1]}" -gt "${BASH_REMATCH[2]}" ] || [ "${BASH_REMATCH[2]}" -gt 65535 ]; then
  echo "FEHLER: PORTBEREICH „$PORTBEREICH“ ungültig – Form von-bis, ab 1024, z. B. 8000-9000." >&2
  exit 1
fi
PORT_VON="${BASH_REMATCH[1]}"
PORT_BIS="${BASH_REMATCH[2]}"

TS_IP="$(tailscale ip -4 2>/dev/null | head -n1 || true)"
case "$NETZ" in
  tailscale)
    BIND_IP="${BIND_IP:-$TS_IP}"
    if [ -z "$BIND_IP" ]; then
      echo "FEHLER: Tailscale-Adresse des VPS nicht gefunden (Befehl: tailscale ip -4)." >&2
      exit 1
    fi
    VERBINDE_IP="$BIND_IP"
    ;;
  extern)
    # Port auf allen Adressen des VPS – auch öffentlich. Standard seit 0.13.0, weil VS Code über Tailscale zu langsam
    # ist (Entscheidung des Nutzers, siehe CLAUDE.md); weicht von AE-13 („nur über VPN“) im Pflichtenheft von talevium ab.
    BIND_IP=0.0.0.0
    VERBINDE_IP="$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<NF;i++) if($i=="src"){print $(i+1); exit}}')"
    echo "HINWEIS: SSH-Port $SSH_PORT ist öffentlich erreichbar (nur Schlüssel, nur Benutzer dev)." >&2
    echo "         Nur über Tailscale: ./start.sh $PROJEKT $SSH_PORT tailscale" >&2
    ;;
  *)
    echo "FEHLER: netz muss „tailscale“ oder „extern“ sein, nicht „$NETZ“." >&2
    exit 1
    ;;
esac
if [ ! -s "$LOGIN_SCHLUESSEL" ]; then
  echo "FEHLER: $LOGIN_SCHLUESSEL fehlt oder ist leer (öffentlicher Schlüssel, mit dem sich VS Code anmeldet)." >&2
  exit 1
fi
for bild in "$IMAGE" "$WAECHTER_IMAGE"; do
  if ! docker image inspect "$bild" >/dev/null 2>&1; then
    echo "FEHLER: Image $bild fehlt – zuerst ./build.sh ausführen." >&2
    exit 1
  fi
done

# Port belegt von einem anderen Container?
BELEGT_VON="$(docker ps --format '{{.Names}} {{.Ports}}' | grep ":$SSH_PORT->" | awk '{print $1}' | grep -vx "$PROJEKT" || true)"
if [ -n "$BELEGT_VON" ]; then
  echo "FEHLER: Port $SSH_PORT wird schon von „$BELEGT_VON“ benutzt – anderen Port angeben: ./start.sh $PROJEKT <port>" >&2
  exit 1
fi

# Eigenes Netz für alle Entwicklungs-Container: Fremde Container auf dem VPS erreichen sie nicht, und sie erreichen
# sich auch untereinander nicht (enable_icc=false) – nur den Host (Portbrücke) und das Internet.
if ! docker network inspect "$DOCKER_NETZ" >/dev/null 2>&1; then
  docker network create --driver bridge \
    -o com.docker.network.bridge.name="br-$DOCKER_NETZ" \
    -o com.docker.network.bridge.enable_icc=false \
    "$DOCKER_NETZ" >/dev/null
  echo "Netz „$DOCKER_NETZ“ angelegt (Schnittstelle br-$DOCKER_NETZ)."
fi
NETZ_SUBNETZ=""
GATEWAY=""
read -r NETZ_SUBNETZ GATEWAY < <(docker network inspect "$DOCKER_NETZ" \
  -f '{{range .IPAM.Config}}{{.Subnet}} {{.Gateway}}{{"\n"}}{{end}}' | grep -E '^[0-9.]+/[0-9]+ [0-9.]+$' | head -n1) || true
if [ -z "$GATEWAY" ]; then
  echo "FEHLER: Adressen des Netzes „$DOCKER_NETZ“ nicht gefunden (docker network inspect $DOCKER_NETZ)." >&2
  exit 1
fi

# Portbrücke: leitet die Ports des Bereichs an 127.0.0.1 des Hosts weiter – erreichbar
#   - auf dem Gateway des Netzes dev_infra (im Container: host.docker.internal), nur für dessen Container,
#   - auf der Tailscale-Adresse des VPS, nur für Geräte im VPN (z. B. dein Rechner zum Testen) – nicht öffentlich.
# Neu starten nur, wenn sie fehlt oder sich Image, Adressen oder Bereich geändert haben – sonst würden laufende
# Verbindungen unterbrochen.
BRUECKE_ZIELE=("$GATEWAY=$NETZ_SUBNETZ")
if [ -n "$TS_IP" ]; then
  BRUECKE_ZIELE+=("$TS_IP=$VPN_NETZ")
else
  echo "HINWEIS: Keine Tailscale-Adresse – die Portbrücke ist nur aus den Entwicklungs-Containern erreichbar." >&2
fi
BRUECKE_STAND="$(docker image inspect -f '{{.Id}}' "$IMAGE") $PORTBEREICH ${BRUECKE_ZIELE[*]}"
if [ "$(docker inspect -f '{{.State.Running}} {{index .Config.Labels "dev_infra.stand"}}' "$BRUECKE" 2>/dev/null || true)" \
     != "true $BRUECKE_STAND" ]; then
  docker rm -f "$BRUECKE" >/dev/null 2>&1 || true
  docker run -d --name "$BRUECKE" --network host --restart unless-stopped \
    --user nobody --cap-drop ALL \
    --label "dev_infra.stand=$BRUECKE_STAND" \
    --entrypoint /usr/local/bin/portbruecke \
    "$IMAGE" "$PORT_VON" "$PORT_BIS" "${BRUECKE_ZIELE[@]}" >/dev/null
  sleep 2
  docker logs "$BRUECKE" 2>&1 | sed 's/^/  /'
fi

# Wächter (gemeinsam für alle Projekte): baut und startet die Container der Anwendung, wenn sich
# ~/projects/<projekt>/anwendung/<dienst>.version ändert – siehe waechter-konzept.md. Der einzige Container mit
# Zugriff auf die Container-Steuerung des Hosts. Sieht nur ~/projects, und zwar unter demselben Pfad wie auf dem
# Host, damit Einbindungen aus compose.yaml auf dem Host stimmen. Netz nur nach außen (Standardnetz, lauscht auf
# keinem Port): Beim Bauen meldet sich der aufrufende Client selbst bei der Registry an (Docker Hub, ghcr.io) –
# ohne Netz scheitert jedes FROM. Neu starten nur, wenn sich Image, Bereich oder Netz geändert haben – sonst bräche
# ein laufender Bau ab.
WAECHTER_NETZ=bridge
WAECHTER_STAND="$(docker image inspect -f '{{.Id}}' "$WAECHTER_IMAGE") $PORTBEREICH $HOME $WAECHTER_NETZ"
if [ "$(docker inspect -f '{{.State.Running}} {{index .Config.Labels "dev_infra.stand"}}' "$WAECHTER" 2>/dev/null || true)" \
     != "true $WAECHTER_STAND" ]; then
  docker rm -f "$WAECHTER" >/dev/null 2>&1 || true
  docker run -d --name "$WAECHTER" --restart unless-stopped --network "$WAECHTER_NETZ" \
    --label "dev_infra.stand=$WAECHTER_STAND" \
    -v /var/run/docker.sock:/var/run/docker.sock \
    -v "$HOME/projects:$HOME/projects" \
    "$WAECHTER_IMAGE" "$HOME/projects" "$HOME/docker" "$PORT_VON" "$PORT_BIS" >/dev/null
  sleep 1
  docker logs "$WAECHTER" 2>&1 | sed 's/^/  /'
fi

# ~/docker/<projekt>/anwendung: Daten und Zugangsdaten der Anwendung außerhalb von Git – befüllst du auf dem Host;
# die Container der Anwendung dürfen es nur lesend einbinden, der Entwicklungs-Container sieht es nicht
mkdir -p "$DATEN/home" "$DATEN/ssh-hostkeys" "$DATEN/anwendung"
chmod 700 "$DATEN/anwendung"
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
  --network "$DOCKER_NETZ" \
  -p "$BIND_IP:$SSH_PORT:22" \
  --add-host "host.docker.internal:$GATEWAY" \
  -e PROJEKT="$PROJEKT" \
  -e PORTBEREICH="$PORTBEREICH" \
  -e VPN_ADRESSE="${TS_IP:-}" \
  -e ANWENDUNG_DATEN="$DATEN/anwendung" \
  -e GITHUB_SSH_KEY="$GITHUB_SSH_KEY" \
  -v "$DATEN/home:/home/dev" \
  -v "$DATEN/ssh-hostkeys:/etc/ssh/hostkeys" \
  -v "$LOGIN_SCHLUESSEL:/etc/ssh/authorized_keys/dev:ro" \
  -v "$VERZEICHNIS:/home/dev/projects/$PROJEKT" \
  -v "$HOME/github-auth:/run/secrets/github:ro" \
  -v "$HOME/cli-auth:/home/dev/cli-auth" \
  "$IMAGE" >/dev/null

HOST_ALIAS="$PROJEKT"
[ "$NETZ" = "extern" ] && HOST_ALIAS="$PROJEKT-direkt"

cat <<EOF
Gestartet: Container „$PROJEKT“, SSH auf $BIND_IP Port $SSH_PORT.
Beim ersten Start wird Claude Code installiert – Fortschritt: docker logs -f $PROJEKT

Eintrag für VS Code (C:\\Users\\<dein Name>\\.ssh\\config):
  Host $HOST_ALIAS
    HostName ${VERBINDE_IP:-<öffentliche Adresse des VPS>}
    Port $SSH_PORT
    User dev
    IdentityFile ~/.ssh/id_rsa
Ordner in VS Code: /home/dev/projects/$PROJEKT

Direkt im Projekt öffnen (auf deinem Rechner, z. B. als Verknüpfung):
  code --folder-uri "vscode-remote://ssh-remote+$HOST_ALIAS/home/dev/projects/$PROJEKT"

Andere Container (Ports auf 127.0.0.1 des Hosts, Bereich $PORTBEREICH) erreichbar als:
  im Entwicklungs-Container:     http://host.docker.internal:<port>
  von deinem Rechner (nur VPN):  http://${TS_IP:-<Tailscale-Adresse des VPS>}:<port>

Anwendung starten: anwendung/compose.yaml und anwendung/<dienst>.version im Projekt (Wächter) – Anleitung im
Container mit dev-info. Daten und Zugangsdaten der Anwendung (nur lesend eingebunden): $DATEN/anwendung
EOF
if [ "$NETZ" = "extern" ]; then
  echo
  if [ -n "$TS_IP" ]; then
    echo "Über Tailscale bleibt der Container ebenfalls erreichbar: $TS_IP Port $SSH_PORT (Eintrag „$PROJEKT“)."
  fi
  echo "Falls die direkte Verbindung nicht klappt: Firewall im Hostinger-Panel – TCP-Port $SSH_PORT freigeben"
  echo "(am besten nur für deine eigene IP-Adresse, wenn sie fest ist)."
fi
