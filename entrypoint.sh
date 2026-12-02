#!/bin/bash
# Start des Entwicklungs-Containers: Home vorbereiten, GitHub-Zugang einrichten, Claude Code sicherstellen,
# Host-Schlüssel sicherstellen, SSH-Dienst starten.
set -euo pipefail

HOME_DEV=/home/dev
GITHUB_KEY="/home/dev/github-auth/${GITHUB_SSH_KEY:-id_ed25519}"

# --- Home (liegt auf dem VPS unter ~/docker/talevium-entwicklung/home) ------------------------------------
chown dev:dev "$HOME_DEV"
for datei in .bashrc .profile .bash_logout; do
  if [ ! -f "$HOME_DEV/$datei" ] && [ -f "/etc/skel/$datei" ]; then
    cp "/etc/skel/$datei" "$HOME_DEV/$datei"
    chown dev:dev "$HOME_DEV/$datei"
  fi
done

# --- GitHub-Zugang über den vorhandenen Schlüssel aus ~/github-auth (nur lesend eingebunden) --------------
install -d -m 700 -o dev -g dev "$HOME_DEV/.ssh"
if ! grep -q "talevium: github" "$HOME_DEV/.ssh/config" 2>/dev/null; then
  cat >> "$HOME_DEV/.ssh/config" <<EOF

# talevium: github – vom entrypoint.sh angelegt
Host github.com
  IdentityFile $GITHUB_KEY
  IdentitiesOnly yes
  StrictHostKeyChecking accept-new
EOF
fi
chown dev:dev "$HOME_DEV/.ssh/config"
chmod 600 "$HOME_DEV/.ssh/config"
if [ ! -f "$GITHUB_KEY" ]; then
  echo "WARNUNG: GitHub-Schlüssel $GITHUB_KEY nicht gefunden – Dateiname mit GITHUB_SSH_KEY=… ./start.sh angeben." >&2
elif ! su dev -s /bin/sh -c "test -r '$GITHUB_KEY'"; then
  echo "WARNUNG: $GITHUB_KEY ist für dev (UID $(id -u dev)) nicht lesbar – Besitzer/Rechte auf dem Host prüfen." >&2
fi

# --- Claude Code: beim ersten Start ins Home installieren; danach aktualisiert es sich selbst ---------------
if [ ! -x "$HOME_DEV/.local/bin/claude" ]; then
  echo "Installiere Claude Code ins Home von dev …"
  su - dev -c 'curl -fsSL https://claude.ai/install.sh | bash' \
    || echo "WARNUNG: Installation von Claude Code fehlgeschlagen – später im Terminal: curl -fsSL https://claude.ai/install.sh | bash" >&2
fi

# --- SSH-Host-Schlüssel nur beim ersten Start erzeugen (sonst meldet VS Code bei jedem Neubau einen Wechsel) --
for typ in ed25519 rsa; do
  datei="/etc/ssh/hostkeys/ssh_host_${typ}_key"
  if [ ! -f "$datei" ]; then
    ssh-keygen -q -t "$typ" -N "" -f "$datei"
    echo "Host-Schlüssel erzeugt: $datei"
  fi
done
chmod 600 /etc/ssh/hostkeys/*_key

# --- Ohne eingebundenen öffentlichen Schlüssel ist keine Anmeldung möglich – dann laut abbrechen --------------
if [ ! -f /etc/ssh/authorized_keys/dev ] || [ ! -s /etc/ssh/authorized_keys/dev ]; then
  echo "FEHLER: Kein öffentlicher Schlüssel unter /etc/ssh/authorized_keys/dev eingebunden." >&2
  echo "        Erwartet auf dem VPS: ~/docker/talevium-entwicklung/authorized_keys (README)." >&2
  exit 1
fi

# --- Hinweis, falls das Projektverzeichnis nicht dem Benutzer dev gehört ------------------------------------
if [ -d "$HOME_DEV/projects" ] && [ "$(stat -c %u "$HOME_DEV/projects")" != "$(id -u dev)" ]; then
  echo "WARNUNG: $HOME_DEV/projects gehört nicht dev (UID $(id -u dev)) – Image mit ./build.sh als Besitzer von ~/projects bauen." >&2
fi

/usr/sbin/sshd -t
echo "Entwicklungs-Container bereit – SSH-Dienst startet."
exec /usr/sbin/sshd -D -e
