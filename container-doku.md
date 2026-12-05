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
| Von außen herein | SSH für VS Code und die Portbrücke, beides nur über das VPN (Ausnahme: SSH im Testmodus `extern`) |

Beispiel: `curl -s http://host.docker.internal:8001/health` hier im Container, `http://{{VPN_ADRESSE}}:8001/health` vom
Rechner des Nutzers.

## Grenzen

- **Kein Docker im Container.** Die Container-Steuerung des Hosts ist von hier aus nicht erreichbar, und das ist
  Absicht. Container der eigentlichen Anwendung startet dieser Container (noch) nicht.
- Den Host erreicht man nur über `host.docker.internal` im Portbereich, sonst nicht.

## Für Claude Code

- Keine Versuche, Docker zu nutzen oder den Host auf anderen Wegen zu erreichen. Fehlt etwas, dem Nutzer sagen.
- Was über diesen Container hinaus gelten soll, gehört ins Repository dev_infra, nicht in diese Datei.
