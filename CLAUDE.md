# Instructions
- This is a public repo. Never expose credentials, secrets, or anything with security risk.
- Do not commit `.env`, generated passwords, private keys, or tenant data.

## Project Overview
Multi-tenant Dolibarr ERP/CRM: one Docker container serves all clients via `X-Tenant-*` headers injected by a reverse proxy. See README.md for architecture and setup details.

## Key Files
| File | Purpose |
|------|---------|
| `docker/conf.php` | Core config; reads X-Tenant-* headers per request to select tenant DB/docs |
| `docker/before-starting.d/00-multi-tenant.sh` | Startup hook; installs conf.php before Apache starts |
| `deployment-templates/nginx/domain-template.conf` | Nginx virtual host template (one copy per tenant) |
| `deployment-templates/traefik/tenant-template.yml` | Traefik dynamic config template (one copy per tenant) |
| `deployment-templates/docker-swarm/docker-compose.prod.yml` | Docker Swarm production stack (uses Docker secrets, pulled image) |
| `docker-compose.yml` | Local dev stack (builds image locally) |

## Common Commands
```bash
make up                          # Start services (builds if needed)
make down / logs / shell         # Stop / tail logs / Bash into container
make db-shell                    # MariaDB CLI
make new-tenant TENANT=slug      # Create documents dir for new tenant
make unlock-install TENANT=slug  # Remove install.lock for wizard re-run
make build VERSION=20.0.0        # Build Docker image
make clean                       # DESTRUCTIVE: stop + delete all volumes
```

## Critical Constraints
- `DOLI_INSTANCE_UNIQUE_ID` is an encryption salt — **never suggest changing it** after first login or all encrypted DB columns become unreadable.
- The strip-then-set header pattern in proxy config is a security requirement — never remove the strip step.
- No automated tests exist; validate changes with `make up` and manual browser testing.
