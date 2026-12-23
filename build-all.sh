#!/usr/bin/env bash
set -e

# informational, on stderr so it never pollutes the tag list that -L writes to stdout
if [ "$GITHUB_ACTIONS" = "true" ]; then
  echo "Running inside GitHub Actions" >&2
  BASE_IMAGENAME=ghcr.io/fduarte42/docker-php
else
  echo "Running locally" >&2
  BASE_IMAGENAME=fduarte42/docker-php
fi

PLATFORMS=linux/amd64,linux/arm64
BUILD_SLIM=true
BUILD_NONE_SLIM=true
LOCAL_BUILD=false
# appended to every tag produced and to the tag every derived flavor resolves its FROM against.
# CI builds one platform per runner into "-amd64"/"-arm64" tags and merges them afterwards.
TAG_SUFFIX=""
LIST_ONLY=false
MATRIX_ONLY=false
VERIFY=false
# absolute, because the build loop runs from build/
ROOT=$(cd "$(dirname "$0")" && pwd)

# VERSION_TABLE, has() and known_versions() - what each PHP version gets
source "$ROOT/versions.sh"

function tag_args() {
  local TAG="$1$TAG_SUFFIX"

  if [ "$GITHUB_ACTIONS" = "true" ]; then
    echo "-t ghcr.io/fduarte42/docker-php:$TAG -t docker.io/fduarte42/docker-php:$TAG"
  else
    echo "-t fduarte42/docker-php:$TAG"
  fi
}

# build_args [stage] - with a stage, only that one ignores the cache in a local build
function build_args() {
  if [ "$LOCAL_BUILD" = true ]; then
    if [ -n "$1" ]; then echo "--load --pull --no-cache-filter $1"; else echo "--load --pull --no-cache"; fi
  else
    echo "--push --pull"
  fi
}

# build <tag> <dockerfile> [extra docker buildx args...]
# $TAG_SUFFIX is applied to the tag; $V is the version currently being built.
function build() {
  local TAG="$1"; shift
  local DOCKERFILE="$1"; shift

  if [ "$LIST_ONLY" = true ]; then
    # unsuffixed on purpose - consumers (the CI merge job) append the arch suffix themselves
    echo "$TAG"
    return 0
  fi

  # The base/slim images compile valkey_glide in a separate valkey-glide-builder stage. Cache just
  # that stage in the registry so an unchanged build-valkey-glide.sh does not recompile the rust
  # core on every run. Deliberately NOT a whole-image cache: that would freeze the build.sh apt
  # layer and defeat the point of rebuilding weekly. Slim and full share the ref on purpose:
  # the builder stage does not depend on the variant.
  local CACHE_ARGS="" VALKEY_ARGS=""
  if [ "$DOCKERFILE" = Dockerfile ]; then
    # no default in the Dockerfile on purpose - the table decides
    VALKEY_ARGS="--build-arg VALKEY_GLIDE=$(has "$V" valkey-glide && echo yes || echo no)"
  fi
  # for pie's GitHub API calls; a secret, not a build arg - image layers and the builder cache are public
  local SECRET_ARGS=""
  if [ -n "$GITHUB_TOKEN" ]; then
    SECRET_ARGS="--secret id=github_token,env=GITHUB_TOKEN"
  fi
  if [ "$GITHUB_ACTIONS" = "true" ] && [ "$DOCKERFILE" = Dockerfile ]; then
    local CACHE_REF="ghcr.io/fduarte42/docker-php:cache-valkey-glide-${V}${TAG_SUFFIX}"
    # --pull must match the main build below, otherwise the two can resolve different
    # debian:trixie-slim digests and the builder stage misses the cache it just wrote
    docker buildx build --platform $PLATFORMS --target valkey-glide-builder --pull \
      --build-arg PHP_VERSION="$V" $VALKEY_ARGS $SECRET_ARGS \
      --cache-from type=registry,ref=$CACHE_REF \
      --cache-to type=registry,ref=$CACHE_REF,mode=max \
      --output type=cacheonly \
      -f "$DOCKERFILE" .
    CACHE_ARGS="--cache-from type=registry,ref=$CACHE_REF"
  fi

  docker buildx build --platform $PLATFORMS $(build_args "$FRESH_STAGE") $CACHE_ARGS $VALKEY_ARGS $SECRET_ARGS \
    --build-arg BASE_IMAGENAME=$BASE_IMAGENAME \
    --build-arg PHP_VERSION="$V" \
    --build-arg TAG_SUFFIX="$TAG_SUFFIX" \
    "$@" -f "$DOCKERFILE" $(tag_args "$TAG") .

  # right after the tag, so a broken base stops the run before its flavors are built FROM it
  if [ "$VERIFY" = true ]; then
    "$ROOT/verify-image.sh" "$BASE_IMAGENAME:$TAG$TAG_SUFFIX" "$TAG"
  fi
}

while getopts "p:t:slnLMVh" opt; do
  case $opt in
    p)
      PLATFORMS="$OPTARG"
      ;;
    t)
      TAG_SUFFIX="$OPTARG"
      ;;
    s)
      BUILD_SLIM=true
      BUILD_NONE_SLIM=false
      ;;
    n)
      BUILD_SLIM=false
      BUILD_NONE_SLIM=true
      ;;
    l)
      LOCAL_BUILD=true
      ;;
    L)
      LIST_ONLY=true
      ;;
    M)
      MATRIX_ONLY=true
      ;;
    V)
      VERIFY=true
      ;;
    h)
      echo "Usage: $0 [OPTIONS] [PHP_VERSIONS...]"
      echo ""
      echo "OPTIONS:"
      echo "  -p PLATFORMS    Comma-separated list of platforms (e.g., linux/amd64,linux/arm64)"
      echo "  -t SUFFIX       Append SUFFIX to every tag built and to every FROM it resolves"
      echo "  -s              Build only slim versions"
      echo "  -n              Skip slim versions"
      echo "  -l              Local build only (do not push)"
      echo "  -L              List the tags that would be built (unsuffixed) and exit"
      echo "  -M              Print the versions as a JSON list for the CI job matrix and exit"
      echo "  -V              Run verify-image.sh on every tag right after building it (stops on"
      echo "                  the first failure; the platform must be this host's architecture)"
      echo "  -h              Show this help message"
      echo ""
      echo "EXAMPLES:"
      echo "  $0 8.4                           # Build 8.4 for default platforms"
      echo "  $0 -p linux/amd64 8.4            # Build 8.4 for amd64 only"
      echo "  $0 -s 8.4                        # Build only slim variant of 8.4"
      echo "  $0 -n 8.4                        # Build 8.4 skipping slim versions"
      echo "  $0 -l 8.4                        # Build 8.4 locally without pushing"
      echo "  $0 -p linux/arm64 -s 8.3 8.4    # Build slim variants of 8.3 and 8.4 for arm64 only"
      echo "  $0 -p linux/arm64 -t -arm64 8.4  # Build 8.4 arm64 only, into ...:8.4-arm64 etc"
      echo "  $0 -L -n 8.4                     # Print the full-variant tags for 8.4, build nothing"
      echo "  $0 -M 7.4 8.2                    # Print the CI matrix for 7.4 and 8.2"
      echo "  $0 -l -V -p linux/amd64 -s 8.4   # Build slim 8.4 locally and verify each tag"
      exit 0
      ;;
    *)
      echo "Invalid option: -$OPTARG" >&2
      exit 1
      ;;
  esac
done

shift $((OPTIND - 1))

if [ "$#" -gt 0 ]; then
  VERSIONS="$*"
else
  VERSIONS=$(for V in $(known_versions); do has "$V" default && echo "$V"; done)
fi

for V in $VERSIONS; do
  if ! known_versions | grep -qxF "$V"; then
    echo "Unknown PHP version '$V' - add it to VERSION_TABLE in versions.sh (known: $(known_versions | xargs))" >&2
    exit 1
  fi
done

# stdout only, like -L: the CI prepare job feeds this straight into its build/merge matrix
if [ "$MATRIX_ONLY" = true ]; then
  printf '["%s"]\n' "$(echo $VERSIONS | sed 's/ /","/g')"
  exit 0
fi

cd build

for V in $VERSIONS; do
    # The bases come first, full right after slim: full is slim plus one layer (stage "full" is FROM slim), and
    # building it while slim is still in the builder's cache is what makes the two share their layers.
    FRESH_STAGE=""
    if [ "$BUILD_SLIM" = true ] && has "$V" slim; then
      build "$V-slim"                     Dockerfile --target slim
      # -l ignores the cache; for full, that must not rebuild the slim stage from a moment ago
      FRESH_STAGE=full
    fi
    if [ "$BUILD_NONE_SLIM" = true ]; then
      build "$V"                          Dockerfile --target full
    fi
    FRESH_STAGE=""

    if [ "$BUILD_SLIM" = true ] && has "$V" slim; then
      build "$V-slim-debug"               Dockerfile-debug --build-arg FLAVOR="-slim"

      if has "$V" oci; then
        # slim oracle version
        build "$V-slim-oci"                Dockerfile-oci --build-arg FLAVOR="-slim"
        build "$V-slim-oci-debug"          Dockerfile-oci --build-arg FLAVOR="-slim-debug"
      fi

      if has "$V" sourceguardian; then
        # sourceguardian
        build "$V-slim-sourceguardian"     Dockerfile-sourceguardian --build-arg FLAVOR="-slim"

        if has "$V" oci; then
          # sourceguardian with oracle
          build "$V-slim-oci-sourceguardian" Dockerfile-sourceguardian --build-arg FLAVOR="-slim-oci"
        fi
      fi
    fi

    if [ "$BUILD_NONE_SLIM" = true ]; then
      build "$V-debug"                      Dockerfile-debug

      if has "$V" oci; then
          # oracle
          build "$V-oci"                     Dockerfile-oci
          build "$V-oci-debug"               Dockerfile-oci --build-arg FLAVOR="-debug"
      fi

      if has "$V" sourceguardian; then
          # sourceguardian
          build "$V-sourceguardian"          Dockerfile-sourceguardian

          if has "$V" oci; then
              # sourceguardian with oracle
              build "$V-oci-sourceguardian"  Dockerfile-sourceguardian --build-arg FLAVOR="-oci"
          fi
      fi

      if has "$V" chartdirector; then
          # chartdirector
          build "$V-chartdirector"           Dockerfile-chartdirector
          build "$V-chartdirector-debug"     Dockerfile-chartdirector --build-arg FLAVOR="-debug"
      fi
    fi
done

cd ..
