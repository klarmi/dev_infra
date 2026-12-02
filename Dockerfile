# Entwicklungs-Container für Talevium
# Repository dev_infra – siehe README.md. Hintergrund: Entwicklungskonzept im Repository talevium.
#
# Enthält: SSH-Dienst (nur Schlüssel) für VS Code Remote-SSH, Git, Claude Code (für die Entwicklung),
# tmux mit dem Befehl claude-sitzung (Claude arbeitet weiter, wenn VS Code nicht verbunden ist).
# Die Laufzeit der Programmiersprache kommt dazu, sobald sie entschieden ist (Pflichtenheft T-01).
# Kein Zugriff auf die Container-Steuerung des Hosts.
#
# Das Home /home/dev wird vom VPS eingebunden (~/docker/<projekt>/home).
# Deshalb wird Claude Code nicht hier, sondern beim ersten Start vom entrypoint.sh ins Home installiert.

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
 && rm -rf /var/lib/apt/lists/*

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

COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod 755 /usr/local/bin/entrypoint.sh /usr/local/bin/claude-sitzung \
 && chmod 644 /etc/tmux.conf

EXPOSE 22
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
