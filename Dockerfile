# Entwicklungs-Container für Talevium
# Repository dev_infra – siehe README.md. Hintergrund: Entwicklungskonzept im Repository talevium.
#
# Enthält: SSH-Dienst (nur Schlüssel) für VS Code Remote-SSH, Git, Claude Code (für die Entwicklung),
# tmux mit dem Befehl claude-sitzung (Claude arbeitet weiter, wenn VS Code nicht verbunden ist),
# Python (Debian 13: 3.13, mit venv und pip) und uv, Node.js (LTS) mit npm, Portbrücke zu anderen Containern.
# Kein Zugriff auf die Container-Steuerung des Hosts.
#
# Das Home /home/dev wird vom VPS eingebunden (~/docker/<projekt>/home).
# Deshalb wird Claude Code nicht hier, sondern beim ersten Start vom entrypoint.sh ins Home installiert.

# Versionen von Node.js (Hauptversion) und uv (0.x: Unterversion) – zum Wechseln hier ändern und neu bauen
ARG NODE_VERSION=26
ARG UV_VERSION=0.13

# Node.js und uv kommen aus ihren offiziellen Images (keine zusätzliche Paketquelle im Container)
FROM node:${NODE_VERSION}-slim AS node
FROM ghcr.io/astral-sh/uv:${UV_VERSION} AS uv

FROM debian:13-slim

ARG USER_UID=1000
ARG USER_GID=1000

ENV LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    TZ=Europe/Berlin

RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      openssh-server sudo git curl ca-certificates bash less nano procps tzdata \
      ripgrep jq unzip tmux \
      python3 python3-venv python3-pip python-is-python3 \
      libatomic1 \
 && rm -rf /var/lib/apt/lists/*

# Node.js mit npm (braucht libatomic1, oben). Global installierte npm-Pakete (npm install -g) landen im Home (~/.local) – ohne sudo,
# und sie bleiben bei einem Neubau des Images erhalten (wie bei „uv tool install“)
COPY --from=node /usr/local/bin/node /usr/local/bin/node
COPY --from=node /usr/local/lib/node_modules /usr/local/lib/node_modules
RUN ln -s ../lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm \
 && ln -s ../lib/node_modules/npm/bin/npx-cli.js /usr/local/bin/npx \
 && mkdir -p /usr/local/etc \
 && echo 'prefix=${HOME}/.local' > /usr/local/etc/npmrc

# uv: Python-Pakete, Lockfile, weitere Python-Versionen je Projekt (landen im Home).
# Kopieren statt Hardlinks: Cache (Home) und Projekt sind getrennt eingebunden – Hardlinks gehen dort nicht.
COPY --from=uv /uv /uvx /usr/local/bin/
RUN mkdir -p /etc/uv \
 && echo 'link-mode = "copy"' > /etc/uv/uv.toml

# Probe: Bricht der Build hier ab, fehlt einem Programm etwas (z. B. eine Bibliothek)
RUN python --version && uv --version && node --version && npm --version

# Benutzer „dev“ – gleiche UID/GID wie dein Benutzer auf dem VPS (setzt build.sh), damit die Dateien in
# ~/projects und ~/github-auth ohne Umwege lesbar und schreibbar sind
RUN groupadd --gid "${USER_GID}" dev \
 && useradd --uid "${USER_UID}" --gid "${USER_GID}" --create-home --shell /bin/bash dev \
 && usermod -p '*' dev \
 && echo "dev ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/dev \
 && chmod 0440 /etc/sudoers.d/dev

# SSH-Dienst: Einstellungen, Verzeichnis für dauerhafte Host-Schlüssel und eingebundene öffentliche Schlüssel
COPY sshd_config /etc/ssh/sshd_config.d/dev_infra.conf
RUN mkdir -p /run/sshd /etc/ssh/hostkeys /etc/ssh/authorized_keys \
 && chmod 755 /etc/ssh/authorized_keys \
 && rm -f /etc/ssh/ssh_host_*

# tmux: Claude Code arbeitet weiter, wenn VS Code nicht verbunden ist (Befehl: claude-sitzung)
COPY tmux.conf /etc/tmux.conf
COPY claude-sitzung /usr/local/bin/claude-sitzung

# Portbrücke: läuft als eigener Container im Netz des Hosts (startet start.sh) und macht die Ports, die andere
# Container auf 127.0.0.1 des Hosts freigeben, in den Entwicklungs-Containern als host.docker.internal erreichbar
COPY portbruecke /usr/local/bin/portbruecke

# Doku im Container: Vorlage, aus der entrypoint.sh bei jedem Start /etc/claude-code/CLAUDE.md erzeugt (Claude Code
# liest sie in jeder Sitzung). Für Menschen: Befehl dev-info, Hinweis in jedem interaktiven Terminal.
COPY container-doku.md VERSION /usr/local/share/dev_infra/
RUN printf '#!/bin/sh\nexec cat /etc/claude-code/CLAUDE.md\n' > /usr/local/bin/dev-info \
 && chmod 755 /usr/local/bin/dev-info \
 && echo 'echo "Entwicklungs-Container – wofür er da ist und wie die Verbindungen gehen: dev-info"' >> /etc/bash.bashrc

COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod 755 /usr/local/bin/entrypoint.sh /usr/local/bin/claude-sitzung /usr/local/bin/portbruecke \
 && chmod 644 /etc/tmux.conf

EXPOSE 22
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
