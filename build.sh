#!/bin/sh
# Builds dist/public, the static assets of *.webpodsandbox.top: for every SDK version in versions,
# v<version>/ with preview-relay.html, preview-relay.js and preview-serviceworker.js (from that
# version's @webpodjs/sdk: its tarball in webpodjs/webpod's release, else npm) and webpod-preview.json; and
# _headers (headers.mjs). A version is served once it is released, before it is on npm. With <version>, also that
# version: from <@webpodjs/sdk dist> when given (one built from webpodjs/webpod's packages/sdk), from its release
# otherwise. deploy.sh adds it to versions once
# it is deployed (dist/new-version).
# Usage: build.sh [<version> [<@webpodjs/sdk dist>]]   (npm run build: the versions listed)
#   <@webpodjs/sdk dist>: webpod's packages/sdk/dist (npm run build, after scripts/release/version.mjs for a
#   release), or package/dist of a release's webpodjs-sdk-<version>.tgz.
# A listed version that is not released yet (no release, not on npm) fails the build, after waiting WEBPOD_RELEASE_WAIT
# seconds for its release (default 0; CI waits, so that a pull request opened at the release goes green once it is out).
set -eu
here=$(cd "$(dirname "$0")" && pwd)
new=${1:-}
new=${new#v}
dist=${2:-}
out=$here/dist/public
rm -rf "$here/dist"
mkdir -p "$out"
is_version() { echo "$1" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$'; }
put() { # put <version> <directory with the SDK's files>
  mkdir -p "$out/v$1"
  for f in preview-relay.html preview-relay.js preview-serviceworker.js; do
    [ -f "$2/$f" ] || { echo "no $f in $2 (version $1)" >&2; exit 1; }
    cp "$2/$f" "$out/v$1/$f"
  done
  # Any app may embed these origins: their names are random per preview, and browsers partition
  # their service workers by the embedding site.
  printf '{ "hosts": ["*"] }\n' > "$out/v$1/webpod-preview.json"
}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
from_release() { # from_release <version>: the directory of that @webpodjs/sdk's dist, from webpodjs/webpod's release v<version>
  # (its webpodjs-sdk-<version>.tgz, checked against the release's SHA256SUMS): a version is served once it is
  # released, before it is on npm (docs/contributing/release.md). npm when the release has no tarball.
  mkdir "$tmp/$1"
  base=https://github.com/webpodjs/webpod/releases/download/v$1
  if (cd "$tmp/$1" && curl -fsSL --retry 3 "$base/SHA256SUMS" -o SHA256SUMS && curl -fsSL --retry 3 "$base/webpodjs-sdk-$1.tgz" -o "webpodjs-sdk-$1.tgz" \
    && grep " webpodjs-sdk-$1.tgz\$" SHA256SUMS > .sum && { shasum -a 256 -c .sum 2> /dev/null || sha256sum -c .sum; } > /dev/null) 2> /dev/null; then
    (cd "$tmp/$1" && tar -xzf "webpodjs-sdk-$1.tgz")
  else
    echo "== @webpodjs/sdk@$1 from npm (no checked tarball in its release)" >&2
    rm -rf "$tmp/$1" && mkdir "$tmp/$1"
    (cd "$tmp/$1" && npm pack --silent "@webpodjs/sdk@$1" > /dev/null && tar -xzf "webpodjs-sdk-$1.tgz")
  fi
  echo "$tmp/$1/package/dist"
}
released() { # released <version>: waits for (WEBPOD_RELEASE_WAIT), or fails without, its release (or the SDK on npm)
  deadline=$(($(date +%s) + ${WEBPOD_RELEASE_WAIT:-0}))
  until curl -fsSL -o /dev/null "https://github.com/webpodjs/webpod/releases/download/v$1/SHA256SUMS" 2> /dev/null ||
    npm view "@webpodjs/sdk@$1" version 2> /dev/null | grep -q .; do
    [ "$(date +%s)" -lt "$deadline" ] || { echo "v$1: not released (no webpodjs/webpod release v$1, not on npm): a version is listed once its release is out (README \"Deploy a version\")" >&2; exit 1; }
    echo "== v$1: waiting for its release" >&2
    sleep 60
  done
}
for v in $(grep -v '^#' "$here/versions"); do
  is_version "$v" || { echo "versions: not a version: $v" >&2; exit 1; }
  [ "$v" = "$new" ] && continue
  released "$v"
  put "$v" "$(from_release "$v")"
done
if [ -n "$new" ]; then
  is_version "$new" || { echo "not a version: $new" >&2; exit 1; }
  if [ -n "$dist" ]; then
    # The SDK's VERSION must be this version: its default relay URL names the directory.
    # (dist/version.js; before 0.1.4 dist/index.js)
    grep -qs "VERSION = \"$new\"" "$dist/version.js" "$dist/index.js" || echo "warning: $dist/version.js is not VERSION $new" >&2
  else
    dist=$(from_release "$new")
  fi
  put "$new" "$dist"
  echo "$new" > "$here/dist/new-version"
fi
# _headers, with the rules of the versions from 0.3.0 on (headers.mjs)
node "$here/headers.mjs" $(cd "$out" && ls -d v* | sed 's/^v//') > "$out/_headers"
echo "== dist/public: $(find "$out" -type f | wc -l | tr -d ' ') files, versions $(cd "$out" && ls -d v* | tr '\n' ' ')"
