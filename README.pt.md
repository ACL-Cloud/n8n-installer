# n8n-installer

Aloje o [n8n](https://n8n.io) num VPS com um único comando: n8n, PostgreSQL 18 e HTTPS automático, com cópias de segurança diárias e atualização num só comando.

```bash
curl -fsSL https://raw.githubusercontent.com/ACL-Cloud/n8n-installer/main/install.sh | sudo bash
```

Não tem domínio? Carregue em Enter na pergunta sobre o domínio e o instalador usa um nome gratuito `n8n.<your-ip>.sslip.io` com um certificado Let's Encrypt verdadeiro. Com um domínio próprio, aponte primeiro um registo A para o servidor:

```bash
sudo bash install.sh --domain n8n.example.com --email you@example.com --timezone Europe/Paris
```

[English](README.md) · [Français](README.fr.md) · [Deutsch](README.de.md) · [Español](README.es.md) · [Italiano](README.it.md) · [Português](README.pt.md) · [Русский](README.ru.md)

## O que faz

1. Verifica o servidor (RAM, disco, arquitetura) e propõe um ficheiro de swap de 2 GB quando a RAM é inferior a 2 GB.
2. Espera que terminem as atualizações automáticas de um VPS acabado de criar e instala o Docker Engine a partir de docker.com, se necessário.
3. Escolhe a versão estável mais recente do n8n e fixa-a, para que um reinício nunca o atualize de surpresa.
4. Escreve `/opt/n8n/.env` (modo 600) com uma `N8N_ENCRYPTION_KEY` e uma palavra-passe da base de dados aleatórias, e `/opt/n8n/compose.yml`:
   - `postgres:18` com verificação de saúde (dados no volume `db-data`),
   - `n8nio/n8n:<version>` com `WEBHOOK_URL`, `N8N_PROXY_HOPS`, cookies seguros, fuso horário e limpeza das execuções (14 dias) bem configurados,
   - o n8n escuta apenas em `127.0.0.1:5678`.
5. Arranca em `/opt/edge-proxy` um reverse proxy Caddy partilhado que obtém e renova o certificado, e abre as portas 80/443 no UFW ou no firewalld quando estão ativos.
6. Espera por `/healthz`, verifica o URL HTTPS e instala o `n8n-ctl` e um temporizador de cópia de segurança noturna.

Voltar a executar o instalador mantém a chave de cifragem, a palavra-passe e as definições, e atualiza a configuração.

## Utilização diária

```bash
sudo n8n-ctl status          # containers, health, last backup, disk and RAM
sudo n8n-ctl update          # backup, then latest stable n8n (or --version 3.5.4)
sudo n8n-ctl backup          # backup now
sudo n8n-ctl restore /var/backups/n8n/n8n-20261208-031500.tar.gz
sudo n8n-ctl logs
sudo n8n-ctl uninstall       # keeps the data volumes; --purge deletes them
```

## Cópias de segurança

Todas as noites por volta das 03:15 (temporizador systemd `n8n-backup.timer`), guardadas durante 14 dias (`--keep N`), em `/var/backups/n8n/`. Cada arquivo contém:

- `n8n.dump`: a base de dados PostgreSQL (`pg_dump`, formato custom),
- `export/workflows` e `export/credentials`: todos os workflows e credenciais em JSON (as credenciais continuam cifradas com a sua chave), importáveis em qualquer n8n,
- `n8n-home.tar`: a pasta de dados do n8n,
- `.env` e `compose.yml`: sem o `.env`, as credenciais cifradas não podem ser lidas. Copie as cópias de segurança para fora do servidor.

`n8n-ctl update` e `n8n-ctl restore` fazem primeiro uma cópia de segurança.

## Opções

| Opção | Predefinição | |
|---|---|---|
| `--domain NAME` | `n8n.<ip>.sslip.io` | Domínio que aponta para o servidor |
| `--email ADDRESS` | nenhum | Avisos de expiração do Let's Encrypt |
| `--timezone ZONE` | fuso horário do servidor | Usado pelo trigger Schedule |
| `--version X.Y.Z` | estável mais recente | Versão do n8n a instalar |
| `--sqlite` | PostgreSQL | SQLite, só para testes rápidos |
| `--no-proxy` | Caddy | Manter o seu próprio Nginx/Traefik; o n8n fica em `127.0.0.1:5678` |
| `--swap SIZE` | perguntado abaixo de 2 GB de RAM | Tamanho do ficheiro de swap, p. ex. `2G` |
| `--keep N` | 14 | Cópias de segurança guardadas |
| `-y`, `--yes` | | Sem perguntas |
| `--lang en\|fr\|de\|es\|it\|pt\|ru` | a partir de `$LANG` | Idioma das mensagens |

## Requisitos

- Debian 11/12/13, Ubuntu 20.04 a 26.04, Rocky Linux ou AlmaLinux 8 a 10, x86_64 ou arm64
- 1 GB de RAM no mínimo (2 GB recomendados para o PostgreSQL e alguns workflows), 5 GB de disco livre
- Portas 80 e 443 acessíveis a partir da internet para o certificado
- Acesso root

## Ficheiros

| Caminho | |
|---|---|
| `/opt/n8n/.env` | Definições e segredos; adicione aqui qualquer [variável de ambiente do n8n](https://docs.n8n.io/hosting/configuration/environment-variables/), é mantida ao voltar a executar |
| `/opt/n8n/compose.yml` | A stack; as suas alterações são copiadas para `compose.yml.bak` antes de uma nova execução o reescrever |
| `/opt/n8n/files` | Montado como `/files` no n8n, para o nó Read/Write Files |
| `/opt/edge-proxy` | Caddy partilhado (`sites/*.caddy`, um ficheiro por aplicação) |
| `/var/backups/n8n` | Cópias de segurança |
| `/var/log/n8n-installer.log` | Registo da instalação |

## Perguntas frequentes

**Posso ter outras aplicações no mesmo servidor?** Sim. O proxy Caddy é partilhado: o [ai-vps-installer](https://github.com/ACL-Cloud/ai-vps-installer) junta um chat de IA privado ao lado do n8n com o mesmo proxy, e pode acrescentar o seu próprio ficheiro `sites/<app>.caddy`.

**Os webhooks mostram URLs com `localhost`.** Volte a executar o instalador com `--domain`: reescreve `WEBHOOK_URL` e `N8N_EDITOR_BASE_URL`.

**Como uso o n8n Assistant / a sandbox?** O n8n 3 inclui uma sandbox de código opcional para o seu assistente. Corre num contentor privilegiado, por isso não é instalada aqui. Se a quiser, siga o [guia do n8n](https://docs.n8n.io/hosting/); tudo o resto funciona sem ela.

**Modo queue com workers?** Não está incluído: uma única instância do n8n aguenta muito mais do que a maioria precisa. Abra uma issue se precisar.

**Como adiciono modelos de IA locais aos workflows?** Instale o [ai-vps-installer](https://github.com/ACL-Cloud/ai-vps-installer) no mesmo servidor e volte a executar este instalador: liga o n8n à rede de IA, e a credencial Ollama no n8n funciona com o URL base `http://ollama:11434`. Nada fica exposto à internet.

## Testes

```bash
bash -n install.sh && shellcheck install.sh
```

Cada versão é instalada numa VM Debian 13 nova: instalação, `n8n-ctl status`, cópia de segurança, restauro, atualização e desinstalação.

## Contribuir

Issues e pull requests são bem-vindos. Mantenha tudo num só ficheiro, o `shellcheck` sem avisos, as mensagens nos 7 idiomas com `T "english" "français" "deutsch" "español" "italiano" "português" "русский"` (se faltar uma tradução, é usado o inglês), e teste numa VM nova. As ideias são discutidas nas [Discussions](https://github.com/ACL-Cloud/n8n-installer/discussions).

## Alojamento

Precisa de um servidor para o n8n? Este instalador é testado nos [VPS n8n da ACLClouds](https://aclclouds.com/pt/vps/n8n?utm_source=github&utm_campaign=n8n-installer), onde o plano mais pequeno (2 vCPU, 8 GB de RAM) corre o n8n, o PostgreSQL e um pequeno modelo de IA local lado a lado.

## Licença

MIT, (c) ACLClouds. O n8n é distribuído sob a [Sustainable Use License](https://github.com/n8n-io/n8n/blob/master/LICENSE.md).
