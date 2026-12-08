# n8n-installer

[n8n](https://n8n.io) mit einem Befehl selbst auf einem VPS hosten: n8n, PostgreSQL 18 und automatisches HTTPS, mit täglichen Backups und Updates per Einzeiler.

```bash
curl -fsSL https://raw.githubusercontent.com/ACL-Cloud/n8n-installer/main/install.sh | sudo bash
```

Keine Domain? Bei der Frage nach der Domain einfach Enter drücken: Der Installer nimmt dann einen kostenlosen Namen `n8n.<your-ip>.sslip.io` mit einem echten Let's-Encrypt-Zertifikat. Bei einer eigenen Domain zuerst einen A-Record auf den Server setzen:

```bash
sudo bash install.sh --domain n8n.example.com --email you@example.com --timezone Europe/Paris
```

[English](README.md) · [Français](README.fr.md) · [Deutsch](README.de.md) · [Español](README.es.md) · [Italiano](README.it.md) · [Português](README.pt.md) · [Русский](README.ru.md)

## Was er macht

1. Prüft den Server (RAM, Festplatte, Architektur) und bietet bei weniger als 2 GB RAM eine 2-GB-Swap-Datei an.
2. Wartet die automatischen Updates ab, die auf einem frischen VPS laufen, und installiert bei Bedarf Docker Engine von docker.com.
3. Wählt die neueste stabile n8n-Version und pinnt sie, damit ein Neustart nie unerwartet ein Upgrade einspielt.
4. Schreibt `/opt/n8n/.env` (Modus 600) mit einem zufälligen `N8N_ENCRYPTION_KEY` und Datenbankpasswort sowie `/opt/n8n/compose.yml`:
   - `postgres:18` mit Healthcheck (Daten im Volume `db-data`),
   - `n8nio/n8n:<version>` mit korrekt gesetzten Werten für `WEBHOOK_URL`, `N8N_PROXY_HOPS`, sichere Cookies, Zeitzone und Bereinigung der Ausführungen (14 Tage),
   - n8n lauscht nur auf `127.0.0.1:5678`.
5. Startet in `/opt/edge-proxy` einen gemeinsamen Caddy-Reverse-Proxy, der das Zertifikat holt und erneuert, und öffnet die Ports 80/443 in UFW oder firewalld, wenn diese aktiv sind.
6. Wartet auf `/healthz`, prüft die HTTPS-URL, installiert `n8n-ctl` und einen nächtlichen Backup-Timer.

Ein erneuter Lauf des Installers behält Verschlüsselungsschlüssel, Passwort und Einstellungen und aktualisiert die Konfiguration.

## Im Alltag

```bash
sudo n8n-ctl status          # containers, health, last backup, disk and RAM
sudo n8n-ctl update          # backup, then latest stable n8n (or --version 3.5.4)
sudo n8n-ctl backup          # backup now
sudo n8n-ctl restore /var/backups/n8n/n8n-20261208-031500.tar.gz
sudo n8n-ctl logs
sudo n8n-ctl uninstall       # keeps the data volumes; --purge deletes them
```

## Backups

Jede Nacht gegen 03:15 Uhr (systemd-Timer `n8n-backup.timer`), 14 Tage aufbewahrt (`--keep N`), in `/var/backups/n8n/`. Jedes Archiv enthält:

- `n8n.dump`: die PostgreSQL-Datenbank (`pg_dump`, Custom-Format),
- `export/workflows` und `export/credentials`: alle Workflows und Zugangsdaten als JSON (die Zugangsdaten bleiben mit Ihrem Schlüssel verschlüsselt), in jedes n8n importierbar,
- `n8n-home.tar`: den n8n-Datenordner,
- `.env` und `compose.yml`: Ohne die `.env` lassen sich die verschlüsselten Zugangsdaten nicht lesen. Kopieren Sie die Backups auf einen anderen Rechner.

`n8n-ctl update` und `n8n-ctl restore` legen vorher ein Backup an.

## Optionen

| Option | Standard | |
|---|---|---|
| `--domain NAME` | `n8n.<ip>.sslip.io` | Domain, die auf den Server zeigt |
| `--email ADDRESS` | keine | Ablaufwarnungen von Let's Encrypt |
| `--timezone ZONE` | Zeitzone des Servers | Wird vom Schedule-Trigger verwendet |
| `--version X.Y.Z` | neueste stabile | Zu installierende n8n-Version |
| `--sqlite` | PostgreSQL | SQLite, nur für schnelle Tests |
| `--no-proxy` | Caddy | Eigenes Nginx/Traefik behalten; n8n bleibt auf `127.0.0.1:5678` |
| `--swap SIZE` | Abfrage unter 2 GB RAM | Größe der Swap-Datei, z. B. `2G` |
| `--keep N` | 14 | Aufbewahrte Backups |
| `-y`, `--yes` | | Keine Rückfragen |
| `--lang en\|fr\|de\|es\|it\|pt\|ru` | aus `$LANG` | Sprache der Meldungen |

## Voraussetzungen

- Debian 11/12/13, Ubuntu 20.04 bis 26.04, Rocky Linux oder AlmaLinux 8 bis 10, x86_64 oder arm64
- Mindestens 1 GB RAM (2 GB empfohlen für PostgreSQL und ein paar Workflows), 5 GB freier Speicherplatz
- Ports 80 und 443 aus dem Internet erreichbar, für das Zertifikat
- Root-Zugriff

## Dateien

| Pfad | |
|---|---|
| `/opt/n8n/.env` | Einstellungen und Secrets; hier kann jede [n8n-Umgebungsvariable](https://docs.n8n.io/hosting/configuration/environment-variables/) ergänzt werden, sie bleibt bei erneuten Läufen erhalten |
| `/opt/n8n/compose.yml` | Der Stack; eigene Änderungen werden nach `compose.yml.bak` kopiert, bevor ein erneuter Lauf die Datei neu schreibt |
| `/opt/n8n/files` | In n8n als `/files` eingebunden, für den Node Read/Write Files |
| `/opt/edge-proxy` | Gemeinsamer Caddy (`sites/*.caddy`, eine Datei pro App) |
| `/var/backups/n8n` | Backups |
| `/var/log/n8n-installer.log` | Installationslog |

## FAQ

**Kann ich andere Apps auf demselben Server betreiben?** Ja. Der Caddy-Proxy wird geteilt: [ai-vps-installer](https://github.com/ACL-Cloud/ai-vps-installer) stellt mit demselben Proxy einen privaten KI-Chat neben n8n, und Sie können eine eigene Datei `sites/<app>.caddy` ablegen.

**Webhooks zeigen `localhost`-URLs.** Den Installer erneut mit `--domain` ausführen: Er schreibt `WEBHOOK_URL` und `N8N_EDITOR_BASE_URL` neu.

**Wie nutze ich den n8n Assistant / die Sandbox?** n8n 3 bringt eine optionale Code-Sandbox für seinen Assistenten mit. Sie läuft als privilegierter Container und wird daher hier nicht installiert. Wer sie möchte, folgt der [Anleitung von n8n](https://docs.n8n.io/hosting/); alles andere funktioniert ohne sie.

**Queue-Modus mit Workern?** Nicht abgedeckt: Eine einzelne n8n-Instanz schafft deutlich mehr, als die meisten brauchen. Eröffnen Sie ein Issue, wenn Sie ihn benötigen.

**Wie binde ich lokale KI-Modelle in Workflows ein?** [ai-vps-installer](https://github.com/ACL-Cloud/ai-vps-installer) auf demselben Server installieren und dann diesen Installer erneut ausführen: Er hängt n8n an das KI-Netzwerk an, und die Ollama-Zugangsdaten in n8n funktionieren mit der Basis-URL `http://ollama:11434`. Nichts davon ist aus dem Internet erreichbar.

## Tests

```bash
bash -n install.sh && shellcheck install.sh
```

Jedes Release wird auf einer frischen Debian-13-VM installiert: Installation, `n8n-ctl status`, Backup, Wiederherstellung, Update und Deinstallation.

## Mitwirken

Issues und Pull Requests sind willkommen. Es bleibt bei einer einzigen Datei, `shellcheck` muss sauber durchlaufen, Meldungen gibt es in allen 7 Sprachen mit `T "english" "français" "deutsch" "español" "italiano" "português" "русский"` (fehlt eine Übersetzung, wird Englisch verwendet), und getestet wird auf einer frischen VM. Ideen werden in den [Discussions](https://github.com/ACL-Cloud/n8n-installer/discussions) besprochen.

## Hosting

Sie brauchen einen Server für n8n? Dieser Installer wird auf den [n8n-VPS von ACLClouds](https://aclclouds.com/de/vps/n8n?utm_source=github&utm_campaign=n8n-installer) getestet; schon der kleinste Tarif (2 vCPU, 8 GB RAM) betreibt n8n, PostgreSQL und ein kleines lokales KI-Modell nebeneinander.

## Lizenz

MIT, (c) ACLClouds. n8n selbst steht unter der [Sustainable Use License](https://github.com/n8n-io/n8n/blob/master/LICENSE.md).
