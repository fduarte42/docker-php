#!/bin/bash
# Assembles the GitHub Pages site: site/ plus tags.txt, the list of every published tag. The page's tag
# picker only offers what is in tags.txt, so it cannot drift from what CI builds.
# It also writes updated.txt ("<version> <date>"), which the version table shows. The dates come from Docker Hub
# at build time because its API sends no CORS header, so the page can't ask for them itself; pages.yml therefore
# redeploys after every image build. Without the dates the site still builds and the page leaves them out.
#
# php.txt ("<version> <package version> <date>") is the PHP inside the published images. Reading it pulls
# every X.Y-slim image (~430 MB each), so that only happens with -u, which pages.yml passes after an image build.
# Otherwise, and for a version that can't be read, the values of the live site are kept.
# Preview: ./build-site.sh && python3 -m http.server -d _site 8000
set -euo pipefail
cd "$(dirname "$0")"
READ_IMAGES=
if [ "${1:-}" = -u ]; then READ_IMAGES=1; shift; fi
OUT=${1:-_site}

. ./versions.sh
mkdir -p "$OUT"
cp -R site/. "$OUT/"
./build-all.sh -L $(known_versions) > "$OUT/tags.txt"
[ -s "$OUT/tags.txt" ] || { echo "build-site: empty tag list" >&2; exit 1; }

# When each version's public tags last moved. The oldest of its tags counts, so a half-finished merge does not
# look up to date. Only tags in tags.txt are looked at, not the per-arch and cache tags.
hub_dates() {
  local url="https://hub.docker.com/v2/repositories/fduarte42/docker-php/tags?page_size=100" page
  while [ -n "$url" ]; do
    page=$(curl -fsS --max-time 30 --retry 5 --retry-all-errors "$url") || return 1
    jq -r '.results[] | "\(.name) \(.last_updated[:10])"' <<< "$page" || return 1
    url=$(jq -r '.next // empty' <<< "$page") || return 1
  done
}
rm -f "$OUT/updated.txt"
if DATES=$(hub_dates); then
  awk 'NR == FNR { published[$1]; next }
       $1 in published { split($1, p, "-"); v = p[1]; if (!(v in d) || $2 < d[v]) d[v] = $2 }
       END { for (v in d) print v, d[v] }' "$OUT/tags.txt" - <<< "$DATES" | sort > "$OUT/updated.txt"
else
  echo "build-site: no dates from Docker Hub, the version table will not show them" >&2
fi

# Prints "<version> <package version> <date>" for the PHP in X.Y-slim, the date being "Build Date" of php -i
php_in_image() {
  local v=$1 tag=$1-slim ref out
  grep -qx "$tag" "$OUT/tags.txt" || tag=$v    # from 8.7 on the plain tag is the slim image
  ref=ghcr.io/fduarte42/docker-php:$tag        # GHCR: no pull limit for anonymous clients
  # -n: some extensions print a "Build Date" of their own
  out=$(docker run --rm --pull always --quiet --entrypoint bash "$ref" -euo pipefail -c '
    export TZ=UTC
    package=$(dpkg-query -W -f "\${Version}" "php$1-cli")
    package=${package#*:}    # epoch
    day=$(php -n -i | sed -n "s/^Build Date => //p")
    # 5.6 has no such line; the binary carries the same time as its mtime
    [ -n "$day" ] || day=$(stat -c %y "/usr/bin/php$1")
    echo "$1 ${package%%+*} $(date -d "$day" +%F)"' _ "$v") || return 1
  # a runner has no room for all of them; elsewhere they are left alone, they may have been there before
  [ "${GITHUB_ACTIONS:-}" != true ] || docker rmi "$ref" > /dev/null || true
  echo "$out"
}

LIVE=$(curl -fs --max-time 30 https://fduarte42.github.io/docker-php/php.txt) ||
  { LIVE=; echo "build-site: no php.txt on the live site to fall back to" >&2; }
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
if [ -n "$READ_IMAGES" ]; then
  for v in $(known_versions); do
    echo "build-site: reading the PHP version of $v from its image" >&2
    php_in_image "$v" > "$TMP/$v.txt" || true
  done
fi
rm -f "$OUT/php.txt"
for v in $(known_versions); do
  if [ -s "$TMP/$v.txt" ]; then
    cat "$TMP/$v.txt"
  else
    [ -z "$READ_IMAGES" ] || echo "build-site: could not read the PHP version of $v, keeping the live value" >&2
    awk -v v="$v" '$1 == v' <<< "$LIVE"
  fi
done > "$TMP/php.txt"
if [ -s "$TMP/php.txt" ]; then cp "$TMP/php.txt" "$OUT/php.txt"; fi
echo "$OUT: $(wc -l < "$OUT/tags.txt" | tr -d ' ') tags" >&2
