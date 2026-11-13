#!/usr/bin/env bash
# Run the browser walk-through (tests/ui-demo.mjs) in a Playwright container. Screenshots go to tests/out/.
set -euo pipefail
cd "$(dirname "$0")/.."
DOCKER=${DOCKER:-docker}
mkdir -p tests/out
$DOCKER run --rm --network host --ipc host -v "$PWD:/repo:ro" -v "$PWD/tests/out:/repo/tests/out" -w /tmp \
  mcr.microsoft.com/playwright:v1.65.0-noble sh -c \
  "npm install --silent --no-audit --no-fund playwright@1.65.0 >/dev/null 2>&1 && cp /repo/tests/ui-demo.mjs /tmp/ui-demo.mjs && node /tmp/ui-demo.mjs"
