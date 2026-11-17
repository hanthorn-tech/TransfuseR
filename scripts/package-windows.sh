#!/usr/bin/env bash
# Build the TransfuseR for Windows package (stand-alone, no Docker on the Windows computer):
#   scripts/package-windows.sh <downloads folder> <data file .tfr> <output folder>
#
# The downloads folder holds the Windows builds of the bundled programs (fetch them with --fetch first):
#   pgsql.zip (PostgreSQL 16 binaries), jre.zip (Eclipse Temurin 21 JRE), keycloak.zip (Keycloak 26.0.8, the same version as
#   compose.yaml), node.zip (Node.js 22), pandoc.zip (pandoc), tinytex.zip (TinyTeX, for the PDF reports).
# The web application is built here as a self-contained server (NEXT_OUTPUT=standalone) from the committed sources (HEAD).
# R itself is not bundled: setup uses the R installed on the Windows computer and installs the R packages from CRAN.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ "${1:-}" = "--fetch" ]; then
  d=${2:?"usage: scripts/package-windows.sh --fetch <downloads folder>"}; mkdir -p "$d"
  get() { [ -s "$d/$2" ] || curl -sSfL -o "$d/$2" "$1"; echo "  $2"; }
  get https://get.enterprisedb.com/postgresql/postgresql-16.16-1-windows-x64-binaries.zip pgsql.zip
  get https://github.com/keycloak/keycloak/releases/download/26.0.8/keycloak-26.0.8.zip keycloak.zip
  get https://nodejs.org/dist/v22.23.5/node-v22.23.5-win-x64.zip node.zip
  get "https://github.com/adoptium/temurin21-binaries/releases/download/jdk-21.0.13%2B9/OpenJDK21U-jre_x64_windows_hotspot_21.0.13_9.zip" jre.zip
  get https://github.com/jgm/pandoc/releases/download/3.14/pandoc-3.14-windows-x86_64.zip pandoc.zip
  get https://github.com/rstudio/tinytex-releases/releases/download/v2026.11/TinyTeX-v2026.11.zip tinytex.zip
  exit 0
fi
dl=${1:?"usage: scripts/package-windows.sh <downloads folder> <data file .tfr> <output folder>"}; data=${2:?"data file"}; outdir=${3:?"output folder"}
DOCKER=${DOCKER:-docker}
for f in pgsql.zip jre.zip keycloak.zip node.zip pandoc.zip tinytex.zip; do [ -s "$dl/$f" ] || { echo "$dl/$f is missing: run scripts/package-windows.sh --fetch $dl"; exit 1; }; done
[ -s "$data" ] || { echo "$data is missing: make it with scripts/windows-data.sh"; exit 1; }
build=$(head -1 VERSION); slug=$(echo "$build" | tr ' ' '-')
name="TransfuseR-Windows-$slug"
stage=$(mktemp -d); trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/app" "$stage/tools" "$stage/pkg/$name/payload" "$stage/pkg/$name/data"

echo "1. Web application (self-contained server)"
git archive HEAD web | tar -x -C "$stage"
$DOCKER run --rm -v "$stage/web:/app" -w /app -e NEXT_TELEMETRY_DISABLED=1 -e NEXT_OUTPUT=standalone node:22-bookworm-slim \
  sh -c "npm install --no-audit --no-fund >/dev/null 2>&1 && npm run build >/dev/null && chown -R $(id -u):$(id -g) /app"
cp -r "$stage/web/.next/standalone" "$stage/app/web"
mkdir -p "$stage/app/web/.next"; cp -r "$stage/web/.next/static" "$stage/app/web/.next/static"
[ -d "$stage/web/public" ] && cp -r "$stage/web/public" "$stage/app/web/public"
rm -rf "$stage/app/web/node_modules/@img" "$stage/app/web/node_modules/sharp"   # Linux image libraries; the application uses none
if find "$stage/app/web" -name '*.node' | grep -q .; then echo "A native module is left in the web application:"; find "$stage/app/web" -name '*.node'; exit 1; fi

echo "2. Dashboard, reports and importers (R)"
git archive HEAD r shiny reports VERSION LICENSE THIRD-PARTY-NOTICES.md SECURITY.md | tar -x -C "$stage/app"
rm -rf "$stage/app/r/tests" "$stage/app/reports/out"

echo "3. Bundled programs"
x() { unzip -q "$dl/$1" -d "$stage/x-$1"; }
x pgsql.zip; mkdir -p "$stage/tools/pgsql"
for p in bin lib share; do cp -r "$stage/x-pgsql.zip/pgsql/$p" "$stage/tools/pgsql/"; done
cp "$stage/x-pgsql.zip/pgsql/server_license.txt" "$stage/x-pgsql.zip/pgsql/commandlinetools_3rd_party_licenses.txt" "$stage/tools/pgsql/" 2>/dev/null || true
rm -rf "$stage/tools/pgsql/bin/stackbuilder"* "$stage/tools/pgsql/bin/pgAdmin"*
x jre.zip; mv "$stage"/x-jre.zip/* "$stage/tools/jre"
x keycloak.zip; mv "$stage"/x-keycloak.zip/keycloak-* "$stage/tools/keycloak"
x node.zip; mkdir -p "$stage/tools/node"; cp "$stage"/x-node.zip/node-*/node.exe "$stage"/x-node.zip/node-*/LICENSE "$stage/tools/node/"
x pandoc.zip; mkdir -p "$stage/tools/pandoc"; cp "$stage"/x-pandoc.zip/pandoc-*/pandoc.exe "$stage"/x-pandoc.zip/pandoc-*/COPYRIGHT* "$stage/tools/pandoc/"
x tinytex.zip; mv "$stage/x-tinytex.zip/TinyTeX" "$stage/tools/TinyTeX"
[ -f "$stage/tools/jre/bin/java.exe" ] && [ -f "$stage/tools/keycloak/bin/kc.bat" ] && [ -f "$stage/tools/pgsql/bin/initdb.exe" ] \
  && [ -d "$stage/tools/TinyTeX/bin/windows" ] || { echo "A bundled program is not where the setup expects it."; exit 1; }

echo "4. Package"
(cd "$stage" && zip -qr -9 "pkg/$name/payload/app.zip" app && zip -qr -6 "pkg/$name/payload/tools.zip" tools)
for f in "Setup TransfuseR.cmd" "Start TransfuseR.cmd" "Stop TransfuseR.cmd" "TransfuseR status.cmd" TransfuseR.ps1 README.txt; do
  sed 's/\r$//; s/$/\r/' "windows/$f" > "$stage/pkg/$name/$f"      # Windows line endings
done
if LC_ALL=C grep -q $'[^\t\r -~]' "windows/TransfuseR.ps1"; then echo "windows/TransfuseR.ps1 must be ASCII only (Windows PowerShell 5.1)."; exit 1; fi
cp "$data" "$stage/pkg/$name/data/transfuser-data.tfr"
mkdir -p "$outdir"; outdir=$(cd "$outdir" && pwd)
rm -f "$outdir/$name.zip"
(cd "$stage/pkg" && zip -qr -0 "$outdir/$name.zip" "$name")
sha=$(sha256sum "$outdir/$name.zip" | cut -d' ' -f1)
echo "$sha  $name.zip" > "$outdir/$name.zip.sha256"
echo "   $outdir/$name.zip  $(du -h "$outdir/$name.zip" | cut -f1)  sha256 $sha"
