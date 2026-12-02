# Entwicklungs-Container „talevium“

Ein Container auf dem VPS, in den sich VS Code per SSH verbindet. Darin: deine Projekte, Git und Claude Code.
Der SSH-Port ist nur über Tailscale erreichbar, nicht aus dem Internet.

**Stand:** Version siehe [VERSION](VERSION). Läuft seit 2026-12-02 (Anmeldung über Tailscale, Claude Code, GitHub-Zugang geprüft).

## Bedienung

Auf dem VPS in `~/projects/talevium/infra/entwicklung`:

| Skript | Was es tut |
|---|---|
| `./build.sh` | Baut den Container (einmalig und nach Änderungen am Dockerfile) |
| `./start.sh` | Startet den Container |
| `./stop.sh` | Stoppt den Container |

## Schlüssel – zwei verschiedene

| Wofür | Welcher | Was zu tun ist |
|---|---|---|
| **Git** im Container (GitHub) | `~/github-auth/id_ed25519` | nichts – wird automatisch verwendet |
| **Anmeldung** von VS Code am Container | `~/vc-auth/id_rsa.pub` (öffentlicher Teil deines VS-Code-Schlüssels) | nichts – wird automatisch verwendet |

## VS Code verbinden

`start.sh` zeigt am Ende Adresse und Port. Eintrag in `C:\Users\<dein Name>\.ssh\config` auf deinem Rechner:

```
Host talevium
  HostName <Adresse aus start.sh>
  Port 2222
  User dev
  IdentityFile ~/.ssh/id_rsa
```

**Wichtig:** In dieser Datei keine Windows-Variablen wie `%USERNAME%` oder `%USERPROFILE%` verwenden – SSH versteht
sie nicht und bricht mit „unknown key %U“ ab. Stattdessen `~/.ssh/…` schreiben.

Dann in VS Code: **Remote-SSH: Connect to Host… → talevium**, Ordner `/home/dev/projects/talevium` öffnen.
Im Terminal dort einmalig: `git config --global user.name …`, `git config --global user.email …`, `claude`.

## Was wo liegt

| Auf dem VPS | Im Container |
|---|---|
| `~/projects/talevium` | `/home/dev/projects/talevium` – **nur dieses Projekt**, keine anderen des VPS |
| `~/github-auth` | `/run/secrets/github` – nur lesend, nur für Git |
| `~/vc-auth/id_rsa.pub` | Schlüssel für die Anmeldung von VS Code – nur lesend |
| `~/docker/talevium/home` | `/home/dev` – Claude-Anmeldung, Git-Einstellungen; bleibt erhalten |
| `~/docker/talevium/ssh-hostkeys` | SSH-Schlüssel des Containers; bleibt erhalten |

## Hinweise

- **Bin ich im Container?** Im Terminal `hostname` eingeben: Im Container erscheint eine Kennung wie `2dd11a492749`,
  auf dem VPS `srv2090214`. Verzeichnisse wie `/etc` oder `/usr` gehören zum Container selbst, nicht zum VPS.
- Anderer Port: `SSH_PORT=2223 ./start.sh` (dann auch in der SSH-Config).
- Nach einem Neustart des VPS ggf. einmal `./start.sh`.
- Im Container hat `dev` `sudo` – das wirkt nur im Container, nicht auf dem VPS. Docker des VPS ist aus dem
  Container nicht erreichbar.
- Bei einer Änderung am Container wird [VERSION](VERSION) erhöht.
