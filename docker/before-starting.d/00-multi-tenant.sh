#!/bin/bash
# =============================================================================
# 00-multi-tenant.sh
#
# Runs inside the container just before Apache starts (via the official
# Dolibarr image's before-starting.d hook mechanism).
#
# The official docker-run.sh entrypoint generates conf.php from DOLI_* env
# vars at startup. This script overwrites that generated file with our dynamic
# multi-tenant version, which reads per-tenant values from reverse-proxy
# headers at PHP request time instead of using static env-var values.
# =============================================================================
set -euo pipefail

CONF_SRC="/var/www/html/conf/conf.php.multi-tenant"
CONF_DEST="/var/www/html/conf/conf.php"

if [ ! -f "$CONF_SRC" ]; then
    echo "[multi-tenant] ERROR: Source template not found at $CONF_SRC" >&2
    echo "[multi-tenant] Check that the Dockerfile COPY step ran correctly." >&2
    exit 1
fi

cp "$CONF_SRC" "$CONF_DEST"

# conf.php is the tenant isolation boundary: it decides which database and
# documents directory a request is served from. If the web user can write it,
# any www-data file-write primitive (Dolibarr's own module upload, or a PHP
# vulnerability) becomes cross-tenant database access. So it is read-only by
# default, owned by root and merely readable by the web user.
#
# The Dolibarr install wizard does need to write it. Set DOLI_CONF_WRITABLE=1
# to allow that, run the wizard, then unset it and restart — this hook restores
# the multi-tenant conf.php (overwriting whatever the wizard wrote) on every
# start. The wizard only needs write permission on the file itself; the conf/
# directory stays read-only, and this hook runs as root regardless.
#
# This cannot be automated from install.lock: locks are per-tenant (each lives
# under that tenant's documents directory), while this hook runs once per
# container start, so it has no single "install finished" state to test.
if [ "${DOLI_CONF_WRITABLE:-0}" = "1" ]; then
    chown www-data:www-data "$CONF_DEST"
    chmod 640 "$CONF_DEST"
    echo "[multi-tenant] WARNING: DOLI_CONF_WRITABLE=1 — conf.php is writable by" >&2
    echo "[multi-tenant] WARNING: www-data. The tenant isolation boundary is NOT" >&2
    echo "[multi-tenant] WARNING: protected. Unset it and restart once the install" >&2
    echo "[multi-tenant] WARNING: wizard has finished." >&2
else
    chown root:www-data "$CONF_DEST"
    chmod 440 "$CONF_DEST"
fi
echo "[multi-tenant] Dynamic conf.php installed successfully."

# Create the top-level documents directory if it does not exist.
# In production, per-tenant subdirectories must be created separately
# before routing traffic to a new tenant (see README: Adding a New Client).
DOCS_ROOT="${DOLI_DATA_ROOT:-/var/www/documents}"
if [ ! -d "$DOCS_ROOT" ]; then
    mkdir -p "$DOCS_ROOT"
    chown www-data:www-data "$DOCS_ROOT"
    echo "[multi-tenant] Created documents root: $DOCS_ROOT"
fi
