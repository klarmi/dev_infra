# Entwicklungs-Container

Ein Container auf dem VPS mit SSH-Zugang für VS Code (Remote-SSH). Der SSH-Port wird **nur auf der Tailscale-Adresse
des VPS** geöffnet, nicht im Internet. Im Container: Git, Claude Code, deine Projekte.
Grundlage: [Entwicklungskonzept](../../docs/planung/03_entwicklungskonzept.md), Abschnitt 3.

**Stand:** Version siehe [VERSION](VERSION). Noch ungetestet – der erste Build auf dem VPS ist der Test.

## Die drei Skripte

Auf dem VPS in `~/projects/talevium/infra/entwicklung`:

| Skript | Was es tut |
|---|---|
| `./build.sh` | Baut das Image (einmalig und nach Änderungen am Dockerfile) |
| `./start.sh` | Startet den Container (ersetzt einen laufenden) |
| `./stop.sh` | Stoppt den Container |

Alle Zustände bleiben beim Stoppen und Neubauen erhalten.

## Einmalig vorbereiten

1. **Auf deinem Rechner** (PowerShell) einen Schlüssel für den Container erzeugen und anzeigen:
   ```powershell
   ssh-keygen -t ed25519 -f $HOME\.ssh\talevium_dev -C "talevium-dev"
   Get-Content $HOME\.ssh\talevium_dev.pub
   ```
2. **Auf dem VPS** die ausgegebene Zeile ablegen:
   ```bash
   mkdir -p ~/docker/talevium-entwicklung
   nano ~/docker/talevium-entwicklung/authorized_keys
   ```
3. **In VS Code** auf deinem Rechner in `%USERPROFILE%\.ssh\config` eintragen:
   ```
   Host talevium-dev
     HostName <Tailscale-Name oder 100.x-Adresse des VPS>
     Port 2222
     User dev
     IdentityFile ~/.ssh/talevium_dev
   ```

Dann `./build.sh` und `./start.sh`. In VS Code: **Remote-SSH: Connect to Host… → talevium-dev**, Ordner
`/home/dev/projects/talevium` öffnen. Im Terminal dort einmalig `git config --global user.name …`,
`git config --global user.email …` und `claude` (Anmeldung).

## Was wo liegt

| Auf dem VPS | Im Container |
|---|---|
| `~/projects` | `/home/dev/projects` – alle Repositorys |
| `~/github-auth` | `/home/dev/github-auth` – nur lesend; der Schlüssel wird beim Start für GitHub eingetragen (Dateiname: `id_ed25519`, sonst `GITHUB_SSH_KEY=… ./start.sh`) |
| `~/docker/talevium-entwicklung/home` | `/home/dev` – Claude-Anmeldung, Git-Einstellungen, VS-Code-Server |
| `~/docker/talevium-entwicklung/ssh-hostkeys` | SSH-Host-Schlüssel des Containers |
| `~/docker/talevium-entwicklung/authorized_keys` | dein öffentlicher Schlüssel, nur lesend |

## Hinweise

- **Port** ändern: `SSH_PORT=2223 ./start.sh`.
- Nach einem **Neustart des VPS** einmal `./start.sh` ausführen, falls der Container nicht von selbst läuft
  (er braucht die Tailscale-Adresse).
- **Docker ohne sudo:** Dein Benutzer muss in der Gruppe `docker` sein, sonst die Skripte mit `sudo` aufrufen.
- **Sicherheit:** SSH nur mit Schlüssel, nur Benutzer `dev`; kein Zugriff auf Docker des VPS aus dem Container.
  `dev` hat im Container `sudo` – das wirkt nur im Container.
- Bei einer Änderung am Container wird [VERSION](VERSION) erhöht (Vorgabe 9 des Entwicklungskonzepts).
