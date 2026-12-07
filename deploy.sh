#!/bin/sh
# Deploys the Worker with dist/public (build.sh) as its static assets. Versions add up: older ones stay, for apps
# still on them. A version build.sh added (dist/new-version) goes into versions once it is deployed: commit that file.
# Usage: deploy.sh [<wrangler deploy options>...]   (npm run deploy; webpodsandbox.top: npm run deploy -- --env production)
# Needs `npx wrangler login` (or CLOUDFLARE_API_TOKEN), which Workers Builds provides.
set -eu
cd "$(dirname "$0")"
[ -f dist/public/_headers ] || { echo "run build.sh first (npm run build)" >&2; exit 1; }
new=$(cat dist/new-version 2>/dev/null || true)
# A deploy replaces the site with dist/public: every SDK version published from the oldest one listed on must be in it.
node check-versions.mjs versions $new
npx wrangler deploy "$@"
if [ -n "$new" ] && ! grep -qx "$new" versions; then
  echo "$new" >> versions && echo "== added $new to versions: commit it"
fi
