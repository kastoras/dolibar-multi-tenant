<?php
// =============================================================================
// Multi-tenant Dolibarr conf.php
//
// Config values are resolved in priority order:
//   1. HTTP header injected by reverse proxy (X-Tenant-*)
//   2. Secret file path from header (_FILE variant)
//   3. Environment variable (DOLI_*)
//   4. Secret file path from env (_FILE variant)
//   5. Hard-coded default
//
// SECURITY: The reverse proxy MUST strip all X-Tenant-* headers from
// incoming client requests before injecting its own values. See the
// nginx/ and traefik/ example configs for the correct pattern.
// =============================================================================

/**
 * Read a secret value from a file.
 * Only paths under /run/secrets/ are allowed to prevent path traversal.
 */
function readFromSecretFile(string $path): string
{
    $allowedPrefix = '/run/secrets/';
    if (strncmp($path, $allowedPrefix, strlen($allowedPrefix)) !== 0) {
        error_log('[multi-tenant] SECURITY: Secret file path outside /run/secrets/ rejected: ' . $path);
        return '';
    }
    if (file_exists($path) && is_readable($path)) {
        return trim(file_get_contents($path));
    }
    return '';
}

/**
 * Resolve a per-tenant config value from headers, env vars, or default.
 *
 * @param string $headerKey  e.g. 'DB_HOST'  → reads HTTP_X_TENANT_DB_HOST
 * @param string $envKey     e.g. 'DOLI_DB_HOST'
 * @param string $default    fallback value
 */
function tenantValue(string $headerKey, string $envKey, string $default = ''): string
{
    $srvKey = 'HTTP_X_TENANT_' . $headerKey;

    // 1. Plain header value
    if (isset($_SERVER[$srvKey]) && $_SERVER[$srvKey] !== '') {
        return $_SERVER[$srvKey];
    }

    // 2. Secret file path supplied via header
    $srvFileKey = $srvKey . '_FILE';
    if (isset($_SERVER[$srvFileKey]) && $_SERVER[$srvFileKey] !== '') {
        $val = readFromSecretFile($_SERVER[$srvFileKey]);
        if ($val !== '') {
            return $val;
        }
    }

    // 3. Plain environment variable
    $envVal = $_SERVER[$envKey] ?? getenv($envKey);
    if ($envVal !== false && $envVal !== '') {
        return (string) $envVal;
    }

    // 4. Secret file path supplied via environment variable
    $envFileKey = $envKey . '_FILE';
    $envFileVal = $_SERVER[$envFileKey] ?? getenv($envFileKey);
    if ($envFileVal !== false && $envFileVal !== '') {
        $val = readFromSecretFile((string) $envFileVal);
        if ($val !== '') {
            return $val;
        }
    }

    return $default;
}

// =============================================================================
// Fixed paths (same inside every container — do not override via headers)
// =============================================================================
$dolibarr_main_document_root     = '/var/www/html';
$dolibarr_main_document_root_alt = '/var/www/html/custom';
$dolibarr_main_url_root_alt      = '/custom';

// =============================================================================
// Per-tenant values — resolved dynamically on every PHP request
// =============================================================================

$dolibarr_main_url_root = tenantValue('URL_ROOT', 'DOLI_URL_ROOT', 'http://localhost');

// Documents path: must stay inside /var/www/documents/ (path traversal guard)
$_rawDocsPath = tenantValue('DOCUMENTS_PATH', 'DOLI_DATA_ROOT', '/var/www/documents');
if (strncmp($_rawDocsPath, '/var/www/documents', strlen('/var/www/documents')) !== 0) {
    error_log('[multi-tenant] SECURITY: Invalid DOCUMENTS_PATH rejected: ' . $_rawDocsPath);
    $_rawDocsPath = '/var/www/documents';
}
$dolibarr_main_data_root = $_rawDocsPath;
unset($_rawDocsPath);

$dolibarr_main_db_type = tenantValue('DB_TYPE',     'DOLI_DB_TYPE',      'mysqli');
$dolibarr_main_db_host = tenantValue('DB_HOST',     'DOLI_DB_HOST',      'mariadb');
$dolibarr_main_db_port = tenantValue('DB_PORT',     'DOLI_DB_HOST_PORT', '3306');
$dolibarr_main_db_name = tenantValue('DB_NAME',     'DOLI_DB_NAME',      'dolibarr');
$dolibarr_main_db_user = tenantValue('DB_USER',     'DOLI_DB_USER',      'dolibarr');
$dolibarr_main_db_pass = tenantValue('DB_PASSWORD', 'DOLI_DB_PASSWORD',  '');

// Instance unique ID: used as an encryption salt for sensitive DB columns.
// Must be unique and stable per tenant. Changing it after first use corrupts
// encrypted data. Generate with: openssl rand -hex 16
$dolibarr_main_instance_unique_id = tenantValue(
    'INSTANCE_UNIQUE_ID',
    'DOLI_INSTANCE_UNIQUE_ID',
    ''
);
if ($dolibarr_main_instance_unique_id === '') {
    http_response_code(500);
    die('[multi-tenant] FATAL: X-Tenant-Instance-Unique-Id / DOLI_INSTANCE_UNIQUE_ID is not set. Refusing to start.');
}

// =============================================================================
// Static settings — shared across all tenants
// =============================================================================
$dolibarr_main_db_character_set       = 'utf8';
$dolibarr_main_db_collation           = 'utf8_unicode_ci';
$dolibarr_main_authentication         = 'dolibarr';
$dolibarr_main_force_https            = '0';   // TLS is terminated at the proxy
$dolibarr_main_prod                   = '1';
$dolibarr_nocsrfcheck                 = '0';
$dolibarr_main_restrict_ip            = '';
$dolibarr_main_restrict_os_commands   = 'mysqldump, mysql, pg_dump, pgrestore';
$dolibarr_cron_allow_cli              = '0';

// =============================================================================
// Per-tenant: allow the Webhook module to POST to private-range URLs
// =============================================================================
// Needed when webhook targets are sibling docker services (e.g. the WedBuddy
// WordPress container), whose IPs Dolibarr's SSRF guard blocks by default.
//
// SECURITY: this is not a narrow "allow the docker network" switch. Dolibarr
// maps a truthy value to $localurl = 2 in webhook/target_card.php and
// core/triggers/interface_95_modWebhook_WebhookTriggers.class.php, and
// isIPAllowed() (core/lib/geturl.lib.php) then skips BOTH the private-range and
// the local-only checks. The only surviving filter is a four-entry metadata
// blocklist that does NOT include 169.254.169.254 (AWS/GCP/Azure IMDS).
//
// Any tenant admin who can create a webhook target therefore gets a full SSRF
// primitive against the host's internal network. Enable it only for tenants
// that actually need it — never as a global default.
$dolibarr_allow_localurl_for_webhooks =
    tenantValue('ALLOW_LOCAL_WEBHOOKS', 'DOLI_ALLOW_LOCAL_WEBHOOKS', '0') === '1' ? 1 : 0;
