# n8n-installer

Свой [n8n](https://n8n.io) на VPS одной командой: n8n, PostgreSQL 18 и автоматический HTTPS, с ежедневными резервными копиями и обновлением одной командой.

```bash
curl -fsSL https://raw.githubusercontent.com/ACL-Cloud/n8n-installer/main/install.sh | sudo bash
```

Нет домена? Нажмите Enter на вопросе о домене, и установщик возьмёт бесплатное имя `n8n.<your-ip>.sslip.io` с настоящим сертификатом Let's Encrypt. Для своего домена сначала направьте A-запись на сервер:

```bash
sudo bash install.sh --domain n8n.example.com --email you@example.com --timezone Europe/Paris
```

[English](README.md) · [Français](README.fr.md) · [Deutsch](README.de.md) · [Español](README.es.md) · [Italiano](README.it.md) · [Português](README.pt.md) · [Русский](README.ru.md)

## Что он делает

1. Проверяет сервер (RAM, диск, архитектуру) и предлагает swap-файл на 2 ГБ, если RAM меньше 2 ГБ.
2. Дожидается окончания автоматических обновлений на свежем VPS и при необходимости ставит Docker Engine с docker.com.
3. Выбирает последний стабильный релиз n8n и фиксирует его, чтобы перезапуск никогда не обновил вас неожиданно.
4. Создаёт `/opt/n8n/.env` (режим 600) со случайными `N8N_ENCRYPTION_KEY` и паролем базы данных, а также `/opt/n8n/compose.yml`:
   - `postgres:18` с проверкой состояния (данные в томе `db-data`),
   - `n8nio/n8n:<version>` с правильно заданными `WEBHOOK_URL`, `N8N_PROXY_HOPS`, защищёнными cookie, часовым поясом и очисткой выполнений (14 дней),
   - n8n слушает только `127.0.0.1:5678`.
5. Запускает в `/opt/edge-proxy` общий обратный прокси Caddy, который получает и продлевает сертификат, и открывает порты 80/443 в UFW или firewalld, если они включены.
6. Ждёт `/healthz`, проверяет HTTPS-адрес, ставит `n8n-ctl` и ночной таймер резервного копирования.

Повторный запуск установщика сохраняет ключ шифрования, пароль и настройки и обновляет конфигурацию.

## Повседневная работа

```bash
sudo n8n-ctl status          # containers, health, last backup, disk and RAM
sudo n8n-ctl update          # backup, then latest stable n8n (or --version 3.5.4)
sudo n8n-ctl backup          # backup now
sudo n8n-ctl restore /var/backups/n8n/n8n-20261208-031500.tar.gz
sudo n8n-ctl logs
sudo n8n-ctl uninstall       # keeps the data volumes; --purge deletes them
```

## Резервные копии

Каждую ночь около 03:15 (таймер systemd `n8n-backup.timer`), хранятся 14 дней (`--keep N`), в `/var/backups/n8n/`. Каждый архив содержит:

- `n8n.dump`: базу данных PostgreSQL (`pg_dump`, формат custom),
- `export/workflows` и `export/credentials`: все workflow и учётные данные в JSON (учётные данные остаются зашифрованы вашим ключом), их можно импортировать в любой n8n,
- `n8n-home.tar`: папку данных n8n,
- `.env` и `compose.yml`: без `.env` зашифрованные учётные данные прочитать нельзя. Копируйте резервные копии за пределы сервера.

`n8n-ctl update` и `n8n-ctl restore` сначала делают резервную копию.

## Параметры

| Параметр | По умолчанию | |
|---|---|---|
| `--domain NAME` | `n8n.<ip>.sslip.io` | Домен, указывающий на сервер |
| `--email ADDRESS` | нет | Уведомления Let's Encrypt об истечении срока |
| `--timezone ZONE` | часовой пояс сервера | Используется триггером Schedule |
| `--version X.Y.Z` | последняя стабильная | Устанавливаемая версия n8n |
| `--sqlite` | PostgreSQL | SQLite, только для быстрых тестов |
| `--no-proxy` | Caddy | Оставить свой Nginx/Traefik; n8n остаётся на `127.0.0.1:5678` |
| `--swap SIZE` | спрашивает при RAM меньше 2 ГБ | Размер swap-файла, например `2G` |
| `--keep N` | 14 | Сколько резервных копий хранить |
| `-y`, `--yes` | | Без вопросов |
| `--lang en\|fr\|de\|es\|it\|pt\|ru` | из `$LANG` | Язык сообщений |

## Требования

- Debian 11/12/13, Ubuntu с 20.04 по 26.04, Rocky Linux или AlmaLinux с 8 по 10, x86_64 или arm64
- Минимум 1 ГБ RAM (2 ГБ рекомендуется для PostgreSQL и нескольких workflow), 5 ГБ свободного места на диске
- Порты 80 и 443 доступны из интернета для получения сертификата
- Доступ root

## Файлы

| Путь | |
|---|---|
| `/opt/n8n/.env` | Настройки и секреты; сюда можно добавить любую [переменную окружения n8n](https://docs.n8n.io/hosting/configuration/environment-variables/), она сохранится при повторных запусках |
| `/opt/n8n/compose.yml` | Стек; ваши правки копируются в `compose.yml.bak` перед тем, как повторный запуск перезапишет файл |
| `/opt/n8n/files` | Подключён в n8n как `/files`, для узла Read/Write Files |
| `/opt/edge-proxy` | Общий Caddy (`sites/*.caddy`, по файлу на приложение) |
| `/var/backups/n8n` | Резервные копии |
| `/var/log/n8n-installer.log` | Журнал установки |

## Вопросы и ответы

**Можно ли запускать другие приложения на том же сервере?** Да. Прокси Caddy общий: [ai-vps-installer](https://github.com/ACL-Cloud/ai-vps-installer) добавляет рядом с n8n приватный ИИ-чат через тот же прокси, а вы можете положить свой файл `sites/<app>.caddy`.

**Вебхуки показывают адреса с `localhost`.** Запустите установщик снова с `--domain`: он перезапишет `WEBHOOK_URL` и `N8N_EDITOR_BASE_URL`.

**Как пользоваться n8n Assistant / песочницей?** В n8n 3 есть необязательная песочница для кода, которую использует ассистент. Она работает в привилегированном контейнере, поэтому здесь не устанавливается. Если она нужна, следуйте [руководству n8n](https://docs.n8n.io/hosting/); всё остальное работает без неё.

**Режим очереди с воркерами?** Не поддерживается: одного экземпляра n8n хватает с большим запасом почти всем. Откройте issue, если он вам нужен.

**Как подключить локальные ИИ-модели к workflow?** Установите [ai-vps-installer](https://github.com/ACL-Cloud/ai-vps-installer) на тот же сервер и снова запустите этот установщик: он подключит n8n к сети ИИ, и учётные данные Ollama в n8n будут работать с базовым адресом `http://ollama:11434`. Ничего не открывается в интернет.

## Тесты

```bash
bash -n install.sh && shellcheck install.sh
```

Каждый релиз устанавливается на чистую ВМ с Debian 13: установка, `n8n-ctl status`, резервная копия, восстановление, обновление и удаление.

## Участие

Issues и pull requests приветствуются. Всё должно оставаться в одном файле, `shellcheck` должен проходить без замечаний, сообщения добавляются на всех 7 языках через `T "english" "français" "deutsch" "español" "italiano" "português" "русский"` (если перевода нет, используется английский), проверка на чистой ВМ. Идеи обсуждаются в [Discussions](https://github.com/ACL-Cloud/n8n-installer/discussions).

## Хостинг

Нужен сервер для n8n? Этот установщик тестируется на [n8n VPS от ACLClouds](https://aclclouds.com/ru/vps/n8n?utm_source=github&utm_campaign=n8n-installer), где самый маленький тариф (2 vCPU, 8 ГБ RAM) одновременно тянет n8n, PostgreSQL и небольшую локальную ИИ-модель.

## Лицензия

MIT, (c) ACLClouds. Сам n8n распространяется по [Sustainable Use License](https://github.com/n8n-io/n8n/blob/master/LICENSE.md).
