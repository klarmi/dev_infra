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
                /workspace   ← /srv/talevium/workspace   (dieser Klon: Code und Doku)
                /geschichte  ← /srv/talevium/geschichte  (Daten der Geschichte, eigenes Repository)
  Nur auf dem Host, nicht im Container: /srv/talevium/secrets/ (Tailscale-Key, dein öffentlicher SSH-Schlüssel)
```

**Stand:** Version siehe [VERSION](VERSION). Noch ungetestet – der erste Build auf dem VPS ist der Test.

## Voraussetzungen

- VPS mit Docker und dem Compose-Plugin (`docker compose version` zeigt eine Version), `/dev/net/tun` vorhanden.
- Mindestens 4 GB RAM (Anforderung von Claude Code).
- Auf deinem Rechner: Tailscale angemeldet, VS Code mit der Erweiterung **Remote - SSH**.

## 1 Auf deinem Rechner: SSH-Schlüssel für den Container

PowerShell:

```powershell
ssh-keygen -t ed25519 -f $HOME\.ssh\talevium_dev -C "talevium-dev"
Get-Content $HOME\.ssh\talevium_dev.pub
```

Die ausgegebene Zeile (beginnt mit `ssh-ed25519`) brauchst du in Schritt 3.

## 2 Tailscale: Auth-Key erzeugen

Tailscale-Admin-Konsole → **Settings → Keys → Generate auth key**. Nicht wiederverwendbar, nicht „ephemeral“.
Der Key wird nur für die erste Anmeldung gebraucht.

## 3 Auf dem VPS: Verzeichnisse, Klon, Zugangsdaten (einmalig)

```bash
sudo mkdir -p /srv/talevium/workspace /srv/talevium/geschichte /srv/talevium/secrets
sudo chmod 700 /srv/talevium/secrets

# Repository klonen. Privates Repository: als Passwort ein GitHub-Token mit Lesezugriff
# (Fine-grained token, nur dieses Repository, kurze Laufzeit). Später übernimmt ein Deploy-Key (Schritt 6).
sudo git clone https://github.com/klarmi/talevium.git /srv/talevium/workspace

# Die Verzeichnisse gehören dem Benutzer „dev“ im Container (UID/GID 1000)
sudo chown -R 1000:1000 /srv/talevium/workspace /srv/talevium/geschichte

# Zugangsdaten – liegen nur auf dem Host
sudo cp /srv/talevium/workspace/infra/entwicklung/.env.example /srv/talevium/secrets/entwicklung.env
sudo nano /srv/talevium/secrets/entwicklung.env          # TS_AUTHKEY=… eintragen
sudo nano /srv/talevium/secrets/dev_authorized_keys      # Zeile aus Schritt 1 einfügen
sudo chmod 600 /srv/talevium/secrets/entwicklung.env
sudo chmod 644 /srv/talevium/secrets/dev_authorized_keys
```

## 4 Bauen und starten

```bash
cd /srv/talevium/workspace/infra/entwicklung
sudo docker compose --env-file /srv/talevium/secrets/entwicklung.env up -d --build
sudo docker compose --env-file /srv/talevium/secrets/entwicklung.env logs -f      # beenden mit Strg+C
```

Erwartet im Log: `Entwicklungs-Container bereit – SSH-Dienst startet.` In der Tailscale-Admin-Konsole erscheint
die Maschine **talevium-dev**. Danach kann `TS_AUTHKEY` in `entwicklung.env` wieder geleert werden – die Anmeldung
bleibt im Volume erhalten.

## 5 VS Code verbinden

In `%USERPROFILE%\.ssh\config` auf deinem Rechner:

```
Host talevium-dev
  HostName talevium-dev
  User dev
  IdentityFile ~/.ssh/talevium_dev
```

`HostName` ist der Name im Tailnet (MagicDNS). Ohne MagicDNS die 100.x.y.z-Adresse aus der Admin-Konsole eintragen.
Dann in VS Code: **Remote-SSH: Connect to Host… → talevium-dev**, Ordner **/workspace** öffnen.

## 6 Im Container einrichten (einmalig, im VS-Code-Terminal)

```bash
# Git-Identität
git config --global user.name  "Dein Name"
git config --global user.email "deine-adresse"

# Deploy-Key: Zugang nur zu diesem einen Repository
ssh-keygen -t ed25519 -f ~/.ssh/github_talevium -C "talevium-dev" -N ""
cat ~/.ssh/github_talevium.pub
```

Den ausgegebenen Schlüssel auf GitHub eintragen: Repository → **Settings → Deploy keys → Add deploy key**,
„Allow write access“ anhaken. Dann:

```bash
cat >> ~/.ssh/config <<'EOF'
Host github.com
  IdentityFile ~/.ssh/github_talevium
  IdentitiesOnly yes
EOF
git -C /workspace remote set-url origin git@github.com:klarmi/talevium.git
git -C /workspace fetch          # beim ersten Mal den GitHub-Host-Schlüssel bestätigen

claude                           # Claude Code: Anmeldung im Browser
```

Alles in `/home/dev` (Git-Einstellungen, Deploy-Key, Claude-Anmeldung) liegt in einem Volume und übersteht
Neustarts und Neubau.

## Betrieb

| Aufgabe | Befehl (in `/srv/talevium/workspace/infra/entwicklung`) |
|---|---|
| Neu bauen nach Änderung an Dockerfile & Co. | `sudo docker compose --env-file /srv/talevium/secrets/entwicklung.env up -d --build` |
| Anhalten | `sudo docker compose --env-file /srv/talevium/secrets/entwicklung.env down` |
| Logs | `sudo docker compose --env-file /srv/talevium/secrets/entwicklung.env logs -f` |

**Nie `down -v`:** Das löscht die Volumes – Home mit Claude-Anmeldung und Deploy-Key, SSH-Host-Schlüssel und die
Tailscale-Anmeldung.

Bei einer Änderung am Container wird [VERSION](VERSION) erhöht (Vorgabe 9 des Entwicklungskonzepts). Der Wächter,
der Container bei geänderter Versionsdatei automatisch neu startet, kommt mit den Containern der Instanz; den
Entwicklungs-Container baust du bis dahin mit dem Befehl oben neu.

## Sicherheit

- Kein Port wird auf dem VPS veröffentlicht; der Container ist nur im Tailnet erreichbar. Optional in den
  Tailscale-ACLs auf Port 22 und deine Geräte beschränken.
- SSH nur mit Schlüssel, nur Benutzer `dev`, kein root-Login.
- Kein Zugriff auf die Container-Steuerung des Hosts (kein Docker-Socket im Container).
- Zugangsdaten liegen in `/srv/talevium/secrets/` auf dem Host und sind im Container nicht sichtbar – außer dem
  öffentlichen SSH-Schlüssel, der nur lesend eingebunden ist.
- `dev` hat im Container `sudo` ohne Passwort. Das wirkt nur im Container, nicht auf dem VPS.
