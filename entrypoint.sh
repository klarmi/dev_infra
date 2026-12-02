#!/bin/bash
# Start des Entwicklungs-Containers: Host-Schlüssel sicherstellen, Schlüssel prüfen, SSH-Dienst starten.
set -euo pipefail

# Host-Schlüssel nur beim ersten Start erzeugen. Sie liegen in einem Volume und bleiben beim Neubau
# erhalten – sonst meldet VS Code bei jedem Neubau einen geänderten Host-Schlüssel.
for typ in ed25519 rsa; do
  datei="/etc/ssh/hostkeys/ssh_host_${typ}_key"
  if [ ! -f "$datei" ]; then
    ssh-keygen -q -t "$typ" -N "" -f "$datei"
    echo "Host-Schlüssel erzeugt: $datei"
  fi
done
chmod 600 /etc/ssh/hostkeys/*_key

# Ohne eingebundenen öffentlichen Schlüssel ist keine Anmeldung möglich – dann lieber laut abbrechen.
if [ ! -s /etc/ssh/authorized_keys/dev ]; then
  echo "FEHLER: Kein öffentlicher Schlüssel unter /etc/ssh/authorized_keys/dev eingebunden." >&2
  echo "        Siehe infra/entwicklung/README.md, Schritt 3 (AUTHORIZED_KEYS_FILE)." >&2
  exit 1
fi

# Hinweis, falls die eingebundenen Verzeichnisse nicht dem Benutzer „dev“ gehören
for verzeichnis in /workspace /geschichte; do
  if [ -d "$verzeichnis" ] && [ "$(stat -c %u "$verzeichnis")" != "$(id -u dev)" ]; then
    echo "WARNUNG: $verzeichnis gehört nicht dem Benutzer dev (UID $(id -u dev)) – auf dem Host chown ausführen." >&2
  fi
done

sshd_pruefen() { /usr/sbin/sshd -t; }
sshd_pruefen
echo "Entwicklungs-Container bereit – SSH-Dienst startet."
exec /usr/sbin/sshd -D -e
