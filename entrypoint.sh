#!/bin/bash
# Start des Entwicklungs-Containers: Home vorbereiten, GitHub-Zugang einrichten, Claude Code sicherstellen,
# Host-Schlüssel sicherstellen, SSH-Dienst starten.
set -euo pipefail

HOME_DEV=/home/dev
GITHUB_KEY="/run/secrets/github/${GITHUB_SSH_KEY:-id_ed25519}"

# --- Home (liegt auf dem VPS unter ~/docker/talevium/home) ------------------------------------
chown dev:dev "$HOME_DEV"
for datei in .bashrc .profile .bash_logout; do
  if [ ! -f "$HOME_DEV/$datei" ] && [ -f "/etc/skel/$datei" ]; then
    cp "/etc/skel/$datei" "$HOME_DEV/$datei"
    chown dev:dev "$HOME_DEV/$datei"
  fi
done

# --- Variablen aus ~/.env des VPS für alle SSH-Sitzungen setzen (z. B. CLAUDE_CODE_OAUTH_TOKEN) -------------
# Docker-Umgebungsvariablen erreichen SSH-Sitzungen nicht; deshalb trägt der Start sie als „SetEnv“ in die
# Konfiguration des SSH-Dienstes ein. Die Datei liegt nur im Container (root, 600). Werte werden nie ausgegeben.
ENV_DATEI=/run/secrets/env
ENV_CONF=/etc/ssh/sshd_config.d/00-env.conf
CLAUDE_DIR="$HOME_DEV/claude-config"
rm -f "$ENV_CONF"
# Immer gesetzt: Claude Code legt Einstellungen, Verlauf und .claude.json in ~/claude-config des VPS ab
paare=("\"CLAUDE_CONFIG_DIR=$CLAUDE_DIR\"")
if [ -f "$ENV_DATEI" ]; then
  re_doppelt='^"(.*)"$'
  re_einfach="^'(.*)'$"
  while IFS= read -r zeile || [ -n "$zeile" ]; do
    zeile="${zeile%$'\r'}"
    [[ "$zeile" =~ ^[[:space:]]*(#.*)?$ ]] && continue
    zeile="${zeile#export }"
    name="${zeile%%=*}"
    wert="${zeile#*=}"
    if ! [[ "$name" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || [ "$name" = "$zeile" ]; then
      echo "WARNUNG: Eine Zeile in ~/.env ist kein NAME=WERT und wurde übersprungen." >&2
      continue
    fi
    if [[ "$wert" =~ $re_doppelt ]] || [[ "$wert" =~ $re_einfach ]]; then
      wert="${BASH_REMATCH[1]}"
    fi
    if [[ "$wert" == *\"* ]]; then
      echo "WARNUNG: $name aus ~/.env übersprungen (Wert enthält Anführungszeichen)." >&2
      continue
    fi
    [ "$name" = "CLAUDE_CONFIG_DIR" ] && continue   # fest auf ~/claude-config
    paare+=("\"$name=$wert\"")
  done < "$ENV_DATEI"
  echo "$(( ${#paare[@]} - 1 )) Variable(n) aus ~/.env für SSH-Sitzungen gesetzt."
else
  echo "HINWEIS: ~/.env des VPS ist nicht eingebunden – Claude Code muss sich dann selbst anmelden." >&2
fi
( umask 077; echo "SetEnv ${paare[*]}" > "$ENV_CONF" )

# --- Claude-Konfiguration: ~/claude-config des VPS, gemeinsam für alle Container ----------------------------
# Einmalig: Ist ~/claude-config noch leer, die bisherigen Einstellungen aus dem Home dieses Containers übernehmen.
if [ -d "$CLAUDE_DIR" ] && [ -z "$(ls -A "$CLAUDE_DIR")" ] && [ -d "$HOME_DEV/.claude" ]; then
  if su dev -s /bin/sh -c "cp -a '$HOME_DEV/.claude/.' '$CLAUDE_DIR/' && { [ ! -f '$HOME_DEV/.claude.json' ] || cp '$HOME_DEV/.claude.json' '$CLAUDE_DIR/.claude.json'; }"; then
    echo "Bisherige Claude-Einstellungen nach ~/claude-config übernommen."
  else
    echo "WARNUNG: Übernahme der Claude-Einstellungen nach ~/claude-config fehlgeschlagen." >&2
  fi
fi
if [ -d "$CLAUDE_DIR" ] && [ "$(stat -c %u "$CLAUDE_DIR")" != "$(id -u dev)" ]; then
  echo "WARNUNG: ~/claude-config gehört nicht dev (UID $(id -u dev)) – Claude kann dort nichts speichern." >&2
fi

# --- GitHub-Zugang: Schlüssel aus ~/github-auth des VPS, nur lesend unter /run/secrets/github ---------------
# Nur Git nutzt ihn (core.sshCommand); bei jedem Start neu gesetzt.
install -d -m 700 -o dev -g dev "$HOME_DEV/.ssh"
su - dev -c "git config --global core.sshCommand 'ssh -i $GITHUB_KEY -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new'"
# Aufräumen aus Version 0.1: früherer Eintrag in ~/.ssh/config und leerer Einhängepunkt im Home
if grep -q "talevium: github" "$HOME_DEV/.ssh/config" 2>/dev/null; then
  awk '/# talevium: github/{weg=1} weg&&/StrictHostKeyChecking/{weg=0;next} !weg' "$HOME_DEV/.ssh/config" > /tmp/ssh-config
  cat /tmp/ssh-config > "$HOME_DEV/.ssh/config" && rm -f /tmp/ssh-config
fi
if [ -d "$HOME_DEV/github-auth" ] && ! mountpoint -q "$HOME_DEV/github-auth"; then
  rmdir "$HOME_DEV/github-auth" 2>/dev/null || true
fi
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
  echo "        Erwartet auf dem VPS: ~/vc-auth/id_rsa.pub (Schlüssel für VS Code)." >&2
  exit 1
fi

# --- Hinweis, falls das Projektverzeichnis nicht dem Benutzer dev gehört ------------------------------------
PROJEKT_DIR="$HOME_DEV/projects/${PROJEKT:-}"
if [ -n "${PROJEKT:-}" ] && [ -d "$PROJEKT_DIR" ] && [ "$(stat -c %u "$PROJEKT_DIR")" != "$(id -u dev)" ]; then
  echo "WARNUNG: $PROJEKT_DIR gehört nicht dev (UID $(id -u dev)) – Image mit ./build.sh als Besitzer des Projekts bauen." >&2
fi
if [ -d "$HOME_DEV/cli-auth" ] && [ "$(stat -c %u "$HOME_DEV/cli-auth")" != "$(id -u dev)" ]; then
  echo "WARNUNG: ~/cli-auth gehört nicht dev (UID $(id -u dev)) – Anmeldungen können nicht gespeichert werden." >&2
fi

/usr/sbin/sshd -t
echo "Entwicklungs-Container bereit – SSH-Dienst startet."
exec /usr/sbin/sshd -D -e
