# Entwicklungs-Container für Talevium
# Siehe docs/planung/03_entwicklungskonzept.md, Abschnitt 3, und README.md in diesem Verzeichnis.
#
# Enthält: SSH-Dienst (nur Schlüssel) für VS Code Remote-SSH, Git, Claude Code (für die Entwicklung).
# Die Laufzeit der Programmiersprache kommt dazu, sobald sie entschieden ist (Pflichtenheft T-01).
# Kein Zugriff auf die Container-Steuerung des Hosts.

FROM debian:13-slim

ARG USER_UID=1000
ARG USER_GID=1000

ENV LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    TZ=Europe/Berlin

RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      openssh-server sudo git curl ca-certificates bash less nano procps tzdata \
      ripgrep jq unzip \
 && rm -rf /var/lib/apt/lists/*

# Benutzer „dev“ – arbeitet in /workspace (Code und Doku) und /geschichte (Daten der Geschichte)
RUN groupadd --gid "${USER_GID}" dev \
 && useradd --uid "${USER_UID}" --gid "${USER_GID}" --create-home --shell /bin/bash dev \
 && usermod -p '*' dev \
 && echo "dev ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/dev \
 && chmod 0440 /etc/sudoers.d/dev

# SSH-Dienst: Einstellungen, Verzeichnis für dauerhafte Host-Schlüssel und eingebundene öffentliche Schlüssel
COPY sshd_config /etc/ssh/sshd_config.d/talevium.conf
RUN mkdir -p /run/sshd /etc/ssh/hostkeys /etc/ssh/authorized_keys \
 && chmod 755 /etc/ssh/authorized_keys \
 && rm -f /etc/ssh/ssh_host_*

# Claude Code, native Installation im Home von „dev“.
# Das Home liegt in einem benannten Volume: Beim ersten Start wird dieser Inhalt hineinkopiert,
# danach bleiben Anmeldestand und automatische Updates über Neustarts und Neubau erhalten.
USER dev
RUN curl -fsSL https://claude.ai/install.sh | bash
USER root

COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod 755 /usr/local/bin/entrypoint.sh

EXPOSE 22
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
