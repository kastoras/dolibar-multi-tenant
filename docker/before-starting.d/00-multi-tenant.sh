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
