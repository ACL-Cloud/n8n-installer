# n8n-installer

Aloja [n8n](https://n8n.io) en tu propio VPS con un solo comando: n8n, PostgreSQL 18 y HTTPS automático, con copias de seguridad diarias y actualización en un comando.

```bash
curl -fsSL https://raw.githubusercontent.com/ACL-Cloud/n8n-installer/main/install.sh | sudo bash
```

¿Sin dominio? Pulsa Intro cuando te pregunte por el dominio y el instalador usará un nombre gratuito `n8n.<your-ip>.sslip.io` con un certificado real de Let's Encrypt. Con tu propio dominio, crea antes un registro A que apunte al servidor:

```bash
sudo bash install.sh --domain n8n.example.com --email you@example.com --timezone Europe/Paris
```

[English](README.md) · [Français](README.fr.md) · [Deutsch](README.de.md) · [Español](README.es.md) · [Italiano](README.it.md) · [Português](README.pt.md) · [Русский](README.ru.md)

## Qué hace

1. Comprueba el servidor (RAM, disco, arquitectura) y ofrece un archivo de swap de 2 GB si hay menos de 2 GB de RAM.
2. Espera a que terminen las actualizaciones automáticas de un VPS recién creado e instala Docker Engine desde docker.com si hace falta.
3. Elige la última versión estable de n8n y la fija, para que un reinicio nunca te actualice por sorpresa.
4. Escribe `/opt/n8n/.env` (modo 600) con una `N8N_ENCRYPTION_KEY` y una contraseña de base de datos aleatorias, y `/opt/n8n/compose.yml`:
   - `postgres:18` con comprobación de salud (datos en el volumen `db-data`),
   - `n8nio/n8n:<version>` con `WEBHOOK_URL`, `N8N_PROXY_HOPS`, cookies seguras, zona horaria y limpieza de ejecuciones (14 días) bien configurados,
   - n8n escucha solo en `127.0.0.1:5678`.
5. Arranca en `/opt/edge-proxy` un proxy inverso Caddy compartido que obtiene y renueva el certificado, y abre los puertos 80/443 en UFW o firewalld si están activos.
6. Espera a `/healthz`, comprueba la URL HTTPS e instala `n8n-ctl` y un temporizador de copia de seguridad nocturna.

Si vuelves a ejecutar el instalador, conserva tu clave de cifrado, tu contraseña y tus ajustes, y actualiza la configuración.

## Uso diario

```bash
sudo n8n-ctl status          # containers, health, last backup, disk and RAM
sudo n8n-ctl update          # backup, then latest stable n8n (or --version 3.5.4)
sudo n8n-ctl backup          # backup now
sudo n8n-ctl restore /var/backups/n8n/n8n-20261208-031500.tar.gz
sudo n8n-ctl logs
sudo n8n-ctl uninstall       # keeps the data volumes; --purge deletes them
```

## Copias de seguridad

Cada noche hacia las 03:15 (temporizador systemd `n8n-backup.timer`), se guardan 14 días (`--keep N`), en `/var/backups/n8n/`. Cada archivo contiene:

- `n8n.dump`: la base de datos PostgreSQL (`pg_dump`, formato custom),
- `export/workflows` y `export/credentials`: todos los workflows y credenciales en JSON (las credenciales siguen cifradas con tu clave), importables en cualquier n8n,
- `n8n-home.tar`: la carpeta de datos de n8n,
- `.env` y `compose.yml`: sin el `.env`, las credenciales cifradas no se pueden leer. Copia las copias de seguridad fuera del servidor.

`n8n-ctl update` y `n8n-ctl restore` hacen antes una copia de seguridad.

## Opciones

| Opción | Por defecto | |
|---|---|---|
| `--domain NAME` | `n8n.<ip>.sslip.io` | Dominio que apunta al servidor |
| `--email ADDRESS` | ninguno | Avisos de caducidad de Let's Encrypt |
| `--timezone ZONE` | zona horaria del servidor | La usa el trigger Schedule |
| `--version X.Y.Z` | última estable | Versión de n8n a instalar |
| `--sqlite` | PostgreSQL | SQLite, solo para pruebas rápidas |
| `--no-proxy` | Caddy | Mantener tu propio Nginx/Traefik; n8n sigue en `127.0.0.1:5678` |
| `--swap SIZE` | se pregunta con menos de 2 GB de RAM | Tamaño del archivo de swap, p. ej. `2G` |
| `--keep N` | 14 | Copias de seguridad conservadas |
| `-y`, `--yes` | | Sin preguntas |
| `--lang en\|fr\|de\|es\|it\|pt\|ru` | según `$LANG` | Idioma de los mensajes |

## Requisitos

- Debian 11/12/13, Ubuntu 20.04 a 26.04, Rocky Linux o AlmaLinux 8 a 10, x86_64 o arm64
- 1 GB de RAM como mínimo (2 GB recomendados para PostgreSQL y algunos workflows), 5 GB de disco libre
- Puertos 80 y 443 accesibles desde internet para el certificado
- Acceso root

## Archivos

| Ruta | |
|---|---|
| `/opt/n8n/.env` | Ajustes y secretos; añade aquí cualquier [variable de entorno de n8n](https://docs.n8n.io/hosting/configuration/environment-variables/), se conserva al volver a ejecutar |
| `/opt/n8n/compose.yml` | El stack; tus cambios se copian en `compose.yml.bak` antes de que una nueva ejecución lo reescriba |
| `/opt/n8n/files` | Montado como `/files` en n8n, para el nodo Read/Write Files |
| `/opt/edge-proxy` | Caddy compartido (`sites/*.caddy`, un archivo por aplicación) |
| `/var/backups/n8n` | Copias de seguridad |
| `/var/log/n8n-installer.log` | Registro de instalación |

## Preguntas frecuentes

**¿Puedo tener otras aplicaciones en el mismo servidor?** Sí. El proxy Caddy es compartido: [ai-vps-installer](https://github.com/ACL-Cloud/ai-vps-installer) añade un chat de IA privado junto a n8n con el mismo proxy, y puedes añadir tu propio archivo `sites/<app>.caddy`.

**Los webhooks muestran URL con `localhost`.** Vuelve a ejecutar el instalador con `--domain`: reescribe `WEBHOOK_URL` y `N8N_EDITOR_BASE_URL`.

**¿Cómo uso el n8n Assistant / la sandbox?** n8n 3 incluye una sandbox de código opcional para su asistente. Funciona en un contenedor privilegiado, así que no se instala aquí. Si la quieres, sigue la [guía de n8n](https://docs.n8n.io/hosting/); todo lo demás funciona sin ella.

**¿Modo cola con workers?** No está cubierto: una sola instancia de n8n aguanta mucho más de lo que necesita la mayoría. Abre una issue si lo necesitas.

**¿Cómo añado modelos de IA locales a los workflows?** Instala [ai-vps-installer](https://github.com/ACL-Cloud/ai-vps-installer) en el mismo servidor y vuelve a ejecutar este instalador: conecta n8n a la red de IA, y la credencial de Ollama en n8n funciona con la URL base `http://ollama:11434`. No se expone nada a internet.

## Pruebas

```bash
bash -n install.sh && shellcheck install.sh
```

Cada versión se instala en una VM Debian 13 nueva: instalación, `n8n-ctl status`, copia de seguridad, restauración, actualización y desinstalación.

## Contribuir

Las issues y pull requests son bienvenidas. Mantén un solo archivo, deja `shellcheck` sin avisos, añade los mensajes en los 7 idiomas con `T "english" "français" "deutsch" "español" "italiano" "português" "русский"` (si falta una traducción, se usa el inglés) y prueba en una VM nueva. Las ideas se discuten en [Discussions](https://github.com/ACL-Cloud/n8n-installer/discussions).

## Alojamiento

¿Necesitas un servidor para n8n? Este instalador se prueba en los [VPS n8n de ACLClouds](https://aclclouds.com/es/vps/n8n?utm_source=github&utm_campaign=n8n-installer), donde el plan más pequeño (2 vCPU, 8 GB de RAM) ejecuta n8n, PostgreSQL y un pequeño modelo de IA local a la vez.

## Licencia

MIT, (c) ACLClouds. n8n se distribuye bajo la [Sustainable Use License](https://github.com/n8n-io/n8n/blob/master/LICENSE.md).
