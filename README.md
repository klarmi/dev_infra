# dev_infra – Entwicklungs-Container

Ein Container je Projekt auf dem VPS, in den sich VS Code per SSH verbindet. Darin: das Projekt, Git, Claude Code,
Python (mit uv) und Node.js.
Der SSH-Port ist öffentlich erreichbar (nur mit Schlüssel), weil VS Code über Tailscale zu langsam ist. Wahlweise
geht er nur über Tailscale. Die Ports der Anwendungen (Portbrücke) sind nur über Tailscale erreichbar. Mehrere
Container können parallel laufen.

**Stand:** Version siehe [VERSION](VERSION). Herausgelöst aus dem Repository talevium (2026-12-02, Verzeichnis
`infra/entwicklung`, mit Geschichte); Hintergrund steht dort im Entwicklungskonzept (`docs/planung/03_entwicklungskonzept.md`).
Ab 0.5 heißt das Image `dev_infra`, ab 0.7 enthält es Python und Node.js, ab 0.8 die Portbrücke zu anderen Containern, ab 0.9 ein eigenes Netz `dev_infra`, ab 0.12 den Wächter für Anwendungs-Container. Ab 0.13 ist der SSH-Port standardmäßig öffentlich.

## Bedienung

Auf dem VPS in `~/projects/dev_infra`:

| Befehl | Was er tut |
|---|---|
| `./build.sh` | Baut die Images „dev_infra“ und „dev_infra-waechter“ (einmalig, nach Änderungen und für Aktualisierungen; holt dabei neuere Basis-Images) – gilt für alle Container |
| `./start.sh <projekt> [port] [netz]` | Startet den Container für `~/projects/<projekt>`; Port Standard 2222. Netz: `extern` (Standard, SSH auch öffentlich) oder `tailscale` (SSH nur über das VPN). Startet bei Bedarf die [Portbrücke](#andere-container-erreichen-portbrücke) und den [Wächter](#anwendung-starten-wächter) |
| `./stop.sh <projekt>` | Stoppt ihn; ohne Angabe: Liste der laufenden |

Beispiel, zwei Projekte parallel:

```bash
./start.sh talevium            # Port 2222
./start.sh anderes-projekt 2223
```

`start.sh` gibt am Ende den passenden Eintrag für VS Code aus.

## Schlüssel und Anmeldungen

Alles liegt auf dem VPS und gilt für alle Container – nichts davon muss im Container neu eingerichtet werden.

| Wofür | Auf dem VPS | Im Container |
|---|---|---|
| Anmeldung von VS Code | `~/vc-auth/id_rsa.pub` | nur lesend |
| Git (GitHub) | `~/github-auth/id_ed25519` | `/run/secrets/github`, nur lesend |
| Claude Code | `~/.env` mit `CLAUDE_CODE_OAUTH_TOKEN` | alle Variablen aus `~/.env` gelten in jeder Sitzung (Terminal, VS Code) – keine Anmeldung im Container nötig |
| Anmeldungen weiterer CLIs | `~/cli-auth` | `/home/dev/cli-auth`, schreibend – bleiben für den nächsten Container erhalten |

## VS Code verbinden

Den Eintrag, den `start.sh` ausgibt, in `C:\Users\<dein Name>\.ssh\config` übernehmen, z. B.:

```
Host talevium-direkt
  HostName <öffentliche Adresse aus start.sh>
  Port 2222
  User dev
  IdentityFile ~/.ssh/id_rsa
```

Der Eintrag `talevium-direkt` geht über die öffentliche Adresse (Standard). Für den Weg über Tailscale gibt es
zusätzlich den Eintrag `talevium` mit der Tailscale-Adresse des VPS als `HostName`. Den gibt `start.sh` aus, wenn
du mit `tailscale` startest. In den Beispielen unten steht `talevium-direkt`. Über Tailscale nimmst du `talevium`.

**Wichtig:** In dieser Datei keine Windows-Variablen wie `%USERNAME%` oder `%USERPROFILE%` verwenden – SSH versteht
sie nicht und bricht mit „unknown key %U“ ab. Stattdessen `~/.ssh/…` schreiben.

Dann in VS Code: **Remote-SSH: Connect to Host… → talevium-direkt**, Ordner `/home/dev/projects/talevium` öffnen.
Schneller, direkt im Projekt (auf deinem Rechner, gern als Desktop-Verknüpfung):

```
code --folder-uri "vscode-remote://ssh-remote+talevium-direkt/home/dev/projects/talevium"
```

Bei langsamer Verbindung hilft in VS Code (`settings.json` auf deinem Rechner)
`"remote.SSH.useLocalServer": true` – die Verbindung wird für weitere Fenster und Neuverbindungen wiederverwendet.
Einmalig je Container im Terminal: `git config --global user.name …` und `git config --global user.email …`.

## Claude weiterarbeiten lassen, auch ohne VS Code

Im Terminal von VS Code (oder per `ssh talevium-direkt -t claude-sitzung`):

```bash
claude-sitzung          # holt die laufende Claude-Sitzung zurück oder startet sie im Projekt
```

Claude Code läuft dann in einer **tmux-Sitzung im Container**. Schließt du VS Code oder bricht die Verbindung ab,
arbeitet Claude weiter. Beim nächsten Verbinden wieder `claude-sitzung` – du bist genau dort, wo Claude gerade ist.

| Aktion | So geht's |
|---|---|
| Sitzung verlassen, Claude läuft weiter | `Strg+B`, dann `D` (oder einfach VS Code schließen) |
| Mehrere Sitzungen | `claude-sitzung zweite` – eigener Name; Übersicht mit `tmux ls` |
| Nach Neustart des Containers | Die Sitzung ist weg; `claude-sitzung` starten, darin `/resume` oder neu mit `claude --continue` |
| Text markieren im VS-Code-Terminal | mit gedrückter Umschalttaste (tmux fängt die Maus zum Scrollen ab) |

Braucht Claude eine Genehmigung (z. B. für einen Befehl), wartet es in der Sitzung, bis du wieder verbunden bist.

## Python und Node.js

Beides ist im Image und damit in jedem Container vorhanden:

| Was | Version | Benutzung |
|---|---|---|
| Python | 3.13 (aus Debian 13), mit `venv` und `pip`; `python` ruft `python3` auf | Pakete nur in einer virtuellen Umgebung im Projekt (`.venv`). Debian sperrt `pip install` außerhalb davon |
| uv | 0.13.x | `uv init`, `uv add <paket>`, `uv run …`. Andere Python-Versionen holt uv je Projekt, z. B. `uv python install 3.14` |
| Node.js | 26 (LTS), mit `npm` und `npx` | `npm install`. Globale Pakete (`npm install -g …`) kommen ohne `sudo` in `~/.local` |

- Werkzeuge aus `uv tool install …` und `npm install -g …` landen in `~/.local/bin` im Home des Containers. Sie
  bleiben bei Neustart und Neubau erhalten und gelten nur für diesen Container.
- `.venv` und `node_modules` liegen im Projektverzeichnis und gehören in die `.gitignore` des Projekts.
- **Version wechseln:** Im [Dockerfile](Dockerfile) `NODE_VERSION` bzw. `UV_VERSION` ändern und `./build.sh`
  ausführen. Danach jeden Container mit `./start.sh <projekt>` neu starten, denn erst dann nutzt er das neue Image.
  Das gilt nach jedem `./build.sh`.

## Andere Container erreichen (Portbrücke)

Ein anderer Container auf dem VPS gibt seinen Port auf `127.0.0.1` des Hosts frei, z. B. eine REST-API, die gerade
entwickelt wird, oder eine Log-Schnittstelle. Dann erreichst du ihn aus jedem Entwicklungs-Container so:

```bash
curl http://host.docker.internal:8001/        # entspricht 127.0.0.1:8001 auf dem Host
```

**Von deinem Rechner aus** erreichst du dieselben Ports über das VPN, z. B. um die Anwendung im Browser zu testen:
`http://<Tailscale-Adresse des VPS>:8001/`. Die Adresse zeigt `start.sh` am Ende an. Das geht nur aus dem VPN
(Tailscale), nicht aus dem Internet.

- Das gilt für den **Portbereich 8000–9000**, die Portnummer bleibt gleich. Für einen anderen Bereich:
  `PORTBEREICH=8000-8099 ./start.sh <projekt>`.
- Dafür startet `start.sh` den Container **`dev_infra-portbruecke`**. Er gilt für alle Entwicklungs-Container
  gemeinsam und läuft im Netz des Hosts, als Benutzer `nobody` ohne Sonderrechte.
  - Er lauscht auf zwei Adressen und prüft jeweils den Absender. Auf der Adresse des Netzes `dev_infra` nimmt er nur
    die Entwicklungs-Container an. Auf der Tailscale-Adresse des VPS nimmt er nur Geräte im VPN an
    (`100.64.0.0/10`). Andere Container und Zugriffe aus dem Internet kommen nicht durch.
  - Ist Tailscale beim Start des VPS noch nicht verbunden, macht das nichts: Verbindungen kommen an, sobald die
    Adresse da ist.
  - `start.sh` startet ihn nur neu, wenn sich Image, Adressen oder Bereich ändern.
- `localhost` im Container bleibt der Container selbst. Eigene Entwicklungsserver im Container können also auch Ports
  aus dem Bereich nutzen.
- **Die anderen Container geben Ports aus dem Bereich nur auf `127.0.0.1` frei**, also `-p 127.0.0.1:8001:8000`.
  Mit einer Freigabe auf allen Adressen (`-p 8001:8000`) kollidieren sie mit der Portbrücke und starten nicht
  („address already in use“).
- **Kommt keine Antwort?** `docker logs dev_infra-portbruecke` zeigt, wie viele Ports offen sind, welche schon
  belegt waren und welche Verbindungen abgewiesen wurden.
- **Hängt die Verbindung bis zur Zeitüberschreitung?** Dann sperrt vermutlich die Firewall des VPS. Bei ufw hilft
  aus dem Container `sudo ufw allow in on br-dev_infra proto tcp to any port 8000:9000` und vom Rechner aus
  `sudo ufw allow in on tailscale0 proto tcp to any port 8000:9000`.

## Anwendung starten (Wächter)

Die Anwendung, die im Entwicklungs-Container entsteht, läuft selbst in Containern. Gestartet werden sie vom
**Wächter**, einem Container auf dem Host, den `start.sh` mitstartet (`dev_infra-waechter`). Der
Entwicklungs-Container selbst hat kein Docker. Konzept, Regeln und Gründe: [waechter-konzept.md](waechter-konzept.md).

So geht es:
1. Im Projekt `anwendung/compose.yaml` anlegen.
2. Je Dienst `anwendung/<dienst>.version` anlegen. Ändert sich eine Versionsdatei, prüft der Wächter die
   Compose-Datei, baut den Dienst und startet ihn neu.
3. Das Ergebnis steht in `anwendung/.waechter/` (`status.json`, `<dienst>.log`).
4. Die Ports der Anwendung (`127.0.0.1:8000–9000`) erreichst du über die Portbrücke, aus dem Container und von
   deinem Rechner.

| Was | Wo / wie |
|---|---|
| Daten und Zugangsdaten der Anwendung, außerhalb von Git | auf dem VPS `~/docker/<projekt>/anwendung/`. Befüllst du, die Anwendung darf es nur lesend einbinden. Legt `start.sh` an. |
| Anwendung stoppen | auf dem VPS `docker compose -p <projekt>-app down`. Über eine Datei geht das noch nicht. |
| Was der Wächter tut | `docker logs dev_infra-waechter` |
| Abgelehnt? | Grund in `anwendung/.waechter/status.json`, Regeln in [waechter-konzept.md](waechter-konzept.md) |

Die Anleitung für Claude im Container steht in der Doku im Container (`dev-info`).

## Doku im Container

Jeder Container bringt eine kurze Doku mit: wofür er da ist, was wo liegt und wie die Verbindungen gehen.

- Im Terminal anzeigen mit **`dev-info`**. Jedes neue Terminal weist mit einer Zeile darauf hin.
- **Claude Code im Container liest sie in jeder Sitzung.** Sie liegt unter `/etc/claude-code/CLAUDE.md`, dem Ort für
  verwaltete Anweisungen, und lässt sich nicht abwählen. Die `CLAUDE.md` des Projekts gilt zusätzlich.
- Die Vorlage ist [container-doku.md](container-doku.md). Beim Start setzt der Container Projekt, Version und
  Portbereich ein. Ändert sich etwas am Container, wird die Vorlage mit angepasst.

## Netz der Entwicklungs-Container

Alle Entwicklungs-Container laufen im Docker-Netz **`dev_infra`** (Schnittstelle auf dem VPS: `br-dev_infra`).
`start.sh` legt es beim ersten Start an.

- **Fremde Container erreichen die Entwicklungs-Container nicht.** Gemeint sind z. B. Apps aus dem Docker-Katalog von
  Hostinger. Früher lagen alle zusammen im Standardnetz.
- **Die Entwicklungs-Container sehen sich auch untereinander nicht.** Jeder erreicht nur den Host (Portbrücke) und
  das Internet.
- VS Code kommt wie bisher über den SSH-Port (`start.sh`) hinein.
- Ein Container aus einer Version vor 0.9 kommt erst mit dem nächsten `./start.sh <projekt>` ins neue Netz.
- Ein eigenes Netz für Test-Container gibt es noch nicht. Es wird sinnvoll, sobald Test-Container direkt über ihren
  Namen erreichbar sein sollen. Bis dahin geht der Weg über die Portbrücke.

## Erweiterungen in VS Code (z. B. Claude Code)

Bei Remote-SSH laufen Erweiterungen im Container und müssen dort installiert sein – die auf deinem Rechner
gelten dort nicht. Einmalig in den VS-Code-Einstellungen **auf deinem Rechner** (`settings.json`):

```json
"remote.SSH.defaultExtensions": ["anthropic.claude-code"]
```

Für Python passt zusätzlich `"ms-python.python"`. Dann installiert VS Code diese Erweiterungen beim Verbinden
automatisch in jeden Container. Einzeln geht es auch in
der Erweiterungsansicht mit **„Install in SSH: talevium-direkt“**. Erweiterungen liegen im Home des Containers
(`~/docker/<projekt>/home/.vscode-server`) und bleiben bei Neustart und Neubau erhalten.

## Was wo liegt

| Auf dem VPS | Im Container |
|---|---|
| `~/projects/<projekt>` | `/home/dev/projects/<projekt>` – **nur dieses Projekt** |
| `~/docker/<projekt>/home` | `/home/dev` – Claude-Konfiguration (Einstellungen, Verlauf), Git-Einstellungen, VS-Code-Server, Claude-Programm, Python-Versionen und Cache von uv, globale npm-Pakete – **je Container getrennt**, bleibt erhalten |
| `~/docker/<projekt>/ssh-hostkeys` | SSH-Schlüssel des Containers |
| `~/.env`, `~/cli-auth`, `~/github-auth`, `~/vc-auth` | siehe oben – gemeinsam für alle Container |

## Hinweise

- **Bin ich im Container?** Im Terminal `hostname` eingeben: Im Container erscheint der Projektname, auf dem VPS
  `srv2090214`. Verzeichnisse wie `/etc` oder `/usr` gehören zum Container selbst, nicht zum VPS.
- **Öffentlicher SSH-Port (Standard):** `./start.sh talevium` öffnet den SSH-Port auf allen Adressen des VPS, auch
  auf der öffentlichen. Über Tailscale war VS Code zu langsam zum Arbeiten. Das weicht von „nur über VPN“ (AE-13 im
  Pflichtenheft von talevium) ab und ist so entschieden (2026-12-05).
  - Schutz: Anmeldung nur mit Schlüssel und nur als `dev`, kein Passwort, kein root.
  - Zusätzlich empfohlen: in der Firewall im Hostinger-Panel den TCP-Port nur für deine eigene IP-Adresse
    freigeben, wenn sie fest ist.
  - Kommt die Verbindung nicht zustande: Firewall im Hostinger-Panel, TCP-Port freigeben.
  - Nur über Tailscale: `./start.sh talevium 2222 tailscale`.
- Nach einem Neustart des VPS ggf. die Container erneut mit `./start.sh` starten.
- **VS Code hängt beim Verbinden.** Das zeigt sich so: Die Ausgabe „Remote - SSH“ endet bei „Installing
  extensions...“, der Ordner öffnet sich nicht. Beobachtet nach einem Neustart des Containers, mit
  `NoAttachedServerError` im Log `~/.vscode-server/.cli.*.log`. Abhilfe: Befehlspalette →
  **„Remote-SSH: Kill VS Code Server on Host…“** → Projekt wählen, danach neu verbinden. Projektdateien und
  Erweiterungen bleiben erhalten.
- Nach einer Änderung an `~/.env` den Container neu starten (`./start.sh <projekt>`) und in VS Code neu verbinden.
- `~/.env` enthält Zugangsdaten: nur für dich lesbar halten (`chmod 600 ~/.env`).
- Im Container hat `dev` `sudo` – das wirkt nur im Container. Docker des VPS ist aus dem Container nicht erreichbar.
- Bei einer Änderung am Container wird [VERSION](VERSION) erhöht.
