# Entwicklungs-Container „{{PROJEKT}}“ (dev_infra {{VERSION}})

Diese Datei erzeugt der Container bei jedem Start aus der Vorlage `container-doku.md` im Repository dev_infra.
Änderungen hier gehen beim Neustart verloren. Anzeigen im Terminal: `dev-info`. Claude Code liest sie in jeder Sitzung.

## Wofür der Container da ist

Entwicklungsumgebung für das Projekt **{{PROJEKT}}** auf dem VPS. VS Code verbindet sich per SSH herein, gearbeitet
wird mit Git, Claude Code, Python und Node.js. Hier läuft kein Produktivbetrieb. Regeln des Projekts stehen in seiner
eigenen `CLAUDE.md` bzw. README.

## Was hier liegt

| Pfad | Inhalt |
|---|---|
| `/home/dev/projects/{{PROJEKT}}` | das Projekt, **nur dieses** (auf dem VPS `~/projects/{{PROJEKT}}`) |
| `/home/dev` | Home: Einstellungen, Claude-Verlauf, VS-Code-Server. Bleibt bei Neustart und Neubau erhalten und gilt nur für diesen Container |
| `/home/dev/cli-auth` | Anmeldungen weiterer CLIs, gemeinsam für alle Container |
| `/run/secrets/github` | Schlüssel für Git (GitHub), nur lesend |

Alles andere, z. B. `/usr`, `/etc` oder `/tmp`, gehört zum Image und ist nach einem Neubau wieder im Ausgangszustand.

## Werkzeuge

- **Python 3.13** mit venv und pip; `python` ruft `python3` auf. Pakete nur in einer virtuellen Umgebung des Projekts
  (`.venv`), am einfachsten mit **uv**: `uv add <paket>`, `uv run …`.
- **Node.js 26** mit npm und npx. `npm install -g` landet in `~/.local`, ohne sudo.
- Außerdem: git, tmux (`claude-sitzung`), ripgrep, jq, curl. `sudo` wirkt nur im Container.

## Verbindungen

| Wohin | Wie |
|---|---|
| **Andere Container auf dem VPS** (z. B. REST-API, Log-Schnittstelle) | `http://host.docker.internal:<port>` erreicht `127.0.0.1:<port>` des Hosts, für die Ports **{{PORTBEREICH}}** (Portbrücke). Lauscht auf dem Host nichts an dem Port, wird die Verbindung sofort geschlossen (curl: „Empty reply from server“). |
| **Dieselben Container vom Rechner des Nutzers aus** (z. B. die App im Browser testen) | `http://{{VPN_ADRESSE}}:<port>`, gleicher Portbereich, nur aus dem VPN (Tailscale), nicht öffentlich. |
| **Eigene Server in diesem Container** | `localhost` ist der Container selbst. Ports aus dem Bereich sind frei nutzbar. Im Browser auf dem Rechner des Nutzers: VS Code leitet den Port weiter (Ansicht „Ports“). Über die VPN-Adresse sind sie nicht erreichbar. |
| Andere Entwicklungs-Container | nicht erreichbar (Docker-Netz `dev_infra`, die Container sind voneinander getrennt) |
| Internet | frei (z. B. Pakete, GitHub, APIs) |
| Von außen herein | SSH für VS Code: öffentlich (nur Schlüssel, nur Benutzer `dev`), wenn der Container mit `tailscale` gestartet wurde, nur über das VPN. Die Portbrücke: nur über das VPN. |

Beispiel: `curl -s http://host.docker.internal:8001/health` hier im Container, `http://{{VPN_ADRESSE}}:8001/health` vom
Rechner des Nutzers.

## Anwendung in Containern starten (Wächter)

Docker gibt es hier nicht. Die Container der Anwendung baut und startet der **Wächter** auf dem Host. Ausgelöst wird
das über Dateien im Projekt:

1. **`anwendung/compose.yaml`** beschreibt die Dienste (Docker Compose). Relative Pfade beziehen sich auf
   `anwendung/`. Beispiel:
   ```yaml
   services:
     api:
       build: ./api                                   # Dockerfile in anwendung/api/
       ports: ["127.0.0.1:8001:8000"]                 # Host-Port aus {{PORTBEREICH}}, nur 127.0.0.1
       volumes:
         - ./daten:/daten                             # aus dem Projekt
         - {{ANWENDUNG_DATEN}}/secrets:/run/secrets:ro   # außerhalb von Git, nur lesend
       restart: unless-stopped
   ```
2. **`anwendung/<dienst>.version`** anlegen oder ändern (z. B. `0.1.0` → `0.1.1`). Dann prüft der Wächter
   `compose.yaml`, baut den Dienst samt Abhängigkeiten und startet ihn neu. Neu geschrieben mit gleichem Inhalt
   startet er ebenfalls neu. **Eine Codeänderung allein startet nichts neu.**
3. **Rückmeldung** nach einigen Sekunden, beim Bauen auch länger:
   - `anwendung/.waechter/status.json` je Dienst: `baut`, `läuft`, `abgelehnt` oder `fehler`, mit Meldung.
   - `anwendung/.waechter/<dienst>.log`: Prüfung, Bau- und Startausgabe, Zustand, die letzten 100 Log-Zeilen.
4. **Testen:** hier mit `curl http://host.docker.internal:8001/…`, vom Rechner des Nutzers aus mit
   `http://{{VPN_ADRESSE}}:8001/…`.

Die Anwendung läuft als Compose-Projekt **`{{COMPOSE_PROJEKT}}`** in einem eigenen Netz. Die Dienste erreichen sich
dort untereinander über ihre Namen, z. B. `http://db:5432`.

**Regeln des Wächters**, sonst lehnt er ab (Grund in `status.json`):

- Ports nur als `127.0.0.1:<host-port>:<intern>`, Host-Port aus {{PORTBEREICH}}.
- Einbindungen nur aus dem Projekt oder nur lesend (`:ro`) aus `{{ANWENDUNG_DATEN}}`. Das ist ein Ordner auf dem
  Host für Daten und Zugangsdaten außerhalb von Git. Ihn befüllt der Nutzer, hier ist er nicht sichtbar.
- Nicht erlaubt:
  - `privileged`, `cap_add`, `devices`, `security_opt`, `volumes_from`
  - Host-Netz und Netz anderer Container
  - externe Netze und Volumes, `driver_opts`, eigene Netz- oder Volume-Namen
  - `container_name` ohne den Anfang `{{COMPOSE_PROJEKT}}-`
  - beim Bauen `secrets`, `ssh` und `privileged`
- Unbekannte Compose-Einträge lehnt er ebenfalls ab. Fehlt etwas, den Nutzer fragen. Freigegeben wird im Wächter
  (Repository dev_infra).
- **Stoppen oder Entfernen** geht noch nicht über Dateien. Den Nutzer bitten:
  `docker compose -p {{COMPOSE_PROJEKT}} down` auf dem VPS.

## Grenzen

- **Kein Docker im Container.** Die Container-Steuerung des Hosts ist von hier aus nicht erreichbar, und das ist
  Absicht. Anwendungs-Container gehen nur über den Wächter (oben).
- Den Host erreicht man nur über `host.docker.internal` im Portbereich, sonst nicht.

## Für Claude Code

- Keine Versuche, Docker zu nutzen oder den Host auf anderen Wegen zu erreichen. Fehlt etwas, dem Nutzer sagen.
- Nach dem Ändern einer Versionsdatei `anwendung/.waechter/status.json` prüfen, bis dort nicht mehr `baut` steht.
  Bei `abgelehnt` oder `fehler` die Ursache im Log beheben und die Version erneut ändern.
- Was über diesen Container hinaus gelten soll, gehört ins Repository dev_infra, nicht in diese Datei.
