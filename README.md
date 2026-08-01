# dolibarr-multi-tenant

A single Dolibarr Docker container that serves **multiple clients (tenants)** from one deployment. Each client connects to their own MariaDB database and document directory, selected at request time via HTTP headers injected by the reverse proxy.

**This is in development stage**

---

## License
This project is licensed under the GNU General Public License v3.0 — see the [LICENSE](LICENSE) file for details.

## How it works

```
Internet
   │
   ▼
Reverse Proxy (Nginx or Traefik)
   │  routes domain1.gr → Dolibarr:80
   │  adds headers:
   │    X-Tenant-DB-Name: domain1_db
   │    X-Tenant-DB-User: domain1_user
   │    X-Tenant-DB-Password-File: /run/secrets/domain1_pass
   │    X-Tenant-Documents-Path: /var/www/documents/domain1
   │    X-Tenant-URL-Root: https://domain1.gr
   │    X-Tenant-Instance-Unique-Id: <stable-uuid>
   ▼
Dolibarr container (port 8080 on host)
   │  conf.php reads headers on every PHP request
   │  connects to → domain1 MariaDB database
   │  serves files from → /var/www/documents/domain1/
   ▼
MariaDB
   ├── domain1_db
   ├── domain2_db
   └── domain3_db

Host filesystem (bind mount)
   └── /your/host/documents/
         ├── domain1/
         ├── domain2/
         └── domain3/
```

The proxy injects different headers per domain → the same container serves all clients in complete isolation. No container restart is required when adding a new tenant.

---

## Quick start (local development)

```bash
# 1. Clone the repo
git clone https://github.com/YOUR_ORG/dolibarr-multi-tenant.git
cd dolibarr-multi-tenant

# 2. Create your .env file
cp .env.example .env
# Edit .env — at minimum change all "changeme" values and generate an instance ID:
#   openssl rand -hex 16

# 3. Create the documents directory on the host
mkdir -p data/documents

# 4. Build and start (creates the shared network first, if missing)
make up

# 5. Open Dolibarr in your browser
open http://localhost:8080
```

On first start Dolibarr automatically installs using the `DOLI_*` env vars. Log in with `DOLI_ADMIN_LOGIN` / `DOLI_ADMIN_PASSWORD`.

Dolibarr joins the external `wedbuddy-shared` Docker network so it can reach the other WedBuddy stacks (WordPress, n8n, images-api) for webhooks. `make up` creates that network if it does not exist, so this repo works standalone; the umbrella project's `make network` creates the same one. Running `docker compose up` directly requires it to exist already:

```bash
docker network create wedbuddy-shared
```

phpMyAdmin is included for local development at <http://127.0.0.1:8191>. It logs in as MariaDB `root` so it can see every tenant database, and is deliberately bound to loopback only — do not publish it or deploy it to production.

---

## Adding a new client (tenant)

Follow these steps for each new client. No container restart is required.

### Step 1 — Create the MariaDB database

```bash
# Open a MySQL session as root
make db-shell   # then use root credentials, or:
docker compose exec mariadb mariadb -u root -p"${MYSQL_ROOT_PASSWORD}"
```

```sql
CREATE DATABASE client_acme CHARACTER SET utf8 COLLATE utf8_unicode_ci;
CREATE USER 'client_acme'@'%' IDENTIFIED BY 'strong_unique_password';
GRANT ALL PRIVILEGES ON client_acme.* TO 'client_acme'@'%';
FLUSH PRIVILEGES;
EXIT;
```

### Step 2 — Create the documents directory

On the Docker host, inside the bind-mounted documents path:

```bash
# Replace /your/host/documents with DOCUMENTS_HOST_PATH from your .env
mkdir -p /your/host/documents/client_acme
chown 33:33 /your/host/documents/client_acme   # 33 = www-data inside the container
```

### Step 3 — Generate a unique instance ID

```bash
openssl rand -hex 16
# Example: a3f1c8e2b9d04567f1e2a3b4c5d6e7f8
```

> **Important:** Store this value safely. Never change it after the client's first login — it is used as an encryption salt for sensitive database columns. Changing it makes those values unreadable.

### Step 4 — Configure the reverse proxy

**Nginx** — create `/etc/nginx/conf.d/client-acme.conf`:

```bash
cp deployment-templates/nginx/domain-template.conf /etc/nginx/conf.d/client-acme.conf
# Edit the file: replace all <ANGLE_BRACKET> placeholders with real values
nginx -t && nginx -s reload
```

**Traefik** — create a new file in Traefik's dynamic config directory:

```bash
cp deployment-templates/traefik/tenant-template.yml /path/to/traefik/dynamic/client-acme.yml
# Edit the file: replace all <ANGLE_BRACKET> placeholders with real values
# Traefik reloads automatically — no restart needed
```

Key values to fill in:

| Placeholder | Example value |
|---|---|
| `<TENANT_DOMAIN>` | `client-acme.example.com` |
| `<TENANT_DB_NAME>` | `client_acme` |
| `<TENANT_DB_USER>` | `client_acme` |
| `<TENANT_SECRET_NAME>` | `client_acme_db_pass` (Docker secret name) |
| `<TENANT_SLUG>` | `client_acme` |
| `<TENANT_INSTANCE_ID>` | output of `openssl rand -hex 16` |

### Step 5 — Install Dolibarr for this client

The installer needs to write `conf.php`, which is read-only by default (see [Security notes](#security-notes)). Allow it temporarily:

```bash
make conf-writable
```

Visit `https://client-acme.example.com/install/` in a browser. The Dolibarr web installer uses the database credentials injected by the proxy headers to create the schema in `client_acme` database.

Complete the wizard, then restore the safe state immediately:

```bash
make conf-readonly
```

This also discards the static `conf.php` the wizard wrote, restoring the multi-tenant version. Log in. Done.

### Step 6 — Verify

Open `https://client-acme.example.com`. Navigate to **Setup → System → About** and confirm the database name shown matches `client_acme`.

---

## Docker images (versioning)

Images are published to Docker Hub as:

```
YOUR_DOCKERHUB_USERNAME/dolibarr-multi-tenant:<dolibarr-version>
YOUR_DOCKERHUB_USERNAME/dolibarr-multi-tenant:<major.minor>
```

Examples:
- `myorg/dolibarr-multi-tenant:20.0.0`
- `myorg/dolibarr-multi-tenant:20.0`
- `myorg/dolibarr-multi-tenant:19.0.0`

### Building locally

```bash
# Default version (set in Makefile)
make build

# Specific version
make build VERSION=19.0.0

# Build and push to Docker Hub
make release VERSION=20.0.0
```

### CI/CD (GitHub Actions)

The workflow in [.github/workflows/docker-publish.yml](.github/workflows/docker-publish.yml) automatically builds and pushes images:

| Event | What builds |
|---|---|
| Push to `main` | All versions in the matrix |
| Push tag `v20.0.0` | Only version `20.0.0` |
| Manual dispatch | Version you specify |

**Required GitHub secrets:**

| Secret | Value |
|---|---|
| `DOCKERHUB_USERNAME` | Your Docker Hub username |
| `DOCKERHUB_TOKEN` | Docker Hub access token (create at hub.docker.com → Account Settings → Security) |

To add a new Dolibarr version to the pipeline, add it to the `matrix.dolibarr_version` list in [.github/workflows/docker-publish.yml](.github/workflows/docker-publish.yml).

---

## Production deployment (Docker Swarm)

Use [deployment-templates/docker-swarm/docker-compose.prod.yml](deployment-templates/docker-swarm/docker-compose.prod.yml) to deploy to a Docker Swarm cluster. It pulls the pre-pushed image from the registry — no build step on the server.

```bash
# 1. Create Docker secrets on the Swarm manager (run once)
printf 'your-db-password'    | docker secret create doli_db_password -
printf 'your-admin-password' | docker secret create doli_admin_password -
printf 'your-root-password'  | docker secret create mysql_root_password -

# 2. Label the node that will hold the MariaDB volume
docker node update --label-add role=db <node-hostname>

# 3. Deploy the stack
docker stack deploy \
  -c deployment-templates/docker-swarm/docker-compose.prod.yml \
  dolibarr

# 4. Check services are running
docker service ls

# Rolling image update (zero-downtime)
docker service update \
  --image myorg/dolibarr-multi-tenant:NEW_VERSION \
  dolibarr_dolibarr
```

> **Volumes:** Named volumes are node-local by default. Either pin both services to the same node (the template pins MariaDB via a placement constraint) or replace named volumes with an NFS/shared-storage driver for true multi-node operation.

Additional deployment templates (Kubernetes, Ansible, etc.) can be added under `deployment-templates/` as the project evolves.

---

## Reverse proxy setup

### Nginx

Use [deployment-templates/nginx/domain-template.conf](deployment-templates/nginx/domain-template.conf) as a starting point. One `server {}` block per tenant domain.

The **strip-then-set pattern** is mandatory — the template clears all `X-Tenant-*` headers (so clients cannot inject fake values) then sets the real ones.

### Traefik

Use [deployment-templates/traefik/tenant-template.yml](deployment-templates/traefik/tenant-template.yml). One file per tenant in Traefik's `providers.file.directory`. Traefik hot-reloads config files without a restart.

The strip and inject steps are separate middlewares and must both be listed in the router's `middlewares` array (strip first).

**Per-tenant passwords:** the template supports two options:

| Option | Header | Trade-off |
|---|---|---|
| Docker secret (recommended) | `X-Tenant-DB-Password-File: /run/secrets/<name>` | Password never in config files; requires mounting a new secret + stack redeploy per tenant |
| Inline (simpler) | `X-Tenant-DB-Password: <password>` | Password in Traefik config file on disk; adding a tenant requires only a new config file drop — no container restart |

For frequent tenant additions the inline approach is more practical. Restrict permissions on the Traefik config directory (`chmod 700`) to limit exposure.

---

## Security notes

| Risk | Mitigation |
|---|---|
| Client spoofs `X-Tenant-*` headers | Proxy strips all X-Tenant-* headers from client requests before injecting real values. Never remove the strip step. |
| DB password exposed in header | Use `X-Tenant-DB-Password-File` with Docker secrets (path under `/run/secrets/`). The password never travels over the network. |
| Path traversal via Documents-Path header | `conf.php` validates the path starts with `/var/www/documents/` and rejects anything else. |
| Path traversal via secret file path | `readFromSecretFile()` only reads files under `/run/secrets/` — all other paths are rejected. |
| Missing Instance Unique ID | `conf.php` returns HTTP 500 and refuses to serve if the ID is empty — prevents accidental shared encryption salts. |
| MariaDB exposed to internet | MariaDB is on an `internal: true` Docker network — unreachable from outside the compose stack. |
| Dolibarr's published port reachable directly | This bypasses the proxy's header strip step entirely, so it must be closed. **aaPanel's firewall UI cannot do this** — it writes `INPUT` rules, while Docker publishes ports by DNAT in `nat PREROUTING`, which never traverses `INPUT`. Use a `DOCKER-USER` rule; see the header of [`docker-compose.aapanel.yml`](deployment-templates/docker-swarm/docker-compose.aapanel.yml). |
| `conf.php` rewritten from the web tier | `conf.php` is the tenant boundary, so it is `440 root:www-data` — the web user cannot write it. Set `DOLI_CONF_WRITABLE=1` (via `make conf-writable`) only while running the install wizard, and revert with `make conf-readonly`. |
| Tenant admin uses webhooks for SSRF | `$dolibarr_allow_localurl_for_webhooks` turns Dolibarr's SSRF guard **fully** off — the remaining metadata blocklist does not cover `169.254.169.254`. It defaults to off and is granted per tenant via `X-Tenant-Allow-Local-Webhooks`, never globally. |
| `.env` committed to git | `.env` is in `.gitignore`. Commit only `.env.example`. |

---

## Backup

Documents for all tenants live on the host at `DOCUMENTS_HOST_PATH` (set in `.env`). Back up this directory with any standard tool:

```bash
# Example: daily rsync to a backup server
rsync -az /your/host/documents/ backup-server:/backups/dolibarr-documents/
```

For the databases, use `mysqldump` per tenant:

```bash
docker compose exec mariadb \
  mysqldump -u root -p"${MYSQL_ROOT_PASSWORD}" client_acme \
  > backups/client_acme_$(date +%Y%m%d).sql
```

---

## Environment variable reference

See [.env.example](.env.example) for the full list with descriptions.

| Variable | Purpose |
|---|---|
| `DOLIBARR_VERSION` | Dolibarr version to build (e.g. `20.0.0`) |
| `DOLI_HOST_PORT` | Host port Dolibarr listens on (default `8080`) |
| `DOCUMENTS_HOST_PATH` | Host path for the documents bind mount |
| `DOLI_DB_*` | Default tenant DB credentials (used on first boot and as dev fallback) |
| `DOLI_INSTANCE_UNIQUE_ID` | Encryption salt — generate with `openssl rand -hex 16` |
| `DOLI_ADMIN_LOGIN/PASSWORD` | First-boot admin credentials |
| `MYSQL_ROOT_PASSWORD` | MariaDB root password (also used by phpMyAdmin) |
| `DOLI_CONF_WRITABLE` | `1` makes `conf.php` writable for the install wizard — insecure, revert to `0` |
| `DOLI_ALLOW_LOCAL_WEBHOOKS` | `1` lets webhooks reach private-range hosts (dev only — disables the SSRF guard) |
| `PHPMYADMIN_VERSION` / `PHPMYADMIN_HOST_PORT` | Local-dev phpMyAdmin image tag and loopback port |
