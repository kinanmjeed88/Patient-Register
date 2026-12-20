#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STUDIO="$ROOT/third_party/echo-report-studio"
OUTPUT="$ROOT/assets/echo_studio"

if [[ ! -f "$STUDIO/package-lock.json" || ! -f "$STUDIO/package.json" ]]; then
  echo "Echo Report Studio source package is missing" >&2
  exit 1
fi

ELECTRON_SKIP_BINARY_DOWNLOAD=1 npm ci --prefix "$STUDIO"
npm run build --prefix "$STUDIO"

rm -rf "$OUTPUT"
mkdir -p "$OUTPUT"
cp -R "$STUDIO/dist/." "$OUTPUT/"
echo "Bundled Echo Report Studio into assets/echo_studio"
