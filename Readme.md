# custom PHP docker image
[![Build and Push to GHCR](https://github.com/fduarte42/docker-php/actions/workflows/docker-build.yml/badge.svg)](https://github.com/fduarte42/docker-php/actions/workflows/docker-build.yml)

PHP-FPM and Apache in one image, for PHP 5.6 to 8.6 on amd64 and arm64. The usual extensions, Composer and
Node.js are included. Xdebug, Oracle (oci8), SourceGuardian and ChartDirector are available as add-ons for
selected versions. Images are rebuilt weekly or monthly, depending on the PHP version.

**[Pick a tag](https://fduarte42.github.io/docker-php/)** |
**[Documentation](https://fduarte42.github.io/docker-php/docs.html)**

```bash
docker run -d -p 8080:80 -v "$PWD":/var/www/html ghcr.io/fduarte42/docker-php:8.5-slim
```

The images are published to [GHCR](https://github.com/users/fduarte42/packages/container/package/docker-php) and
[Docker Hub](https://hub.docker.com/r/fduarte42/docker-php).

To build them yourself or work on this repository, see [repo.md](repo.md).
