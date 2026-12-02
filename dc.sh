#!/bin/bash
# Kurzform für docker compose mit der env-Datei aus /home/dev/docker/talevium-entwicklung/secrets.
# Beispiele:  ./dc.sh up -d --build    ./dc.sh logs -f    ./dc.sh down    ./dc.sh ps
set -euo pipefail
cd "$(dirname "$0")"
ENV_DATEI="${TALEVIUM_ENV:-/home/dev/docker/talevium-entwicklung/secrets/entwicklung.env}"
if [ ! -f "$ENV_DATEI" ]; then
  echo "FEHLER: $ENV_DATEI fehlt – siehe README.md, Schritt 2." >&2
  exit 1
fi
exec docker compose --env-file "$ENV_DATEI" "$@"
