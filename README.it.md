# n8n-installer

Ospita [n8n](https://n8n.io) su un VPS con un solo comando: n8n, PostgreSQL 18 e HTTPS automatico, con backup giornalieri e aggiornamento in un comando.

```bash
curl -fsSL https://raw.githubusercontent.com/ACL-Cloud/n8n-installer/main/install.sh | sudo bash
```

Niente dominio? Premi Invio alla domanda sul dominio e l'installer usa un nome gratuito `n8n.<your-ip>.sslip.io` con un vero certificato Let's Encrypt. Con un dominio tuo, crea prima un record A che punti al server:

```bash
sudo bash install.sh --domain n8n.example.com --email you@example.com --timezone Europe/Paris
```

[English](README.md) · [Français](README.fr.md) · [Deutsch](README.de.md) · [Español](README.es.md) · [Italiano](README.it.md) · [Português](README.pt.md) · [Русский](README.ru.md)

## Cosa fa

1. Controlla il server (RAM, disco, architettura) e propone un file di swap da 2 GB se la RAM è sotto i 2 GB.
2. Attende la fine degli aggiornamenti automatici di un VPS appena creato, poi installa Docker Engine da docker.com se serve.
3. Sceglie l'ultima release stabile di n8n e la fissa, così un riavvio non ti aggiorna mai a sorpresa.
4. Scrive `/opt/n8n/.env` (modalità 600) con una `N8N_ENCRYPTION_KEY` e una password del database casuali, e `/opt/n8n/compose.yml`:
   - `postgres:18` con health check (dati nel volume `db-data`),
   - `n8nio/n8n:<version>` con `WEBHOOK_URL`, `N8N_PROXY_HOPS`, cookie sicuri, fuso orario e pulizia delle esecuzioni (14 giorni) impostati correttamente,
   - n8n ascolta solo su `127.0.0.1:5678`.
5. Avvia in `/opt/edge-proxy` un reverse proxy Caddy condiviso che ottiene e rinnova il certificato, e apre le porte 80/443 in UFW o firewalld se sono attivi.
6. Attende `/healthz`, verifica l'URL HTTPS, installa `n8n-ctl` e un timer per il backup notturno.

Rilanciando l'installer, chiave di cifratura, password e impostazioni vengono mantenute e la configurazione viene aggiornata.

## Uso quotidiano

```bash
sudo n8n-ctl status          # containers, health, last backup, disk and RAM
sudo n8n-ctl update          # backup, then latest stable n8n (or --version 3.5.4)
sudo n8n-ctl backup          # backup now
sudo n8n-ctl restore /var/backups/n8n/n8n-20261208-031500.tar.gz
sudo n8n-ctl logs
sudo n8n-ctl uninstall       # keeps the data volumes; --purge deletes them
```

## Backup

Ogni notte verso le 03:15 (timer systemd `n8n-backup.timer`), conservati 14 giorni (`--keep N`), in `/var/backups/n8n/`. Ogni archivio contiene:

- `n8n.dump`: il database PostgreSQL (`pg_dump`, formato custom),
- `export/workflows` e `export/credentials`: tutti i workflow e le credenziali in JSON (le credenziali restano cifrate con la tua chiave), importabili in qualsiasi n8n,
- `n8n-home.tar`: la cartella dati di n8n,
- `.env` e `compose.yml`: senza il `.env` le credenziali cifrate non si possono leggere. Copia i backup fuori dal server.

`n8n-ctl update` e `n8n-ctl restore` fanno prima un backup.

## Opzioni

| Opzione | Predefinito | |
|---|---|---|
| `--domain NAME` | `n8n.<ip>.sslip.io` | Dominio che punta al server |
| `--email ADDRESS` | nessuno | Avvisi di scadenza di Let's Encrypt |
| `--timezone ZONE` | fuso orario del server | Usato dal trigger Schedule |
| `--version X.Y.Z` | ultima stabile | Versione di n8n da installare |
| `--sqlite` | PostgreSQL | SQLite, solo per test veloci |
| `--no-proxy` | Caddy | Tieni il tuo Nginx/Traefik; n8n resta su `127.0.0.1:5678` |
| `--swap SIZE` | chiesto sotto i 2 GB di RAM | Dimensione del file di swap, es. `2G` |
| `--keep N` | 14 | Backup conservati |
| `-y`, `--yes` | | Nessuna domanda |
| `--lang en\|fr\|de\|es\|it\|pt\|ru` | da `$LANG` | Lingua dei messaggi |

## Requisiti

- Debian 11/12/13, Ubuntu da 20.04 a 26.04, Rocky Linux o AlmaLinux da 8 a 10, x86_64 o arm64
- Almeno 1 GB di RAM (2 GB consigliati per PostgreSQL e qualche workflow), 5 GB di disco libero
- Porte 80 e 443 raggiungibili da internet per il certificato
- Accesso root

## File

| Percorso | |
|---|---|
| `/opt/n8n/.env` | Impostazioni e segreti; aggiungi qui qualsiasi [variabile d'ambiente di n8n](https://docs.n8n.io/hosting/configuration/environment-variables/), viene mantenuta quando rilanci l'installer |
| `/opt/n8n/compose.yml` | Lo stack; le tue modifiche vengono copiate in `compose.yml.bak` prima che un nuovo lancio lo riscriva |
| `/opt/n8n/files` | Montato come `/files` in n8n, per il nodo Read/Write Files |
| `/opt/edge-proxy` | Caddy condiviso (`sites/*.caddy`, un file per app) |
| `/var/backups/n8n` | Backup |
| `/var/log/n8n-installer.log` | Log di installazione |

## FAQ

**Posso far girare altre app sullo stesso server?** Sì. Il proxy Caddy è condiviso: [ai-vps-installer](https://github.com/ACL-Cloud/ai-vps-installer) aggiunge una chat IA privata accanto a n8n con lo stesso proxy, e puoi aggiungere un tuo file `sites/<app>.caddy`.

**I webhook mostrano URL con `localhost`.** Rilancia l'installer con `--domain`: riscrive `WEBHOOK_URL` e `N8N_EDITOR_BASE_URL`.

**Come uso l'n8n Assistant / la sandbox?** n8n 3 include una sandbox di codice opzionale per il suo assistente. Gira in un container privilegiato, quindi qui non viene installata. Se ti serve, segui la [guida di n8n](https://docs.n8n.io/hosting/); tutto il resto funziona senza.

**Modalità queue con worker?** Non è prevista: una singola istanza di n8n regge molto più di quanto serva alla maggior parte delle persone. Apri una issue se ti serve.

**Come aggiungo modelli IA locali ai workflow?** Installa [ai-vps-installer](https://github.com/ACL-Cloud/ai-vps-installer) sullo stesso server, poi rilancia questo installer: collega n8n alla rete IA, e la credenziale Ollama in n8n funziona con l'URL base `http://ollama:11434`. Niente viene esposto su internet.

## Test

```bash
bash -n install.sh && shellcheck install.sh
```

Ogni release viene installata su una VM Debian 13 nuova: installazione, `n8n-ctl status`, backup, ripristino, aggiornamento e disinstallazione.

## Contribuire

Issue e pull request sono benvenute. Resta un solo file, `shellcheck` deve passare senza avvisi, aggiungi i messaggi in tutte e 7 le lingue con `T "english" "français" "deutsch" "español" "italiano" "português" "русский"` (se manca una traduzione si usa l'inglese) e testa su una VM nuova. Le idee si discutono nelle [Discussions](https://github.com/ACL-Cloud/n8n-installer/discussions).

## Hosting

Ti serve un server per n8n? Questo installer è testato sui [VPS n8n di ACLClouds](https://aclclouds.com/it/vps/n8n?utm_source=github&utm_campaign=n8n-installer), dove il piano più piccolo (2 vCPU, 8 GB di RAM) fa girare insieme n8n, PostgreSQL e un piccolo modello IA locale.

## Licenza

MIT, (c) ACLClouds. n8n è distribuito con la [Sustainable Use License](https://github.com/n8n-io/n8n/blob/master/LICENSE.md).
