#!/usr/bin/env bash
# the full variant: the slim image plus the browser, PDF rendering and font packages. Runs in the Dockerfile's
# "full" stage, which is FROM slim - everything both variants need belongs in build.sh.
set -e

export DEBIAN_FRONTEND=noninteractive
export TERM=linux

apt-get update

echo ttf-mscorefonts-installer msttcorefonts/accepted-mscorefonts-eula \
    select true | debconf-set-selections

apt-get install -y --no-install-recommends \
  chromium \
  pngquant \
  ttf-mscorefonts-installer \
  xfonts-base \
  xfonts-75dpi

# wkhtmltopdf with patched qt, bind-mounted read-only at /tmp/packages by the Dockerfile.
# Its font dependencies (xfonts-*) are installed above. The deb installs straight into
# /usr/local/bin (wkhtmltopdf + wkhtmltoimage), so no symlink is needed.
dpkg -i /tmp/packages/wkhtmltox_*_${TARGETARCH}.deb

# cleanup
apt-get clean
apt-get autoremove -y
rm -rf /var/lib/apt/lists/*
