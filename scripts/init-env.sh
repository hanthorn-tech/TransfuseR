#!/usr/bin/env bash
# Create .env from .env.example with random secrets. Does nothing if .env exists.
set -euo pipefail
cd "$(dirname "$0")/.."
[ -f .env ] && exit 0
while IFS= read -r line; do
  if [[ "$line" == *__GENERATE__* ]]; then
    line="${line/__GENERATE__/$(head -c 18 /dev/urandom | od -An -tx1 | tr -d ' \n')}"
  fi
  if [[ "$line" == *__SHORT__* ]]; then
    line="${line/__SHORT__/$(head -c 4 /dev/urandom | od -An -tx1 | tr -d ' \n')}"
  fi
  printf '%s\n' "$line"
done < .env.example > .env
chmod 600 .env
echo "created .env with generated secrets"
