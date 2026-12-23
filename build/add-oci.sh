#!/usr/bin/env bash
set -e

apt update
apt install -y --no-install-recommends libaio1t64
# libaio1 compatability
for d in /usr/lib/*-linux-gnu; do
  if [ -e "$d/libaio.so.1t64" ] && [ ! -e "$d/libaio.so.1" ]; then
    ln -s libaio.so.1t64 "$d/libaio.so.1"
  fi
done
ldconfig

# extract libs and sdk (zips are on the read-only /tmp/vendor mount)
if [ "$TARGETARCH" = "arm64" ]; then
  unzip /tmp/vendor/instantclient-basic-linux.arm64-19.10.0.0.0dbru.zip -d /opt/oracle
  unzip /tmp/vendor/instantclient-sdk-linux.arm64-19.10.0.0.0dbru.zip -d /opt/oracle
  ln -s /opt/oracle/instantclient_19_10 /opt/oracle/instantclient
fi

if [ "$TARGETARCH" = "amd64" ]; then
  unzip /tmp/vendor/instantclient-basic-linux.x64-21.4.0.0.0dbru.zip -d /opt/oracle
  unzip /tmp/vendor/instantclient-sdk-linux.x64-21.4.0.0.0dbru.zip -d /opt/oracle
  ln -s /opt/oracle/instantclient_21_4 /opt/oracle/instantclient
fi

# update ldconfig
echo /opt/oracle/instantclient >> /etc/ld.so.conf
ldconfig

# make only ever came in as a recommend; gcc arrives through libtool, a dependency of php-dev
apt install -y --no-install-recommends php${PHP_VERSION}-dev make

OCI_CONFIGURE=--with-oci8=shared,instantclient,/opt/oracle/instantclient

# install oci8
if [[ $PHP_VERSION =~ (5\.6|7\.4) ]]; then
  # the PIE package needs PHP >= 8.2 and PIE itself >= 8.1, so these stay on the last PECL releases.
  # vendored next to the instant client zips, so the build does not depend on pecl.php.net
  if [[ $PHP_VERSION =~ (5\.6) ]]; then
    OCI_VERSION=2.0.12
  else
    OCI_VERSION=2.2.0
  fi
  cd /tmp
  tar xvzf /tmp/vendor/oci8-${OCI_VERSION}.tgz
  cd oci8-${OCI_VERSION}
  phpize
  ./configure ${OCI_CONFIGURE}
  make install
  cd
  rm -rf /tmp/oci8-${OCI_VERSION}
else
  OCI_VERSION=3.4.1
  # bump these together, and with the same pin in build-valkey-glide.sh (8.6 needs PIE >= 1.6)
  PIE_VERSION=1.6.4
  PIE_SHA256=16e87b4e3870dc3045690afaf0b6833dab4af23b418cebd121aedb96ffe1946d
  # keep pie's state and composer's cache out of the image
  export PIE_WORKING_DIRECTORY=/tmp/pie COMPOSER_CACHE_DIR=/tmp/pie/cache
  mkdir -p /tmp/pie
  curl -fsSL --retry 5 --retry-all-errors -o /tmp/pie/pie.phar \
    "https://github.com/php/pie/releases/download/${PIE_VERSION}/pie.phar"
  echo "${PIE_SHA256}  /tmp/pie/pie.phar" | sha256sum -c -
  # enabled below through mods-available/phpenmod, like every other extension
  php${PHP_VERSION} /tmp/pie/pie.phar install "oci8/oci8:${OCI_VERSION}" \
    --with-php-config=/usr/bin/php-config${PHP_VERSION} \
    --skip-enable-extension \
    --no-build-tools-check \
    --no-system-dependencies-check \
    --no-interaction \
    ${OCI_CONFIGURE}
  rm -rf /tmp/pie
fi

echo "extension=oci8.so" > /etc/php/${PHP_VERSION}/mods-available/oci8.ini
phpenmod oci8

apt remove -y php${PHP_VERSION}-dev make

# cleanup
apt clean
apt autoremove -y
rm -rf /var/lib/apt/lists/*
