ARG DOLI_VERSION=23.0.2
ARG PHP_VERSION=php8.2
FROM dolibarr/dolibarr:${DOLI_VERSION}-${PHP_VERSION}

LABEL org.opencontainers.image.title="dolibarr-multi-tenant"
LABEL org.opencontainers.image.description="Multi-tenant Dolibarr — per-request config from reverse-proxy headers"
LABEL org.opencontainers.image.source="https://github.com/kastoras/dolibarr-multi-tenant"

# Store our dynamic conf as a sidecar file.
# The official docker-run.sh entrypoint generates /var/www/html/conf/conf.php
# from DOLI_* env vars at container startup and would overwrite anything placed
# directly at that path. By using a .multi-tenant suffix, the entrypoint leaves
# it untouched. The before-starting hook copies it to conf.php just before
# Apache starts.
COPY docker/conf.php /var/www/html/conf/conf.php.multi-tenant

# Install the before-starting hook that overwrites conf.php at runtime.
COPY docker/before-starting.d/00-multi-tenant.sh \
     /var/www/scripts/before-starting.d/00-multi-tenant.sh
RUN chmod +x /var/www/scripts/before-starting.d/00-multi-tenant.sh
