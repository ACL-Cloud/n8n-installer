# n8n-installer

Self-host [n8n](https://n8n.io) on a VPS in one command: n8n, PostgreSQL 18 and automatic HTTPS, with daily backups and a one-command update.

```bash
curl -fsSL https://raw.githubusercontent.com/ACL-Cloud/n8n-installer/main/install.sh | sudo bash
```

No domain? Press Enter at the domain question and the installer uses a free `n8n.<your-ip>.sslip.io` name with a real Let's Encrypt certificate. With your own domain, point an A record to the server first:

```bash
sudo bash install.sh --domain n8n.example.com --email you@example.com --timezone Europe/Paris
```

[English](README.md) · [Français](README.fr.md) · [Deutsch](README.de.md) · [Español](README.es.md) · [Italiano](README.it.md) · [Português](README.pt.md) · [Русский](README.ru.md)

## What it does

1. Checks the server (RAM, disk, architecture) and offers a 2 GB swap file when RAM is under 2 GB.
2. Waits for automatic updates that run on a fresh VPS, then installs Docker Engine from docker.com if needed.
3. Picks the latest stable n8n release and pins it, so a restart never upgrades you by surprise.
4. Writes `/opt/n8n/.env` (mode 600) with a random `N8N_ENCRYPTION_KEY` and database password, and `/opt/n8n/compose.yml`:
   - `postgres:18` with a health check (data in the `db-data` volume),
   - `n8nio/n8n:<version>` with `WEBHOOK_URL`, `N8N_PROXY_HOPS`, secure cookies, timezone and execution pruning (14 days) set correctly,
   - n8n listens on `127.0.0.1:5678` only.
5. Starts a shared Caddy reverse proxy in `/opt/edge-proxy` that gets and renews the certificate, and opens ports 80/443 in UFW or firewalld when they are active.
6. Waits for `/healthz`, checks the HTTPS URL, installs `n8n-ctl` and a nightly backup timer.

Running the installer again keeps your encryption key, password and settings, and updates the configuration.

## Daily use

```bash
sudo n8n-ctl status          # containers, health, last backup, disk and RAM
sudo n8n-ctl update          # backup, then latest stable n8n (or --version 3.5.4)
sudo n8n-ctl backup          # backup now
sudo n8n-ctl restore /var/backups/n8n/n8n-20261208-031500.tar.gz
sudo n8n-ctl logs
sudo n8n-ctl uninstall       # keeps the data volumes; --purge deletes them
```

## Backups

Every night at about 03:15 (systemd timer `n8n-backup.timer`), kept 14 days (`--keep N`), in `/var/backups/n8n/`. Each archive holds:

- `n8n.dump`: the PostgreSQL database (`pg_dump`, custom format),
- `export/workflows` and `export/credentials`: every workflow and credential as JSON (credentials stay encrypted with your key), importable into any n8n,
- `n8n-home.tar`: the n8n data folder,
- `.env` and `compose.yml`: without the `.env`, encrypted credentials cannot be read. Copy the backups off the server.

`n8n-ctl update` and `n8n-ctl restore` make a backup first.

## Options

| Option | Default | |
|---|---|---|
| `--domain NAME` | `n8n.<ip>.sslip.io` | Domain pointing to the server |
| `--email ADDRESS` | none | Let's Encrypt expiry notices |
| `--timezone ZONE` | server timezone | Used by the Schedule trigger |
| `--version X.Y.Z` | latest stable | n8n version to install |
| `--sqlite` | PostgreSQL | SQLite, for quick tests only |
| `--no-proxy` | Caddy | Keep your own Nginx/Traefik; n8n stays on `127.0.0.1:5678` |
| `--swap SIZE` | asked under 2 GB RAM | Swap file size, e.g. `2G` |
| `--keep N` | 14 | Backups kept |
| `-y`, `--yes` | | No questions |
| `--lang en\|fr\|de\|es\|it\|pt\|ru` | from `$LANG` | Message language |

## Requirements

- Debian 11/12/13, Ubuntu 20.04 to 26.04, Rocky Linux or AlmaLinux 8 to 10, x86_64 or arm64
- 1 GB of RAM minimum (2 GB recommended for PostgreSQL and a few workflows), 5 GB of free disk
- Ports 80 and 443 reachable from the internet for the certificate
- Root access

## Files

| Path | |
|---|---|
| `/opt/n8n/.env` | Settings and secrets; add any [n8n environment variable](https://docs.n8n.io/hosting/configuration/environment-variables/) here, it is kept on re-runs |
| `/opt/n8n/compose.yml` | The stack; your edits are copied to `compose.yml.bak` before a re-run rewrites it |
| `/opt/n8n/files` | Mounted as `/files` in n8n, for the Read/Write Files node |
| `/opt/edge-proxy` | Shared Caddy (`sites/*.caddy`, one file per app) |
| `/var/backups/n8n` | Backups |
| `/var/log/n8n-installer.log` | Install log |

## FAQ

**Can I run other apps on the same server?** Yes. The Caddy proxy is shared: [ai-vps-installer](https://github.com/ACL-Cloud/ai-vps-installer) adds a private AI chat next to n8n with the same proxy, and you can drop your own `sites/<app>.caddy` file.

**Webhooks show `localhost` URLs.** Re-run the installer with `--domain`: it rewrites `WEBHOOK_URL` and `N8N_EDITOR_BASE_URL`.

**How do I use the n8n Assistant / sandbox?** n8n 3 bundles an optional code sandbox for its assistant. It runs a privileged container, so it is not installed here. Follow [n8n's guide](https://docs.n8n.io/hosting/) if you want it; everything else works without it.

**Queue mode with workers?** Not covered: a single n8n instance handles a lot more than most people need. Open an issue if you want it.

**How do I add local AI models to workflows?** Install [ai-vps-installer](https://github.com/ACL-Cloud/ai-vps-installer) on the same server, then run this installer again: it attaches n8n to the AI network, and the Ollama credential in n8n works with the base URL `http://ollama:11434`. Nothing is exposed to the internet.

## Tests

```bash
bash -n install.sh && shellcheck install.sh
```

Each release is installed on a fresh Debian 13 VM: install, `n8n-ctl status`, backup, restore, update and uninstall.

## Contributing

Issues and pull requests are welcome. Keep it a single file, keep `shellcheck` clean, add messages in all 7 languages with `T "english" "français" "deutsch" "español" "italiano" "português" "русский"` (English is the fallback when a translation is missing), and test on a fresh VM. Ideas are discussed in [Discussions](https://github.com/ACL-Cloud/n8n-installer/discussions).

## Hosting

Need a server for n8n? This installer is tested on [ACLClouds n8n VPS](https://aclclouds.com/en/vps/n8n?utm_source=github&utm_campaign=n8n-installer), where the smallest plan (2 vCPU, 8 GB RAM) runs n8n, PostgreSQL and a small local AI model side by side.

## License

MIT, (c) ACLClouds. n8n itself is under the [Sustainable Use License](https://github.com/n8n-io/n8n/blob/master/LICENSE.md).
