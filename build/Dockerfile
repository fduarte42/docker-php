ARG TARGETARCH
ARG PHP_VERSION=7.4
# unused here (these build FROM debian), declared so build-all.sh can pass it uniformly
ARG TAG_SUFFIX=""

# valkey glide needs a rust toolchain + cbindgen + protobuf compilers to compile glide's ffi core.
# Building it in its own stage keeps all of that out of the final image, which only gets the .so.
FROM debian:trixie-slim AS valkey-glide-builder
ARG TARGETARCH
ARG PHP_VERSION
# yes|no from the version table in build-all.sh; no default on purpose
ARG VALKEY_GLIDE
ENV DEBIAN_FRONTEND=noninteractive
COPY build-valkey-glide.sh /build-valkey-glide.sh
RUN --mount=type=secret,id=github_token bash /build-valkey-glide.sh

FROM debian:trixie-slim AS slim
ARG TARGETARCH
ARG PHP_VERSION

ENV DEBIAN_FRONTEND=noninteractive

# Register the COMPOSER_HOME environment variable
ENV COMPOSER_HOME=/composer

# Add global binary directory to PATH and make sure to re-export it
ENV PATH=/composer/vendor/bin:$PATH

# Allow Composer to be run as root
ENV COMPOSER_ALLOW_SUPERUSER=1

# Set PHP session max lifetime
ENV PHP_GC_MAX_LIFETIME=1440

ENV DOCUMENT_ROOT=/

# pre-build
COPY config/keyboard /etc/default/keyboard
COPY scripts/.bashrc /root/.bashrc
COPY scripts/.bashrc /var/www/.bashrc
RUN chown -R www-data:www-data /var/www/.bashrc
COPY scripts/php-fpm-reload.sh /usr/local/bin/php-fpm-reload.sh
RUN chmod 755 /usr/local/bin/php-fpm-reload.sh

# build
# the valkey_glide .so is bind-mounted (read-only) rather than COPYed: a COPY would leave it in a layer
# behind even though build.sh only installs from it.
COPY build.sh /build.sh
RUN --mount=type=bind,from=valkey-glide-builder,source=/out,target=/tmp/valkey-glide \
    bash /build.sh && rm /build.sh

# post-build
# pdftk compatibility shim on top of qpdf (no java)
COPY scripts/pdftk /usr/local/bin/pdftk
RUN chmod 755 /usr/local/bin/pdftk
COPY scripts/cron-foreground /usr/local/bin/cron-foreground
RUN chmod 700 /usr/local/bin/cron-foreground
COPY scripts/docker-php-init /docker-php-init
RUN chmod 755 /docker-php-init
COPY scripts/docker-php-entrypoint /usr/local/bin/docker-php-entrypoint
RUN chmod 755 /usr/local/bin/docker-php-entrypoint
COPY config/supervisord.conf /etc/supervisor/conf.d/supervisord.conf

WORKDIR /var/www/html

EXPOSE 80

# remaps www-data to WWW_DATA_UID/WWW_DATA_GID (if set) before anything runs as www-data, then execs CMD
ENTRYPOINT ["/usr/local/bin/docker-php-entrypoint"]
CMD ["/usr/bin/supervisord", "-c", "/etc/supervisor/conf.d/supervisord.conf"]

# full = slim plus one layer. When both are built by the same builder the slim layers are cached and therefore
# identical, so registries and hosts store them once.
FROM slim AS full
ARG TARGETARCH
ENV PUPPETEER_SKIP_CHROMIUM_DOWNLOAD=true
ENV PUPPETEER_EXECUTABLE_PATH=/usr/bin/chromium
RUN --mount=type=bind,source=packages,target=/tmp/packages \
    --mount=type=bind,source=add-full.sh,target=/tmp/add-full.sh \
    bash /tmp/add-full.sh
