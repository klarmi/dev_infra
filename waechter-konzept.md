# Wächter – Anwendungs-Container aus der Entwicklung heraus starten

Stand: Version 0.12.0, 2026-12-05. Die Entscheidungen des Nutzers stehen im Wortlaut in [CLAUDE.md](CLAUDE.md).

## Aufgabe

Im Entwicklungs-Container entsteht eine Anwendung, z. B. eine REST-API, die selbst in Containern laufen soll.
Diese Container sollen sich aus der Entwicklung heraus bauen und starten lassen, auch durch Claude Code. Dabei darf
der Entwicklungs-Container **keinen Zugriff auf die Container-Steuerung des Hosts** bekommen. Wer die bedienen
darf, hat praktisch Vollzugriff auf den VPS (talevium, Entwicklungskonzept Vorgabe 7).

## Entscheidungen

| Frage | Entscheidung |
|---|---|
| Weg | **Wächter auf dem Host**. Entspricht talevium Vorgabe 9 (Neustart über Versionsdateien) und dem GitOps-Prinzip: Der Soll-Zustand steht im Repository, ein Dienst auf dem Host setzt ihn um. |
| Form | **eigener Container** `dev_infra-waechter`, startet `start.sh`. Auf dem Host ist nichts zu installieren. |
| Sprache | Python, wie die Portbrücke |
| Ablage im Projekt | `anwendung/compose.yaml`, je Dienst `anwendung/<dienst>.version`. Claude darf beides ändern, der Wächter prüft. |
| Daten und Zugangsdaten | `~/docker/<projekt>/anwendung/` auf dem Host. Befüllt der Nutzer, die Anwendung darf es **nur lesend** einbinden. |

Verworfen (Vergleich in der Sitzung vom 2026-12-04):
- **Docker-Socket in den Entwicklungs-Container** (Docker-outside-of-Docker): Das ergibt Vollzugriff auf den Host.
- **Docker-in-Docker mit `--privileged`**: ebenfalls Vollzugriff auf den Host.
- **Sysbox:** wäre sicher, verlangt aber eine eigene Laufzeit auf dem Host, und die Anwendung liefe nicht als
  normale Container auf dem Host.

## Aufbau

```
Entwicklungs-Container (kein Docker)          Host
  ~/projects/<projekt>/anwendung/        ───►  dev_infra-waechter  (Docker-Socket, Netz nur nach außen,
    compose.yaml, <dienst>.version              sieht nur ~/projects unter demselben Pfad)
    .waechter/status.json, <dienst>.log  ◄───      │ prüft, baut, startet
                                                   ▼
                                               Compose-Projekt <projekt>-app (eigenes Netz)
                                                   Ports auf 127.0.0.1:8000–9000
                                                   │
  host.docker.internal:<port>  ◄── Portbrücke ─────┤
  dein Rechner im VPN          ◄── Portbrücke ─────┘
```

## Ablauf

1. Alle 5 Sekunden sieht sich der Wächter `~/projects/*/anwendung/*.version` an. Hat sich eine Datei geändert,
   gemessen an Inhalt und Zeitstempel im Vergleich zum letzten Lauf, ist der gleichnamige Dienst dran.
2. `docker compose config --format json` liefert die vollständig aufgelöste Konfiguration: Pfade absolut, Variablen
   eingesetzt. Die wird **geprüft** (Regeln unten).
3. **Gebaut** werden der Dienst und alle Dienste, von denen er abhängt, und zwar genau aus der geprüften Fassung.
   Spätere Änderungen an `compose.yaml` wirken erst beim nächsten Mal.
4. **Noch einmal geprüft** wird direkt vor dem Start, denn Verweise im Projekt könnten sich während des Bauens
   geändert haben. Danach folgt `up -d --no-build <dienst>`.
5. 10 Sekunden nach dem Start sichert der Wächter Zustand und die letzten 100 Log-Zeilen.
6. Die Rückmeldung landet in `anwendung/.waechter/`:
   - `status.json`: `baut`, `läuft`, `abgelehnt` oder `fehler`
   - `<dienst>.log`
   - eine eigene `.gitignore`

   Die Dateien gehören dem Besitzer des Projekts. Nach einem Neustart des Wächters wird nichts doppelt gestartet.

## Regeln

Der Wächter prüft nach einer **Positivliste**: Compose-Einträge, die nicht ausdrücklich erlaubt sind, lehnt er ab.
Neue Compose-Funktionen müssen also erst geprüft und freigegeben werden.

| Regel | Warum |
|---|---|
| Kein `privileged`, `cap_add`, `devices`, `security_opt`, GPU über `deploy` | Jede davon öffnet den Weg auf den Host |
| `network_mode` und `ipc` nur `none`, `bridge`, `private`/`shareable` oder `service:<eigener Dienst>` | `host` oder `container:<entwicklungs-container>` hebelt die Trennung aus |
| Kein `pid`, `userns_mode`, `cgroup`, `volumes_from`, `runtime` (nicht in der Positivliste) | Zugriff auf Prozesse und Einbindungen anderer Container |
| Einbindungen nur aus dem Projekt (Verweise werden aufgelöst) oder nur lesend aus `~/docker/<projekt>/anwendung` | Sonst ließen sich `/`, der Docker-Socket, das Home des Entwicklungs-Containers mit Schlüsseln oder andere Projekte einbinden |
| Volumes und Netze: nicht `external`, kein `driver_opts`, Name beginnt mit `<projekt>-app_` | `driver_opts` mit `o=bind` ist eine Hintertür für Einbindungen. Mit fremden Namen könnte man Netze oder Volumes anderer Container übernehmen. |
| Ports nur `127.0.0.1:<8000–9000>:<intern>` | Nur über Portbrücke und VPN erreichbar, nicht öffentlich |
| Bauen: Kontext im Projekt, kein `secrets`, `ssh`, `privileged`, `network: host` | Über Build-Secrets ließen sich Dateien des Hosts ins Image kopieren |
| `env_file`, `label_file`, `secrets`/`configs` mit `file:` nur aus dem Projekt bzw. dem Daten-Ordner | Kein Lesen fremder Dateien |
| `container_name` beginnt mit `<projekt>-app-` | Keine Verwechslung mit Entwicklungs-Containern, Portbrücke oder Wächter |

**Netz des Wächters:** bis 0.13.0 `--network none`, seit 0.13.1 das Standardnetz von Docker, nur nach außen. Der
Wächter lauscht auf keinem Port, von außen ist er also nicht erreichbar. Grund: Beim Bauen mit BuildKit holt sich
der aufrufende Client selbst die Anmeldung bei der Registry (Docker Hub, ghcr.io), auch die anonyme. Ohne Netz
scheiterte deshalb jedes `FROM`, gesehen am 2026-12-05 bei talevium: `failed to fetch anonymous token … network is
unreachable`. Viel Schutz hat das fehlende Netz ohnehin nicht gebracht. Wer den Wächter übernimmt, hat über den
Docker-Socket schon den Host.

## Was die Regeln nicht abdecken

- **Was in der Anwendung läuft.** Images und Code können ins Internet und Rechenzeit verbrauchen. Grenzen für CPU,
  Arbeitsspeicher und Platte erzwingt der Wächter nicht.
- **Eine sehr kleine Zeitlücke:** Zwischen der zweiten Prüfung und dem Einbinden durch Docker vergehen
  Millisekunden.
- **Der Wächter selbst hat Vollzugriff.** Sein Code liegt in diesem Repository. Ein Entwicklungs-Container für das
  Projekt `dev_infra` könnte ihn ändern, aber wirksam wird eine Änderung erst mit `./build.sh`, und das führt der
  Nutzer aus. Änderungen am Wächter deshalb vor dem Bauen ansehen.

## Mögliche Erweiterungen

- Dienste über eine Datei stoppen, z. B. mit dem Inhalt `aus` in der Versionsdatei. Bis dahin stoppt der Nutzer auf
  dem Host: `docker compose -p <projekt>-app down`.
- Weitere erlaubte Einbindungen über eine Freigabeliste, z. B. das Geschichten-Repository von talevium für den
  Daten-Container.
- Ressourcengrenzen vorschreiben.
