# dev_infra

Entwicklungs-Container für Projekte auf dem VPS: ein Container je Projekt unter `~/projects`, VS Code verbindet sich
per Remote-SSH hinein, darin Git und Claude Code. Bedienung und Aufbau: [README.md](README.md).
Herkunft: aus dem Repository talevium herausgelöst (2026-12-02, mit Geschichte). Die Vorgaben, die zu diesem Aufbau
geführt haben, stehen dort im Entwicklungskonzept (`docs/planung/03_entwicklungskonzept.md`, Vorgaben 6 … 29).

## Arbeitsweise

- **Deutsch** für Dokumentation, Kommentare und Kommunikation; Commit-Nachrichten auf Deutsch.
- **Vor dem Arbeiten `git pull`.** Gearbeitet wird auf mehreren Rechnern. **Arbeitsteilung (Nutzer, 2026-12-02):** Die
  lokale Sitzung (Windows, `c:\10_work\dev_infra`) arbeitet an diesem Repository; am Projekt talevium wird im
  Container auf dem VPS gearbeitet.
- **Committen** nach jeder abgeschlossenen Änderung ohne Rückfrage; **pushen nur auf ausdrücklichen Wunsch**.
- **Keine wesentliche Entscheidung allein** – Vorschläge mit Empfehlung, der Nutzer entscheidet. Vorgaben des Nutzers
  im **Wortlaut** festhalten (unten unter „Festlegungen“), eigene Auslegungen kennzeichnen.
- **Einfach halten:** Erst prüfen, was auf dem VPS schon vorhanden ist (Tailscale, Verzeichnisse, Schlüssel), und darauf
  aufbauen. Wenige, klar benannte Skripte statt Compose-, env- und Wrapper-Konstrukten. Erst die minimale Variante.
- **Bei jeder Änderung am Container** `VERSION` erhöhen, die README und die Doku im Container
  ([container-doku.md](container-doku.md)) nachziehen. Shell-Skripte mit `bash -n`
  prüfen; Zeilenenden LF (`.gitattributes`). Lokal gibt es kein Docker – der Build auf dem VPS ist der Test; das
  ehrlich so sagen.
- **Kommunikation:** knapp; Nachrichten des Nutzers haben oft Tippfehler – bei Mehrdeutigkeit nachfragen statt raten.
  Fragen gesammelt in einer Nachricht.
- **Gedächtnis gehört ins Repository:** Was dauerhaft gelten soll, kommt in diese Datei; das automatische Gedächtnis
  von Claude Code ist je Rechner getrennt.

## Festlegungen des Nutzers (Stand 0.13.0)

| Thema | Festlegung |
|---|---|
| Verzeichnisse auf dem VPS | `~/projects` (alle Repositorys), `~/github-auth` (Git-Schlüssel), `~/vc-auth` (Schlüssel für VS Code), `~/docker/<projekt>` (Laufzeitdaten je Container), `~/.env` (Variablen, z. B. `CLAUDE_CODE_OAUTH_TOKEN`), `~/cli-auth` (weitere CLIs) |
| Bedienung | Drei Skripte: `build.sh`, `start.sh <projekt> [port] [netz]`, `stop.sh <projekt>` |
| Ein Container je Projekt | Container heißt wie das Projekt; nur `~/projects/<projekt>` ist sichtbar; mehrere parallel über verschiedene Ports |
| Anmeldung VS Code | Schlüssel `~/vc-auth/id_rsa.pub` |
| Git | Schlüssel `~/github-auth/id_ed25519`, nur lesend eingebunden |
| Claude Code | Anmeldung über `CLAUDE_CODE_OAUTH_TOKEN` aus `~/.env`; Konfiguration **je Container** im Home (`~/docker/<projekt>/home`) |
| Netz (SSH-Port; geändert 2026-12-05) | Wortlaut: „wichtig die entwicklungs umgebung behählt ihren exteren ssh zugang also den port map auf das host netzwerk das ist so umgesetzt richtig ? ohne ist die performance zu schlecht für arbeiten mit vc“, auf Vorschlag „ja umsetzen und push“. Seit 0.13.0 **Standard `extern`**: SSH-Port auf allen Adressen des VPS, auch öffentlich. `tailscale` als dritter Parameter: nur über das VPN. Weicht bewusst von AE-13 (talevium, „nur über VPN“) ab. Vorher war Tailscale Standard und `extern` nur zum Testen. *Eigene Auslegung:* Die Namen der SSH-Einträge bleiben (`<projekt>-direkt` öffentlich, `<projekt>` über Tailscale). Die Portbrücke bleibt nur im VPN. Empfohlen, aber nicht erzwungen: im Hostinger-Panel den Port nur für die eigene IP freigeben |
| Weiterarbeiten ohne VS Code | tmux; Befehl `claude-sitzung` |
| Namen | Repository und Image heißen `dev_infra` |
| Python und Node.js (2026-12-02) | Wortlaut: „die container struktur muss um python als entwicklungs umgebung erweitert werden und um node.js“. Auf Rückfrage entschieden: Python 3.13 aus Debian (venv, pip) **plus uv**; **Node.js 26 LTS** mit npm; `npm install -g` ins Home (`~/.local`). Nicht gewählt: pnpm, build-essential. *Eigene Auslegung:* Node.js und uv aus ihren offiziellen Images (`node:<NODE_VERSION>-slim`, `ghcr.io/astral-sh/uv:<UV_VERSION>`), `python` = `python3`, uv kopiert statt Hardlinks (`/etc/uv/uv.toml`) |
| Portbrücke zu anderen Containern (2026-12-03) | Wortlaut: „erweiter den container so das er ein portrange hat auf der er man sich mit andern container die ihre ports im host freigeben kann verbinden kann ziehl ist es das man z.b. einer Rest api die gerade entwickelt wird und im anderen container des Hosts läuft testen kann oder das man eine log schnittstelle abfragen kann die ein andere container bereit stellt / die ports der anderen container stellen diese immer beim localhost des host für die container bereit“. Auf Rückfrage entschieden: **Brücke für einen Portbereich** (nicht Host-Netz, nicht gemeinsames Docker-Netz), Bereich **8000-9000**, im Container erreichbar als `host.docker.internal:<port>`. *Eigene Auslegung:* ein Python-Programm `portbruecke` statt socat (ein Prozess für alle Ports); eigener Container `dev_infra-portbruecke` im Netz des Hosts, als `nobody` ohne Capabilities, lauscht auf dem Gateway des Docker-Standardnetzes; `start.sh` startet ihn (es bleibt bei drei Skripten) |
| Docker-Netz der Entwicklungs-Container (2026-12-04) | Wortlaut: „wäre es dann nicht sinnvoll wenn wir für unseren etwicklungs container netzwerke anlegen ... ggf 2 ein für test container eine für entwicklungs container?“. Auf Rückfrage entschieden: **ein Netz `dev_infra`** für alle Entwicklungs-Container (kein Test-Netz vorerst – erst, wenn Test-Container direkt über den Namen erreichbar sein sollen); die Entwicklungs-Container **sehen sich untereinander nicht**. *Eigene Auslegung:* `enable_icc=false`, Schnittstelle `br-dev_infra`; die Portbrücke lauscht auf dem Gateway dieses Netzes und nimmt nur Verbindungen aus seinem Subnetz an (jeder Container erreicht jede Host-Adresse, die Adresse allein schützt nicht) |
| Doku im Container (2026-12-04) | Wortlaut: „im container soll immer eine doku enthalten sein für was der container gedacht ist und wie die verbindungen zu nutzen sind“. *Eigene Auslegung:* Vorlage `container-doku.md`, beim Start mit Projekt, Version und Portbereich nach `/etc/claude-code/CLAUDE.md` geschrieben (Claude Code lädt sie in jeder Sitzung, nicht abwählbar); für Menschen der Befehl `dev-info` und ein Hinweis in jedem interaktiven Terminal |
| Ports 8000–9000 über das VPN (2026-12-05) | Wortlaut: „das mit den ports ist ein generelles problem wir müssen zumindes die 100.126.61.100 ip im vpn für verbindungen zulassen (port 8000 - 9000) weil damit möglich wird das der user von seinem pc die container testen kann“. 100.126.61.100 ist die Tailscale-Adresse des VPS (srv2090214, im VPN „develop“). *Eigene Auslegung:* Die Portbrücke lauscht zusätzlich auf der Tailscale-Adresse (von `tailscale ip -4`, nicht fest eingetragen) und lässt dort alle Geräte im VPN zu (`100.64.0.0/10`), nicht öffentlich. Bindet mit IP_FREEBIND, damit sie startet, auch wenn Tailscale noch nicht verbunden ist |
| Anwendungs-Container über den Wächter (2026-12-04/05) | Wortlaut: „ausserdem suche ich noch ein konzept wie der container eigene container starten kann für die eigenliche applikation was ist hier das bewärte vorgehen in anderen entwicklungs projekten“, dann „über den wächter ... der wächter ist ein script das im vpshost läuft richtig? in was für einer sprache sollte der wächter laufen was brauchen wir dafür installiert auf dem vpshost“ und auf Rückfrage „1 container, 2 ja, 3 ja und push“. Entschieden: Wächter als **eigener Container** `dev_infra-waechter` (auf dem Host nichts zu installieren), in Python; im Projekt `anwendung/compose.yaml` und je Dienst `anwendung/<dienst>.version`; Daten und Zugangsdaten in `~/docker/<projekt>/anwendung/`, von der Anwendung **nur lesend** einzubinden. Die Entwicklungs-Container bekommen **keinen** Zugriff auf Docker. *Eigene Auslegung:* Image aus `docker:<Hauptversion des Servers>-cli` plus python3; Netz nur nach außen (Standardnetz; bis 0.13.0 `--network none`, damit scheiterte das Bauen, siehe Konzept), Docker-Socket, `~/projects` unter demselben Pfad; alle 5 s; Prüfung nach Positivliste vor dem Bauen und noch einmal vor dem Start; Ports nur `127.0.0.1` im Portbereich; Compose-Projekt `<projekt>-app`; Rückmeldung in `anwendung/.waechter/`; Stoppen vorerst nur auf dem Host. Begründung und Regeln: [waechter-konzept.md](waechter-konzept.md) |
