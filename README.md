# Entwicklungs-Container (Iteration 0)

Eigener Container für die Entwicklung auf dem VPS, erreichbar **nur über Tailscale**. VS Code verbindet sich per
**Remote-SSH in diesen Container**, nicht auf den VPS. Grundlage: [Entwicklungskonzept](../../docs/planung/03_entwicklungskonzept.md),
Abschnitt 3.

```
  Dein Rechner: VS Code + Tailscale
        │  Tailnet (kein öffentlicher Port)
        ▼
  VPS ── tailscale (Container, Name im Tailnet: talevium-dev)
           └─ dev (Entwicklungs-Container, teilt sich das Netzwerk mit „tailscale“)
                SSH-Dienst · Git · Claude Code

  Verzeichnisse auf dem VPS (Benutzer dev)          im Container
  /home/dev/project        alle Repositorys     →   /home/dev/project      (gleicher Pfad)
  /home/dev/github-auth    SSH-Key für GitHub   →   /home/dev/github-auth  (nur lesend)
  /home/dev/docker/talevium-entwicklung/
      home/                Home des Containers  →   /home/dev  (Claude-Anmeldung, Git-Einstellungen, VS-Code-Server)
      ssh-hostkeys/        SSH-Host-Schlüssel   →   /etc/ssh/hostkeys
      tailscale/           Tailscale-Anmeldung  →   (nur im tailscale-Container)
      secrets/
          entwicklung.env  Tailscale-Key u. a.      nicht sichtbar
          authorized_keys  dein öffentl. Schlüssel → nur lesend
```

**Stand:** Version siehe [VERSION](VERSION). Noch ungetestet – der erste Build auf dem VPS ist der Test.

## Voraussetzungen

- VPS mit Docker und dem Compose-Plugin (`docker compose version` zeigt eine Version), `/dev/net/tun` vorhanden.
- Benutzer `dev` auf dem VPS darf Docker bedienen (Gruppe `docker`), sonst die Befehle mit `sudo`.
- Mindestens 4 GB RAM (Anforderung von Claude Code).
- Auf deinem Rechner: Tailscale angemeldet, VS Code mit der Erweiterung **Remote - SSH**.

## 1 Auf deinem Rechner: SSH-Schlüssel für den Container

PowerShell:

```powershell
ssh-keygen -t ed25519 -f $HOME\.ssh\talevium_dev -C "talevium-dev"
Get-Content $HOME\.ssh\talevium_dev.pub
```

Die ausgegebene Zeile (beginnt mit `ssh-ed25519`) brauchst du in Schritt 2.

## 2 Auf dem VPS als Benutzer dev: Repository, Zugangsdaten (einmalig)

Tailscale-Auth-Key vorher erzeugen: Admin-Konsole → **Settings → Keys → Generate auth key** (nicht wiederverwendbar,
nicht „ephemeral“).

```bash
id dev                                    # UID/GID merken; wenn nicht 1000, in entwicklung.env eintragen

# Repository mit dem vorhandenen GitHub-Schlüssel klonen (Dateiname ggf. anpassen)
GIT_SSH_COMMAND="ssh -i /home/dev/github-auth/id_ed25519 -o IdentitiesOnly=yes" \
  git clone git@github.com:klarmi/talevium.git /home/dev/project/talevium

# Laufzeitverzeichnisse und Zugangsdaten
D=/home/dev/docker/talevium-entwicklung
mkdir -p $D/home $D/ssh-hostkeys $D/tailscale $D/secrets
chmod 700 $D/secrets
cp /home/dev/project/talevium/infra/entwicklung/.env.example $D/secrets/entwicklung.env
nano $D/secrets/entwicklung.env           # TS_AUTHKEY=… eintragen, GITHUB_SSH_KEY prüfen
nano $D/secrets/authorized_keys           # Zeile aus Schritt 1 einfügen
chmod 600 $D/secrets/entwicklung.env
chmod 644 $D/secrets/authorized_keys
```

Der private GitHub-Schlüssel in `/home/dev/github-auth` muss dem Benutzer dev gehören und darf nur für ihn lesbar
sein (`chmod 600`), sonst verweigert SSH ihn.

## 3 Bauen und starten

```bash
cd /home/dev/project/talevium/infra/entwicklung
chmod +x dc.sh
./dc.sh up -d --build
./dc.sh logs -f                           # beenden mit Strg+C
```

`dc.sh` ruft `docker compose` mit der env-Datei aus `secrets/` auf. Erwartet im Log: zuerst die Installation von
Claude Code, dann `Entwicklungs-Container bereit – SSH-Dienst startet.` In der Tailscale-Admin-Konsole erscheint die
Maschine **talevium-dev**. Danach kann `TS_AUTHKEY` in `entwicklung.env` wieder geleert werden.

## 4 VS Code verbinden

In `%USERPROFILE%\.ssh\config` auf deinem Rechner:

```
Host talevium-dev
  HostName talevium-dev
  User dev
  IdentityFile ~/.ssh/talevium_dev
```

`HostName` ist der Name im Tailnet (MagicDNS). Ohne MagicDNS die 100.x.y.z-Adresse aus der Admin-Konsole eintragen.
Dann in VS Code: **Remote-SSH: Connect to Host… → talevium-dev**, Ordner **/home/dev/project/talevium** öffnen.

## 5 Im Container einrichten (einmalig, im VS-Code-Terminal)

```bash
git config --global user.name  "Dein Name"
git config --global user.email "deine-adresse"
git -C /home/dev/project/talevium fetch   # prüft den GitHub-Zugang (Schlüssel aus github-auth)
claude                                    # Claude Code: Anmeldung im Browser
```

Der GitHub-Zugang ist schon eingerichtet: Der Container trägt beim Start in `~/.ssh/config` den Schlüssel aus
`/home/dev/github-auth` ein. Alles im Home bleibt über Neustarts und Neubau erhalten.

## Betrieb

| Aufgabe | Befehl (in `/home/dev/project/talevium/infra/entwicklung`) |
|---|---|
| Neu bauen nach Änderung an Dockerfile & Co. | `./dc.sh up -d --build` |
| Anhalten | `./dc.sh down` |
| Logs | `./dc.sh logs -f` |
| Zustand | `./dc.sh ps` |

Alle Zustände liegen als Verzeichnisse unter `/home/dev/docker/talevium-entwicklung/` und bleiben beim Anhalten und
Neubau erhalten. Gesichert wird, indem man dieses Verzeichnis sichert.

Bei einer Änderung am Container wird [VERSION](VERSION) erhöht (Vorgabe 9 des Entwicklungskonzepts). Der Wächter,
der Container bei geänderter Versionsdatei automatisch neu startet, kommt mit den Containern der Instanz; den
Entwicklungs-Container baust du bis dahin mit `./dc.sh up -d --build` neu.

## Sicherheit

- Kein Port wird auf dem VPS veröffentlicht; der Container ist nur im Tailnet erreichbar. Optional in den
  Tailscale-ACLs auf Port 22 und deine Geräte beschränken.
- SSH nur mit Schlüssel, nur Benutzer `dev`, kein root-Login.
- Kein Zugriff auf die Container-Steuerung des Hosts (kein Docker-Socket im Container).
- Der Tailscale-Key in `secrets/entwicklung.env` ist im Container nicht sichtbar. Der GitHub-Schlüssel ist sichtbar
  (er wird für Git gebraucht), aber nur lesend.
- `dev` hat im Container `sudo` ohne Passwort. Das wirkt nur im Container, nicht auf dem VPS.
