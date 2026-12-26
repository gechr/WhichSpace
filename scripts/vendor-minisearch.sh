#!/usr/bin/env bash

# Downloads MiniSearch, which the website's search uses, and minifies it with
# Hugo. `make update` has Clover move the pins below, then runs this. Read the
# changes it prints before you commit, as this code runs on the website.

set -euo pipefail
${TRACE:+set -x}

# clover: provider=npm id=minisearch package=minisearch constraint=minor cooldown=1w
VERSION=7.3.0
# clover: from=minisearch value=sha256 pattern=minisearch-<version>.tgz
SHA256=0a6204557f38083dd1c91d31add517e155d46e3ce27ae0a10bc52ec5442d4275

SCRIPT=${0##*/}
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
OUTPUT=$ROOT/Website/assets/vendor/minisearch.js
HUGO=${HUGO:-hugo}

BOLD='' DIM='' NORMAL='' RED='' BLUE='' MAGENTA='' GREEN='' BRIGHT_GREEN='' BRIGHT_YELLOW=''
if [[ -t 1 ]]; then
  BOLD=$'\033[1m'
  DIM=$'\033[2m'
  NORMAL=$'\033[m'
  RED=$'\033[31m'
  GREEN=$'\033[32m'
  BLUE=$'\033[34m'
  MAGENTA=$'\033[35m'
  BRIGHT_GREEN=$'\033[92m'
  BRIGHT_YELLOW=$'\033[93m'
fi

_usage() {
  echo -e "${BOLD}${BRIGHT_YELLOW}Usage${NORMAL}

  ${BOLD}${BRIGHT_GREEN}$SCRIPT${NORMAL} ${RED}[options]${NORMAL}

  Does nothing if version $VERSION is already in place.

${BOLD}${BRIGHT_YELLOW}Miscellaneous${NORMAL}

  ${RED}-f${NORMAL}, ${RED}--force${NORMAL}  Download it again anyway
  ${RED}-h${NORMAL}, ${RED}--help${NORMAL}   Print help

${BOLD}${BRIGHT_YELLOW}Environment${NORMAL}

  ${MAGENTA}HUGO${NORMAL}  Hugo command to minify with ${DIM}(default: hugo)${NORMAL}" >&2
  exit "$1"
}

_error() {
  echo -e "${RED}error:${NORMAL} $*" >&2
  exit 1
}

_info() {
  echo -e "${BLUE}info:${NORMAL} $*" >&2
}

_success() {
  echo -e "${GREEN}success:${NORMAL} $*" >&2
}

# Runs the file through a one-page Hugo site, as Hugo has a minifier built in
_minify() {
  local source=$1 site=$2
  mkdir -p "$site/assets" "$site/layouts"
  cp "$source" "$site/assets/minisearch.js"
  echo 'disableKinds = ["taxonomy", "term", "rss", "sitemap", "404"]' >"$site/hugo.toml"
  echo '{{ (resources.Get "minisearch.js" | js.Build (dict "format" "esm" "minify" true)).Publish }}' >"$site/layouts/home.html"
  "$HUGO" build --quiet --panicOnWarning --source "$site" >&2
  cat "$site/public/minisearch.js"
}

_download() {
  local version=$1 dir=$2
  mkdir -p "$dir"
  curl -fsSL -o "$dir/package.tgz" "https://registry.npmjs.org/minisearch/-/minisearch-$version.tgz" >&2
}

_extract() {
  tar -xzf "$1/package.tgz" -C "$1" package/dist/es/index.js package/LICENSE.txt
}

_main() {
  local force=$1 previous
  if [[ -z "$force" ]] && grep -qsF "MiniSearch $VERSION " "$OUTPUT"; then
    exit 0
  fi

  TEMP=$(mktemp -d)
  trap 'rm -rf "$TEMP"' EXIT

  _info "Downloading MiniSearch $VERSION"
  _download "$VERSION" "$TEMP/new"
  echo "$SHA256  $TEMP/new/package.tgz" | shasum -a 256 -c - &>/dev/null || _error "The download does not match its pinned checksum"
  _extract "$TEMP/new"

  previous=$(sed -nE '2s/^MiniSearch ([0-9.]+) .*/\1/p' "$OUTPUT" 2>/dev/null || :)
  if [[ -n "$previous" && "$previous" != "$VERSION" ]]; then
    _download "$previous" "$TEMP/old"
    _extract "$TEMP/old"
    _info "Changes from $previous to $VERSION"
    diff -u --label "$previous" --label "$VERSION" "$TEMP/old/package/dist/es/index.js" "$TEMP/new/package/dist/es/index.js" || :
  fi

  {
    printf '/*!\nMiniSearch %s - https://github.com/lucaong/minisearch\n\n' "$VERSION"
    cat "$TEMP/new/package/LICENSE.txt"
    echo '*/'
    _minify "$TEMP/new/package/dist/es/index.js" "$TEMP/site"
  } >"$TEMP/minisearch.js"

  mkdir -p "${OUTPUT%/*}"
  mv "$TEMP/minisearch.js" "$OUTPUT"
  _success "Updated MiniSearch to $VERSION"
}

FORCE=''
while [[ -n "${1:-}" ]]; do
  case "$1" in
    -f | --force) FORCE=1 ;;
    -h | --help) _usage 0 ;;
    *) _error "Unknown argument: $1" ;;
  esac
  shift
done

_main "$FORCE"
